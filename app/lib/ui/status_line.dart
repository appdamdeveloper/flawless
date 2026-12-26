import 'package:material_ui/material_ui.dart';

/// A colored dot and a short text about the connection.
class StatusLine extends StatelessWidget {
  const StatusLine({super.key, required this.color, required this.text});

  final Color color;
  final String text;

  @override
  Widget build(BuildContext context) {
    return Row(
      mainAxisSize: MainAxisSize.min,
      children: [
        Icon(Icons.circle, size: 12, color: color),
        const SizedBox(width: 8),
        Flexible(child: Text(text)),
      ],
    );
  }
}
