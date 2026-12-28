import 'dart:async';
import 'dart:io';

import 'package:desktop_drop/desktop_drop.dart';
import 'package:file_selector/file_selector.dart';
import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';

import '../files/transfer_progress.dart';
import '../files/received.dart';
import '../server/desktop_server.dart';
import '../server/identity.dart';
import '../server/nearby.dart';
import '../server/pair_exchange.dart';
import 'open_file.dart';
import 'phone_files.dart';
import 'phone_panel.dart';
import 'received_list.dart';
import 'show_in_folder.dart';
import '../server/outbox.dart';
import '../server/pairing.dart';
import '../server/screen_monitor.dart';
import '../server/settings.dart';
import 'connect_page.dart';
import 'pair_dialogs.dart';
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
  final _identity = Identity.load();
  late final _token = _identity.token;
  late final _certificate = _identity.certificate;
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
  PairHost? _pairing;
  Nearby? _nearby;

  @override
  void initState() {
    super.initState();
    clearOpenFolder();
    final history = File(
      '${Identity.defaultFile().parent.path}'
      '${Platform.pathSeparator}history.json',
    );
    Received.history.open(
      read: () async =>
          await history.exists() ? await history.readAsString() : null,
      write: (data) async {
        await history.parent.create(recursive: true);
        history.writeAsStringSync(data);
      },
    );
    _server = DesktopServer(
      token: _token,
      deviceName: Platform.localHostname,
      certificate: _certificate,
      receiveFolder: _settings.loadReceiveFolder(),
      onTransfer: (progress) {
        if (mounted) setState(() => _transfer = progress);
        // A file that was clicked in the phone's folders.
        final path = progress.path;
        if (progress.done &&
            path != null &&
            path.startsWith(openFolder().path)) {
          openWithWindows(path);
        } else if (progress.done) {
          Received.history.add(progress.name, path);
          // The popup of Windows; a click on it shows the file.
          const MethodChannel('flawless/notify')
              .invokeMethod<void>(
                'file',
                path ?? '${_server.receiveFolder.path}/${progress.name}',
              )
              .catchError((Object _) {});
        }
      },
      onOutgoing: (progress) {
        if (progress.done) Received.history.add(progress.name, null, true);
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
    _server.files.send = (path) => _queue([path]);
    const pc = MethodChannel('flawless/pc');
    _server.screen.capture = (key) =>
        pc.invokeMethod<Uint8List>(key ? 'key' : 'video');
    _server.screen.control = (input) => pc
        .invokeMethod<void>('input', {
          'action': input.action,
          'x': input.points[0],
          'y': input.points[1],
        })
        .catchError((Object _) {});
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
      await _startNearby(port);
      await _refresh();
    } on SocketException catch (e) {
      if (mounted) setState(() => _error = e.message);
    }
  }

  static const _radioChannel = MethodChannel('flawless/pc');
  Timer? _radioTimer;
  int _pairPort = 0;
  int _radio = 3;
  bool _visible = true;

  /// Keeps this computer visible to phones that share no network with it.
  Future<void> _watchRadio() async {
    if (!_visible) return;
    try {
      await _radioChannel.invokeMethod<void>('nearbyStart', {
        'name': Platform.localHostname,
        'port': _pairPort,
      });
      final status = await _radioChannel.invokeMethod<int>('nearbyStatus');
      if (mounted && status != null) setState(() => _radio = status);
      // The new network has its own address, which the QR code needs.
      await _refresh();
    } on PlatformException {
      // Tries again with the next tick.
    } on MissingPluginException {
      // Not on Windows.
    }
  }

  void _setVisible(bool visible) {
    setState(() => _visible = visible);
    if (visible) {
      _watchRadio();
    } else {
      _radioChannel.invokeMethod<void>('nearbyStop').catchError((Object _) {});
    }
  }

  Widget _radioCard() {
    final problem = !_visible || _radio == 3
        ? null
        : _radio & 1 == 0
        ? 'Turn on Bluetooth.'
        : 'Turn on Wi-Fi.';
    return Panel(
      child: Column(
        children: [
          SwitchListTile(
            contentPadding: EdgeInsets.zero,
            title: const Text('Visible to phones nearby'),
            subtitle: const Text('Works without a shared network.'),
            value: _visible,
            onChanged: _setVisible,
          ),
          if (problem != null) ...[
            Text(problem),
            TextButton(
              onPressed: () =>
                  _radioChannel.invokeMethod<void>('radioSettings'),
              child: const Text('Open settings'),
            ),
          ],
        ],
      ),
    );
  }

  /// Lets other computers find this one and ask to pair.
  Future<void> _startNearby(int port) async {
    final pairing = _pairing = PairHost(
      certificate: _certificate,
      token: _token,
      serverPort: port,
      ask: _allow,
    );
    final pairPort = await pairing.start();
    if (!mounted) return pairing.stop();
    final nearby = Nearby(name: Platform.localHostname, pairPort: pairPort);
    setState(() => _nearby = nearby);
    _pairPort = pairPort;
    _watchRadio();
    _radioTimer = Timer.periodic(
      const Duration(seconds: 4),
      (_) => _watchRadio(),
    );
    await nearby.start();
  }

  /// The request shown under the QR code.
  ({String name, String number, Completer<bool> answer})? _request;
  bool _typed = false;

  void _reply(bool allow) {
    final request = _request;
    if (request == null) return;
    setState(() => _request = null);
    request.answer.complete(allow);
  }

  Widget? _requestView() {
    final request = _request;
    if (request == null) return null;
    return Column(
      children: [
        const SizedBox(height: 16),
        Text('${request.name} wants to connect'),
        Text(request.number, style: Theme.of(context).textTheme.displayMedium),
        Text(_typed ? 'Allow this device?' : 'Type this number on it.'),
        const SizedBox(height: 8),
        Row(
          mainAxisAlignment: MainAxisAlignment.center,
          spacing: 12,
          children: [
            TextButton(
              onPressed: () => _reply(false),
              child: const Text('Reject'),
            ),
            FilledButton(
              onPressed: _typed ? () => _reply(true) : null,
              child: const Text('Allow'),
            ),
          ],
        ),
      ],
    );
  }

  Future<bool> _allow(String name, String number, Future<bool> typed) async {
    if (!mounted) return false;
    // With no QR code on the screen, a dialog asks.
    if (_clients.isEmpty && !_browsing) {
      final answer = Completer<bool>();
      setState(() {
        _request = (name: name, number: number, answer: answer);
        _typed = false;
      });
      typed.then((ok) {
        if (!mounted || _request?.answer != answer) return;
        if (ok) {
          setState(() => _typed = true);
        } else {
          _reply(false);
        }
      });
      return answer.future;
    }
    final allowed = await showDialog<bool>(
      context: context,
      barrierDismissible: false,
      builder: (_) =>
          AllowPairDialog(name: name, number: number, typed: typed),
    );
    return allowed ?? false;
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
    _pairing?.stop();
    _nearby?.stop();
    _radioTimer?.cancel();
    _radioChannel.invokeMethod<void>('nearbyStop').catchError((Object _) {});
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
        builder: (_) =>
            ConnectPage(folder: _server.receiveFolder, nearby: _nearby),
      ),
    );
    if (mounted) setState(() => _browsing = false);
  }

  /// One column of cards that scrolls when the window is small.
  Widget _page(List<Widget> cards) => Align(
    alignment: Alignment.topLeft,
    child: SingleChildScrollView(
      padding: const EdgeInsets.all(16),
      child: ConstrainedBox(
        constraints: const BoxConstraints(maxWidth: 640),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          spacing: 16,
          children: cards,
        ),
      ),
    ),
  );

  List<Widget> _cards(int? port) => [
    Align(alignment: Alignment.centerLeft, child: _statusLine()),
    Panel(child: SizedBox(height: 180, child: TextBox(shared: _server.text))),
    // The code is needed only until a device connects.
    if (_clients.isEmpty)
      Panel(
        child: _error != null
            ? Text('Server failed to start: $_error')
            : port == null
            ? const Center(child: CircularProgressIndicator())
            : _ips.isEmpty
            ? const Text('No network. Connect to the hotspot, then press refresh.')
            : PairingView(
                request: _requestView(),
                info: PairingInfo(
                  ips: _ips,
                  port: port,
                  token: _token,
                  fingerprint: _certificate.fingerprint,
                ),
              ),
      ),
    if (_clients.isEmpty) _radioCard(),
    Panel(
      child: SendToPhone(
        enabled: _clients.isNotEmpty,
        waiting: _outbox.waiting,
        onFiles: _sendFiles,
        onFolder: _sendFolder,
      ),
    ),
    Panel(
      child: ServerTransfers(
        folder: _server.receiveFolder.path,
        onChooseFolder: _chooseFolder,
        sent: _sent,
        received: _transfer,
        onCancel: _outbox.busy ? _outbox.cancel : null,
      ),
    ),
    Panel(
      child: SwitchListTile(
        value: _server.files.allowed,
        onChanged: (value) => setState(() => _server.files.allowed = value),
        title: const Text('Let the phone browse this computer'),
        subtitle: const Text('The phone can then download any of your files.'),
      ),
    ),
    Panel(
      child: SwitchListTile(
        value: _server.screen.allowed,
        onChanged: (value) => setState(() => _server.screen.allowed = value),
        title: const Text('Let the phone see and control this computer'),
        subtitle: const Text('Turn it off when you finish.'),
      ),
    ),
    ReceivedList(
      onOpen: (file) {
        if (file.sent) return;
        final folder = _server.receiveFolder.path;
        showInFolder(file.path ?? '$folder/${file.name}', folder);
      },
    ),
  ];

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
            onPressed: () => _say(
              Identity.forget()
                  ? 'Right-click the tray icon, Quit, then open Flawless again.'
                  : 'Could not reset the pairing.',
            ),
            tooltip: 'New pairing code',
            icon: const Icon(Icons.lock_reset),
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
          // The phone is always on the right; everything else is on the left.
          child: Row(
            children: [
              Expanded(child: _page(_cards(port))),
              SizedBox(
                width: (MediaQuery.sizeOf(context).width * .34).clamp(
                  300.0,
                  460.0,
                ),
                child: _screen == null
                    ? PhonePanel(
                        connected: _clients.isNotEmpty,
                        onAsk: () {
                          if (_server.screen.watched) {
                            _say('The phone is controlling this computer now.');
                          } else {
                            _server.requestScreen();
                          }
                        },
                      )
                    : ScreenView(
                        player: _player,
                        stats: _screen!,
                        onStop: _server.stopScreen,
                        onInput: _server.sendInput,
                      ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}
