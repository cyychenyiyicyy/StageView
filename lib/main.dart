// ignore_for_file: deprecated_member_use
import 'dart:async';
import 'dart:io';

import 'package:flutter/foundation.dart';
import 'package:material_ui/material_ui.dart';
import 'package:window_manager/legacy.dart';

import 'app/theme.dart';
import 'state/stage_controller.dart';
import 'ui/stage_screen.dart';

Future<void> main() async {
  WidgetsFlutterBinding.ensureInitialized();

  final safeMode =
      !kIsWeb &&
      Platform.isLinux &&
      Platform.environment['STAGEVIEW_SAFE_MODE'] == '1';
  final isDesktop =
      !kIsWeb &&
      !safeMode &&
      (Platform.isWindows || Platform.isLinux || Platform.isMacOS);

  if (isDesktop) {
    await windowManager.ensureInitialized();
    const windowOptions = WindowOptions(
      size: Size(1440, 900),
      minimumSize: Size(960, 600),
      center: true,
      backgroundColor: StageViewTheme.stageCanvasBg,
      title: 'StageView',
      titleBarStyle: TitleBarStyle.hidden,
    );
    await windowManager.waitUntilReadyToShow(windowOptions, () async {
      await windowManager.show();
      await windowManager.focus();
    });
  }

  final controller = StageController(
    onMinimizeWindow: isDesktop
        ? () async {
            await windowManager.minimize();
          }
        : null,
    onExitApp: isDesktop
        ? () async {
            await windowManager.destroy();
          }
        : () async {
            exit(0);
          },
  );
  unawaited(controller.initialize());

  runApp(StageViewApp(controller: controller, enableWindowHooks: isDesktop));
}

class StageViewApp extends StatefulWidget {
  const StageViewApp({
    super.key,
    required this.controller,
    this.fontFamily,
    this.enableWindowHooks = false,
  });

  final StageController controller;
  final String? fontFamily;
  final bool enableWindowHooks;

  @override
  State<StageViewApp> createState() => _StageViewAppState();
}

class _StageViewAppState extends State<StageViewApp> with WindowListener {
  @override
  void initState() {
    super.initState();
    if (widget.enableWindowHooks) {
      windowManager.addListener(this);
    }
  }

  @override
  void onWindowRestore() {
    unawaited(widget.controller.handleWindowRestored());
  }

  @override
  void onWindowClose() {
    unawaited(widget.controller.camera.shutdown());
  }

  @override
  void dispose() {
    if (widget.enableWindowHooks) {
      windowManager.removeListener(this);
    }
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return MaterialApp(
      title: 'StageView',
      debugShowCheckedModeBanner: false,
      theme: StageViewTheme.dark(fontFamily: widget.fontFamily),
      themeMode: ThemeMode.dark,
      locale: const Locale('zh', 'CN'),
      supportedLocales: const <Locale>[
        Locale('zh', 'CN'),
        Locale('en', 'US'),
      ],
      localizationsDelegates: GlobalMaterialLocalizations.delegates,
      home: StageScreen(controller: widget.controller),
    );
  }
}
