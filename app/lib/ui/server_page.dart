import 'dart:io';

import 'package:desktop_drop/desktop_drop.dart';
import 'package:file_selector/file_selector.dart';
import 'package:material_ui/material_ui.dart';

import '../files/transfer_progress.dart';
import '../security/server_certificate.dart';
import '../server/desktop_server.dart';
import '../server/outbox.dart';
import '../server/pairing.dart';
import '../server/settings.dart';
import 'pairing_view.dart';
import 'text_box.dart';
import 'transfer_tile.dart';

class ServerPage extends StatefulWidget {
  const ServerPage({super.key});

  @override
  State<ServerPage> createState() => _ServerPageState();
}

class _ServerPageState extends State<ServerPage> {
  final String _token = newToken();
  final _certificate = ServerCertificate.generate();
  late final DesktopServer _server;
  late final Outbox _outbox;
  final _settings = Settings();
  bool _dragging = false;
  List<String> _ips = [];
  List<String> _clients = [];
  bool _hadClient = false;
  int? _port;
  String? _error;
  TransferProgress? _transfer;
  TransferProgress? _sent;

  @override
  void initState() {
    super.initState();
    _server = DesktopServer(
      token: _token,
      deviceName: Platform.localHostname,
      certificate: _certificate,
      receiveFolder: _settings.loadReceiveFolder(),
      onTransfer: (progress) {
        if (mounted) setState(() => _transfer = progress);
      },
      onOutgoing: (progress) {
        if (mounted) setState(() => _sent = progress);
      },
      onClientsChanged: (names) {
        if (!mounted) return;
        setState(() {
          _clients = names;
          _hadClient = _hadClient || names.isNotEmpty;
        });
      },
    );
    _outbox = Outbox(
      _server,
      onChanged: () {
        if (mounted) setState(() {});
      },
      onError: _say,
    );
    _start();
  }

  Future<void> _start() async {
    try {
      final port = await _server.start();
      if (!mounted) return;
      setState(() => _port = port);
      await _refresh();
    } on SocketException catch (e) {
      if (mounted) setState(() => _error = e.message);
    }
  }

  /// Needed when the hotspot is turned on after the app is opened.
  Future<void> _refresh() async {
    final ips = await localIps();
    if (mounted) setState(() => _ips = ips);
  }

  Future<void> _sendFiles() async {
    final picked = await openFiles();
    if (picked.isNotEmpty && mounted) _queue([for (final f in picked) f.path]);
  }

  void _queue(List<String> paths) {
    if (_clients.isEmpty) return _say('Connect the phone first.');
    _outbox.add(paths);
  }

  void _dropped(DropDoneDetails details) {
    final paths = <String>[];
    var folders = false;
    for (final item in details.files) {
      if (FileSystemEntity.isDirectorySync(item.path)) {
        folders = true;
      } else {
        paths.add(item.path);
      }
    }
    if (folders) _say('Folders are not supported yet. Drop files only.');
    if (paths.isNotEmpty) _queue(paths);
  }

  Future<void> _chooseFolder() async {
    final path = await getDirectoryPath();
    if (path == null || !mounted) return;
    setState(() => _server.receiveFolder = Directory(path));
    _settings.saveReceiveFolder(_server.receiveFolder);
  }

  void _say(String text) {
    if (!mounted) return;
    ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(text)));
  }

  @override
  void dispose() {
    _outbox.cancel();
    _server.stop();
    super.dispose();
  }

  Widget _statusLine() {
    final (color, text) = _clients.isNotEmpty
        ? (Colors.green, 'Connected: ${_clients.join(' , ')}')
        : _hadClient
        ? (Colors.orange, 'Phone disconnected. Waiting for it to return…')
        : (Colors.grey, 'Waiting for connection…');
    return Row(
      mainAxisSize: MainAxisSize.min,
      children: [
        Icon(Icons.circle, size: 12, color: color),
        const SizedBox(width: 8),
        Flexible(child: Text(text)),
      ],
    );
  }

  @override
  Widget build(BuildContext context) {
    final port = _port;
    return Scaffold(
      appBar: AppBar(
        title: const Text('Flawless'),
        actions: [
          IconButton(
            onPressed: _refresh,
            tooltip: 'Refresh addresses',
            icon: const Icon(Icons.refresh),
          ),
        ],
      ),
      body: DropTarget(
        onDragEntered: (_) => setState(() => _dragging = true),
        onDragExited: (_) => setState(() => _dragging = false),
        onDragDone: _dropped,
        child: Container(
          foregroundDecoration: _dragging
              ? BoxDecoration(border: Border.all(color: Colors.blue, width: 4))
              : null,
          child: Row(
        children: [
          Expanded(
            child: Center(
              child: SingleChildScrollView(
                padding: const EdgeInsets.all(16),
                child: Column(
                  children: [
                    if (_error != null)
                      Text('Server failed to start: $_error')
                    else if (port == null)
                      const CircularProgressIndicator()
                    else if (_ips.isEmpty)
                      const Text(
                        'No network. Connect to the hotspot, then press '
                        'refresh.',
                      )
                    else
                      PairingView(
                        info: PairingInfo(
                          ips: _ips,
                          port: port,
                          token: _token,
                          fingerprint: _certificate.fingerprint,
                        ),
                      ),
                    const SizedBox(height: 16),
                    _statusLine(),
                    const SizedBox(height: 16),
                    FilledButton.icon(
                      onPressed: _clients.isEmpty ? null : _sendFiles,
                      icon: const Icon(Icons.send_to_mobile),
                      label: const Text('Send files to phone'),
                    ),
                    const SizedBox(height: 4),
                    const Text('Or drag files onto this window.'),
                    if (_outbox.waiting > 0)
                      Text('Waiting: ${_outbox.waiting}'),
                    TextButton.icon(
                      onPressed: _chooseFolder,
                      icon: const Icon(Icons.folder_open),
                      label: const Text('Receive folder'),
                    ),
                    Text(
                      _server.receiveFolder.path,
                      textAlign: TextAlign.center,
                    ),
                    if (_sent case final sent?) ...[
                      const SizedBox(height: 16),
                      TransferTile(progress: sent),
                      if (!sent.finished)
                        TextButton(
                          onPressed: _outbox.cancel,
                          child: const Text('Cancel all'),
                        ),
                    ],
                    if (_transfer case final transfer?) ...[
                      const SizedBox(height: 16),
                      TransferTile(progress: transfer),
                      if (transfer.done)
                        SelectableText(
                          'Saved in: ${_server.receiveFolder.path}',
                        ),
                    ],
                  ],
                ),
              ),
            ),
          ),
          Expanded(
            child: Padding(
              padding: const EdgeInsets.all(16),
              child: TextBox(shared: _server.text),
            ),
          ),
        ],
          ),
        ),
      ),
    );
  }
}
