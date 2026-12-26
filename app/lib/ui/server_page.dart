import 'dart:io';

import 'package:material_ui/material_ui.dart';

import '../files/transfer_progress.dart';
import '../security/server_certificate.dart';
import '../server/desktop_server.dart';
import '../server/pairing.dart';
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
  List<String> _ips = [];
  List<String> _clients = [];
  bool _hadClient = false;
  int? _port;
  String? _error;
  TransferProgress? _transfer;

  @override
  void initState() {
    super.initState();
    _server = DesktopServer(
      token: _token,
      deviceName: Platform.localHostname,
      certificate: _certificate,
      onTransfer: (progress) {
        if (mounted) setState(() => _transfer = progress);
      },
      onClientsChanged: (names) {
        if (!mounted) return;
        setState(() {
          _clients = names;
          _hadClient = _hadClient || names.isNotEmpty;
        });
      },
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

  @override
  void dispose() {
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
      body: Row(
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
    );
  }
}
