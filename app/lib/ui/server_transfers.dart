import 'package:material_ui/material_ui.dart';

import '../files/transfer_progress.dart';
import 'show_in_folder.dart';
import 'transfer_tile.dart';

/// The receive folder and the progress of both directions on the server page.
class ServerTransfers extends StatelessWidget {
  const ServerTransfers({
    super.key,
    required this.folder,
    required this.onChooseFolder,
    this.sent,
    this.received,
    this.onCancel,
  });

  final String folder;
  final VoidCallback onChooseFolder;
  final TransferProgress? sent;
  final TransferProgress? received;

  /// Null when nothing is being sent.
  final VoidCallback? onCancel;

  @override
  Widget build(BuildContext context) {
    final sent = this.sent;
    final received = this.received;
    return Column(
      children: [
        TextButton.icon(
          onPressed: onChooseFolder,
          icon: const Icon(Icons.folder_open),
          label: const Text('Receive folder'),
        ),
        Text(folder, textAlign: TextAlign.center),
        if (sent != null) ...[
          const SizedBox(height: 16),
          TransferTile(progress: sent),
          if (onCancel != null)
            TextButton(onPressed: onCancel, child: const Text('Cancel all')),
        ],
        if (received != null) ...[
          const SizedBox(height: 16),
          TransferTile(
            progress: received,
            doneTitle: 'File received',
            doneDetail: 'Saved in: ${received.path ?? folder}',
            action: 'Show in folder',
            onAction: () =>
                showInFolder(received.path ?? '$folder/${received.name}', folder),
          ),
        ],
      ],
    );
  }
}
