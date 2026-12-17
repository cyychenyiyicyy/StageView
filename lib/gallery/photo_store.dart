import 'dart:async';
import 'dart:collection';
import 'dart:io';
import 'dart:typed_data';
import 'dart:ui' as ui;

import 'package:path/path.dart' as p;
import 'package:path_provider/path_provider.dart';

import 'photo_models.dart';

/// Global LRU GPU texture pool capping resident decoded photo [ui.Image]s.
///
/// Guarantees a flat VRAM ceiling (e.g., max 4 decoded display-sized photos
/// ≈ 32 MB) regardless of whether the teacher captures 10 or 200 snapshots.
class PhotoTextureLruPool {
  PhotoTextureLruPool({
    this.maxResidentImages = 4,
    this.targetDecodeWidth = 1920,
  });

  final int maxResidentImages;
  final int targetDecodeWidth;

  final LinkedHashMap<String, ui.Image> _images =
      LinkedHashMap<String, ui.Image>();
  final Map<String, Future<ui.Image?>> _inFlight =
      <String, Future<ui.Image?>>{};

  int _totalEvictions = 0;
  bool _disposed = false;

  int get residentCount => _images.length;
  int get totalEvictions => _totalEvictions;

  /// Returns an already-decoded [ui.Image] synchronously (0ms switch) if cached.
  ui.Image? getCached(String photoId) {
    final existing = _images.remove(photoId);
    if (existing != null) {
      _images[photoId] = existing; // Mark most recently used.
    }
    return existing;
  }

  /// Ensures [photo] is decoded into GPU memory at display-appropriate width.
  Future<ui.Image?> load(CapturedPhoto photo) {
    if (_disposed) return Future<ui.Image?>.value(null);
    final cached = getCached(photo.id);
    if (cached != null) return Future<ui.Image?>.value(cached);

    final pending = _inFlight[photo.id];
    if (pending != null) return pending;

    final future = _decodeAndStore(photo);
    _inFlight[photo.id] = future;
    return future.whenComplete(() => _inFlight.remove(photo.id));
  }

  /// Stores a pre-decoded image directly (e.g., right after capture or in tests).
  void put(String photoId, ui.Image image) {
    if (_disposed) {
      image.dispose();
      return;
    }
    final old = _images.remove(photoId);
    if (old != null && !identical(old, image)) {
      old.dispose();
    }
    _images[photoId] = image;
    _evictIfNeeded();
  }

  /// Prewarms adjacent photos in the background without blocking UI switch.
  void prewarmNeighbors(List<CapturedPhoto> photos, int activeIndex) {
    if (_disposed || activeIndex < 0 || activeIndex >= photos.length) return;
    final indices = <int>[activeIndex - 1, activeIndex + 1];
    for (final idx in indices) {
      if (idx >= 0 && idx < photos.length) {
        final photo = photos[idx];
        if (!_images.containsKey(photo.id) &&
            !_inFlight.containsKey(photo.id)) {
          unawaited(load(photo));
        }
      }
    }
  }

  void remove(String photoId) {
    final img = _images.remove(photoId);
    img?.dispose();
  }

  Future<ui.Image?> _decodeAndStore(CapturedPhoto photo) async {
    try {
      Uint8List? bytes = photo.encodedBytes;
      if (bytes == null && photo.filePath != null) {
        final file = File(photo.filePath!);
        if (await file.exists()) {
          bytes = await file.readAsBytes();
        }
      }
      if (bytes == null || bytes.isEmpty || _disposed) return null;

      final codec = await ui.instantiateImageCodec(
        bytes,
        targetWidth: photo.width > targetDecodeWidth ? targetDecodeWidth : null,
      );
      final frame = await codec.getNextFrame();
      codec.dispose();

      if (_disposed) {
        frame.image.dispose();
        return null;
      }

      put(photo.id, frame.image);
      return frame.image;
    } catch (_) {
      return null;
    }
  }

  void _evictIfNeeded() {
    while (_images.length > maxResidentImages) {
      final oldestKey = _images.keys.first;
      final oldestImg = _images.remove(oldestKey);
      oldestImg?.dispose();
      _totalEvictions++;
    }
  }

  void disposeAll() {
    if (_disposed) return;
    _disposed = true;
    for (final img in _images.values) {
      img.dispose();
    }
    _images.clear();
    _inFlight.clear();
  }
}

/// Persists clean captured frames to disk and produces lightweight thumbnails.
class PhotoDiskStore {
  PhotoDiskStore({this.persistToDisk = true});

  final bool persistToDisk;
  Directory? _sessionDir;

  Future<Directory?> _ensureSessionDir() async {
    if (!persistToDisk) return null;
    if (_sessionDir != null) return _sessionDir;
    try {
      final base = await getApplicationSupportDirectory();
      final now = DateTime.now();
      final stamp =
          '${now.year}${now.month.toString().padLeft(2, '0')}${now.day.toString().padLeft(2, '0')}-${now.hour.toString().padLeft(2, '0')}${now.minute.toString().padLeft(2, '0')}${now.second.toString().padLeft(2, '0')}';
      final dir = Directory(p.join(base.path, 'sessions', stamp));
      await dir.create(recursive: true);
      _sessionDir = dir;
      return dir;
    } catch (_) {
      return null;
    }
  }

  /// Converts an RGBA buffer into a clean [ui.Image] + PNG bytes + thumbnail.
  Future<CapturedPhoto> saveFromRgba({
    required String id,
    required int sequenceNumber,
    required Uint8List rgbaBytes,
    required int width,
    required int height,
  }) async {
    final completer = Completer<ui.Image>();
    ui.decodeImageFromPixels(
      rgbaBytes,
      width,
      height,
      ui.PixelFormat.rgba8888,
      completer.complete,
    );
    final image = await completer.future;
    try {
      return await saveFromImage(
        id: id,
        sequenceNumber: sequenceNumber,
        image: image,
      );
    } finally {
      image.dispose();
    }
  }

  /// Encodes a clean [ui.Image] to disk PNG and generates a crisp 320px thumb.
  Future<CapturedPhoto> saveFromImage({
    required String id,
    required int sequenceNumber,
    required ui.Image image,
  }) async {
    final fullData = await image.toByteData(format: ui.ImageByteFormat.png);
    final fullBytes = fullData?.buffer.asUint8List() ?? Uint8List(0);
    final thumbBytes = await _generateThumbnail(image, targetWidth: 320);

    String? savedPath;
    final dir = await _ensureSessionDir();
    if (dir != null && fullBytes.isNotEmpty) {
      final path = p.join(dir.path, '$id.png');
      final file = File(path);
      await file.writeAsBytes(fullBytes, flush: false);
      savedPath = path;
    }

    return CapturedPhoto(
      id: id,
      sequenceNumber: sequenceNumber,
      capturedAt: DateTime.now(),
      width: image.width,
      height: image.height,
      filePath: savedPath,
      thumbBytes: thumbBytes,
      // Keep bytes in memory ONLY if disk write was skipped (e.g. unit test).
      encodedBytes: savedPath == null ? fullBytes : null,
    );
  }

  Future<Uint8List?> _generateThumbnail(
    ui.Image source, {
    required int targetWidth,
  }) async {
    if (source.width <= 0 || source.height <= 0) return null;
    final scale = targetWidth / source.width;
    final w = targetWidth.clamp(64, source.width);
    final h = (source.height * scale).round().clamp(36, source.height);

    final recorder = ui.PictureRecorder();
    final canvas = ui.Canvas(recorder);
    final srcRect = ui.Rect.fromLTWH(
      0,
      0,
      source.width.toDouble(),
      source.height.toDouble(),
    );
    final dstRect = ui.Rect.fromLTWH(0, 0, w.toDouble(), h.toDouble());
    canvas.drawImageRect(
      source,
      srcRect,
      dstRect,
      ui.Paint()..filterQuality = ui.FilterQuality.medium,
    );
    final pic = recorder.endRecording();
    final thumbImg = await pic.toImage(w, h);
    pic.dispose();
    try {
      final data = await thumbImg.toByteData(format: ui.ImageByteFormat.png);
      return data?.buffer.asUint8List();
    } finally {
      thumbImg.dispose();
    }
  }

  Future<void> deleteFileIfExists(String? filePath) async {
    if (filePath == null) return;
    try {
      final file = File(filePath);
      if (await file.exists()) {
        await file.delete();
      }
    } catch (_) {
      // Ignore cleanup errors.
    }
  }
}
