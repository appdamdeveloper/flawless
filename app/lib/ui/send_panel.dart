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
  bool _cancelled = false;
  String _count = '';

  Future<void> _send() async {
    setState(() => _busy = true);
    _cancelled = false;
    try {
      final chosen = await PickedFile.choose();
      for (var i = 0; i < chosen.length; i++) {
        if (!mounted || _cancelled) break;
        setState(() => _count = '${i + 1} of ${chosen.length}');
        if (!await _sendOne(chosen[i])) break;
      }
    } on PlatformException {
      if (mounted) _say('Cannot open this file.');
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  /// Returns false when the rest of the files should not be sent.
  Future<bool> _sendOne(PickedInfo chosen) async {
    final file = await PickedFile.open(chosen);
    if (!mounted || file.size < 0) {
      await file.close();
      if (mounted) _say('A file with no known size was skipped.');
      return mounted;
    }
    final connection = widget.session.connection;
    // While the picker is open the link can drop for a moment.
    final sender = _sender = FileSender(
      widget.session.info,
      ip: connection?.ip ?? widget.session.lastIp,
      deviceName: widget.session.deviceName,
    );
    var ok = false;
    await sender.send(file, (progress) {
      ok = progress.done;
      if (mounted) setState(() => _progress = progress);
    });
    _sender = null;
    return ok;
  }

  void _say(String text) => ScaffoldMessenger.of(context)
      .showSnackBar(SnackBar(content: Text(text)));

  @override
  void dispose() {
    _cancelled = true;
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
          Text('File $_count'),
          TransferTile(progress: progress),
          const SizedBox(height: 8),
        ],
        if (sending)
          OutlinedButton(
            onPressed: () {
              _cancelled = true;
              _sender?.cancel();
            },
            child: const Text('Cancel all'),
          )
        else
          FilledButton.icon(
            onPressed: _busy ? null : _send,
            icon: const Icon(Icons.upload_file),
            label: const Text('Send files'),
          ),
      ],
    );
  }
}
