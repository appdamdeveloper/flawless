import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';

/// The dark look of the pages before a computer is connected.
class ScanShell extends StatelessWidget {
  const ScanShell({super.key, required this.child});

  final Widget child;

  @override
  Widget build(BuildContext context) {
    return AnnotatedRegion<SystemUiOverlayStyle>(
      value: SystemUiOverlayStyle.light,
      child: SafeArea(
        child: LayoutBuilder(
          builder: (context, box) => SingleChildScrollView(
            child: ConstrainedBox(
              constraints: BoxConstraints(
                minWidth: box.maxWidth,
                minHeight: box.maxHeight,
              ),
              child: Padding(
                padding: const EdgeInsets.all(24),
                child: Column(
                  mainAxisAlignment: MainAxisAlignment.center,
                  children: [
                    Image.asset(
                      'assets/wordmark.png',
                      width: 220,
                      semanticLabel: 'Flawless',
                    ),
                    const SizedBox(height: 40),
                    child,
                  ],
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }
}

/// A square window for the camera, with marked corners and a moving line.
class ScanFrame extends StatefulWidget {
  const ScanFrame({super.key, required this.child});

  final Widget child;

  @override
  State<ScanFrame> createState() => _ScanFrameState();
}

class _ScanFrameState extends State<ScanFrame>
    with SingleTickerProviderStateMixin {
  late final _line = AnimationController(
    vsync: this,
    duration: const Duration(milliseconds: 1800),
  );

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    if (MediaQuery.disableAnimationsOf(context)) {
      _line.stop();
    } else if (!_line.isAnimating) {
      _line.repeat(reverse: true);
    }
  }

  @override
  void dispose() {
    _line.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final width = MediaQuery.sizeOf(context).width * .7;
    return SizedBox.square(
      dimension: width > 300 ? 300 : width,
      child: CustomPaint(
        foregroundPainter: _FramePainter(_line),
        child: ClipRRect(
          borderRadius: BorderRadius.circular(28),
          child: widget.child,
        ),
      ),
    );
  }
}

class _FramePainter extends CustomPainter {
  _FramePainter(this.line) : super(repaint: line);

  final Animation<double> line;

  @override
  void paint(Canvas canvas, Size size) {
    final rect = Offset.zero & size;
    final paint = Paint()
      ..style = PaintingStyle.stroke
      ..strokeWidth = 5
      ..strokeCap = StrokeCap.round
      ..shader = const LinearGradient(
        begin: Alignment.topLeft,
        end: Alignment.bottomRight,
        colors: [Color(0xFF12C8F5), Color(0xFF7B2FF7)],
      ).createShader(rect);
    // Only the corners of a rounded square.
    final corners = Path()
      ..addRect(const Rect.fromLTWH(-6, -6, 64, 64))
      ..addRect(Rect.fromLTWH(size.width - 58, -6, 64, 64))
      ..addRect(Rect.fromLTWH(-6, size.height - 58, 64, 64))
      ..addRect(Rect.fromLTWH(size.width - 58, size.height - 58, 64, 64));
    canvas.save();
    canvas.clipPath(corners);
    canvas.drawRRect(
      RRect.fromRectAndRadius(rect, const Radius.circular(28)),
      paint,
    );
    canvas.restore();
    final y = 24 + (size.height - 48) * line.value;
    canvas.drawLine(
      Offset(24, y),
      Offset(size.width - 24, y),
      paint..strokeWidth = 2,
    );
  }

  @override
  bool shouldRepaint(_FramePainter old) => false;
}
