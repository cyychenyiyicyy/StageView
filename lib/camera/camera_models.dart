import 'dart:typed_data';

/// Visual enhancement presets rendered on the GPU via ColorFiltered matrices.
enum ImageEnhanceMode {
  normal('标准原画'),
  document('文档增强'),
  grayscale('黑白打印'),
  invert('护眼反色');

  const ImageEnhanceMode(this.label);
  final String label;
}

/// Resolution / FPS profile negotiated with the native UVC backend.
class CameraResolution {
  const CameraResolution({
    required this.width,
    required this.height,
    required this.fps,
    this.label,
  });

  final int width;
  final int height;
  final int fps;
  final String? label;

  String get displayName => label ?? '${width}×$height · ${fps}fps';

  static const List<CameraResolution> presets = <CameraResolution>[
    CameraResolution(width: 1920, height: 1080, fps: 30, label: '1080p · 30fps'),
    CameraResolution(width: 1920, height: 1080, fps: 60, label: '1080p · 60fps'),
    CameraResolution(width: 3840, height: 2160, fps: 30, label: '4K · 30fps'),
    CameraResolution(width: 1280, height: 720, fps: 60, label: '720p · 60fps'),
  ];

  @override
  bool operator ==(Object other) =>
      identical(this, other) ||
      other is CameraResolution &&
          other.width == width &&
          other.height == height &&
          other.fps == fps;

  @override
  int get hashCode => Object.hash(width, height, fps);
}

/// Represents a discovered UVC / platform camera device.
class CameraDeviceInfo {
  const CameraDeviceInfo({
    required this.id,
    required this.name,
    this.backend = 'native',
  });

  final String id;
  final String name;
  final String backend;

  factory CameraDeviceInfo.fromMap(Map<Object?, Object?> map) {
    return CameraDeviceInfo(
      id: (map['id'] ?? '').toString(),
      name: (map['name'] ?? '未命名摄像头').toString(),
      backend: (map['backend'] ?? 'native').toString(),
    );
  }
}

/// Result returned when opening a native camera stream.
class CameraOpenResult {
  const CameraOpenResult({
    required this.textureId,
    required this.width,
    required this.height,
  });

  final int textureId;
  final int width;
  final int height;
}

/// Captured raw frame returned by the native camera backend.
class RawCapturedFrame {
  const RawCapturedFrame({
    required this.rgbaBytes,
    required this.width,
    required this.height,
  });

  final Uint8List rgbaBytes;
  final int width;
  final int height;
}

/// Snapshot of camera runtime state.
class CameraRuntimeState {
  const CameraRuntimeState({
    this.devices = const <CameraDeviceInfo>[],
    this.selectedDeviceId,
    this.resolution = const CameraResolution(
      width: 1920,
      height: 1080,
      fps: 30,
      label: '1080p · 30fps',
    ),
    this.textureId,
    this.frameWidth = 1920,
    this.frameHeight = 1080,
    this.isOpening = false,
    this.isStreaming = false,
    this.isUploadPaused = false,
    this.isDemoFallback = false,
    this.statusMessage,
  });

  final List<CameraDeviceInfo> devices;
  final String? selectedDeviceId;
  final CameraResolution resolution;
  final int? textureId;
  final int frameWidth;
  final int frameHeight;
  final bool isOpening;
  final bool isStreaming;
  final bool isUploadPaused;
  final bool isDemoFallback;
  final String? statusMessage;

  CameraDeviceInfo? get selectedDevice {
    if (selectedDeviceId == null) return null;
    for (final d in devices) {
      if (d.id == selectedDeviceId) return d;
    }
    return null;
  }

  CameraRuntimeState copyWith({
    List<CameraDeviceInfo>? devices,
    String? selectedDeviceId,
    bool clearSelectedDevice = false,
    CameraResolution? resolution,
    int? textureId,
    bool clearTextureId = false,
    int? frameWidth,
    int? frameHeight,
    bool? isOpening,
    bool? isStreaming,
    bool? isUploadPaused,
    bool? isDemoFallback,
    String? statusMessage,
    bool clearStatusMessage = false,
  }) {
    return CameraRuntimeState(
      devices: devices ?? this.devices,
      selectedDeviceId: clearSelectedDevice
          ? null
          : (selectedDeviceId ?? this.selectedDeviceId),
      resolution: resolution ?? this.resolution,
      textureId: clearTextureId ? null : (textureId ?? this.textureId),
      frameWidth: frameWidth ?? this.frameWidth,
      frameHeight: frameHeight ?? this.frameHeight,
      isOpening: isOpening ?? this.isOpening,
      isStreaming: isStreaming ?? this.isStreaming,
      isUploadPaused: isUploadPaused ?? this.isUploadPaused,
      isDemoFallback: isDemoFallback ?? this.isDemoFallback,
      statusMessage: clearStatusMessage
          ? null
          : (statusMessage ?? this.statusMessage),
    );
  }
}
