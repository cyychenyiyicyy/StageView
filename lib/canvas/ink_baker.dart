import 'dart:collection';
import 'dart:ui' as ui;

import 'ink_models.dart';

class _BakeCheckpoint {
  _BakeCheckpoint({required this.strokeCount, required this.image});

  final int strokeCount;
  final ui.Image image;
}

/// Offscreen O(1) raster baking engine for a single [InkDocument].
///
/// Completed strokes are incrementally flattened into a GPU-backed [ui.Image]
/// so rendering 1,000+ strokes on every frame costs a single texture blit.
/// Periodic checkpoints make undo/erase rebuilds sub-5ms without redrawing
/// the entire history from scratch.
class InkLayerCache {
  InkLayerCache({
    this.logicalSize = const ui.Size(1920, 1080),
    this.checkpointInterval = 24,
    this.maxCheckpoints = 4,
  });

  final ui.Size logicalSize;
  final int checkpointInterval;
  final int maxCheckpoints;

  ui.Image? _bakedImage;
  int _bakedStrokeCount = 0;
  int _bakedRevision = -1;
  int _bakeOperations = 0;
  int _incrementalBakes = 0;
  int _checkpointRebuilds = 0;
  bool _isDisposed = false;

  final List<_BakeCheckpoint> _checkpoints = <_BakeCheckpoint>[];

  ui.Image? get bakedImage => _bakedImage;
  int get bakedStrokeCount => _bakedStrokeCount;
  int get bakedRevision => _bakedRevision;
  int get bakeOperations => _bakeOperations;
  int get incrementalBakes => _incrementalBakes;
  int get checkpointRebuilds => _checkpointRebuilds;
  bool get isDisposed => _isDisposed;

  /// Synchronizes this offscreen cache with [document].
  ///
  /// - Appending 1 stroke: incremental O(1) blit of previous image + 1 path.
  /// - Undo / erase / jump: replays from nearest checkpoint `<= strokeCount`.
  /// - Empty document: disposes GPU image immediately to keep VRAM at 0.
  Future<void> sync(InkDocument document) async {
    if (_isDisposed) return;
    if (_bakedRevision == document.revision &&
        _bakedStrokeCount == document.strokeCount) {
      return;
    }

    final strokes = document.strokes;
    if (strokes.isEmpty) {
      _clearImages();
      _bakedStrokeCount = 0;
      _bakedRevision = document.revision;
      return;
    }

    final width = logicalSize.width.round().clamp(64, 3840);
    final height = logicalSize.height.round().clamp(64, 2160);

    // Fast path: purely appended new strokes on top of the current baked image.
    final isPureAppend =
        _bakedImage != null &&
        strokes.length > _bakedStrokeCount &&
        document.revision == _bakedRevision + (strokes.length - _bakedStrokeCount);

    if (isPureAppend) {
      final recorder = ui.PictureRecorder();
      final canvas = ui.Canvas(recorder);
      canvas.drawImage(_bakedImage!, ui.Offset.zero, ui.Paint());
      for (int i = _bakedStrokeCount; i < strokes.length; i++) {
        final s = strokes[i];
        canvas.drawPath(s.buildPath(), s.createPaint());
      }
      final picture = recorder.endRecording();
      final nextImage = await picture.toImage(width, height);
      picture.dispose();

      if (_isDisposed) {
        nextImage.dispose();
        return;
      }

      // Preserve old image as a checkpoint if crossing a checkpoint boundary.
      final shouldKeepAsCheckpoint =
          _bakedStrokeCount > 0 &&
          _bakedStrokeCount % checkpointInterval == 0 &&
          !_checkpoints.any((c) => c.strokeCount == _bakedStrokeCount);

      if (shouldKeepAsCheckpoint) {
        _checkpoints.add(
          _BakeCheckpoint(strokeCount: _bakedStrokeCount, image: _bakedImage!),
        );
        while (_checkpoints.length > maxCheckpoints) {
          _checkpoints.removeAt(0).image.dispose();
        }
      } else {
        _bakedImage?.dispose();
      }

      _bakedImage = nextImage;
      _bakedStrokeCount = strokes.length;
      _bakedRevision = document.revision;
      _bakeOperations++;
      _incrementalBakes++;
      return;
    }

    // Rebuild path (undo, erase, or initial hydration after LRU eviction):
    // Invalidate checkpoints beyond current stroke count and pick nearest base.
    while (_checkpoints.isNotEmpty &&
        _checkpoints.last.strokeCount > strokes.length) {
      _checkpoints.removeLast().image.dispose();
    }

    _BakeCheckpoint? base;
    for (int i = _checkpoints.length - 1; i >= 0; i--) {
      if (_checkpoints[i].strokeCount <= strokes.length) {
        base = _checkpoints[i];
        break;
      }
    }

    final recorder = ui.PictureRecorder();
    final canvas = ui.Canvas(recorder);
    var startIndex = 0;
    if (base != null) {
      canvas.drawImage(base.image, ui.Offset.zero, ui.Paint());
      startIndex = base.strokeCount;
      _checkpointRebuilds++;
    }

    for (int i = startIndex; i < strokes.length; i++) {
      final s = strokes[i];
      canvas.drawPath(s.buildPath(), s.createPaint());
    }

    final picture = recorder.endRecording();
    final rebuilt = await picture.toImage(width, height);
    picture.dispose();

    if (_isDisposed) {
      rebuilt.dispose();
      return;
    }

    _bakedImage?.dispose();
    _bakedImage = rebuilt;
    _bakedStrokeCount = strokes.length;
    _bakedRevision = document.revision;
    _bakeOperations++;
  }

  void _clearImages() {
    _bakedImage?.dispose();
    _bakedImage = null;
    for (final cp in _checkpoints) {
      cp.image.dispose();
    }
    _checkpoints.clear();
  }

  void dispose() {
    if (_isDisposed) return;
    _isDisposed = true;
    _clearImages();
  }
}

/// Global LRU pool capping resident offscreen ink textures across all photos.
///
/// Leaving old photos automatically disposes their GPU [ui.Image] layers while
/// retaining compact vector [InkDocument] data in RAM for instant re-baking.
class InkCacheLruPool {
  InkCacheLruPool({
    this.maxResidentCaches = 4,
    this.logicalSize = const ui.Size(1920, 1080),
  });

  final int maxResidentCaches;
  final ui.Size logicalSize;
  final LinkedHashMap<String, InkLayerCache> _entries =
      LinkedHashMap<String, InkLayerCache>();

  int _totalEvictions = 0;

  int get residentCount => _entries.length;
  int get totalEvictions => _totalEvictions;

  InkLayerCache acquire(String docId) {
    final existing = _entries.remove(docId);
    if (existing != null && !existing.isDisposed) {
      _entries[docId] = existing;
      return existing;
    }

    final created = InkLayerCache(logicalSize: logicalSize);
    _entries[docId] = created;
    _evictIfNeeded();
    return created;
  }

  InkLayerCache? peek(String docId) => _entries[docId];

  void remove(String docId) {
    final removed = _entries.remove(docId);
    removed?.dispose();
  }

  void _evictIfNeeded() {
    while (_entries.length > maxResidentCaches) {
      final oldestKey = _entries.keys.first;
      final oldest = _entries.remove(oldestKey);
      oldest?.dispose();
      _totalEvictions++;
    }
  }

  void disposeAll() {
    for (final entry in _entries.values) {
      entry.dispose();
    }
    _entries.clear();
  }
}
