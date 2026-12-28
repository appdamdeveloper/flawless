import 'dart:async';
import 'dart:math';

import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';

import '../server/nearby.dart';
import '../server/pair_exchange.dart';
import '../server/pairing.dart';
import 'pair_dialogs.dart';
import 'theme.dart';

const _device = MethodChannel('flawless/device');
const _radio = MethodChannel('flawless/radio');

/// Android is asked to turn things on by itself only once.
final _asked = <String>{};

/// The first page of the phone: this phone in the middle of moving waves, and
/// the computers that have Flawless open around it.
class PhoneRadar extends StatefulWidget {
  const PhoneRadar({
    super.key,
    required this.onScan,
    required this.onPaired,
    this.footer,
  });

  final VoidCallback onScan;
  final void Function(PairingInfo info) onPaired;
  final Widget? footer;

  @override
  State<PhoneRadar> createState() => _PhoneRadarState();
}

class _PhoneRadarState extends State<PhoneRadar>
    with SingleTickerProviderStateMixin {
  late final _wave = AnimationController(
    vsync: this,
    duration: const Duration(seconds: 6),
  );
  final _nearby = Nearby(name: '', pairPort: 0, listenOnly: true);
  String _name = 'My phone';
  bool _pairing = false;

  /// What keeps Bluetooth from working, and the computers it found.
  String? _missing;
  List<Peer> _close = [];
  Timer? _timer;

  List<Peer> get _peers {
    final lan = _nearby.peers;
    return [
      ...lan,
      // The same computer is listed once: the network way is simpler.
      for (final peer in _close)
        if (!lan.any((other) => other.name.startsWith(peer.name))) peer,
    ];
  }

  Future<void> _poll() async {
    try {
      final state = await _radio.invokeMapMethod<String, Object?>('state');
      if (!mounted || state == null) return;
      final missing = state['missing'] as String?;
      setState(() {
        _missing = missing;
        _close = [
          for (final peer in (state['peers'] as List).cast<Map<Object?, Object?>>())
            Peer(
              peer['seed'] as String,
              peer['name'] as String,
              '',
              peer['port'] as int,
            ),
        ];
      });
      if (missing != null && _asked.add(missing)) await _ask();
    } on MissingPluginException {
      _timer?.cancel();
    } on PlatformException {
      // Tries again with the next tick.
    }
  }

  Future<void> _ask() =>
      _radio.invokeMethod<void>('ask').catchError((Object _) {});

  @override
  void initState() {
    super.initState();
    // Back on this page: the computer's own network is not needed now.
    _radio.invokeMethod<void>('leave').catchError((Object _) {});
    _poll();
    _timer = Timer.periodic(const Duration(seconds: 2), (_) => _poll());
    _start();
  }

  Future<void> _start() async {
    try {
      // Also lets Android hear the computers' "I am here".
      final name = await _device.invokeMethod<String>('name');
      if (mounted && name != null) setState(() => _name = name);
    } on MissingPluginException {
      // Not on Android.
    } on PlatformException {
      // Keeps the plain name.
    }
    if (mounted) await _nearby.start();
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    if (MediaQuery.disableAnimationsOf(context)) {
      _wave.stop();
    } else if (!_wave.isAnimating) {
      _wave.repeat();
    }
  }

  @override
  void dispose() {
    _nearby.stop();
    _timer?.cancel();
    _radio.invokeMethod<void>('stop').catchError((Object _) {});
    _device.invokeMethod<void>('quiet').catchError((Object _) {});
    _wave.dispose();
    super.dispose();
  }

  void _say(String text) {
    if (!mounted) return;
    ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(text)));
  }

  Future<void> _picked(Peer found) async {
    HapticFeedback.selectionClick();
    var peer = found;
    if (peer.address.isEmpty) {
      if (_pairing) return;
      if (_missing == 'wifi') return _ask();
      _pairing = true;
      _say('Connecting to ${peer.name}… Accept the message from Android.');
      String? host;
      try {
        host = await _radio.invokeMethod<String>('join', {'seed': peer.id});
      } on PlatformException {
        // Said below.
      }
      _pairing = false;
      if (!mounted) return;
      if (host == null) return _say('Could not connect to ${peer.name}.');
      peer = Peer(peer.id, peer.name, host, peer.pairPort);
    }
    final code = await showGeneralDialog<bool>(
      context: context,
      barrierDismissible: true,
      barrierLabel: 'Close',
      barrierColor: const Color(0xB00C0A1C),
      transitionDuration: const Duration(milliseconds: 550),
      pageBuilder: (context, _, _) => _Choice(name: peer.name),
      transitionBuilder: (context, animation, _, child) {
        final bounce = CurvedAnimation(
          parent: animation,
          curve: Curves.elasticOut,
          reverseCurve: Curves.easeInCubic,
        );
        return FadeTransition(
          opacity: CurvedAnimation(
            parent: animation,
            curve: const Interval(0, .4),
          ),
          child: ScaleTransition(
            scale: Tween(begin: .6, end: 1.0).animate(bounce),
            child: child,
          ),
        );
      },
    );
    if (!mounted || code == null) return;
    if (!code) return widget.onScan();
    await _pair(peer);
  }

  Future<void> _pair(Peer peer) async {
    if (_pairing) return;
    _pairing = true;
    try {
      final request = await PairRequest.start(
        peer.address,
        peer.pairPort,
        name: _name,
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
        widget.onPaired(info);
      }
    } catch (_) {
      _say('${peer.name} did not answer. It may be busy.');
    } finally {
      _pairing = false;
    }
  }

  Widget _avatar(String name, IconData? icon, double size) {
    return Column(
      mainAxisSize: MainAxisSize.min,
      children: [
        Container(
          width: size,
          height: size,
          alignment: Alignment.center,
          decoration: const BoxDecoration(
            shape: BoxShape.circle,
            gradient: flawlessGradient,
            boxShadow: [BoxShadow(color: Color(0x808A4DFF), blurRadius: 28)],
          ),
          child: icon != null
              ? Icon(icon, color: Colors.white, size: size * .45)
              : Text(
                  name.characters.first.toUpperCase(),
                  style: TextStyle(
                    color: Colors.white,
                    fontSize: size * .4,
                    fontWeight: FontWeight.w700,
                  ),
                ),
        ),
        const SizedBox(height: 8),
        Text(name, maxLines: 1, overflow: TextOverflow.ellipsis),
      ],
    );
  }

  @override
  Widget build(BuildContext context) {
    return SafeArea(
      child: Column(
        children: [
          const SizedBox(height: 16),
          const Brand(),
          Expanded(
            child: ListenableBuilder(
              listenable: _nearby,
              builder: (context, _) => LayoutBuilder(
                builder: (context, box) {
                  final peers = _peers;
                  final center = Offset(box.maxWidth / 2, box.maxHeight / 2);
                  final radius = max(100.0, min(center.dx, center.dy) - 60);
                  return Stack(
                    children: [
                      Positioned.fill(
                        child: RepaintBoundary(
                          child: CustomPaint(painter: _Waves(_wave)),
                        ),
                      ),
                      Positioned(
                        left: center.dx - 70,
                        top: center.dy - 48,
                        width: 140,
                        child: _avatar(_name, null, 96),
                      ),
                      for (final (i, peer) in peers.indexed)
                        Positioned(
                          key: ValueKey(peer.id),
                          left:
                              center.dx -
                              60 +
                              radius * cos(2 * pi * i / peers.length - pi / 2),
                          top:
                              center.dy -
                              32 +
                              radius * sin(2 * pi * i / peers.length - pi / 2),
                          width: 120,
                          child: TweenAnimationBuilder<double>(
                            tween: Tween(begin: 0, end: 1),
                            duration: const Duration(milliseconds: 700),
                            curve: Curves.elasticOut,
                            builder: (context, t, child) =>
                                Transform.scale(scale: t, child: child),
                            child: GestureDetector(
                              behavior: HitTestBehavior.opaque,
                              onTap: () => _picked(peer),
                              child: _avatar(peer.name, Icons.laptop, 64),
                            ),
                          ),
                        ),
                    ],
                  );
                },
              ),
            ),
          ),
          ListenableBuilder(
            listenable: _nearby,
            builder: (context, _) => Text(
              _peers.isEmpty
                  ? 'Looking for computers…'
                  : 'Tap a computer to connect.',
            ),
          ),
          if (_missing != null)
            TextButton.icon(
              onPressed: _ask,
              icon: const Icon(Icons.bluetooth),
              label: Text(switch (_missing) {
                'bluetooth' => 'Turn on Bluetooth',
                'wifi' => 'Turn on Wi-Fi',
                _ => 'Allow finding nearby computers',
              }),
            ),
          const SizedBox(height: 12),
          OutlinedButton.icon(
            onPressed: widget.onScan,
            icon: const Icon(Icons.qr_code_scanner),
            label: const Text('Scan a QR code'),
          ),
          widget.footer ?? const SizedBox.shrink(),
          const SizedBox(height: 16),
        ],
      ),
    );
  }
}

/// The popup of a computer. Returns true for the code, false for the camera.
class _Choice extends StatelessWidget {
  const _Choice({required this.name});

  final String name;

  @override
  Widget build(BuildContext context) {
    return Center(
      child: Padding(
        padding: const EdgeInsets.all(24),
        child: Material(
          color: Colors.transparent,
          child: ConstrainedBox(
            constraints: const BoxConstraints(maxWidth: 380),
            child: Panel(
              child: Column(
                mainAxisSize: MainAxisSize.min,
                children: [
                  const Icon(Icons.laptop, size: 48),
                  const SizedBox(height: 8),
                  Text(name, style: Theme.of(context).textTheme.titleLarge),
                  const SizedBox(height: 20),
                  Row(
                    children: [
                      Expanded(
                        child: ActionTile(
                          icon: Icons.qr_code_scanner,
                          label: 'Scan QR',
                          highlight: true,
                          onPressed: () => Navigator.pop(context, false),
                        ),
                      ),
                      const SizedBox(width: 12),
                      Expanded(
                        child: ActionTile(
                          icon: Icons.dialpad,
                          label: 'Enter code',
                          onPressed: () => Navigator.pop(context, true),
                        ),
                      ),
                    ],
                  ),
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }
}

/// Rings that grow from the middle and fade, with a slow sweep.
class _Waves extends CustomPainter {
  _Waves(this.time) : super(repaint: time);

  final Animation<double> time;

  @override
  void paint(Canvas canvas, Size size) {
    final center = size.center(Offset.zero);
    final most = size.longestSide * .55;
    for (var i = 0; i < 4; i++) {
      final t = (time.value * 2 + i / 4) % 1;
      final color = Color.lerp(
        flawlessGradient.colors.first,
        flawlessGradient.colors.last,
        t,
      )!;
      final radius = 48 + (most - 48) * t;
      canvas.drawCircle(
        center,
        radius,
        Paint()..color = color.withValues(alpha: .10 * (1 - t)),
      );
      canvas.drawCircle(
        center,
        radius,
        Paint()
          ..style = PaintingStyle.stroke
          ..strokeWidth = 1.5
          ..color = color.withValues(alpha: .7 * (1 - t)),
      );
    }
    final area = Rect.fromCircle(center: center, radius: size.shortestSide / 2);
    canvas.drawCircle(
      center,
      size.shortestSide / 2,
      Paint()
        ..shader = SweepGradient(
          colors: const [Color(0x002A8CFF), Color(0x442A8CFF)],
          stops: const [.75, 1],
          transform: GradientRotation(time.value * 2 * pi),
        ).createShader(area),
    );
  }

  @override
  bool shouldRepaint(_Waves old) => false;
}
