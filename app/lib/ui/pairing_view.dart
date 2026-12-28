import 'package:material_ui/material_ui.dart';
import 'package:qr/qr.dart';

import '../server/computer_code.dart';
import 'theme.dart';
import '../server/pairing.dart';

class PairingView extends StatelessWidget {
  const PairingView({super.key, required this.info, this.request});

  final PairingInfo info;

  /// The number of a device that asks to connect, with its buttons.
  final Widget? request;

  @override
  Widget build(BuildContext context) {
    return Column(
      mainAxisSize: MainAxisSize.min,
      children: [
        const Text('Scan this code with your phone'),
        const SizedBox(height: 16),
        Container(
          decoration: BoxDecoration(
            color: Colors.white,
            borderRadius: BorderRadius.circular(20),
          ),
          padding: const EdgeInsets.all(20),
          child: CustomPaint(
            size: const Size.square(260),
            painter: _QrPainter(info.encode()),
          ),
        ),
        request ?? const SizedBox.shrink(),
        const SizedBox(height: 16),
        SelectableText('IP: ${info.ips.join(' , ')}'),
        SelectableText('Port: ${info.port}'),
        SelectableText(
          'Computer code: ${computerCode(info.token, info.fingerprint)}',
        ),
      ],
    );
  }
}

class _QrPainter extends CustomPainter {
  _QrPainter(this.data);

  final String data;

  @override
  void paint(Canvas canvas, Size size) {
    final image = QrImage(
      QrCode(
        payload: QrPayload.fromString(data),
        errorCorrectLevel: QrErrorCorrectLevel.low,
      ),
    );
    final cell = size.width / image.moduleCount;
    final paint = Paint()
      ..color = Colors.black
      ..isAntiAlias = false;
    for (var row = 0; row < image.moduleCount; row++) {
      for (var col = 0; col < image.moduleCount; col++) {
        if (image.isDark(row, col)) {
          canvas.drawRect(
            Rect.fromLTWH(col * cell, row * cell, cell + 0.3, cell + 0.3),
            paint,
          );
        }
      }
    }
  }

  @override
  bool shouldRepaint(_QrPainter old) => old.data != data;
}
