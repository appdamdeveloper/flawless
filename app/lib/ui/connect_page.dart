import 'dart:io';

import 'package:desktop_drop/desktop_drop.dart';
import 'package:file_selector/file_selector.dart';
import 'package:material_ui/material_ui.dart';

import '../client/computer_link.dart';
import '../client/connection_session.dart';
import '../server/nearby.dart';
import '../server/pair_exchange.dart';
import '../server/pairing.dart';
import 'connect_form.dart';
import 'pair_dialogs.dart';
import 'radar_view.dart';
import 'send_to_phone.dart';
import 'show_in_folder.dart';
import 'status_line.dart';
import 'text_box.dart';
import 'theme.dart';
import 'transfer_tile.dart';

/// Connects this computer to another computer. Going back disconnects.
class ConnectPage extends StatefulWidget {
  const ConnectPage({super.key, required this.folder, this.nearby});

  /// Null when there is no network to search.
  final Nearby? nearby;

  /// Where received files are saved.
  final Directory folder;

  @override
  State<ConnectPage> createState() => _ConnectPageState();
}

class _ConnectPageState extends State<ConnectPage> {
  ComputerLink? _link;
  String? _error;

  /// The address and code are typed instead of picked on the map.
  bool _manual = false;
  bool _pairing = false;

  Future<void> _pair(Peer peer) async {
    if (_pairing) return;
    _pairing = true;
    try {
      final request = await PairRequest.start(
        peer.address,
        peer.pairPort,
        name: Platform.localHostname,
      );
      if (!mounted) return request.cancel();
      final typed = await showDialog<String>(
        context: context,
        builder: (_) => TypeNumberDialog(name: peer.name),
      );
      if (typed == null || !mounted) return request.cancel();
      _say('Now press Allow on ${peer.name}.');
      final info = await request.confirm(typed);
      if (!mounted) return;
      if (info == null) {
        _say('Not paired. Check the number and try again.');
      } else {
        _connect(info);
      }
    } catch (_) {
      _say('${peer.name} did not answer. It may be busy.');
    } finally {
      _pairing = false;
    }
  }

  Widget _finder() {
    final nearby = widget.nearby;
    if (nearby == null || _manual) {
      return Column(
        key: const ValueKey('manual'),
        children: [
          Expanded(child: ConnectForm(onConnect: _connect, error: _error)),
          if (nearby != null)
            TextButton(
              onPressed: () => setState(() => _manual = false),
              child: const Text('Back to the map'),
            ),
        ],
      );
    }
    return Column(
      key: const ValueKey('map'),
      children: [
        if (_error != null) Text(_error!),
        Expanded(child: RadarView(nearby: nearby, onPick: _pair)),
        TextButton(
          onPressed: () => setState(() => _manual = true),
          child: const Text('Enter the address manually'),
        ),
      ],
    );
  }

  void _connect(PairingInfo info) {
    late final ComputerLink link;
    link = ComputerLink(
      info,
      deviceName: Platform.localHostname,
      folder: widget.folder,
      onChanged: () => _changed(link),
      onError: _say,
    );
    setState(() {
      _link = link;
      _error = null;
    });
    link.session.start();
  }

  void _changed(ComputerLink link) {
    if (!mounted || _link != link) return;
    setState(() {
      if (link.session.state == LinkState.failed) {
        _error = link.session.error;
        _link = null;
        link.close();
      }
    });
  }

  void _disconnect() {
    final link = _link;
    setState(() => _link = null);
    link?.close();
  }

  void _say(String text) {
    if (!mounted) return;
    ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(text)));
  }

  Future<void> _sendFiles() async {
    final picked = await openFiles();
    if (picked.isNotEmpty) _link?.send([for (final f in picked) f.path]);
  }

  Future<void> _sendFolder() async {
    final path = await getDirectoryPath();
    if (path != null) _link?.send([path]);
  }

  @override
  void dispose() {
    _link?.close();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final link = _link;
    return Scaffold(
      appBar: AppBar(title: const Text('Connect to a computer')),
      body: Swap(
        child: link == null
          ? _finder()
          : link.session.state == LinkState.connecting
          ? Center(
              key: const ValueKey('connecting'),
              child: Column(
                mainAxisSize: MainAxisSize.min,
                children: [
                  const CircularProgressIndicator(),
                  const SizedBox(height: 16),
                  TextButton(
                    onPressed: _disconnect,
                    child: const Text('Cancel'),
                  ),
                ],
              ),
            )
          : KeyedSubtree(key: ObjectKey(link), child: _connected(link)),
      ),
    );
  }

  Widget _connected(ComputerLink link) {
    final online = link.session.state == LinkState.connected;
    final sent = link.sent;
    final received = link.received;
    return DropTarget(
      onDragDone: (details) =>
          link.send([for (final item in details.files) item.path]),
      child: Row(
        children: [
          Expanded(
            child: Center(
              child: SingleChildScrollView(
                padding: const EdgeInsets.all(16),
                child: Column(
                  children: [
                    StatusLine(
                      color: online ? Colors.green : Colors.orange,
                      text: online
                          ? 'Connected: ${link.session.serverName}'
                          : 'Connection lost. Reconnecting…',
                    ),
                    const SizedBox(height: 16),
                    SendToPhone(
                      enabled: online,
                      waiting: link.waiting,
                      onFiles: _sendFiles,
                      onFolder: _sendFolder,
                    ),
                    const SizedBox(height: 8),
                    Text(
                      'Received files go to: ${link.folder.path}',
                      textAlign: TextAlign.center,
                    ),
                    if (sent != null) ...[
                      const SizedBox(height: 16),
                      TransferTile(progress: sent),
                      if (link.sending)
                        TextButton(
                          onPressed: link.cancelSend,
                          child: const Text('Cancel all'),
                        ),
                    ],
                    if (received != null) ...[
                      const SizedBox(height: 16),
                      TransferTile(
                        progress: received,
                        doneTitle: 'File received',
                        action: 'Show in folder',
                        onAction: () => showInFolder(
                          '${link.folder.path}/${received.name}',
                          link.folder.path,
                        ),
                      ),
                      if (!received.finished)
                        TextButton(
                          onPressed: link.cancelReceive,
                          child: const Text('Cancel receiving'),
                        ),
                    ],
                    const SizedBox(height: 16),
                    TextButton(
                      onPressed: _disconnect,
                      child: const Text('Disconnect'),
                    ),
                  ],
                ),
              ),
            ),
          ),
          Expanded(
            child: Align(
              alignment: Alignment.center,
              child: Padding(
                padding: const EdgeInsets.all(16),
                child: ConstrainedBox(
                  constraints: const BoxConstraints(maxWidth: 420),
                  child: Panel(
                    child: SizedBox(
                      height: 180,
                      child: TextBox(
                        key: ObjectKey(link),
                        shared: link.session.text,
                      ),
                    ),
                  ),
                ),
              ),
            ),
          ),
        ],
      ),
    );
  }
}
