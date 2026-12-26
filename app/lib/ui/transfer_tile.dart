import 'package:material_ui/material_ui.dart';

import '../files/transfer_progress.dart';

/// File name, progress bar and speed.
class TransferTile extends StatelessWidget {
  const TransferTile({super.key, required this.progress});

  final TransferProgress progress;

  @override
  Widget build(BuildContext context) {
    final p = progress;
    final moved = '${(p.bytes / 1e6).toStringAsFixed(1)} / '
        '${(p.size / 1e6).toStringAsFixed(1)} MB';
    final speed = '${p.speed.toStringAsFixed(1)} MB/s';
    final status = p.error ??
        (p.waiting
            ? 'Waiting for the connection… · $moved'
            : p.done
            ? 'Done · Verified · $moved · $speed'
            : '$moved · $speed');
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text(p.name, maxLines: 1, overflow: TextOverflow.ellipsis),
        const SizedBox(height: 4),
        TweenAnimationBuilder<double>(
          key: ValueKey(p.name),
          tween: Tween<double>(end: p.fraction.toDouble()),
          duration: const Duration(milliseconds: 250),
          builder: (context, value, _) => LinearProgressIndicator(value: value),
        ),
        const SizedBox(height: 4),
        Text(
          status,
          style: p.error == null ? null : const TextStyle(color: Colors.red),
        ),
      ],
    );
  }
}
