import 'dart:async';

import 'package:material_ui/material_ui.dart';
import 'package:flutter/services.dart';

import '../state/stage_controller.dart';
import 'widgets/bottom_dock.dart';
import 'widgets/demo_document_surface.dart';
import 'widgets/photo_drawer.dart';
import 'widgets/popovers.dart';
import 'widgets/stage_canvas.dart';

/// Main fullscreen Material Design 3 visual presenter screen for StageView.
class StageScreen extends StatefulWidget {
  const StageScreen({super.key, required this.controller});

  final StageController controller;

  @override
  State<StageScreen> createState() => _StageScreenState();
}

class _StageScreenState extends State<StageScreen> {
  final FocusNode _focusNode = FocusNode();

  StageController get _c => widget.controller;

  @override
  void dispose() {
    _focusNode.dispose();
    super.dispose();
  }

  Future<void> _handleCapture() async {
    final variant = _c.photoCount;
    await _c.capturePhoto(
      fallbackImageBuilder: () =>
          DemoDocumentSurface.renderSnapshotImage(variant: variant),
    );
  }

  KeyEventResult _handleKeyEvent(FocusNode _, KeyEvent event) {
    if (event is! KeyDownEvent) return KeyEventResult.ignored;

    final isCtrl =
        HardwareKeyboard.instance.isControlPressed ||
        HardwareKeyboard.instance.isMetaPressed;

    if (event.logicalKey == LogicalKeyboardKey.escape) {
      if (_c.activePopover != StagePopover.none) {
        _c.closePopovers();
        return KeyEventResult.handled;
      }
      if (_c.isReviewingPhoto) {
        unawaited(_c.returnToLiveCamera());
        return KeyEventResult.handled;
      }
    } else if (isCtrl && event.logicalKey == LogicalKeyboardKey.keyZ) {
      unawaited(_c.undoInk());
      return KeyEventResult.handled;
    } else if (isCtrl && event.logicalKey == LogicalKeyboardKey.keyY) {
      unawaited(_c.redoInk());
      return KeyEventResult.handled;
    } else if (event.logicalKey == LogicalKeyboardKey.digit0) {
      _c.resetActiveViewport(includeRotation: true);
      return KeyEventResult.handled;
    } else if (event.logicalKey == LogicalKeyboardKey.keyR && !isCtrl) {
      _c.rotateActiveViewport(1);
      return KeyEventResult.handled;
    }
    return KeyEventResult.ignored;
  }

  @override
  Widget build(BuildContext context) {
    return Focus(
      focusNode: _focusNode,
      autofocus: true,
      onKeyEvent: _handleKeyEvent,
      child: Scaffold(
        body: AnimatedBuilder(
          animation: _c,
          builder: (BuildContext context, Widget? _) {
            return Row(
              children: <Widget>[
                // Main visualizer canvas + floating MD3 HUD & 3-segment dock
                Expanded(
                  child: Stack(
                    fit: StackFit.expand,
                    children: <Widget>[
                      StageCanvas(controller: _c),

                      // Subtle top status HUD (Live / Photo indicator + Zoom pill)
                      _TopStatusHud(controller: _c),

                      // Shutter white flash feedback
                      IgnorePointer(
                        child: AnimatedOpacity(
                          opacity: _c.shutterFlashVisible ? 0.55 : 0.0,
                          duration: const Duration(milliseconds: 140),
                          child: const ColoredBox(color: Colors.white),
                        ),
                      ),

                      // Transient MD3 floating toast banner
                      ValueListenableBuilder<String?>(
                        valueListenable: _c.toastMessage,
                        builder: (BuildContext context, String? msg, _) {
                          if (msg == null) return const SizedBox.shrink();
                          final cs = Theme.of(context).colorScheme;
                          return Positioned(
                            top: 58,
                            left: 0,
                            right: 0,
                            child: IgnorePointer(
                              child: Center(
                                child: Material(
                                  color: cs.inverseSurface.withValues(
                                    alpha: 0.94,
                                  ),
                                  borderRadius: BorderRadius.circular(999),
                                  elevation: 4,
                                  child: Padding(
                                    padding: const EdgeInsets.symmetric(
                                      horizontal: 16,
                                      vertical: 8,
                                    ),
                                    child: Text(
                                      msg,
                                      style: TextStyle(
                                        color: cs.onInverseSurface,
                                        fontSize: 12.5,
                                        fontWeight: FontWeight.w500,
                                      ),
                                    ),
                                  ),
                                ),
                              ),
                            ),
                          );
                        },
                      ),

                      // Floating MD3 popovers (Pen / Eraser Slide-to-Clear / Settings)
                      StagePopoverOverlay(controller: _c),

                      // Bottom 3-segment MD3 floating dock
                      Positioned(
                        left: 0,
                        right: 0,
                        bottom: 0,
                        child: StageBottomDock(
                          controller: _c,
                          onCapture: () => unawaited(_handleCapture()),
                        ),
                      ),
                    ],
                  ),
                ),

                // Right collapsible captured-photo drawer
                StagePhotoDrawer(controller: _c),
              ],
            );
          },
        ),
      ),
    );
  }
}

class _TopStatusHud extends StatelessWidget {
  const _TopStatusHud({required this.controller});

  final StageController controller;

  @override
  Widget build(BuildContext context) {
    final cs = Theme.of(context).colorScheme;
    final photo = controller.selectedPhoto;
    final vp = controller.activeViewport;
    final cam = controller.camera.state;

    return Positioned(
      top: 14,
      left: 16,
      right: 16,
      child: Row(
        mainAxisAlignment: MainAxisAlignment.spaceBetween,
        children: <Widget>[
          // Left status pill: Live camera or Active reviewed photo
          Material(
            color: cs.surfaceContainerHigh.withValues(alpha: 0.88),
            shape: RoundedRectangleBorder(
              borderRadius: BorderRadius.circular(999),
              side: BorderSide(
                color: cs.outlineVariant.withValues(alpha: 0.35),
              ),
            ),
            child: InkWell(
              borderRadius: BorderRadius.circular(999),
              onTap: photo != null
                  ? () => unawaited(controller.returnToLiveCamera())
                  : null,
              child: Padding(
                padding: const EdgeInsets.symmetric(
                  horizontal: 13,
                  vertical: 7,
                ),
                child: Row(
                  mainAxisSize: MainAxisSize.min,
                  children: <Widget>[
                    Container(
                      width: 8,
                      height: 8,
                      decoration: BoxDecoration(
                        shape: BoxShape.circle,
                        color: photo != null
                            ? cs.primary
                            : (cam.isDemoFallback
                                  ? cs.tertiary
                                  : const Color(0xFF4ADE80)),
                      ),
                    ),
                    const SizedBox(width: 8),
                    Text(
                      photo != null
                          ? '正在查看 ${photo.displayTitle} · 点击返回实时画面'
                          : (cam.selectedDevice?.name ??
                                'StageView · 实时展台'),
                      style: TextStyle(
                        fontSize: 12,
                        fontWeight: FontWeight.w600,
                        color: cs.onSurface,
                      ),
                    ),
                  ],
                ),
              ),
            ),
          ),

          // Right zoom & rotation indicator pill (click to reset)
          if (vp.isTransformed)
            Material(
              color: cs.surfaceContainerHigh.withValues(alpha: 0.88),
              shape: RoundedRectangleBorder(
                borderRadius: BorderRadius.circular(999),
                side: BorderSide(
                  color: cs.outlineVariant.withValues(alpha: 0.35),
                ),
              ),
              child: InkWell(
                key: const ValueKey<String>('hud_reset_zoom'),
                borderRadius: BorderRadius.circular(999),
                onTap: () =>
                    controller.resetActiveViewport(includeRotation: true),
                child: Padding(
                  padding: const EdgeInsets.symmetric(
                    horizontal: 12,
                    vertical: 7,
                  ),
                  child: Row(
                    mainAxisSize: MainAxisSize.min,
                    children: <Widget>[
                      Text(
                        '×${vp.scale.toStringAsFixed(1)} · ${vp.rotationDegrees}°',
                        style: TextStyle(
                          fontSize: 12,
                          fontWeight: FontWeight.w600,
                          color: cs.primary,
                        ),
                      ),
                      const SizedBox(width: 6),
                      Text(
                        '点击复位',
                        style: TextStyle(
                          fontSize: 11.5,
                          color: cs.onSurfaceVariant,
                        ),
                      ),
                    ],
                  ),
                ),
              ),
            ),
        ],
      ),
    );
  }
}
