import 'package:material_ui/material_ui.dart';
import 'package:mobile_scanner/mobile_scanner.dart';

import '../client/mobile_client.dart';
import '../server/pairing.dart';

class ScanPage extends StatefulWidget {
  const ScanPage({super.key});

  @override
  State<ScanPage> createState() => _ScanPageState();
}

class _ScanPageState extends State<ScanPage> {
  MobileConnection? _connection;
  bool _busy = false;
  String? _message;

  Future<void> _onDetect(BarcodeCapture capture) async {
    if (_busy || _message != null || _connection != null) return;
    final raw = capture.barcodes.firstOrNull?.rawValue;
    if (raw == null) return;
    final info = PairingInfo.decode(raw);
    if (info == null) {
      setState(() => _message = 'This is not a Flawless code.');
      return;
    }
    setState(() => _busy = true);
    try {
      final connection = await MobileConnection.connect(
        info,
        deviceName: 'Android phone',
      );
      if (!mounted) return connection.close();
      setState(() => _connection = connection);
      connection.closed.then((_) {
        if (!mounted || _connection != connection) return;
        setState(() {
          _connection = null;
          _message = 'Disconnected.';
        });
      });
    } on ConnectException catch (e) {
      if (mounted) setState(() => _message = e.message);
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  void _disconnect() {
    final connection = _connection;
    setState(() => _connection = null);
    connection?.close();
  }

  @override
  void dispose() {
    _connection?.close();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(title: const Text('Flawless')),
      body: _body(),
    );
  }

  Widget _body() {
    if (_busy) return const Center(child: CircularProgressIndicator());
    final connection = _connection;
    if (connection != null) {
      return _status(
        'Connected to ${connection.serverName}',
        'Disconnect',
        _disconnect,
      );
    }
    final message = _message;
    if (message != null) {
      return _status(
        message,
        'Scan again',
        () => setState(() => _message = null),
      );
    }
    return MobileScanner(
      onDetect: _onDetect,
      errorBuilder: (context, error) => const Center(
        child: Padding(
          padding: EdgeInsets.all(24),
          child: Text(
            'Cannot open the camera. Allow the camera permission in Settings.',
            textAlign: TextAlign.center,
          ),
        ),
      ),
    );
  }

  Widget _status(String text, String action, VoidCallback onPressed) {
    return Center(
      child: Padding(
        padding: const EdgeInsets.all(24),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            Text(text, textAlign: TextAlign.center),
            const SizedBox(height: 16),
            FilledButton(onPressed: onPressed, child: Text(action)),
          ],
        ),
      ),
    );
  }
}
