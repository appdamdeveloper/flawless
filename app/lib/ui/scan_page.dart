import 'dart:io';

import 'package:material_ui/material_ui.dart';
import 'package:mobile_scanner/mobile_scanner.dart';

import '../client/app_link.dart';
import '../client/connection_session.dart';
import '../client/screen_share.dart';
import '../files/file_sink.dart';
import 'access_button.dart';
import 'computer_files_page.dart';
import 'computer_screen_page.dart';
import 'phone_radar.dart';
import 'control_button.dart';
import 'receive_panel.dart';
import 'received_list.dart';
import 'scan_frame.dart';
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
  final _link = AppLink.instance;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    _link.addListener(_changed);
  }

  /// The camera is open instead of the radar.
  bool _scanning = false;

  void _changed() => setState(() {
    if (_link.session != null) _scanning = false;
  });

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state == AppLifecycleState.resumed) _link.session?.retryNow();
  }

  void _onDetect(BarcodeCapture capture) {
    final raw = capture.barcodes.firstOrNull?.rawValue;
    if (raw != null) _link.connect(raw);
  }

  // The connection stays: only the notification or the button ends it.
  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    _link.removeListener(_changed);
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final state = _link.session?.state;
    final linked =
        state == LinkState.connected || state == LinkState.reconnecting;
    // Always dark until connected: the name is nearly white.
    return Theme(
      data: linked ? Theme.of(context) : flawlessTheme(Brightness.dark),
      child: Scaffold(
        appBar: linked ? AppBar(title: const Brand()) : null,
        body: Swap(
          child: KeyedSubtree(
            key: ValueKey((
              linked ? LinkState.connected : state,
              _link.message,
              _scanning,
            )),
            child: _body(),
          ),
        ),
      ),
    );
  }

  Widget _body() {
    final session = _link.session;
    if (session != null) return _sessionView(session);
    final message = _link.message;
    if (message != null) {
      return _status(Icons.error_outline, Colors.red, message, [
        FilledButton(onPressed: _link.disconnect, child: const Text('Scan again')),
      ]);
    }
    final waiting = ListenableBuilder(
      listenable: _link.queue,
      builder: (context, _) => _link.queue.waiting == 0
          ? const SizedBox.shrink()
          : Column(
              children: [
                Text('Files ready to send: ${_link.queue.waiting}'),
                TextButton(
                  onPressed: _link.queue.cancel,
                  child: const Text('Cancel'),
                ),
              ],
            ),
    );
    if (!_scanning) {
      return PhoneRadar(
        onScan: () => setState(() => _scanning = true),
        onPaired: (info) => _link.connect(info.encode()),
        footer: waiting,
      );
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
    return PopScope(
      canPop: false,
      onPopInvokedWithResult: (didPop, _) {
        if (!didPop) setState(() => _scanning = false);
      },
      child: ScanShell(
        child: Column(
          children: [
            ScanFrame(child: scanner),
            const SizedBox(height: 28),
            const Text(
              'Point the camera at the code on your computer',
              textAlign: TextAlign.center,
            ),
            TextButton(
              onPressed: () => setState(() => _scanning = false),
              child: const Text('Back'),
            ),
          ],
        ),
      ),
    );
  }

  Widget _sessionView(ConnectionSession session) {
    return switch (session.state) {
      LinkState.connecting => const ScanShell(
        child: Column(
          children: [
            CircularProgressIndicator(),
            SizedBox(height: 16),
            Text('Connecting…'),
          ],
        ),
      ),
      LinkState.connected ||
      LinkState.reconnecting => _linkedView(session),
      LinkState.failed => _status(
        Icons.error_outline,
        Colors.red,
        session.error ?? 'Disconnected.',
        [FilledButton(onPressed: _link.disconnect, child: const Text('Scan again'))],
      ),
    };
  }

  Widget _linkedView(ConnectionSession session) {
    final connected = session.state == LinkState.connected;
    const gap = SizedBox(height: 16);
    // Not a ListView: it would dispose the panels that scroll away.
    return SafeArea(
      child: SingleChildScrollView(
        padding: const EdgeInsets.all(16),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Panel(
              child: Column(
                children: [
                  Row(
                    children: [
                      Icon(
                        connected ? Icons.check_circle : Icons.sync,
                        color: connected ? Colors.green : Colors.orange,
                      ),
                      const SizedBox(width: 12),
                      Expanded(
                        child: Text(
                          connected
                              ? 'Connected to ${session.serverName}'
                              : 'Reconnecting to ${session.serverName}…',
                        ),
                      ),
                    ],
                  ),
                  const SizedBox(height: 8),
                  Wrap(
                    spacing: 12,
                    children: [
                      if (!connected)
                        TextButton(
                          onPressed: session.retryNow,
                          child: const Text('Retry now'),
                        ),
                      TextButton(
                        onPressed: _link.disconnect,
                        child: Text(connected ? 'Disconnect' : 'Cancel'),
                      ),
                    ],
                  ),
                ],
              ),
            ),
            gap,
            Panel(
              child: SizedBox(
                height: 180,
                child: TextBox(shared: session.text),
              ),
            ),
            gap,
            ReceivePanel(session: session),
            SendPanel(queue: _link.queue),
            gap,
            Row(
              children: [
                Expanded(
                  child: ActionTile(
                    icon: Icons.folder_open,
                    label: 'Computer files',
                    onPressed: connected
                        ? () => Navigator.of(context).push(
                            MaterialPageRoute<void>(
                              builder: (_) =>
                                  ComputerFilesPage(session: session),
                            ),
                          )
                        : null,
                  ),
                ),
                if (Platform.isAndroid) ...[
                  const SizedBox(width: 12),
                  Expanded(
                    child: ActionTile(
                      icon: Icons.desktop_windows,
                      label: 'Control computer',
                      onPressed: connected
                          ? () => _control(session)
                          : null,
                    ),
                  ),
                ],
              ],
            ),
            gap,
            Panel(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  ScreenButton(session: session),
                  const AccessButton(),
                  const ControlButton(),
                ],
              ),
            ),
            gap,
            ReceivedList(onOpen: (_) => showDownloads()),
          ],
        ),
      ),
    );
  }

  void _control(ConnectionSession session) {
    if (ScreenShare.sharing) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text('Stop sharing your screen first.')),
      );
      return;
    }
    Navigator.of(context).push(
      MaterialPageRoute<void>(
        builder: (_) => ComputerScreenPage(session: session),
      ),
    );
  }

  Widget _status(
    IconData icon,
    Color color,
    String text,
    List<Widget> actions,
  ) {
    return ScanShell(
      child: Column(
        children: [
          Icon(icon, size: 56, color: color),
          const SizedBox(height: 16),
          Text(text, textAlign: TextAlign.center),
          const SizedBox(height: 16),
          ...actions,
        ],
      ),
    );
  }
}
