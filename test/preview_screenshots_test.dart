import 'dart:io';
import 'dart:ui' as ui;

import 'package:material_ui/material_ui.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:stageview/camera/camera_controller.dart';
import 'package:stageview/camera/camera_models.dart';
import 'package:stageview/gallery/photo_store.dart';
import 'package:stageview/main.dart';
import 'package:stageview/state/stage_controller.dart';
import 'package:stageview/ui/widgets/demo_document_surface.dart';

class _PreviewCameraBackend implements CameraBackend {
  @override
  Future<RawCapturedFrame?> captureFrame() async => null;
  @override
  Future<void> close() async {}
  @override
  Future<List<CameraDeviceInfo>> listDevices() async =>
      const <CameraDeviceInfo>[];
  @override
  Future<CameraOpenResult?> open({
    required String deviceId,
    required int width,
    required int height,
    required int fps,
  }) async => null;
  @override
  Future<void> pauseUpload() async {}
  @override
  Future<void> resumeUpload() async {}
}

Future<String?> _loadRealFonts() async {
  final flutterRoot = Platform.environment['FLUTTER_ROOT'];
  if (flutterRoot != null && flutterRoot.isNotEmpty) {
    final iconFont = File(
      '$flutterRoot/bin/cache/artifacts/material_fonts/MaterialIcons-Regular.otf',
    );
    if (iconFont.existsSync()) {
      final bytes = iconFont.readAsBytesSync();
      final loader = FontLoader('MaterialIcons')
        ..addFont(Future<ByteData>.value(ByteData.sublistView(bytes)));
      await loader.load();
    }
  }

  final fontPath = Platform.environment['STAGEVIEW_CJK_FONT'];
  if (fontPath != null && fontPath.isNotEmpty) {
    final file = File(fontPath);
    if (file.existsSync()) {
      const family = 'StageViewTestCJK';
      final bytes = file.readAsBytesSync();
      final loader = FontLoader(family)
        ..addFont(Future<ByteData>.value(ByteData.sublistView(bytes)));
      await loader.load();
      return family;
    }
  }
  return null;
}

Future<void> _captureWidgetPng(
  WidgetTester tester,
  GlobalKey boundaryKey,
  String outPath,
) async {
  await tester.runAsync(() async {
    final boundary =
        boundaryKey.currentContext!.findRenderObject()!
            as RenderRepaintBoundary;
    final image = await boundary.toImage(pixelRatio: 1.0);
    final data = await image.toByteData(format: ui.ImageByteFormat.png);
    image.dispose();
    final file = File(outPath);
    await file.parent.create(recursive: true);
    await file.writeAsBytes(data!.buffer.asUint8List(), flush: true);
  });
}

void main() {
  final shouldGenerate = Platform.environment['GENERATE_SCREENSHOTS'] == '1';

  testWidgets(
    'Render real-font MD3 UI preview screenshots for StageView',
    (WidgetTester tester) async {
      final fontFamily = await tester.runAsync(_loadRealFonts);
      tester.view.physicalSize = const Size(1440, 900);
      tester.view.devicePixelRatio = 1.0;
      addTearDown(tester.view.resetPhysicalSize);

      final controller = StageController(
        cameraController: StageCameraController(
          backend: _PreviewCameraBackend(),
        ),
        photoStore: PhotoDiskStore(persistToDisk: false),
      );
      await controller.initialize();

      final boundaryKey = GlobalKey();
      await tester.pumpWidget(
        RepaintBoundary(
          key: boundaryKey,
          child: StageViewApp(controller: controller, fontFamily: fontFamily),
        ),
      );
      await tester.pumpAndSettle();

      // 1. Live view with clean collapsed bottom dock
      await _captureWidgetPng(tester, boundaryKey, 'screenshots/01-live.png');

      // 2. Capture 3 photos, draw strokes, open right drawer, select photo #2
      await tester.runAsync(() async {
        for (int i = 0; i < 3; i++) {
          await controller.capturePhoto(
            fallbackImageBuilder: () => DemoDocumentSurface.renderSnapshotImage(
              variant: i,
              fontFamily: fontFamily,
            ),
          );
        }
        controller.toggleDrawer();
        final secondPhoto = controller.photos[1];
        await controller.toggleSelectPhoto(secondPhoto.id);

        // Draw crimson annotation on photo #2
        controller.setPenColor(0xFFE53935);
        controller.setPenStrokeWidth(6.0);
        controller.beginStroke(const Offset(520, 390));
        controller.appendStrokePoint(const Offset(700, 360));
        controller.appendStrokePoint(const Offset(940, 395));
        await controller.endStroke();
      });

      // Let shutter flash & transient toast fade out before capturing review shot
      await tester.pump(const Duration(milliseconds: 2500));
      await tester.pumpAndSettle();
      await _captureWidgetPng(
        tester,
        boundaryKey,
        'screenshots/02-photo-review-mask.png',
      );

      // 3. Eraser Seewo-style slide-to-clear popover
      controller.selectTool(StageTool.eraser);
      await tester.pumpAndSettle();
      await _captureWidgetPng(
        tester,
        boundaryKey,
        'screenshots/03-eraser-slide-clear.png',
      );

      // 4. Settings popover (rotation + camera + resolution + GPU presets)
      controller.toggleSettingsPopover();
      await tester.pumpAndSettle();
      await _captureWidgetPng(
        tester,
        boundaryKey,
        'screenshots/04-settings-popover.png',
      );

      controller.dispose();
    },
    skip: !shouldGenerate,
  );
}
