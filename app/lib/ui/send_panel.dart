import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';

import '../client/connection_session.dart';
import '../client/file_sender.dart';
import '../files/file_source.dart';
import '../files/transfer_progress.dart';
import 'transfer_tile.dart';

/// The "Send file" button on the phone, with the progress of the transfer.
class SendPanel extends StatefulWidget {
  const SendPanel({super.key, required this.session});

  final ConnectionSession session;

  @override
  State<SendPanel> createState() => _SendPanelState();
}

class _SendPanelState extends State<SendPanel> {
  FileSender? _sender;
  TransferProgress? _progress;
  bool _busy = false;

  Future<void> _send() async {
    setState(() => _busy = true);
    try {
      final file = await PickedFile.pick();
      if (file == null) return;
      if (!mounted || file.size < 0) {
        await file.close();
        if (mounted) _say('This file has no known size.');
        return;
      }
      final connection = widget.session.connection;
      // While the picker is open the link can drop for a moment.
      final sender = _sender = FileSender(
        widget.session.info,
        ip: connection?.ip ?? widget.session.lastIp,
        deviceName: widget.session.deviceName,
      );
      await sender.send(file, (progress) {
        if (mounted) setState(() => _progress = progress);
      });
    } on PlatformException {
      if (mounted) _say('Cannot open this file.');
    } finally {
      _sender = null;
      if (mounted) setState(() => _busy = false);
    }
  }

  void _say(String text) => ScaffoldMessenger.of(context)
      .showSnackBar(SnackBar(content: Text(text)));

  @override
  void dispose() {
    _sender?.cancel();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final progress = _progress;
    final sending = _busy && progress != null && !progress.finished;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        if (progress != null) ...[
          TransferTile(progress: progress),
          const SizedBox(height: 8),
        ],
        if (sending)
          OutlinedButton(
            onPressed: () => _sender?.cancel(),
            child: const Text('Cancel sending'),
          )
        else
          FilledButton.icon(
            onPressed: _busy ? null : _send,
            icon: const Icon(Icons.upload_file),
            label: const Text('Send file'),
          ),
      ],
    );
  }
}
