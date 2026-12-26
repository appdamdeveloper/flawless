import 'dart:io';

import 'package:material_ui/material_ui.dart';

import '../security/server_certificate.dart';
import '../server/desktop_server.dart';
import '../server/pairing.dart';
import 'pairing_view.dart';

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
  int? _port;
  String? _error;

  @override
  void initState() {
    super.initState();
    _server = DesktopServer(
      token: _token,
      deviceName: Platform.localHostname,
      certificate: _certificate,
      onClientsChanged: (names) {
        if (mounted) setState(() => _clients = names);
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

  @override
  Widget build(BuildContext context) {
    final port = _port;
    return Scaffold(
      appBar: AppBar(title: const Text('Flawless')),
      floatingActionButton: FloatingActionButton(
        onPressed: _refresh,
        tooltip: 'Refresh addresses',
        child: const Icon(Icons.refresh),
      ),
      body: Center(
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
                  'No network. Connect to the hotspot, then press refresh.',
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
              Text(
                _clients.isEmpty
                    ? 'Waiting for connection…'
                    : 'Connected: ${_clients.join(' , ')}',
              ),
            ],
          ),
        ),
      ),
    );
  }
}
