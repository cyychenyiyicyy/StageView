import 'dart:async';
import 'dart:math' as math;
import 'dart:ui' as ui;

import 'package:flutter/gestures.dart';
import 'package:material_ui/material_ui.dart';

import '../../camera/camera_models.dart';
import '../../canvas/ink_models.dart';
import '../../state/stage_controller.dart';
import 'demo_document_surface.dart';

/// Three-layer high-performance visualizer canvas:
/// - Layer 0: Native GPU camera [Texture] OR LRU-cached photo [RawImage]
///   (with instant 0ms thumbnail placeholder so switching never flashes black)
/// - Layer 1: Offscreen baked history ink [ui.Image] (O(1) single texture blit)
/// - Layer 2: Live active stroke in an isolated [RepaintBoundary]
class StageCanvas extends StatefulWidget {
  const StageCanvas({super.key, required this.controller});

  final StageController controller;

  @override
  State<StageCanvas> createState() => _StageCanvasState();
}

class _StageCanvasState extends State<StageCanvas> {
  final GlobalKey _stageKey = GlobalKey();
  double _gestureStartScale = 1.0;
  Offset? _lastErasePoint;

  StageController get _c => widget.controller;

  /// Maps a widget-local pointer position inside the FittedBox stage to
  /// canonical logical ink coordinates (`inkLogicalSize`, default 1920×1080).
  Offset _toLogicalInkPoint(Offset localPos, Size stageSize) {
    final logical = _c.inkLogicalSize;
    if (stageSize.width <= 0 || stageSize.height <= 0) return Offset.zero;
    return Offset(
      (localPos.dx / stageSize.width) * logical.width,
      (localPos.dy / stageSize.height) * logical.height,
    );
  }

  Size _currentStageBoxSize() {
    final box = _stageKey.currentContext?.findRenderObject() as RenderBox?;
    return box?.size ?? const Size(1280, 720);
  }

  void _handlePointerSignal(PointerSignalEvent event, Size viewportSize) {
    if (event is! PointerScrollEvent) return;
    if (_c.activeTool != StageTool.select) return;
    final factor = event.scrollDelta.dy < 0 ? 1.12 : 0.89;
    _c.zoomActiveViewport(
      factor: factor,
      focalPoint: event.localPosition,
      viewportSize: viewportSize,
    );
  }

  ColorFilter? _buildEnhanceFilter(ImageEnhanceMode mode) {
    switch (mode) {
      case ImageEnhanceMode.normal:
        return null;
      case ImageEnhanceMode.document:
        // High-contrast crisp text boost for paper worksheets & textbooks.
        return const ColorFilter.matrix(<double>[
          1.28, 0, 0, 0, -28,
          0, 1.28, 0, 0, -28,
          0, 0, 1.28, 0, -28,
          0, 0, 0, 1, 0,
        ]);
      case ImageEnhanceMode.grayscale:
        return const ColorFilter.matrix(<double>[
          0.35, 0.55, 0.10, 0, -10,
          0.35, 0.55, 0.10, 0, -10,
          0.35, 0.55, 0.10, 0, -10,
          0, 0, 0, 1, 0,
        ]);
      case ImageEnhanceMode.invert:
        return const ColorFilter.matrix(<double>[
          -1, 0, 0, 0, 255,
          0, -1, 0, 0, 255,
          0, 0, -1, 0, 255,
          0, 0, 0, 1, 0,
        ]);
    }
  }

  @override
  Widget build(BuildContext context) {
    return LayoutBuilder(
      builder: (BuildContext context, BoxConstraints constraints) {
        final viewportSize = Size(constraints.maxWidth, constraints.maxHeight);
        final vp = _c.activeViewport;
        final quarterTurns = vp.rotationQuarterTurns;
        final angleRad = quarterTurns * (math.pi / 2.0);
        final mirrorX = _c.mirrorHorizontal && !_c.isReviewingPhoto ? -1.0 : 1.0;

        final transformMatrix = Matrix4.identity()
          ..translateByDouble(vp.offset.dx, vp.offset.dy, 0.0, 1.0)
          ..scaleByDouble(vp.scale * mirrorX, vp.scale, 1.0, 1.0)
          ..rotateZ(angleRad);

        final cursor = switch (_c.activeTool) {
          StageTool.select => SystemMouseCursors.grab,
          StageTool.pen => SystemMouseCursors.precise,
          StageTool.eraser => SystemMouseCursors.cell,
        };

        return MouseRegion(
          cursor: cursor,
          child: Listener(
            behavior: HitTestBehavior.opaque,
            onPointerSignal: (e) => _handlePointerSignal(e, viewportSize),
            child: GestureDetector(
              behavior: HitTestBehavior.opaque,
              onTap: _c.closePopovers,
              onDoubleTap: _c.activeTool == StageTool.select
                  ? () => _c.resetActiveViewport()
                  : null,
              onScaleStart: _c.activeTool == StageTool.select
                  ? (details) {
                      _c.closePopovers();
                      _gestureStartScale = _c.activeViewport.scale;
                    }
                  : null,
              onScaleUpdate: _c.activeTool == StageTool.select
                  ? (details) {
                      if (details.pointerCount >= 2 &&
                          (details.scale - 1.0).abs() > 0.005) {
                        final targetScale =
                            (_gestureStartScale * details.scale)
                                .clamp(0.6, 6.0);
                        final factor = targetScale / _c.activeViewport.scale;
                        _c.zoomActiveViewport(
                          factor: factor,
                          focalPoint: details.localFocalPoint,
                          viewportSize: viewportSize,
                        );
                      } else if (details.focalPointDelta != Offset.zero) {
                        _c.panActiveViewport(details.focalPointDelta);
                      }
                    }
                  : null,
              child: ClipRect(
                child: Center(
                  child: Transform(
                    alignment: Alignment.center,
                    transform: transformMatrix,
                    child: AspectRatio(
                      aspectRatio: 16 / 9,
                      child: _buildStageContent(),
                    ),
                  ),
                ),
              ),
            ),
          ),
        );
      },
    );
  }

  Widget _buildStageContent() {
    final enhanceFilter = _buildEnhanceFilter(_c.enhanceMode);
    final baseLayer = _buildBaseVisualLayer();
    final filteredBase = enhanceFilter == null
        ? baseLayer
        : ColorFiltered(colorFilter: enhanceFilter, child: baseLayer);

    final isDrawingMode =
        _c.activeTool == StageTool.pen || _c.activeTool == StageTool.eraser;

    return Listener(
      key: _stageKey,
      behavior: HitTestBehavior.translucent,
      onPointerDown: isDrawingMode
          ? (event) {
              final pt = _toLogicalInkPoint(
                event.localPosition,
                _currentStageBoxSize(),
              );
              if (_c.activeTool == StageTool.pen) {
                _c.beginStroke(pt);
              } else if (_c.activeTool == StageTool.eraser) {
                _lastErasePoint = pt;
                unawaited(_c.eraseAtPoint(pt));
              }
            }
          : null,
      onPointerMove: isDrawingMode
          ? (event) {
              final pt = _toLogicalInkPoint(
                event.localPosition,
                _currentStageBoxSize(),
              );
              if (_c.activeTool == StageTool.pen) {
                _c.appendStrokePoint(pt);
              } else if (_c.activeTool == StageTool.eraser) {
                if (_lastErasePoint == null ||
                    (pt - _lastErasePoint!).distanceSquared > 36.0) {
                  _lastErasePoint = pt;
                  unawaited(_c.eraseAtPoint(pt));
                }
              }
            }
          : null,
      onPointerUp: isDrawingMode
          ? (_) {
              if (_c.activeTool == StageTool.pen) {
                unawaited(_c.endStroke());
              }
              _lastErasePoint = null;
            }
          : null,
      onPointerCancel: isDrawingMode
          ? (_) {
              if (_c.activeTool == StageTool.pen) {
                unawaited(_c.endStroke());
              }
              _lastErasePoint = null;
            }
          : null,
      child: Stack(
        fit: StackFit.expand,
        children: <Widget>[
          // Layer 0: Camera Texture or Reviewed Photo
          RepaintBoundary(child: filteredBase),

          // Layer 1 + Layer 2: Baked History Ink (O(1)) + Live Active Stroke
          RepaintBoundary(
            child: ValueListenableBuilder<int>(
              valueListenable: _c.inkLayerTick,
              builder: (BuildContext context, int _, Widget? _) {
                return ValueListenableBuilder<ActiveStrokeDraft?>(
                  valueListenable: _c.activeStrokeNotifier,
                  builder: (BuildContext context, ActiveStrokeDraft? draft, _) {
                    return CustomPaint(
                      isComplex: true,
                      willChange: draft != null,
                      painter: _StageInkPainter(
                        bakedImage: _c.activeBakedInkImage,
                        fallbackStrokes: _c.activeBakedInkImage == null
                            ? _c.activeInkDocument.strokes
                            : const <InkStroke>[],
                        activeDraft: draft,
                        logicalSize: _c.inkLogicalSize,
                      ),
                    );
                  },
                );
              },
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildBaseVisualLayer() {
    final photo = _c.selectedPhoto;
    if (photo != null) {
      final decoded = _c.activePhotoImage;
      if (decoded != null) {
        return RawImage(
          image: decoded,
          fit: BoxFit.contain,
          filterQuality: FilterQuality.medium,
        );
      }
      // 0ms thumbnail placeholder while LRU decodes full-res photo off-thread.
      if (photo.thumbBytes != null && photo.thumbBytes!.isNotEmpty) {
        return Image.memory(
          photo.thumbBytes!,
          fit: BoxFit.contain,
          gaplessPlayback: true,
          filterQuality: FilterQuality.low,
        );
      }
      return const ColoredBox(color: Color(0xFF161922));
    }

    // Live camera view
    final cam = _c.camera.state;
    if (cam.isStreaming && cam.textureId != null && !cam.isDemoFallback) {
      return Texture(
        textureId: cam.textureId!,
        filterQuality: FilterQuality.medium,
      );
    }

    return DemoDocumentSurface(
      statusMessage: cam.statusMessage,
      onRefreshCamera: () => unawaited(_c.camera.refreshDevices(autoOpen: true)),
    );
  }
}

class _StageInkPainter extends CustomPainter {
  _StageInkPainter({
    required this.bakedImage,
    required this.fallbackStrokes,
    required this.activeDraft,
    required this.logicalSize,
  });

  final ui.Image? bakedImage;
  final List<InkStroke> fallbackStrokes;
  final ActiveStrokeDraft? activeDraft;
  final Size logicalSize;

  @override
  void paint(Canvas canvas, Size size) {
    if (size.width <= 0 || size.height <= 0) return;

    // Layer 1: Single O(1) GPU blit of all historical strokes.
    if (bakedImage != null) {
      final src = Rect.fromLTWH(
        0,
        0,
        bakedImage!.width.toDouble(),
        bakedImage!.height.toDouble(),
      );
      final dst = Offset.zero & size;
      canvas.drawImageRect(
        bakedImage!,
        src,
        dst,
        Paint()..filterQuality = FilterQuality.medium,
      );
    } else if (fallbackStrokes.isNotEmpty) {
      canvas.save();
      canvas.scale(
        size.width / logicalSize.width,
        size.height / logicalSize.height,
      );
      for (final s in fallbackStrokes) {
        canvas.drawPath(s.buildPath(), s.createPaint());
      }
      canvas.restore();
    }

    // Layer 2: Active stroke currently being drawn.
    if (activeDraft != null && activeDraft!.pointCount > 0) {
      canvas.save();
      canvas.scale(
        size.width / logicalSize.width,
        size.height / logicalSize.height,
      );
      canvas.drawPath(activeDraft!.buildPath(), activeDraft!.createPaint());
      canvas.restore();
    }
  }

  @override
  bool shouldRepaint(covariant _StageInkPainter oldDelegate) {
    return !identical(oldDelegate.bakedImage, bakedImage) ||
        oldDelegate.activeDraft != activeDraft ||
        oldDelegate.fallbackStrokes.length != fallbackStrokes.length;
  }
}
