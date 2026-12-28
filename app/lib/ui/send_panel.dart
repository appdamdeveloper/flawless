import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';

import '../client/send_queue.dart';
import '../files/file_source.dart';
import 'theme.dart';
import 'transfer_tile.dart';

/// The send buttons on the phone, with the progress of the transfer.
class SendPanel extends StatefulWidget {
  const SendPanel({super.key, required this.queue});

  final SendQueue queue;

  @override
  State<SendPanel> createState() => _SendPanelState();
}

class _SendPanelState extends State<SendPanel> {
  bool _picking = false;

  Future<void> _pick({bool folder = false}) async {
    setState(() => _picking = true);
    try {
      final chosen = folder
          ? await PickedFile.chooseFolder()
          : await PickedFile.choose();
      if (chosen == null) return;
      if (folder && chosen.isEmpty) _say('This folder has no files.');
      widget.queue.add(chosen);
    } on PlatformException {
      _say(folder ? 'Cannot read this folder.' : 'Cannot open this file.');
    } finally {
      if (mounted) setState(() => _picking = false);
    }
  }

  void _say(String text) {
    if (!mounted) return;
    ScaffoldMessenger.of(context)
        .showSnackBar(SnackBar(content: Text(text)));
  }

  Widget _button(
    IconData icon,
    String label,
    VoidCallback onPressed, {
    bool highlight = false,
  }) {
    return Expanded(
      child: ActionTile(
        icon: icon,
        label: label,
        highlight: highlight,
        onPressed: _picking ? null : onPressed,
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    return ListenableBuilder(
      listenable: widget.queue,
      builder: (context, _) {
        final queue = widget.queue;
        final progress = queue.progress;
        return Panel(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              if (progress != null) ...[
                if (queue.sending) ...[
                  Text('File ${queue.sent + 1} of ${queue.total}'),
                  const SizedBox(height: 8),
                ],
                TransferTile(
                  progress: progress,
                  doneTitle: queue.total > 1
                      ? '${queue.sent} files sent'
                      : 'File sent',
                ),
                const SizedBox(height: 16),
              ],
              if (queue.sending)
                OutlinedButton(
                  onPressed: queue.cancel,
                  child: const Text('Cancel all'),
                )
              else
                Row(
                  children: [
                    _button(
                      Icons.upload_file,
                      'Send files',
                      _pick,
                      highlight: true,
                    ),
                    const SizedBox(width: 12),
                    _button(
                      Icons.drive_folder_upload,
                      'Send folder',
                      () => _pick(folder: true),
                    ),
                  ],
                ),
            ],
          ),
        );
      },
    );
  }
}
