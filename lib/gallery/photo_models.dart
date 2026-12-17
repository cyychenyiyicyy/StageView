import 'dart:typed_data';

import '../canvas/ink_models.dart';
import '../canvas/viewport_controller.dart';

/// Represents a captured snapshot with its own independent ink & viewport state.
class CapturedPhoto {
  CapturedPhoto({
    required this.id,
    required this.sequenceNumber,
    required this.capturedAt,
    required this.width,
    required this.height,
    this.filePath,
    this.thumbBytes,
    this.encodedBytes,
    InkDocument? inkDocument,
    this.viewport = const ViewportState(),
  }) : inkDocument = inkDocument ?? InkDocument();

  final String id;
  final int sequenceNumber;
  final DateTime capturedAt;
  final int width;
  final int height;

  /// On-disk full-resolution PNG/JPEG path when persisted to session directory.
  final String? filePath;

  /// Lightweight thumbnail (~10-25 KB) kept ready for instant 0ms preview.
  final Uint8List? thumbBytes;

  /// Optional in-memory encoded bytes (used when disk persistence is disabled
  /// or during headless/unit tests).
  final Uint8List? encodedBytes;

  /// Independent vector ink strokes attached strictly to this photo.
  final InkDocument inkDocument;

  /// Independent pan/zoom/rotation state for this photo.
  ViewportState viewport;

  String get timeLabel {
    final h = capturedAt.hour.toString().padLeft(2, '0');
    final m = capturedAt.minute.toString().padLeft(2, '0');
    final s = capturedAt.second.toString().padLeft(2, '0');
    return '$h:$m:$s';
  }

  String get displayTitle => '照片 #$sequenceNumber';
}
