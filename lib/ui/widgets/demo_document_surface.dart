import 'dart:ui' as ui;

import 'package:material_ui/material_ui.dart';

/// Clean optical standby / demo document sheet rendered when no physical UVC
/// camera is connected (e.g., first launch before plugging in a visualizer or
/// automated CI screenshot verification).
class DemoDocumentSurface extends StatelessWidget {
  const DemoDocumentSurface({
    super.key,
    required this.statusMessage,
    this.onRefreshCamera,
  });

  final String? statusMessage;
  final VoidCallback? onRefreshCamera;

  /// Generates a clean offscreen [ui.Image] snapshot of the demo document sheet
  /// so capture & photo-review work seamlessly even without physical hardware.
  static Future<ui.Image> renderSnapshotImage({
    int width = 1280,
    int height = 720,
    int variant = 0,
    String? fontFamily,
  }) async {
    final recorder = ui.PictureRecorder();
    final canvas = ui.Canvas(recorder);
    final size = ui.Size(width.toDouble(), height.toDouble());
    _paintDemoDocument(canvas, size, variant: variant, fontFamily: fontFamily);
    final picture = recorder.endRecording();
    final image = await picture.toImage(width, height);
    picture.dispose();
    return image;
  }

  @override
  Widget build(BuildContext context) {
    final fontFamily = DefaultTextStyle.of(context).style.fontFamily;
    return CustomPaint(
      painter: _DemoDocumentPainter(fontFamily: fontFamily),
      child: Stack(
        children: <Widget>[
          Positioned(
            right: 16,
            top: 14,
            child: IgnorePointer(
              ignoring: onRefreshCamera == null,
              child: Material(
                color: const Color(0xCC181C24),
                borderRadius: BorderRadius.circular(999),
                child: InkWell(
                  borderRadius: BorderRadius.circular(999),
                  onTap: onRefreshCamera,
                  child: Padding(
                    padding: const EdgeInsets.symmetric(
                      horizontal: 14,
                      vertical: 8,
                    ),
                    child: Row(
                      mainAxisSize: MainAxisSize.min,
                      children: <Widget>[
                        const Icon(
                          Icons.videocam_off_outlined,
                          size: 16,
                          color: Color(0xFFA8C7FA),
                        ),
                        const SizedBox(width: 8),
                        Text(
                          statusMessage ?? '未检测到摄像头 · 点击重新扫描',
                          style: const TextStyle(
                            color: Color(0xFFE3E2E6),
                            fontSize: 12,
                            fontWeight: FontWeight.w500,
                          ),
                        ),
                      ],
                    ),
                  ),
                ),
              ),
            ),
          ),
        ],
      ),
    );
  }
}

class _DemoDocumentPainter extends CustomPainter {
  const _DemoDocumentPainter({this.fontFamily});

  final String? fontFamily;

  @override
  void paint(Canvas canvas, Size size) {
    _paintDemoDocument(canvas, size, variant: 0, fontFamily: fontFamily);
  }

  @override
  bool shouldRepaint(covariant _DemoDocumentPainter oldDelegate) =>
      oldDelegate.fontFamily != fontFamily;
}

void _paintDemoDocument(
  Canvas canvas,
  Size size, {
  required int variant,
  String? fontFamily,
}) {
  // Subtle tabletop desk background
  final deskPaint = Paint()
    ..shader = const LinearGradient(
      begin: Alignment.topLeft,
      end: Alignment.bottomRight,
      colors: <Color>[Color(0xFF1A1E27), Color(0xFF12151C)],
    ).createShader(Offset.zero & size);
  canvas.drawRect(Offset.zero & size, deskPaint);

  // Subtle calibration grid on desk
  final gridPaint = Paint()
    ..color = const Color(0x10FFFFFF)
    ..strokeWidth = 1;
  const gridStep = 48.0;
  for (double x = 0; x < size.width; x += gridStep) {
    canvas.drawLine(Offset(x, 0), Offset(x, size.height), gridPaint);
  }
  for (double y = 0; y < size.height; y += gridStep) {
    canvas.drawLine(Offset(0, y), Offset(size.width, y), gridPaint);
  }

  // Paper worksheet centered on the visualizer stage
  final paperW = size.width * 0.68;
  final paperH = size.height * 0.76;
  final paperRect = Rect.fromCenter(
    center: Offset(size.width * 0.5, size.height * 0.48),
    width: paperW,
    height: paperH,
  );

  // Drop shadow
  final shadowPaint = Paint()
    ..color = const Color(0x66000000)
    ..maskFilter = const MaskFilter.blur(BlurStyle.normal, 22);
  canvas.drawRRect(
    RRect.fromRectAndRadius(paperRect.shift(const Offset(0, 10)), const Radius.circular(10)),
    shadowPaint,
  );

  final paperColors = <Color>[
    const Color(0xFFF7F6F1),
    const Color(0xFFF3F6FB),
    const Color(0xFFFAF7F0),
  ];
  final paperColor = paperColors[variant % paperColors.length];
  canvas.drawRRect(
    RRect.fromRectAndRadius(paperRect, const Radius.circular(8)),
    Paint()..color = paperColor,
  );

  final padX = paperW * 0.07;
  final padY = paperH * 0.08;
  final contentLeft = paperRect.left + padX;
  final contentRight = paperRect.right - padX;
  var cursorY = paperRect.top + padY;

  // Header line & worksheet title
  final titles = <String>[
    'StageView 实物展台 · 课堂例题演示纸',
    '物理受力分析随堂练习 · 拍摄样本',
    '数学函数与几何综合 · 拍摄样本',
  ];
  _drawText(
    canvas,
    titles[variant % titles.length],
    Offset(contentLeft, cursorY),
    maxWidth: contentRight - contentLeft,
    style: TextStyle(
      color: const Color(0xFF1A202C),
      fontSize: (paperH * 0.052).clamp(16.0, 30.0).toDouble(),
      fontWeight: FontWeight.w700,
      fontFamily: fontFamily,
    ),
  );
  cursorY += paperH * 0.095;

  canvas.drawLine(
    Offset(contentLeft, cursorY),
    Offset(contentRight, cursorY),
    Paint()
      ..color = const Color(0xFFCBD5E1)
      ..strokeWidth = 1.6,
  );
  cursorY += paperH * 0.055;

  // Problem text lines
  final bodyFontSize = (paperH * 0.036).clamp(12.0, 21.0).toDouble();
  _drawText(
    canvas,
    '例 1. 已知二次函数 y = ax² + bx + c 的图像经过点 A(-1, 0)、B(3, 0) 与 C(0, 3)：',
    Offset(contentLeft, cursorY),
    maxWidth: contentRight - contentLeft,
    style: TextStyle(
      color: const Color(0xFF2D3748),
      fontSize: bodyFontSize,
      height: 1.5,
      fontFamily: fontFamily,
    ),
  );
  cursorY += paperH * 0.12;

  _drawText(
    canvas,
    '（1）求该抛物线的解析式及顶点 P 的坐标；\n（2）在对称轴上找一点 Q，使 △QAC 的周长最小，并说明理由。',
    Offset(contentLeft + 16, cursorY),
    maxWidth: contentRight - contentLeft - 16,
    style: TextStyle(
      color: const Color(0xFF4A5568),
      fontSize: bodyFontSize * 0.94,
      height: 1.7,
      fontFamily: fontFamily,
    ),
  );
  cursorY += paperH * 0.18;

  // Coordinate graph illustration on the worksheet
  final graphRect = Rect.fromLTWH(
    contentLeft,
    cursorY,
    contentRight - contentLeft,
    paperH * 0.34,
  );
  canvas.drawRRect(
    RRect.fromRectAndRadius(graphRect, const Radius.circular(8)),
    Paint()..color = const Color(0x101A64E8),
  );
  canvas.drawRRect(
    RRect.fromRectAndRadius(graphRect, const Radius.circular(8)),
    Paint()
      ..color = const Color(0x301A64E8)
      ..style = PaintingStyle.stroke
      ..strokeWidth = 1.2,
  );

  // Coordinate axes
  final axisPaint = Paint()
    ..color = const Color(0xFF64748B)
    ..strokeWidth = 1.4;
  final origin = Offset(
    graphRect.left + graphRect.width * 0.35,
    graphRect.bottom - graphRect.height * 0.25,
  );
  canvas.drawLine(
    Offset(graphRect.left + 20, origin.dy),
    Offset(graphRect.right - 20, origin.dy),
    axisPaint,
  );
  canvas.drawLine(
    Offset(origin.dx, graphRect.top + 16),
    Offset(origin.dx, graphRect.bottom - 14),
    axisPaint,
  );

  // Parabola curve y = -x^2 + 2x + 3
  final curve = Path();
  final unitX = graphRect.width * 0.085;
  final unitY = graphRect.height * 0.145;
  for (int i = 0; i <= 60; i++) {
    final xVal = -1.6 + (5.2 * i / 60);
    final yVal = -(xVal * xVal) + 2 * xVal + 3;
    final px = origin.dx + xVal * unitX;
    final py = origin.dy - yVal * unitY;
    if (i == 0) {
      curve.moveTo(px, py);
    } else {
      curve.lineTo(px, py);
    }
  }
  canvas.drawPath(
    curve,
    Paint()
      ..color = const Color(0xFF1A64E8)
      ..strokeWidth = 2.6
      ..style = PaintingStyle.stroke
      ..isAntiAlias = true,
  );

  // Highlight vertex P(1, 4)
  final vertex = Offset(origin.dx + 1 * unitX, origin.dy - 4 * unitY);
  canvas.drawCircle(vertex, 4.5, Paint()..color = const Color(0xFFE53935));
}

void _drawText(
  Canvas canvas,
  String text,
  Offset offset, {
  required double maxWidth,
  required TextStyle style,
}) {
  final painter = TextPainter(
    text: TextSpan(text: text, style: style),
    textDirection: TextDirection.ltr,
  )..layout(maxWidth: maxWidth);
  painter.paint(canvas, offset);
}
