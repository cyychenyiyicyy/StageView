import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';

import 'camera_models.dart';

/// Platform abstraction for native zero-copy UVC camera access.
abstract class CameraBackend {
  Future<List<CameraDeviceInfo>> listDevices();

  Future<CameraOpenResult?> open({
    required String deviceId,
    required int width,
    required int height,
    required int fps,
  });

  Future<void> pauseUpload();

  Future<void> resumeUpload();

  Future<RawCapturedFrame?> captureFrame();

  Future<void> close();
}

/// MethodChannel bridge to the C++ native camera runners on Windows & Linux.
class MethodChannelCameraBackend implements CameraBackend {
  MethodChannelCameraBackend({MethodChannel? channel})
    : _channel = channel ?? const MethodChannel('stageview/camera');

  final MethodChannel _channel;

  @override
  Future<List<CameraDeviceInfo>> listDevices() async {
    try {
      final raw = await _channel.invokeMethod<List<Object?>>('listDevices');
      if (raw == null) return const <CameraDeviceInfo>[];
      return raw
          .whereType<Map<Object?, Object?>>()
          .map(CameraDeviceInfo.fromMap)
          .where((d) => d.id.isNotEmpty)
          .toList(growable: false);
    } on MissingPluginException {
      return const <CameraDeviceInfo>[];
    } on PlatformException {
      return const <CameraDeviceInfo>[];
    }
  }

  @override
  Future<CameraOpenResult?> open({
    required String deviceId,
    required int width,
    required int height,
    required int fps,
  }) async {
    try {
      final raw = await _channel.invokeMethod<Map<Object?, Object?>>(
        'open',
        <String, Object>{
          'deviceId': deviceId,
          'width': width,
          'height': height,
          'fps': fps,
        },
      );
      if (raw == null) return null;
      final textureId = (raw['textureId'] as num?)?.toInt();
      if (textureId == null || textureId < 0) return null;
      return CameraOpenResult(
        textureId: textureId,
        width: (raw['width'] as num?)?.toInt() ?? width,
        height: (raw['height'] as num?)?.toInt() ?? height,
      );
    } on MissingPluginException {
      return null;
    } on PlatformException {
      return null;
    }
  }

  @override
  Future<void> pauseUpload() async {
    try {
      await _channel.invokeMethod<void>('pauseUpload');
    } on MissingPluginException {
      // No native camera active.
    } on PlatformException {
      // Ignore transient pause failure.
    }
  }

  @override
  Future<void> resumeUpload() async {
    try {
      await _channel.invokeMethod<void>('resumeUpload');
    } on MissingPluginException {
      // No native camera active.
    } on PlatformException {
      // Ignore transient resume failure.
    }
  }

  @override
  Future<RawCapturedFrame?> captureFrame() async {
    try {
      final raw = await _channel.invokeMethod<Map<Object?, Object?>>(
        'captureFrame',
      );
      if (raw == null) return null;
      final bytes = raw['rgba'];
      final width = (raw['width'] as num?)?.toInt();
      final height = (raw['height'] as num?)?.toInt();
      if (bytes is! Uint8List || width == null || height == null) return null;
      if (bytes.length < width * height * 4) return null;
      return RawCapturedFrame(rgbaBytes: bytes, width: width, height: height);
    } on MissingPluginException {
      return null;
    } on PlatformException {
      return null;
    }
  }

  @override
  Future<void> close() async {
    try {
      await _channel.invokeMethod<void>('close');
    } on MissingPluginException {
      // Nothing to close.
    } on PlatformException {
      // Ignore on shutdown.
    }
  }
}

/// Manages camera discovery, stream lifecycle, and smart pause-on-review.
class StageCameraController extends ChangeNotifier {
  StageCameraController({CameraBackend? backend})
    : _backend = backend ?? MethodChannelCameraBackend();

  final CameraBackend _backend;
  CameraRuntimeState _state = const CameraRuntimeState();
  bool _disposed = false;

  CameraRuntimeState get state => _state;

  Future<void> initialize({String? preferredDeviceId}) async {
    await refreshDevices(
      autoOpen: true,
      preferredDeviceId: preferredDeviceId,
    );
  }

  Future<void> refreshDevices({
    bool autoOpen = false,
    String? preferredDeviceId,
  }) async {
    final devices = await _backend.listDevices();
    if (_disposed) return;

    if (devices.isEmpty) {
      _state = _state.copyWith(
        devices: const <CameraDeviceInfo>[],
        clearSelectedDevice: true,
        clearTextureId: true,
        isOpening: false,
        isStreaming: false,
        isDemoFallback: true,
        statusMessage: '未检测到实体摄像头 · 已启用内置演示画布',
      );
      notifyListeners();
      return;
    }

    String targetId = devices.first.id;
    final candidate = preferredDeviceId ?? _state.selectedDeviceId;
    if (candidate != null && devices.any((d) => d.id == candidate)) {
      targetId = candidate;
    }

    _state = _state.copyWith(
      devices: devices,
      selectedDeviceId: targetId,
      isDemoFallback: false,
      clearStatusMessage: true,
    );
    notifyListeners();

    if (autoOpen || !_state.isStreaming) {
      await openDevice(targetId, resolution: _state.resolution);
    }
  }

  Future<void> openDevice(
    String deviceId, {
    CameraResolution? resolution,
  }) async {
    final targetRes = resolution ?? _state.resolution;
    _state = _state.copyWith(
      selectedDeviceId: deviceId,
      resolution: targetRes,
      isOpening: true,
      clearStatusMessage: true,
    );
    notifyListeners();

    final result = await _backend.open(
      deviceId: deviceId,
      width: targetRes.width,
      height: targetRes.height,
      fps: targetRes.fps,
    );
    if (_disposed) return;

    if (result == null) {
      _state = _state.copyWith(
        isOpening: false,
        isStreaming: false,
        clearTextureId: true,
        isDemoFallback: true,
        statusMessage: '无法打开摄像头，已切换演示画布',
      );
      notifyListeners();
      return;
    }

    _state = _state.copyWith(
      textureId: result.textureId,
      frameWidth: result.width,
      frameHeight: result.height,
      isOpening: false,
      isStreaming: true,
      isUploadPaused: false,
      isDemoFallback: false,
      clearStatusMessage: true,
    );
    notifyListeners();
  }

  Future<void> selectResolution(CameraResolution resolution) async {
    _state = _state.copyWith(resolution: resolution);
    notifyListeners();
    final deviceId = _state.selectedDeviceId;
    if (deviceId != null && !_state.isDemoFallback) {
      await openDevice(deviceId, resolution: resolution);
    }
  }

  /// Pauses texture upload when viewing captured photos or minimized,
  /// freeing CPU/GPU while keeping the UVC device handle hot for 0ms resume.
  Future<void> pauseUpload() async {
    if (!_state.isStreaming || _state.isUploadPaused) return;
    _state = _state.copyWith(isUploadPaused: true);
    notifyListeners();
    await _backend.pauseUpload();
  }

  Future<void> resumeUpload() async {
    if (!_state.isStreaming || !_state.isUploadPaused) return;
    _state = _state.copyWith(isUploadPaused: false);
    notifyListeners();
    await _backend.resumeUpload();
  }

  Future<RawCapturedFrame?> captureRawFrame() async {
    if (!_state.isStreaming || _state.isDemoFallback) return null;
    return _backend.captureFrame();
  }

  Future<void> shutdown() async {
    await _backend.close();
    if (_disposed) return;
    _state = _state.copyWith(
      isStreaming: false,
      isUploadPaused: false,
      clearTextureId: true,
    );
    notifyListeners();
  }

  @override
  void dispose() {
    _disposed = true;
    super.dispose();
  }
}
