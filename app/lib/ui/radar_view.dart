import 'dart:math';

import 'package:material_ui/material_ui.dart';

import '../server/nearby.dart';

/// This computer in the middle, the others around it.
class RadarView extends StatelessWidget {
  const RadarView({super.key, required this.nearby, required this.onPick});

  final Nearby nearby;
  final void Function(Peer peer) onPick;

  Widget _computer(BuildContext context, String name, VoidCallback? onTap) {
    final colors = Theme.of(context).colorScheme;
    return SizedBox(
      width: 140,
      height: 110,
      child: InkWell(
        onTap: onTap,
        borderRadius: BorderRadius.circular(20),
        child: Column(
          mainAxisAlignment: MainAxisAlignment.center,
          children: [
            CircleAvatar(
              radius: 32,
              backgroundColor: onTap == null
                  ? colors.primary
                  : colors.primaryContainer,
              child: Icon(
                Icons.laptop,
                size: 34,
                color: onTap == null
                    ? colors.onPrimary
                    : colors.onPrimaryContainer,
              ),
            ),
            const SizedBox(height: 6),
            Text(name, maxLines: 1, overflow: TextOverflow.ellipsis),
          ],
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    return ListenableBuilder(
      listenable: nearby,
      builder: (context, _) => LayoutBuilder(
        builder: (context, box) {
          final peers = nearby.peers;
          final center = Offset(box.maxWidth / 2, box.maxHeight / 2);
          final radius = max(130.0, min(center.dx, center.dy) - 80);
          return Stack(
            children: [
              Positioned.fill(
                child: CustomPaint(
                  painter: _Rings(
                    radius,
                    Theme.of(context).colorScheme.outlineVariant,
                  ),
                ),
              ),
              Positioned(
                left: center.dx - 70,
                top: center.dy - 55,
                child: _computer(context, 'This computer', null),
              ),
              for (final (i, peer) in peers.indexed)
                Positioned(
                  left:
                      center.dx - 70 +
                      radius * cos(2 * pi * i / peers.length - pi / 2),
                  top:
                      center.dy - 55 +
                      radius * sin(2 * pi * i / peers.length - pi / 2),
                  child: _computer(context, peer.name, () => onPick(peer)),
                ),
              Positioned(
                left: 16,
                right: 16,
                bottom: 8,
                child: Text(
                  peers.isEmpty
                      ? 'Looking for computers that have Flawless open…'
                      : 'Click a computer to pair with it.',
                  textAlign: TextAlign.center,
                ),
              ),
            ],
          );
        },
      ),
    );
  }
}

class _Rings extends CustomPainter {
  _Rings(this.radius, this.color);

  final double radius;
  final Color color;

  @override
  void paint(Canvas canvas, Size size) {
    final paint = Paint()
      ..style = PaintingStyle.stroke
      ..color = color;
    for (final part in const [.5, 1.0, 1.5]) {
      canvas.drawCircle(size.center(Offset.zero), radius * part, paint);
    }
  }

  @override
  bool shouldRepaint(_Rings old) => old.radius != radius || old.color != color;
}
