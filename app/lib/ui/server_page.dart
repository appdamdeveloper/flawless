import 'dart:io';

import 'package:desktop_drop/desktop_drop.dart';
import 'package:file_selector/file_selector.dart';
import 'package:material_ui/material_ui.dart';

import '../files/transfer_progress.dart';
import '../security/server_certificate.dart';
import '../server/computer_code.dart';
import '../server/desktop_server.dart';
import 'phone_files.dart';
import '../server/outbox.dart';
import '../server/pairing.dart';
import '../server/screen_monitor.dart';
import '../server/settings.dart';
import 'connect_page.dart';
import 'pairing_view.dart';
import 'screen_player.dart';
import 'screen_view.dart';
import 'send_to_phone.dart';
import 'server_transfers.dart';
import 'status_line.dart';
import 'text_box.dart';
import 'theme.dart';
import 'update_prompt.dart';

class ServerPage extends StatefulWidget {
  const ServerPage({super.key});

  @override
  State<ServerPage> createState() => _ServerPageState();
}

class _ServerPageState extends State<ServerPage> {
  final String _token = newServerToken();
  final _certificate = ServerCertificate.generate();
  late final DesktopServer _server;
  late final Outbox _outbox;
  final _settings = Settings();
  bool _dragging = false;

  /// Another window takes the drops while it is open.
  bool _browsing = false;
  List<String> _ips = [];
  List<String> _clients = [];
  bool _hadClient = false;
  int? _port;
  String? _error;
  TransferProgress? _transfer;
  TransferProgress? _sent;
  ScreenStats? _screen;
  final _player = ScreenPlayer();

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
      onFrame: _player.add,
      onScreen: (stats) {
        if (stats == null) _player.close();
        if (mounted) setState(() => _screen = stats);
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
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted) offerUpdate(context);
    });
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

  Future<void> _sendFolder() async {
    final path = await getDirectoryPath();
    if (path != null && mounted) _queue([path]);
  }

  void _queue(List<String> paths) {
    if (_clients.isEmpty) return _say('Connect a device first.');
    _outbox.add(paths);
  }

  void _dropped(DropDoneDetails details) {
    final paths = [for (final item in details.files) item.path];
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
    _player.close();
    super.dispose();
  }

  Widget _statusLine() {
    final (color, text) = _clients.isNotEmpty
        ? (Colors.green, 'Connected: ${_clients.join(' , ')}')
        : _hadClient
        ? (Colors.orange, 'Disconnected. Waiting for the device to return…')
        : (Colors.grey, 'Waiting for connection…');
    return StatusLine(color: color, text: text);
  }

  Future<void> _connectToComputer() async {
    setState(() => _browsing = true);
    await Navigator.of(context).push(
      MaterialPageRoute<void>(
        builder: (_) => ConnectPage(folder: _server.receiveFolder),
      ),
    );
    if (mounted) setState(() => _browsing = false);
  }

  @override
  Widget build(BuildContext context) {
    final port = _port;
    return Scaffold(
      appBar: AppBar(
        title: const Brand(),
        actions: [
          TextButton.icon(
            onPressed: _connectToComputer,
            icon: const Icon(Icons.computer),
            label: const Text('Connect to a computer'),
          ),
          IconButton(
            onPressed: () async {
              setState(() => _browsing = true);
              await showDialog<void>(
                context: context,
                builder: (_) =>
                    PhoneFiles(server: _server, outbox: _outbox),
              );
              if (mounted) setState(() => _browsing = false);
            },
            tooltip: 'Phone files',
            icon: const Icon(Icons.folder_open),
          ),
          IconButton(
            onPressed: _refresh,
            tooltip: 'Refresh addresses',
            icon: const Icon(Icons.refresh),
          ),
        ],
      ),
      body: DropTarget(
        enable: !_browsing,
        onDragEntered: (_) => setState(() => _dragging = true),
        onDragExited: (_) => setState(() => _dragging = false),
        onDragDone: _dropped,
        child: AnimatedContainer(
          duration: const Duration(milliseconds: 200),
          foregroundDecoration: BoxDecoration(
            borderRadius: BorderRadius.circular(24),
            border: Border.all(
              color: _dragging
                  ? Theme.of(context).colorScheme.primary
                  : Colors.transparent,
              width: 3,
            ),
          ),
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
                      Panel(child: PairingView(
                        info: PairingInfo(
                          ips: _ips,
                          port: port,
                          token: _token,
                          fingerprint: _certificate.fingerprint,
                        ),
                      )),
                    const SizedBox(height: 16),
                    _statusLine(),
                    const SizedBox(height: 16),
                    SendToPhone(
                      enabled: _clients.isNotEmpty,
                      waiting: _outbox.waiting,
                      onFiles: _sendFiles,
                      onFolder: _sendFolder,
                    ),
                    ServerTransfers(
                      folder: _server.receiveFolder.path,
                      onChooseFolder: _chooseFolder,
                      sent: _sent,
                      received: _transfer,
                      onCancel: _outbox.busy ? _outbox.cancel : null,
                    ),
                  ],
                ),
              ),
            ),
          ),
          if (_screen != null)
            Expanded(
              child: ScreenView(
                player: _player,
                stats: _screen!,
                onStop: _server.stopScreen,
                onInput: _server.sendInput,
              ),
            ),
          // A small window has no room for three columns.
          if (_screen == null || MediaQuery.sizeOf(context).width >= 1000)
            Expanded(
              child: Padding(
                padding: const EdgeInsets.all(16),
                child: Panel(child: TextBox(shared: _server.text)),
            ),
          ),
        ],
          ),
        ),
      ),
    );
  }
}
