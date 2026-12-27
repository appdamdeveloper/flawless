import 'package:material_ui/material_ui.dart';

import '../files/transfer_progress.dart';

/// File name, progress bar and speed.
class TransferTile extends StatelessWidget {
  const TransferTile({
    super.key,
    required this.progress,
    this.doneTitle = 'File sent',
    this.doneDetail,
    this.action,
    this.onAction,
  });

  final TransferProgress progress;

  /// Shown instead of the bar when the file is saved.
  final String doneTitle;
  final String? doneDetail;
  final String? action;
  final VoidCallback? onAction;

  Widget _done(BuildContext context) {
    final theme = Theme.of(context);
    return Card(
      margin: EdgeInsets.zero,
      color: Colors.green.withValues(alpha: .12),
      elevation: 0,
      child: Padding(
        padding: const EdgeInsets.all(16),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Row(
              children: [
                const Icon(Icons.check_circle, color: Colors.green),
                const SizedBox(width: 12),
                Expanded(
                  child: Text(doneTitle, style: theme.textTheme.titleMedium),
                ),
              ],
            ),
            const SizedBox(height: 8),
            Text(progress.name, maxLines: 2, overflow: TextOverflow.ellipsis),
            if (doneDetail != null)
              Text(doneDetail!, style: theme.textTheme.bodySmall),
            if (action != null) ...[
              const SizedBox(height: 12),
              OutlinedButton.icon(
                onPressed: onAction,
                icon: const Icon(Icons.folder_open),
                label: Text(action!),
              ),
            ],
          ],
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final p = progress;
    if (p.done) return _done(context);
    final moved = '${(p.bytes / 1e6).toStringAsFixed(1)} / '
        '${(p.size / 1e6).toStringAsFixed(1)} MB';
    final speed = '${p.speed.toStringAsFixed(1)} MB/s';
    final status = p.error ??
        (p.waiting
            ? 'Waiting for the connection… · $moved'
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
