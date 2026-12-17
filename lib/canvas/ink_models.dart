import 'dart:math' as math;
import 'dart:typed_data';
import 'dart:ui';

enum InkStrokeTool {
  pen,
  highlighter,
}

/// Compact vector stroke backed by a flat [Float32List] `[x0, y0, x1, y1, ...]`
/// to keep 1,000+ strokes per photo under ~1-2 MB with zero GC churn.
class InkStroke {
  InkStroke({
    required this.id,
    required this.tool,
    required this.colorValue,
    required this.strokeWidth,
    required this.points,
    required this.bounds,
  });

  final int id;
  final InkStrokeTool tool;
  final int colorValue;
  final double strokeWidth;

  /// Flat interleaved logical coordinates `[x0, y0, x1, y1, ...]`.
  final Float32List points;
  final Rect bounds;

  int get pointCount => points.length >> 1;

  Color get color {
    final base = Color(colorValue);
    return tool == InkStrokeTool.highlighter
        ? base.withValues(alpha: 0.36)
        : base;
  }

  Paint createPaint() {
    return Paint()
      ..color = color
      ..strokeWidth = tool == InkStrokeTool.highlighter
          ? strokeWidth * 2.6
          : strokeWidth
      ..strokeCap = StrokeCap.round
      ..strokeJoin = StrokeJoin.round
      ..style = PaintingStyle.stroke
      ..isAntiAlias = true;
  }

  /// Builds a smooth quadratic-Bezier path using midpoint interpolation.
  Path buildPath() {
    final path = Path();
    final n = pointCount;
    if (n == 0) return path;
    final x0 = points[0];
    final y0 = points[1];
    path.moveTo(x0, y0);
    if (n == 1) {
      path.lineTo(x0 + 0.01, y0 + 0.01);
      return path;
    }
    if (n == 2) {
      path.lineTo(points[2], points[3]);
      return path;
    }
    for (int i = 1; i < n - 1; i++) {
      final cx = points[i * 2];
      final cy = points[i * 2 + 1];
      final nx = points[(i + 1) * 2];
      final ny = points[(i + 1) * 2 + 1];
      path.quadraticBezierTo(cx, cy, (cx + nx) * 0.5, (cy + ny) * 0.5);
    }
    path.lineTo(points[(n - 1) * 2], points[(n - 1) * 2 + 1]);
    return path;
  }

  /// Fast bounding-box pre-check + point-to-segment distance check for erasing.
  bool hitTest(Offset point, double eraserRadius) {
    final expand = eraserRadius + strokeWidth * 0.6;
    if (!bounds.inflate(expand).contains(point)) return false;

    final thresholdSq = expand * expand;
    final n = pointCount;
    if (n == 1) {
      final dx = point.dx - points[0];
      final dy = point.dy - points[1];
      return dx * dx + dy * dy <= thresholdSq;
    }

    for (int i = 0; i < n - 1; i++) {
      final ax = points[i * 2];
      final ay = points[i * 2 + 1];
      final bx = points[(i + 1) * 2];
      final by = points[(i + 1) * 2 + 1];
      if (_distanceToSegmentSquared(point.dx, point.dy, ax, ay, bx, by) <=
          thresholdSq) {
        return true;
      }
    }
    return false;
  }

  static double _distanceToSegmentSquared(
    double px,
    double py,
    double ax,
    double ay,
    double bx,
    double by,
  ) {
    final abx = bx - ax;
    final aby = by - ay;
    final lenSq = abx * abx + aby * aby;
    if (lenSq <= 1e-6) {
      final dx = px - ax;
      final dy = py - ay;
      return dx * dx + dy * dy;
    }
    final t = (((px - ax) * abx + (py - ay) * aby) / lenSq).clamp(0.0, 1.0);
    final projX = ax + t * abx;
    final projY = ay + t * aby;
    final dx = px - projX;
    final dy = py - projY;
    return dx * dx + dy * dy;
  }
}

/// Mutable in-progress stroke collected on the UI thread with point decimation.
class ActiveStrokeDraft {
  ActiveStrokeDraft({
    required this.id,
    required this.tool,
    required this.colorValue,
    required this.strokeWidth,
    Offset? initialPoint,
  }) {
    if (initialPoint != null) {
      _coords.add(initialPoint.dx);
      _coords.add(initialPoint.dy);
      _minX = _maxX = initialPoint.dx;
      _minY = _maxY = initialPoint.dy;
    }
  }

  static const double minPointDistanceSq = 4.0; // 2.0 logical px decimation

  final int id;
  final InkStrokeTool tool;
  final int colorValue;
  final double strokeWidth;

  final List<double> _coords = <double>[];
  double _minX = double.infinity;
  double _minY = double.infinity;
  double _maxX = double.negativeInfinity;
  double _maxY = double.negativeInfinity;

  int get pointCount => _coords.length >> 1;

  bool addPoint(Offset p) {
    if (_coords.length >= 2) {
      final lx = _coords[_coords.length - 2];
      final ly = _coords[_coords.length - 1];
      final dx = p.dx - lx;
      final dy = p.dy - ly;
      if (dx * dx + dy * dy < minPointDistanceSq) {
        return false;
      }
    }
    _coords.add(p.dx);
    _coords.add(p.dy);
    if (p.dx < _minX) _minX = p.dx;
    if (p.dy < _minY) _minY = p.dy;
    if (p.dx > _maxX) _maxX = p.dx;
    if (p.dy > _maxY) _maxY = p.dy;
    return true;
  }

  InkStroke finalize() {
    final pts = Float32List.fromList(_coords);
    final rect = _coords.isEmpty
        ? Rect.zero
        : Rect.fromLTRB(
            _minX,
            _minY,
            math.max(_maxX, _minX + 0.1),
            math.max(_maxY, _minY + 0.1),
          );
    return InkStroke(
      id: id,
      tool: tool,
      colorValue: colorValue,
      strokeWidth: strokeWidth,
      points: pts,
      bounds: rect,
    );
  }

  Paint createPaint() {
    final base = Color(colorValue);
    return Paint()
      ..color = tool == InkStrokeTool.highlighter
          ? base.withValues(alpha: 0.36)
          : base
      ..strokeWidth = tool == InkStrokeTool.highlighter
          ? strokeWidth * 2.6
          : strokeWidth
      ..strokeCap = StrokeCap.round
      ..strokeJoin = StrokeJoin.round
      ..style = PaintingStyle.stroke
      ..isAntiAlias = true;
  }

  Path buildPath() {
    final path = Path();
    final n = pointCount;
    if (n == 0) return path;
    path.moveTo(_coords[0], _coords[1]);
    if (n == 1) {
      path.lineTo(_coords[0] + 0.01, _coords[1] + 0.01);
      return path;
    }
    if (n == 2) {
      path.lineTo(_coords[2], _coords[3]);
      return path;
    }
    for (int i = 1; i < n - 1; i++) {
      final cx = _coords[i * 2];
      final cy = _coords[i * 2 + 1];
      final nx = _coords[(i + 1) * 2];
      final ny = _coords[(i + 1) * 2 + 1];
      path.quadraticBezierTo(cx, cy, (cx + nx) * 0.5, (cy + ny) * 0.5);
    }
    path.lineTo(_coords[(n - 1) * 2], _coords[(n - 1) * 2 + 1]);
    return path;
  }
}

/// Independent vector ink store owned by the live camera view or a photo.
class InkDocument {
  final List<InkStroke> _strokes = <InkStroke>[];
  final List<List<InkStroke>> _undoHistory = <List<InkStroke>>[];
  final List<List<InkStroke>> _redoHistory = <List<InkStroke>>[];
  int _nextStrokeId = 1;
  int _revision = 0;

  static const int maxHistorySnapshots = 40;

  List<InkStroke> get strokes => List<InkStroke>.unmodifiable(_strokes);
  int get strokeCount => _strokes.length;
  int get revision => _revision;
  bool get isEmpty => _strokes.isEmpty;
  bool get canUndo => _undoHistory.isNotEmpty;
  bool get canRedo => _redoHistory.isNotEmpty;

  int allocateStrokeId() => _nextStrokeId++;

  void _pushUndoSnapshot() {
    _undoHistory.add(List<InkStroke>.from(_strokes));
    if (_undoHistory.length > maxHistorySnapshots) {
      _undoHistory.removeAt(0);
    }
    _redoHistory.clear();
  }

  void addStroke(InkStroke stroke) {
    _pushUndoSnapshot();
    _strokes.add(stroke);
    _revision++;
  }

  /// Erases all strokes intersecting [point] within [radius].
  /// Returns true if at least one stroke was removed.
  bool eraseAt(Offset point, {double radius = 18.0}) {
    final hitIndices = <int>[];
    for (int i = 0; i < _strokes.length; i++) {
      if (_strokes[i].hitTest(point, radius)) {
        hitIndices.add(i);
      }
    }
    if (hitIndices.isEmpty) return false;
    _pushUndoSnapshot();
    for (int i = hitIndices.length - 1; i >= 0; i--) {
      _strokes.removeAt(hitIndices[i]);
    }
    _revision++;
    return true;
  }

  bool clearAll() {
    if (_strokes.isEmpty) return false;
    _pushUndoSnapshot();
    _strokes.clear();
    _revision++;
    return true;
  }

  bool undo() {
    if (_undoHistory.isEmpty) return false;
    _redoHistory.add(List<InkStroke>.from(_strokes));
    final prev = _undoHistory.removeLast();
    _strokes
      ..clear()
      ..addAll(prev);
    _revision++;
    return true;
  }

  bool redo() {
    if (_redoHistory.isEmpty) return false;
    _undoHistory.add(List<InkStroke>.from(_strokes));
    final next = _redoHistory.removeLast();
    _strokes
      ..clear()
      ..addAll(next);
    _revision++;
    return true;
  }
}
