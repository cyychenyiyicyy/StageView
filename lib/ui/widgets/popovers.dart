import 'dart:async';

import 'package:material_ui/material_ui.dart';

import '../../camera/camera_models.dart';
import '../../canvas/ink_models.dart';
import '../../state/stage_controller.dart';

/// Floating MD3 popover deck anchored above the center bottom dock.
class StagePopoverOverlay extends StatelessWidget {
  const StagePopoverOverlay({super.key, required this.controller});

  final StageController controller;

  @override
  Widget build(BuildContext context) {
    final pop = controller.activePopover;
    if (pop == StagePopover.none) return const SizedBox.shrink();

    final Widget card = switch (pop) {
      StagePopover.pen => _PenPopoverCard(controller: controller),
      StagePopover.eraser => _EraserClearPopoverCard(controller: controller),
      StagePopover.settings => _SettingsPopoverCard(controller: controller),
      StagePopover.none => const SizedBox.shrink(),
    };

    return Positioned(
      left: 0,
      right: 0,
      bottom: 88,
      child: Center(
        child: TweenAnimationBuilder<double>(
          key: ValueKey<StagePopover>(pop),
          tween: Tween<double>(begin: 0.94, end: 1.0),
          duration: const Duration(milliseconds: 150),
          curve: Curves.easeOutCubic,
          builder: (BuildContext context, double value, Widget? child) {
            return Opacity(
              opacity: ((value - 0.94) / 0.06).clamp(0.0, 1.0),
              child: Transform.scale(scale: value, child: child),
            );
          },
          child: card,
        ),
      ),
    );
  }
}

class _PopoverShell extends StatelessWidget {
  const _PopoverShell({
    required this.title,
    required this.child,
    this.trailing,
    this.width = 320,
  });

  final String title;
  final Widget child;
  final Widget? trailing;
  final double width;

  @override
  Widget build(BuildContext context) {
    final cs = Theme.of(context).colorScheme;
    return Material(
      color: cs.surfaceContainerHighest.withValues(alpha: 0.96),
      elevation: 10,
      shadowColor: Colors.black.withValues(alpha: 0.55),
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(22),
        side: BorderSide(color: cs.outlineVariant.withValues(alpha: 0.45)),
      ),
      child: SizedBox(
        width: width,
        child: Padding(
          padding: const EdgeInsets.fromLTRB(16, 14, 16, 16),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: <Widget>[
              Row(
                mainAxisAlignment: MainAxisAlignment.spaceBetween,
                children: <Widget>[
                  Text(
                    title,
                    style: TextStyle(
                      fontSize: 13,
                      fontWeight: FontWeight.w600,
                      color: cs.onSurface,
                    ),
                  ),
                  ?trailing,
                ],
              ),
              const SizedBox(height: 12),
              child,
            ],
          ),
        ),
      ),
    );
  }
}

class _PenPopoverCard extends StatelessWidget {
  const _PenPopoverCard({required this.controller});

  final StageController controller;

  @override
  Widget build(BuildContext context) {
    final cs = Theme.of(context).colorScheme;
    final doc = controller.activeInkDocument;

    return _PopoverShell(
      title: '画笔设置',
      width: 340,
      trailing: Row(
        mainAxisSize: MainAxisSize.min,
        children: <Widget>[
          IconButton(
            key: const ValueKey<String>('pen_undo'),
            tooltip: '撤销 (Ctrl+Z)',
            visualDensity: VisualDensity.compact,
            onPressed: doc.canUndo ? () => unawaited(controller.undoInk()) : null,
            icon: const Icon(Icons.undo_rounded, size: 18),
          ),
          IconButton(
            key: const ValueKey<String>('pen_redo'),
            tooltip: '重做 (Ctrl+Y)',
            visualDensity: VisualDensity.compact,
            onPressed: doc.canRedo ? () => unawaited(controller.redoInk()) : null,
            icon: const Icon(Icons.redo_rounded, size: 18),
          ),
        ],
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: <Widget>[
          // Pen / Highlighter SegmentedButton (pure MD3)
          SizedBox(
            width: double.infinity,
            child: SegmentedButton<InkStrokeTool>(
              showSelectedIcon: false,
              segments: const <ButtonSegment<InkStrokeTool>>[
                ButtonSegment<InkStrokeTool>(
                  value: InkStrokeTool.pen,
                  icon: Icon(Icons.edit_rounded, size: 16),
                  label: Text('钢笔'),
                ),
                ButtonSegment<InkStrokeTool>(
                  value: InkStrokeTool.highlighter,
                  icon: Icon(Icons.border_color_rounded, size: 16),
                  label: Text('荧光笔'),
                ),
              ],
              selected: <InkStrokeTool>{controller.penSubTool},
              onSelectionChanged: (s) => controller.setPenSubTool(s.first),
            ),
          ),
          const SizedBox(height: 14),
          // Color swatches
          Row(
            mainAxisAlignment: MainAxisAlignment.spaceBetween,
            children: StageController.defaultPenColors.map((colorVal) {
              final isSelected = controller.penColorValue == colorVal;
              return InkResponse(
                key: ValueKey<String>('pen_color_$colorVal'),
                onTap: () => controller.setPenColor(colorVal),
                radius: 20,
                child: AnimatedContainer(
                  duration: const Duration(milliseconds: 140),
                  width: 34,
                  height: 34,
                  decoration: BoxDecoration(
                    color: Color(colorVal),
                    shape: BoxShape.circle,
                    border: Border.all(
                      color: isSelected
                          ? cs.onSurface
                          : Colors.white.withValues(alpha: 0.25),
                      width: isSelected ? 3.0 : 1.2,
                    ),
                    boxShadow: isSelected
                        ? <BoxShadow>[
                            BoxShadow(
                              color: Color(colorVal).withValues(alpha: 0.45),
                              blurRadius: 10,
                            ),
                          ]
                        : null,
                  ),
                  child: isSelected
                      ? const Icon(
                          Icons.check_rounded,
                          size: 16,
                          color: Colors.white,
                        )
                      : null,
                ),
              );
            }).toList(growable: false),
          ),
          const SizedBox(height: 14),
          // Stroke width selector (compact MD3 tonal pills — zero overflow)
          Row(
            children: StageController.defaultStrokeWidths.map((w) {
              final selected = (controller.penStrokeWidth - w).abs() < 0.2;
              final label = switch (w) {
                <= 3.5 => '细',
                <= 6.5 => '中',
                <= 10.5 => '粗',
                _ => '特粗',
              };
              return Expanded(
                child: Padding(
                  padding: const EdgeInsets.symmetric(horizontal: 3),
                  child: Material(
                    color: selected
                        ? cs.secondaryContainer
                        : cs.surfaceContainerHigh,
                    shape: RoundedRectangleBorder(
                      borderRadius: BorderRadius.circular(12),
                      side: BorderSide(
                        color: selected
                            ? cs.primary.withValues(alpha: 0.7)
                            : cs.outlineVariant.withValues(alpha: 0.4),
                      ),
                    ),
                    child: InkWell(
                      key: ValueKey<String>('pen_width_$w'),
                      borderRadius: BorderRadius.circular(12),
                      onTap: () => controller.setPenStrokeWidth(w),
                      child: Padding(
                        padding: const EdgeInsets.symmetric(
                          horizontal: 6,
                          vertical: 8,
                        ),
                        child: Row(
                          mainAxisAlignment: MainAxisAlignment.center,
                          mainAxisSize: MainAxisSize.min,
                          children: <Widget>[
                            Container(
                              width: (w * 0.85).clamp(4.0, 11.0),
                              height: (w * 0.85).clamp(4.0, 11.0),
                              decoration: BoxDecoration(
                                color: selected
                                    ? cs.onSecondaryContainer
                                    : cs.onSurfaceVariant,
                                shape: BoxShape.circle,
                              ),
                            ),
                            const SizedBox(width: 5),
                            Flexible(
                              child: Text(
                                label,
                                overflow: TextOverflow.ellipsis,
                                style: TextStyle(
                                  fontSize: 12,
                                  fontWeight: selected
                                      ? FontWeight.w600
                                      : FontWeight.w500,
                                  color: selected
                                      ? cs.onSecondaryContainer
                                      : cs.onSurface,
                                ),
                              ),
                            ),
                          ],
                        ),
                      ),
                    ),
                  ),
                ),
              );
            }).toList(growable: false),
          ),
        ],
      ),
    );
  }
}

/// Eraser popover featuring the Seewo-inspired horizontal slide-to-clear track.
class _EraserClearPopoverCard extends StatefulWidget {
  const _EraserClearPopoverCard({required this.controller});

  final StageController controller;

  @override
  State<_EraserClearPopoverCard> createState() =>
      _EraserClearPopoverCardState();
}

class _EraserClearPopoverCardState extends State<_EraserClearPopoverCard> {
  double _progress = 0.0;

  @override
  Widget build(BuildContext context) {
    final cs = Theme.of(context).colorScheme;
    final strokeCount = widget.controller.activeInkDocument.strokeCount;

    return _PopoverShell(
      title: '橡皮擦',
      width: 320,
      trailing: Text(
        strokeCount > 0 ? '当前 $strokeCount 笔' : '画面无笔迹',
        style: TextStyle(fontSize: 11.5, color: cs.onSurfaceVariant),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: <Widget>[
          Text(
            '直接在画布上滑动擦除单条笔迹，或拖动下方滑块一键清屏：',
            style: TextStyle(
              fontSize: 12,
              color: cs.onSurfaceVariant,
              height: 1.4,
            ),
          ),
          const SizedBox(height: 12),
          LayoutBuilder(
            builder: (BuildContext context, BoxConstraints constraints) {
              const thumbSize = 40.0;
              const padding = 4.0;
              final trackWidth = constraints.maxWidth;
              final maxTravel = (trackWidth - thumbSize - padding * 2)
                  .clamp(1.0, double.infinity);

              return GestureDetector(
                key: const ValueKey<String>('slide_to_clear_track'),
                onHorizontalDragUpdate: (details) {
                  setState(() {
                    _progress = (_progress + details.delta.dx / maxTravel)
                        .clamp(0.0, 1.0);
                  });
                },
                onHorizontalDragEnd: (_) {
                  if (_progress >= 0.86) {
                    unawaited(widget.controller.clearActiveInk());
                  }
                  setState(() => _progress = 0.0);
                },
                onHorizontalDragCancel: () {
                  setState(() => _progress = 0.0);
                },
                child: Container(
                  height: thumbSize + padding * 2,
                  decoration: BoxDecoration(
                    color: cs.errorContainer.withValues(alpha: 0.35),
                    borderRadius: BorderRadius.circular(999),
                    border: Border.all(
                      color: cs.error.withValues(alpha: 0.45),
                    ),
                  ),
                  child: Stack(
                    alignment: Alignment.centerLeft,
                    children: <Widget>[
                      // Animated progress fill
                      Container(
                        width: thumbSize + padding * 2 + _progress * maxTravel,
                        decoration: BoxDecoration(
                          color: cs.error.withValues(alpha: 0.28),
                          borderRadius: BorderRadius.circular(999),
                        ),
                      ),
                      // Centered label
                      Center(
                        child: Padding(
                          padding: const EdgeInsets.only(left: 26),
                          child: Text(
                            _progress >= 0.86
                                ? '松手清空全部笔迹'
                                : '向右滑动清空全部笔迹 →',
                            style: TextStyle(
                              fontSize: 12.5,
                              fontWeight: FontWeight.w600,
                              color: cs.onErrorContainer,
                            ),
                          ),
                        ),
                      ),
                      // Draggable circular MD3 thumb
                      Positioned(
                        left: padding + _progress * maxTravel,
                        child: Container(
                          key: const ValueKey<String>('slide_to_clear_thumb'),
                          width: thumbSize,
                          height: thumbSize,
                          decoration: BoxDecoration(
                            color: cs.error,
                            shape: BoxShape.circle,
                            boxShadow: <BoxShadow>[
                              BoxShadow(
                                color: Colors.black.withValues(alpha: 0.35),
                                blurRadius: 8,
                              ),
                            ],
                          ),
                          child: Icon(
                            Icons.double_arrow_rounded,
                            color: cs.onError,
                            size: 20,
                          ),
                        ),
                      ),
                    ],
                  ),
                ),
              );
            },
          ),
        ],
      ),
    );
  }
}

/// Compact MD3 floating settings popover for rotation, camera, resolution,
/// mirror toggle, and GPU image enhancement presets.
class _SettingsPopoverCard extends StatelessWidget {
  const _SettingsPopoverCard({required this.controller});

  final StageController controller;

  @override
  Widget build(BuildContext context) {
    final cs = Theme.of(context).colorScheme;
    final cam = controller.camera.state;
    final rotDeg = controller.activeViewport.rotationDegrees;

    return _PopoverShell(
      title: '展台设置',
      width: 360,
      trailing: Text(
        '$rotDeg° · ${(controller.activeViewport.scale * 100).round()}%',
        style: TextStyle(
          fontSize: 12,
          fontWeight: FontWeight.w600,
          color: cs.primary,
        ),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: <Widget>[
          // Rotation controls
          Row(
            children: <Widget>[
              Text(
                '画面旋转',
                style: TextStyle(fontSize: 12.5, color: cs.onSurfaceVariant),
              ),
              const Spacer(),
              FilledButton.tonalIcon(
                key: const ValueKey<String>('settings_rotate_left'),
                onPressed: () => controller.rotateActiveViewport(-1),
                icon: const Icon(Icons.rotate_left_rounded, size: 17),
                label: const Text('-90°'),
                style: FilledButton.styleFrom(
                  visualDensity: VisualDensity.compact,
                  padding: const EdgeInsets.symmetric(horizontal: 10),
                ),
              ),
              const SizedBox(width: 6),
              FilledButton.tonalIcon(
                key: const ValueKey<String>('settings_rotate_right'),
                onPressed: () => controller.rotateActiveViewport(1),
                icon: const Icon(Icons.rotate_right_rounded, size: 17),
                label: const Text('+90°'),
                style: FilledButton.styleFrom(
                  visualDensity: VisualDensity.compact,
                  padding: const EdgeInsets.symmetric(horizontal: 10),
                ),
              ),
              const SizedBox(width: 6),
              IconButton.outlined(
                key: const ValueKey<String>('settings_reset_view'),
                tooltip: '复位旋转与缩放',
                visualDensity: VisualDensity.compact,
                onPressed: () =>
                    controller.resetActiveViewport(includeRotation: true),
                icon: const Icon(Icons.restart_alt_rounded, size: 18),
              ),
            ],
          ),
          const SizedBox(height: 12),

          // Camera selector + refresh
          Row(
            children: <Widget>[
              Text(
                '摄像头',
                style: TextStyle(fontSize: 12.5, color: cs.onSurfaceVariant),
              ),
              const SizedBox(width: 12),
              Expanded(
                child: DropdownButtonFormField<String>(
                  key: ValueKey<String?>(cam.selectedDeviceId),
                  initialValue: cam.devices.any((d) => d.id == cam.selectedDeviceId)
                      ? cam.selectedDeviceId
                      : null,
                  isExpanded: true,
                  decoration: InputDecoration(
                    isDense: true,
                    contentPadding: const EdgeInsets.symmetric(
                      horizontal: 12,
                      vertical: 8,
                    ),
                    border: OutlineInputBorder(
                      borderRadius: BorderRadius.circular(12),
                    ),
                  ),
                  hint: Text(
                    cam.devices.isEmpty ? '未检测到 UVC 设备（演示模式）' : '选择摄像头',
                    style: const TextStyle(fontSize: 12),
                  ),
                  items: cam.devices
                      .map(
                        (d) => DropdownMenuItem<String>(
                          value: d.id,
                          child: Text(
                            d.name,
                            overflow: TextOverflow.ellipsis,
                            style: const TextStyle(fontSize: 12.5),
                          ),
                        ),
                      )
                      .toList(growable: false),
                  onChanged: (id) {
                    if (id != null) {
                      unawaited(controller.camera.openDevice(id));
                    }
                  },
                ),
              ),
              const SizedBox(width: 6),
              IconButton.filledTonal(
                key: const ValueKey<String>('settings_refresh_camera'),
                tooltip: '重新扫描摄像头',
                visualDensity: VisualDensity.compact,
                onPressed: () =>
                    unawaited(controller.camera.refreshDevices(autoOpen: true)),
                icon: const Icon(Icons.refresh_rounded, size: 18),
              ),
            ],
          ),
          const SizedBox(height: 10),

          // Resolution selector
          Row(
            children: <Widget>[
              Text(
                '分辨率',
                style: TextStyle(fontSize: 12.5, color: cs.onSurfaceVariant),
              ),
              const SizedBox(width: 12),
              Expanded(
                child: DropdownButtonFormField<CameraResolution>(
                  initialValue: CameraResolution.presets.contains(cam.resolution)
                      ? cam.resolution
                      : CameraResolution.presets.first,
                  isExpanded: true,
                  decoration: InputDecoration(
                    isDense: true,
                    contentPadding: const EdgeInsets.symmetric(
                      horizontal: 12,
                      vertical: 8,
                    ),
                    border: OutlineInputBorder(
                      borderRadius: BorderRadius.circular(12),
                    ),
                  ),
                  items: CameraResolution.presets
                      .map(
                        (r) => DropdownMenuItem<CameraResolution>(
                          value: r,
                          child: Text(
                            r.displayName,
                            style: const TextStyle(fontSize: 12.5),
                          ),
                        ),
                      )
                      .toList(growable: false),
                  onChanged: (res) {
                    if (res != null) {
                      unawaited(controller.camera.selectResolution(res));
                    }
                  },
                ),
              ),
            ],
          ),
          const SizedBox(height: 10),

          // Horizontal mirror toggle
          Row(
            mainAxisAlignment: MainAxisAlignment.spaceBetween,
            children: <Widget>[
              Text(
                '实时画面水平镜像',
                style: TextStyle(fontSize: 12.5, color: cs.onSurfaceVariant),
              ),
              Switch(
                key: const ValueKey<String>('settings_mirror_switch'),
                value: controller.mirrorHorizontal,
                onChanged: controller.setMirrorHorizontal,
              ),
            ],
          ),
          const SizedBox(height: 6),

          // GPU image enhancement presets
          Text(
            '画质情景（GPU 零延迟）',
            style: TextStyle(fontSize: 12, color: cs.onSurfaceVariant),
          ),
          const SizedBox(height: 6),
          Wrap(
            spacing: 6,
            runSpacing: 6,
            children: ImageEnhanceMode.values.map((mode) {
              final selected = controller.enhanceMode == mode;
              return ChoiceChip(
                key: ValueKey<String>('enhance_${mode.name}'),
                selected: selected,
                showCheckmark: false,
                label: Text(mode.label, style: const TextStyle(fontSize: 11.5)),
                onSelected: (_) => controller.setEnhanceMode(mode),
              );
            }).toList(growable: false),
          ),
        ],
      ),
    );
  }
}
