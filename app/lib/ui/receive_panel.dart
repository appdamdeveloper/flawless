import 'package:material_ui/material_ui.dart';

import '../client/connection_session.dart';
import '../client/file_downloader.dart';
import '../files/file_sink.dart';
import '../files/transfer_progress.dart';
import 'theme.dart';
import 'transfer_tile.dart';

/// Shows on the phone a file that comes from the computer.
class ReceivePanel extends StatefulWidget {
  const ReceivePanel({super.key, required this.session});

  final ConnectionSession session;

  @override
  State<ReceivePanel> createState() => _ReceivePanelState();
}

class _ReceivePanelState extends State<ReceivePanel> {
  FileDownloader? _downloader;
  TransferProgress? _progress;
  Future<void> _pending = Future.value();

  @override
  void initState() {
    super.initState();
    // The next file can be announced before the last one has closed.
    widget.session.onFile = (id) {
      _pending = _pending.then((_) => _receive(id));
    };
  }

  Future<void> _receive(int id) async {
    if (!mounted) return;
    final session = widget.session;
    final downloader = _downloader = FileDownloader(
      session.info,
      ip: session.connection?.ip ?? session.lastIp,
      deviceName: session.deviceName,
      currentIp: () => session.connection?.ip ?? session.lastIp,
    );
    await downloader.receive(id, DownloadFile(), (progress) {
      if (mounted) setState(() => _progress = progress);
    });
    _downloader = null;
    if (mounted) setState(() {});
  }

  @override
  void dispose() {
    widget.session.onFile = null;
    _downloader?.cancel();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final progress = _progress;
    if (progress == null) return const SizedBox.shrink();
    return Padding(
      padding: const EdgeInsets.only(bottom: 16),
      child: Panel(
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            TransferTile(
              progress: progress,
              doneTitle: 'File received',
              doneDetail: progress.name.startsWith('/')
                  ? 'Saved on this phone'
                  : 'Saved in Downloads/Flawless',
              action: 'Open Downloads',
              onAction: showDownloads,
            ),
            if (!progress.finished)
              TextButton(
                onPressed: () => _downloader?.cancel(),
                child: const Text('Cancel receiving'),
              ),
          ],
        ),
      ),
    );
  }
}
