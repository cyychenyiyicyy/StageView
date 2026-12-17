import 'dart:typed_data';
import 'dart:ui' as ui;

import 'package:flutter_test/flutter_test.dart';
import 'package:stageview/camera/camera_controller.dart';
import 'package:stageview/camera/camera_models.dart';
import 'package:stageview/canvas/ink_baker.dart';
import 'package:stageview/canvas/ink_models.dart';
import 'package:stageview/canvas/viewport_controller.dart';
import 'package:stageview/gallery/photo_models.dart';
import 'package:stageview/gallery/photo_store.dart';
import 'package:stageview/state/stage_controller.dart';

class _FakeCameraBackend implements CameraBackend {
  int pauseCount = 0;
  int resumeCount = 0;
  int closeCount = 0;

  @override
  Future<List<CameraDeviceInfo>> listDevices() async {
    return const <CameraDeviceInfo>[
      CameraDeviceInfo(id: 'uvc-0', name: '希沃 1300W 实物展台', backend: 'fake'),
      CameraDeviceInfo(id: 'uvc-1', name: '讲台辅助摄像头', backend: 'fake'),
    ];
  }

  @override
  Future<CameraOpenResult?> open({
    required String deviceId,
    required int width,
    required int height,
    required int fps,
  }) async {
    return CameraOpenResult(textureId: 42, width: width, height: height);
  }

  @override
  Future<void> pauseUpload() async {
    pauseCount++;
  }

  @override
  Future<void> resumeUpload() async {
    resumeCount++;
  }

  @override
  Future<RawCapturedFrame?> captureFrame() async {
    const w = 16;
    const h = 9;
    final bytes = Uint8List(w * h * 4);
    for (int i = 0; i < bytes.length; i += 4) {
      bytes[i] = 240;
      bytes[i + 1] = 244;
      bytes[i + 2] = 250;
      bytes[i + 3] = 255;
    }
    return RawCapturedFrame(rgbaBytes: bytes, width: w, height: h);
  }

  @override
  Future<void> close() async {
    closeCount++;
  }
}

Future<ui.Image> _makeSolidImage(int w, int h, ui.Color color) async {
  final rec = ui.PictureRecorder();
  final c = ui.Canvas(rec);
  c.drawRect(
    ui.Rect.fromLTWH(0, 0, w.toDouble(), h.toDouble()),
    ui.Paint()..color = color,
  );
  final pic = rec.endRecording();
  final img = await pic.toImage(w, h);
  pic.dispose();
  return img;
}

InkStroke _makeStroke(int id, double y) {
  final draft = ActiveStrokeDraft(
    id: id,
    tool: InkStrokeTool.pen,
    colorValue: 0xFFE53935,
    strokeWidth: 4.5,
    initialPoint: ui.Offset(10, y),
  );
  for (int x = 20; x <= 200; x += 15) {
    draft.addPoint(ui.Offset(x.toDouble(), y + (x % 30) * 0.1));
  }
  return draft.finalize();
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  test('InkDocument decimation, hit-test erase, undo/redo, and clearAll', () {
    final doc = InkDocument();
    final draft = ActiveStrokeDraft(
      id: doc.allocateStrokeId(),
      tool: InkStrokeTool.pen,
      colorValue: 0xFFE53935,
      strokeWidth: 5.0,
      initialPoint: const ui.Offset(100, 100),
    );
    // Micro-jitter within 2px should be filtered out.
    expect(draft.addPoint(const ui.Offset(100.5, 100.5)), isFalse);
    expect(draft.addPoint(const ui.Offset(120, 100)), isTrue);
    expect(draft.addPoint(const ui.Offset(160, 100)), isTrue);
    expect(draft.pointCount, 3);

    doc.addStroke(draft.finalize());
    expect(doc.strokeCount, 1);

    // Hit-test miss & hit
    expect(doc.eraseAt(const ui.Offset(100, 300), radius: 12), isFalse);
    expect(doc.eraseAt(const ui.Offset(130, 102), radius: 12), isTrue);
    expect(doc.strokeCount, 0);

    // Undo restores erased stroke; redo removes again
    expect(doc.undo(), isTrue);
    expect(doc.strokeCount, 1);
    expect(doc.redo(), isTrue);
    expect(doc.strokeCount, 0);

    doc.addStroke(_makeStroke(doc.allocateStrokeId(), 50));
    doc.addStroke(_makeStroke(doc.allocateStrokeId(), 80));
    expect(doc.clearAll(), isTrue);
    expect(doc.strokeCount, 0);
    expect(doc.undo(), isTrue);
    expect(doc.strokeCount, 2);
  });

  test('InkLayerCache performs O(1) incremental bakes and checkpoint undo rebuilds', () async {
    final doc = InkDocument();
    final cache = InkLayerCache(
      logicalSize: const ui.Size(320, 180),
      checkpointInterval: 10,
      maxCheckpoints: 3,
    );

    for (int i = 0; i < 25; i++) {
      doc.addStroke(_makeStroke(doc.allocateStrokeId(), 10.0 + i * 5));
      await cache.sync(doc);
    }
    expect(cache.bakedImage, isNotNull);
    expect(cache.bakedStrokeCount, 25);
    expect(cache.incrementalBakes, greaterThanOrEqualTo(20));

    // Undo 1 stroke: should rebuild from checkpoint at stroke 20, not from 0!
    doc.undo();
    await cache.sync(doc);
    expect(cache.bakedStrokeCount, 24);
    expect(cache.checkpointRebuilds, 1);

    cache.dispose();
    expect(cache.isDisposed, isTrue);
    expect(cache.bakedImage, isNull);
  });

  test('60-photo x 150-stroke switching stress test respects strict VRAM LRU caps', () async {
    final backend = _FakeCameraBackend();
    final controller = StageController(
      cameraController: StageCameraController(backend: backend),
      photoStore: PhotoDiskStore(persistToDisk: false),
      photoTexturePool: PhotoTextureLruPool(maxResidentImages: 4),
      inkCachePool: InkCacheLruPool(
        maxResidentCaches: 4,
        logicalSize: const ui.Size(320, 180),
      ),
      inkLogicalSize: const ui.Size(320, 180),
    );
    await controller.initialize();
    expect(controller.camera.state.isStreaming, isTrue);

    // Populate 60 captured photos with 150 independent strokes on key photos
    for (int i = 1; i <= 60; i++) {
      final img = await _makeSolidImage(
        64,
        36,
        ui.Color.fromARGB(255, (i * 19) % 255, (i * 37) % 255, 220),
      );
      final photo = CapturedPhoto(
        id: 'photo_$i',
        sequenceNumber: i,
        capturedAt: DateTime(2026, 12, 17, 14, i % 60),
        width: 1920,
        height: 1080,
      );
      if (i % 10 == 0) {
        for (int s = 0; s < 150; s++) {
          photo.inkDocument.addStroke(
            _makeStroke(photo.inkDocument.allocateStrokeId(), (s % 160) + 5.0),
          );
        }
      }
      controller.insertPhotoForTest(photo, preDecodedImage: img);
    }

    expect(controller.photoCount, 60);
    // Hard VRAM cap must hold immediately after inserting 60 photos.
    expect(controller.photoTextures.residentCount, lessThanOrEqualTo(4));
    expect(controller.photoTextures.totalEvictions, greaterThanOrEqualTo(56));

    // Rapidly jump across 20 different photos + back to live camera
    for (final idx in <int>[10, 20, 30, 40, 50, 60, 10, 50, 20, 60]) {
      await controller.toggleSelectPhoto('photo_$idx');
      expect(controller.selectedPhotoId, 'photo_$idx');
      expect(controller.activeInkDocument.strokeCount, 150);
      expect(controller.inkCaches.residentCount, lessThanOrEqualTo(4));
      expect(controller.photoTextures.residentCount, lessThanOrEqualTo(4));
    }

    // Camera upload paused while reviewing photos
    expect(backend.pauseCount, greaterThan(0));

    // Clicking the currently selected photo again returns to live camera!
    await controller.toggleSelectPhoto('photo_60');
    expect(controller.selectedPhotoId, isNull);
    expect(controller.isReviewingPhoto, isFalse);
    expect(backend.resumeCount, greaterThan(0));

    controller.dispose();
  });

  test('ViewportState supports zoom, pan, 90-degree rotation, and reset', () {
    var vp = const ViewportState();
    vp = vp.zoomAt(
      factor: 2.0,
      focalPoint: const ui.Offset(640, 360),
      viewportSize: const ui.Size(1280, 720),
    );
    expect(vp.scale, closeTo(2.0, 0.01));
    vp = vp.panBy(const ui.Offset(30, -20));
    expect(vp.offset, const ui.Offset(30, -20));
    vp = vp.rotateBy(1);
    expect(vp.rotationDegrees, 90);
    vp = vp.rotateBy(-2);
    expect(vp.rotationDegrees, 270);
    vp = vp.resetAll();
    expect(vp.isTransformed, isFalse);
    expect(vp.rotationDegrees, 0);
  });
}
