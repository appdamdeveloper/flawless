import 'package:material_ui/material_ui.dart' hide KeepAlive;
import 'package:mobile_scanner/mobile_scanner.dart';

import '../client/connection_session.dart';
import '../client/keep_alive.dart';
import '../server/pairing.dart';
import 'access_button.dart';
import 'control_button.dart';
import 'receive_panel.dart';
import 'screen_button.dart';
import 'send_panel.dart';
import 'theme.dart';
import 'text_box.dart';

class ScanPage extends StatefulWidget {
  const ScanPage({super.key});

  @override
  State<ScanPage> createState() => _ScanPageState();
}

class _ScanPageState extends State<ScanPage> with WidgetsBindingObserver {
  ConnectionSession? _session;
  String? _message;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state == AppLifecycleState.resumed) _session?.retryNow();
  }

  void _onDetect(BarcodeCapture capture) {
    if (_message != null || _session != null) return;
    final raw = capture.barcodes.firstOrNull?.rawValue;
    if (raw == null) return;
    final info = PairingInfo.decode(raw);
    if (info == null) {
      setState(() => _message = 'This is not a Flawless code.');
      return;
    }
    late final ConnectionSession session;
    session = ConnectionSession(
      info,
      deviceName: 'Android phone',
      onChanged: () {
        KeepAlive.set(
          session.state == LinkState.connected ||
              session.state == LinkState.reconnecting,
        );
        if (mounted) setState(() {});
      },
    );
    setState(() => _session = session);
    session.start();
  }

  /// Ends the session and opens the camera again.
  void _reset() {
    _session?.stop();
    KeepAlive.set(false);
    setState(() {
      _session = null;
      _message = null;
    });
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    _session?.stop();
    KeepAlive.set(false);
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(title: const Brand()),
      body: Swap(
        child: KeyedSubtree(
          key: ValueKey((_session?.state == LinkState.reconnecting
              ? LinkState.connected
              : _session?.state, _message)),
          child: _body(),
        ),
      ),
    );
  }

  Widget _body() {
    final session = _session;
    if (session != null) return _sessionView(session);
    final message = _message;
    if (message != null) {
      return _status(Icons.error_outline, Colors.red, message, [
        FilledButton(onPressed: _reset, child: const Text('Scan again')),
      ]);
    }
    final scanner = MobileScanner(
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
    return Padding(
      padding: const EdgeInsets.all(16),
      child: Column(
        children: [
          Expanded(
            child: ClipRRect(
              borderRadius: BorderRadius.circular(28),
              child: SizedBox.expand(child: scanner),
            ),
          ),
          const SizedBox(height: 16),
          const Text(
            'Point the camera at the code on your computer',
            textAlign: TextAlign.center,
          ),
        ],
      ),
    );
  }

  Widget _sessionView(ConnectionSession session) {
    return switch (session.state) {
      LinkState.connecting => const Center(child: CircularProgressIndicator()),
      LinkState.connected ||
      LinkState.reconnecting => _linkedView(session),
      LinkState.failed => _status(
        Icons.error_outline,
        Colors.red,
        session.error ?? 'Disconnected.',
        [FilledButton(onPressed: _reset, child: const Text('Scan again'))],
      ),
    };
  }

  Widget _linkedView(ConnectionSession session) {
    final connected = session.state == LinkState.connected;
    return Padding(
      padding: const EdgeInsets.all(12),
      child: Column(
        children: [
          Row(
            children: [
              Icon(
                connected ? Icons.check_circle : Icons.sync,
                color: connected ? Colors.green : Colors.orange,
              ),
              const SizedBox(width: 8),
              Expanded(
                child: Text(
                  connected
                      ? 'Connected to ${session.serverName}'
                      : 'Reconnecting to ${session.serverName}…',
                ),
              ),
              if (!connected)
                TextButton(
                  onPressed: session.retryNow,
                  child: const Text('Retry now'),
                ),
              TextButton(
                onPressed: _reset,
                child: Text(connected ? 'Disconnect' : 'Cancel'),
              ),
            ],
          ),
          const SizedBox(height: 8),
          Expanded(child: TextBox(shared: session.text)),
          const SizedBox(height: 8),
          ScreenButton(session: session),
          const AccessButton(),
          const ControlButton(),
          ReceivePanel(session: session),
          SendPanel(session: session),
        ],
      ),
    );
  }

  Widget _status(
    IconData icon,
    Color color,
    String text,
    List<Widget> actions,
  ) {
    return Center(
      child: Padding(
        padding: const EdgeInsets.all(24),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            Icon(icon, size: 56, color: color),
            const SizedBox(height: 16),
            Text(text, textAlign: TextAlign.center),
            const SizedBox(height: 16),
            ...actions,
          ],
        ),
      ),
    );
  }
}
