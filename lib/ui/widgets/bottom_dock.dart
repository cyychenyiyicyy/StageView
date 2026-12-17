import 'dart:async';

import 'package:material_ui/material_ui.dart';

import '../../state/stage_controller.dart';

/// Three-segment Material Design 3 floating bottom dock.
///
/// Strict user-specified layout order:
/// - Left capsule:   [退出, 最小化]
/// - Center capsule: [选择, 画笔, 橡皮, 拍照, 设置]
/// - Right capsule:  [展开 / 收起] (toggles right captured-photo drawer)
class StageBottomDock extends StatelessWidget {
  const StageBottomDock({
    super.key,
    required this.controller,
    required this.onCapture,
  });

  final StageController controller;
  final VoidCallback onCapture;

  @override
  Widget build(BuildContext context) {
    final cs = Theme.of(context).colorScheme;
    final activeTool = controller.activeTool;
    final openPopover = controller.activePopover;
    final isDrawerOpen = controller.isDrawerOpen;
    final photoCount = controller.photoCount;

    return Padding(
      padding: const EdgeInsets.fromLTRB(18, 0, 18, 16),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.end,
        mainAxisAlignment: MainAxisAlignment.spaceBetween,
        children: <Widget>[
          // Left capsule: Exit + Minimize
          _DockCapsule(
            children: <Widget>[
              _DockActionButton(
                key: const ValueKey<String>('dock_exit'),
                icon: Icons.logout_rounded,
                label: '退出',
                isDanger: true,
                onPressed: () => unawaited(controller.exitApplication()),
              ),
              _DockActionButton(
                key: const ValueKey<String>('dock_minimize'),
                icon: Icons.remove_rounded,
                label: '最小化',
                onPressed: () => unawaited(controller.minimizeWindow()),
              ),
            ],
          ),

          // Center capsule: Select, Pen, Eraser, Capture, Settings (exact 5)
          _DockCapsule(
            children: <Widget>[
              _DockActionButton(
                key: const ValueKey<String>('dock_select'),
                icon: Icons.near_me_outlined,
                selectedIcon: Icons.near_me_rounded,
                label: '选择',
                selected: activeTool == StageTool.select,
                onPressed: () => controller.selectTool(StageTool.select),
              ),
              _DockActionButton(
                key: const ValueKey<String>('dock_pen'),
                icon: Icons.edit_outlined,
                selectedIcon: Icons.edit_rounded,
                label: '画笔',
                selected: activeTool == StageTool.pen,
                accentIndicatorColor: Color(controller.penColorValue),
                onPressed: () => controller.selectTool(StageTool.pen),
              ),
              _DockActionButton(
                key: const ValueKey<String>('dock_eraser'),
                icon: Icons.auto_fix_normal_outlined,
                selectedIcon: Icons.auto_fix_normal_rounded,
                label: '橡皮',
                selected: activeTool == StageTool.eraser,
                onPressed: () => controller.selectTool(StageTool.eraser),
              ),
              _DockActionButton(
                key: const ValueKey<String>('dock_capture'),
                icon: Icons.camera_alt_outlined,
                selectedIcon: Icons.camera_alt_rounded,
                label: '拍照',
                isPrimaryFab: true,
                onPressed: onCapture,
              ),
              _DockActionButton(
                key: const ValueKey<String>('dock_settings'),
                icon: Icons.tune_outlined,
                selectedIcon: Icons.tune_rounded,
                label: '设置',
                selected: openPopover == StagePopover.settings,
                onPressed: controller.toggleSettingsPopover,
              ),
            ],
          ),

          // Right capsule: Expand / Collapse photo drawer
          _DockCapsule(
            children: <Widget>[
              _DockActionButton(
                key: const ValueKey<String>('dock_drawer_toggle'),
                icon: isDrawerOpen
                    ? Icons.chevron_right_rounded
                    : Icons.chevron_left_rounded,
                selectedIcon: Icons.chevron_right_rounded,
                label: isDrawerOpen ? '收起' : '展开',
                selected: isDrawerOpen,
                badgeCount: photoCount > 0 ? photoCount : null,
                badgeBackground: cs.primary,
                badgeForeground: cs.onPrimary,
                onPressed: controller.toggleDrawer,
              ),
            ],
          ),
        ],
      ),
    );
  }
}

class _DockCapsule extends StatelessWidget {
  const _DockCapsule({required this.children});

  final List<Widget> children;

  @override
  Widget build(BuildContext context) {
    final cs = Theme.of(context).colorScheme;
    return Material(
      color: cs.surfaceContainerHigh.withValues(alpha: 0.94),
      elevation: 6,
      shadowColor: Colors.black.withValues(alpha: 0.45),
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(24),
        side: BorderSide(
          color: cs.outlineVariant.withValues(alpha: 0.35),
        ),
      ),
      child: Padding(
        padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 6),
        child: Row(
          mainAxisSize: MainAxisSize.min,
          children: _withSpacing(children, 4),
        ),
      ),
    );
  }

  List<Widget> _withSpacing(List<Widget> items, double gap) {
    if (items.length <= 1) return items;
    final out = <Widget>[];
    for (int i = 0; i < items.length; i++) {
      out.add(items[i]);
      if (i < items.length - 1) out.add(SizedBox(width: gap));
    }
    return out;
  }
}

class _DockActionButton extends StatelessWidget {
  const _DockActionButton({
    super.key,
    required this.icon,
    this.selectedIcon,
    required this.label,
    required this.onPressed,
    this.selected = false,
    this.isPrimaryFab = false,
    this.isDanger = false,
    this.accentIndicatorColor,
    this.badgeCount,
    this.badgeBackground,
    this.badgeForeground,
  });

  final IconData icon;
  final IconData? selectedIcon;
  final String label;
  final VoidCallback onPressed;
  final bool selected;
  final bool isPrimaryFab;
  final bool isDanger;
  final Color? accentIndicatorColor;
  final int? badgeCount;
  final Color? badgeBackground;
  final Color? badgeForeground;

  @override
  Widget build(BuildContext context) {
    final cs = Theme.of(context).colorScheme;

    final Color bgColor;
    final Color fgColor;
    if (isPrimaryFab) {
      bgColor = cs.primaryContainer;
      fgColor = cs.onPrimaryContainer;
    } else if (selected) {
      bgColor = cs.secondaryContainer;
      fgColor = cs.onSecondaryContainer;
    } else {
      bgColor = Colors.transparent;
      fgColor = isDanger ? cs.error : cs.onSurfaceVariant;
    }

    return Material(
      color: bgColor,
      borderRadius: BorderRadius.circular(18),
      child: InkWell(
        borderRadius: BorderRadius.circular(18),
        onTap: onPressed,
        child: ConstrainedBox(
          constraints: const BoxConstraints(minWidth: 58, minHeight: 54),
          child: Stack(
            clipBehavior: Clip.none,
            alignment: Alignment.center,
            children: <Widget>[
              Padding(
                padding: const EdgeInsets.symmetric(
                  horizontal: 10,
                  vertical: 7,
                ),
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  children: <Widget>[
                    Stack(
                      clipBehavior: Clip.none,
                      children: <Widget>[
                        Icon(
                          selected ? (selectedIcon ?? icon) : icon,
                          size: 22,
                          color: fgColor,
                        ),
                        if (accentIndicatorColor != null)
                          Positioned(
                            right: -4,
                            bottom: -2,
                            child: Container(
                              width: 9,
                              height: 9,
                              decoration: BoxDecoration(
                                color: accentIndicatorColor,
                                shape: BoxShape.circle,
                                border: Border.all(
                                  color: cs.surfaceContainerHigh,
                                  width: 1.5,
                                ),
                              ),
                            ),
                          ),
                      ],
                    ),
                    const SizedBox(height: 3),
                    Text(
                      label,
                      style: TextStyle(
                        fontSize: 11.5,
                        fontWeight: selected || isPrimaryFab
                            ? FontWeight.w600
                            : FontWeight.w500,
                        color: fgColor,
                        height: 1.1,
                      ),
                    ),
                  ],
                ),
              ),
              if (badgeCount != null)
                Positioned(
                  top: 4,
                  right: 5,
                  child: Container(
                    padding: const EdgeInsets.symmetric(
                      horizontal: 5,
                      vertical: 1,
                    ),
                    constraints: const BoxConstraints(
                      minWidth: 18,
                      minHeight: 16,
                    ),
                    decoration: BoxDecoration(
                      color: badgeBackground ?? cs.primary,
                      borderRadius: BorderRadius.circular(999),
                    ),
                    alignment: Alignment.center,
                    child: Text(
                      badgeCount! > 99 ? '99+' : '$badgeCount',
                      style: TextStyle(
                        fontSize: 10,
                        fontWeight: FontWeight.w700,
                        color: badgeForeground ?? cs.onPrimary,
                        height: 1.1,
                      ),
                    ),
                  ),
                ),
            ],
          ),
        ),
      ),
    );
  }
}
