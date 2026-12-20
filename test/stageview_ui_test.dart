import 'package:material_ui/material_ui.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:stageview/camera/camera_controller.dart';
import 'package:stageview/camera/camera_models.dart';
import 'package:stageview/gallery/photo_store.dart';
import 'package:stageview/main.dart';
import 'package:stageview/state/stage_controller.dart';

class _EmptyCameraBackend implements CameraBackend {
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

void main() {
  StageController makeController({
    VoidCallback? onMin,
    VoidCallback? onExit,
  }) {
    return StageController(
      cameraController: StageCameraController(backend: _EmptyCameraBackend()),
      photoStore: PhotoDiskStore(persistToDisk: false),
      inkLogicalSize: const Size(640, 360),
      onMinimizeWindow: onMin == null ? null : () async => onMin(),
      onExitApp: onExit == null ? null : () async => onExit(),
    );
  }

  testWidgets('Bottom dock enforces exact left/center/right order and actions', (
    WidgetTester tester,
  ) async {
    tester.view.physicalSize = const Size(1440, 900);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(tester.view.resetPhysicalSize);

    var minimized = false;
    var exited = false;
    final controller = makeController(
      onMin: () => minimized = true,
      onExit: () => exited = true,
    );
    await controller.initialize();

    await tester.pumpWidget(StageViewApp(controller: controller));
    await tester.pumpAndSettle();

    // Verify exact left-to-right visual X ordering of every bottom button
    final keysInOrder = <String>[
      'dock_exit',
      'dock_minimize',
      'dock_select',
      'dock_pen',
      'dock_eraser',
      'dock_capture',
      'dock_settings',
      'dock_drawer_toggle',
    ];
    double prevX = -1;
    for (final k in keysInOrder) {
      final finder = find.byKey(ValueKey<String>(k));
      expect(finder, findsOneWidget, reason: 'Missing dock button $k');
      final x = tester.getCenter(finder).dx;
      expect(x, greaterThan(prevX), reason: '$k must appear to the right');
      prevX = x;
    }

    // Left buttons: Minimize & Exit
    await tester.tap(find.byKey(const ValueKey<String>('dock_minimize')));
    await tester.pump();
    expect(minimized, isTrue);

    await tester.tap(find.byKey(const ValueKey<String>('dock_exit')));
    await tester.pump();
    expect(exited, isTrue);

    // Right button starts as 展开 -> click turns into 收起
    expect(find.text('展开'), findsOneWidget);
    await tester.tap(find.byKey(const ValueKey<String>('dock_drawer_toggle')));
    await tester.pumpAndSettle();
    expect(find.text('收起'), findsOneWidget);
    expect(find.text('已拍摄照片'), findsOneWidget);

    controller.dispose();
  });

  testWidgets('Capture photo -> click replaces canvas with mask -> click again returns live', (
    WidgetTester tester,
  ) async {
    tester.view.physicalSize = const Size(1440, 900);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(tester.view.resetPhysicalSize);

    final controller = makeController();
    await controller.initialize();
    await tester.pumpWidget(StageViewApp(controller: controller));
    await tester.pumpAndSettle();

    // Capture a photo using the capture button (uses engine raster toByteData)
    await tester.runAsync(() async {
      await tester.tap(find.byKey(const ValueKey<String>('dock_capture')));
      await Future<void>.delayed(const Duration(milliseconds: 250));
    });
    await tester.pumpAndSettle();
    expect(controller.photoCount, 1);

    // Expand right photo drawer
    await tester.tap(find.byKey(const ValueKey<String>('dock_drawer_toggle')));
    await tester.pumpAndSettle();
    expect(find.text('照片 #1'), findsOneWidget);

    final photoId = controller.photos.first.id;
    final cardFinder = find.byKey(ValueKey<String>('photo_card_$photoId'));
    expect(cardFinder, findsOneWidget);

    // First click: switches main canvas to this photo & shows return mask
    await tester.runAsync(() async {
      await tester.tap(cardFinder);
      await Future<void>.delayed(const Duration(milliseconds: 200));
    });
    await tester.pumpAndSettle();
    expect(controller.selectedPhotoId, photoId);
    expect(find.byKey(ValueKey<String>('photo_mask_$photoId')), findsOneWidget);
    expect(find.text('再次点击返回实时画面'), findsOneWidget);
    // Top-left brand badge must remain fixed (Logo + StageView) during review
    final brandBadge = find.byKey(const ValueKey<String>('hud_brand_badge'));
    expect(brandBadge, findsOneWidget);
    expect(
      find.descendant(of: brandBadge, matching: find.text('StageView')),
      findsOneWidget,
    );
    expect(
      find.descendant(of: brandBadge, matching: find.byType(Image)),
      findsOneWidget,
    );

    // Second click on same photo: returns to live camera and hides mask
    await tester.runAsync(() async {
      await tester.tap(cardFinder);
      await Future<void>.delayed(const Duration(milliseconds: 150));
    });
    await tester.pumpAndSettle();
    expect(controller.selectedPhotoId, isNull);
    expect(find.byKey(ValueKey<String>('photo_mask_$photoId')), findsNothing);
    expect(
      find.descendant(of: brandBadge, matching: find.text('StageView')),
      findsOneWidget,
    );

    controller.dispose();
  });

  testWidgets('Pen popover, Eraser slide-to-clear, and Settings rotation work cleanly', (
    WidgetTester tester,
  ) async {
    tester.view.physicalSize = const Size(1440, 900);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(tester.view.resetPhysicalSize);

    final controller = makeController();
    await controller.initialize();
    await tester.pumpWidget(StageViewApp(controller: controller));
    await tester.pumpAndSettle();

    // Activate Pen + open pen settings on second tap
    await tester.tap(find.byKey(const ValueKey<String>('dock_pen')));
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const ValueKey<String>('dock_pen')));
    await tester.pumpAndSettle();
    expect(find.text('画笔设置'), findsOneWidget);

    // Pick blue color
    await tester.tap(find.byKey(const ValueKey<String>('pen_color_4280191205')));
    await tester.pumpAndSettle();
    expect(controller.penColorValue, 0xFF1E88E5);

    // Draw a stroke programmatically and verify slide-to-clear wipes it
    await tester.runAsync(() async {
      controller.beginStroke(const Offset(100, 100));
      controller.appendStrokePoint(const Offset(240, 180));
      await controller.endStroke();
    });
    await tester.pumpAndSettle();
    expect(controller.activeInkDocument.strokeCount, 1);

    // Open Eraser slide-to-clear popover
    await tester.tap(find.byKey(const ValueKey<String>('dock_eraser')));
    await tester.pumpAndSettle();
    expect(find.text('向右滑动清空全部笔迹 →'), findsOneWidget);

    // Drag slider all the way right
    await tester.runAsync(() async {
      await tester.drag(
        find.byKey(const ValueKey<String>('slide_to_clear_thumb')),
        const Offset(280, 0),
      );
      await Future<void>.delayed(const Duration(milliseconds: 100));
    });
    await tester.pumpAndSettle();
    expect(controller.activeInkDocument.strokeCount, 0);

    // Open Settings popover and rotate +90°
    await tester.tap(find.byKey(const ValueKey<String>('dock_settings')));
    await tester.pumpAndSettle();
    expect(find.text('展台设置'), findsOneWidget);
    await tester.tap(find.byKey(const ValueKey<String>('settings_rotate_right')));
    await tester.pumpAndSettle();
    expect(controller.activeViewport.rotationDegrees, 90);

    controller.dispose();
  });
}
