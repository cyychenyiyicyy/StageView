import 'dart:ui';

/// Per-document independent zoom, pan, and 90-degree rotation state.
class ViewportState {
  const ViewportState({
    this.scale = 1.0,
    this.offset = Offset.zero,
    this.rotationQuarterTurns = 0,
  });

  static const double minScale = 0.6;
  static const double maxScale = 6.0;

  final double scale;
  final Offset offset;
  final int rotationQuarterTurns;

  int get rotationDegrees => ((rotationQuarterTurns % 4) + 4) % 4 * 90;

  bool get isTransformed =>
      (scale - 1.0).abs() > 0.01 ||
      offset.distanceSquared > 1.0 ||
      rotationDegrees != 0;

  ViewportState copyWith({
    double? scale,
    Offset? offset,
    int? rotationQuarterTurns,
  }) {
    return ViewportState(
      scale: (scale ?? this.scale).clamp(minScale, maxScale),
      offset: offset ?? this.offset,
      rotationQuarterTurns:
          ((rotationQuarterTurns ?? this.rotationQuarterTurns) % 4 + 4) % 4,
    );
  }

  ViewportState zoomAt({
    required double factor,
    required Offset focalPoint,
    required Size viewportSize,
  }) {
    final nextScale = (scale * factor).clamp(minScale, maxScale);
    if ((nextScale - scale).abs() < 0.0001) return this;

    final center = Offset(viewportSize.width * 0.5, viewportSize.height * 0.5);
    final relative = focalPoint - center - offset;
    final scaleRatio = nextScale / scale;
    final nextOffset = offset - relative * (scaleRatio - 1.0);
    return copyWith(scale: nextScale, offset: nextOffset);
  }

  ViewportState panBy(Offset delta) {
    return copyWith(offset: offset + delta);
  }

  ViewportState rotateBy(int quarterTurnsDelta) {
    return copyWith(
      rotationQuarterTurns: rotationQuarterTurns + quarterTurnsDelta,
    );
  }

  ViewportState resetViewOnly() {
    return copyWith(scale: 1.0, offset: Offset.zero);
  }

  ViewportState resetAll() => const ViewportState();
}
