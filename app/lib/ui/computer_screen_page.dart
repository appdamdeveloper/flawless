import 'dart:async';
import 'dart:collection';
import 'dart:typed_data';

import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';

import '../client/connection_session.dart';
import '../protocol/messages.dart';

/// The computer's screen, full screen, used like a touchpad: a swipe moves the
/// cursor, a tap clicks (two taps are a double click), a long press is a right
/// click, two fingers scroll.
class ComputerScreenPage extends StatefulWidget {
  const ComputerScreenPage({super.key, required this.session});

  final ConnectionSession session;

  /// The phone does not share its screen while this page is open.
  static bool open = false;

  @override
  State<ComputerScreenPage> createState() => _ComputerScreenPageState();
}

class _ComputerScreenPageState extends State<ComputerScreenPage> {
  final _text = TextEditingController();
  static const _video = MethodChannel('flawless/pcvideo');
  int? _texture;
  double _ratio = 16 / 9;
  double _dragged = 0;
  bool _keys = false;
  int _frames = 0;
  int _fps = 0;
  Timer? _counter;

  @override
  void initState() {
    super.initState();
    ComputerScreenPage.open = true;
    SystemChrome.setEnabledSystemUIMode(SystemUiMode.immersiveSticky);
    SystemChrome.setPreferredOrientations([
      DeviceOrientation.landscapeLeft,
      DeviceOrientation.landscapeRight,
    ]);
    _counter = Timer.periodic(const Duration(seconds: 1), (_) {
      setState(() => _fps = _frames);
      _frames = 0;
    });
    _watch();
  }

  /// Up to 3 requests are on the way, at most 30 a second, so that the delay
  /// of the network does not set the frame rate.
  Future<void> _watch() async {
    final pending = Queue<Future<Uint8List>>();
    final clock = Stopwatch()..start();
    var askKey = true;
    var waitKey = true;
    while (mounted) {
      final state = WidgetsBinding.instance.lifecycleState;
      if (state != null && state != AppLifecycleState.resumed) {
        pending.clear();
        askKey = waitKey = true;
        await Future<void>.delayed(const Duration(seconds: 1));
        continue;
      }
      clock.reset();
      pending.add(widget.session.computerShot(key: askKey));
      askKey = false;
      if (pending.length == 3) {
        final data = await pending.removeFirst();
        if (!mounted) return;
        if (data.isEmpty) {
          pending.clear();
          askKey = waitKey = true;
          setState(() => _texture = null);
          await Future<void>.delayed(const Duration(seconds: 1));
          continue;
        }
        final key = data[0] == 1;
        if (data.length > 5 && (key || !waitKey)) {
          waitKey = false;
          final width = data[1] << 8 | data[2];
          final height = data[3] << 8 | data[4];
          final texture = await _video
              .invokeMethod<int>('frame', {
                'data': Uint8List.sublistView(data, 5),
                'width': width,
                'height': height,
              })
              .catchError((Object _) => null);
          if (!mounted) return;
          if (texture != null) _frames++;
          // The decoder lost a picture: start again from a key frame.
          if (texture == null) askKey = waitKey = true;
          if (texture != _texture || width / height != _ratio) {
            setState(() {
              _texture = texture;
              _ratio = width / height;
            });
          }
        }
      }
      final left = 33 - clock.elapsedMilliseconds;
      if (left > 0) await Future<void>.delayed(Duration(milliseconds: left));
    }
  }

  void _send(String action, [Offset at = Offset.zero]) {
    widget.session.sendToComputer(
      RemoteInput(action, points: [at.dx, at.dy]),
    );
  }

  /// One finger moves the cursor, two fingers scroll.
  void _drag(ScaleUpdateDetails details) {
    final delta = details.focalPointDelta;
    if (details.pointerCount == 1) {
      final size = MediaQuery.sizeOf(context);
      _send(
        'move',
        Offset(delta.dx / size.width, delta.dy / size.height) * 1.5,
      );
      return;
    }
    _dragged += delta.dy;
    if (_dragged.abs() < 30) return;
    // The page follows the fingers.
    _send(_dragged > 0 ? 'scrollup' : 'scrolldown');
    _dragged = 0;
  }

  void _type() {
    if (_text.text.isEmpty) return _send('key:enter');
    _send('text:${_text.text}');
    _text.clear();
  }

  @override
  void dispose() {
    ComputerScreenPage.open = false;
    _counter?.cancel();
    SystemChrome.setEnabledSystemUIMode(SystemUiMode.edgeToEdge);
    SystemChrome.setPreferredOrientations([]);
    _text.dispose();
    _video.invokeMethod<void>('close').catchError((Object _) {});
    super.dispose();
  }

  Widget _keyboard() => ColoredBox(
    color: Theme.of(context).colorScheme.surface,
    child: Padding(
      padding: const EdgeInsets.symmetric(horizontal: 8),
      child: Row(
        children: [
          Expanded(
            child: TextField(
              controller: _text,
              autofocus: true,
              onSubmitted: (_) => _type(),
              decoration: InputDecoration(
                hintText: 'Type here, then send',
                suffixIcon: IconButton(
                  onPressed: _type,
                  icon: const Icon(Icons.send),
                ),
              ),
            ),
          ),
          for (final (label, key) in const [
            ('Enter', 'key:enter'),
            ('⌫', 'key:backspace'),
            ('Esc', 'key:escape'),
            ('Win', 'key:windows'),
          ])
            TextButton(onPressed: () => _send(key), child: Text(label)),
        ],
      ),
    ),
  );

  @override
  Widget build(BuildContext context) {
    final texture = _texture;
    return Scaffold(
      backgroundColor: Colors.black,
      body: Stack(
        children: [
          Positioned.fill(
            child: GestureDetector(
              behavior: HitTestBehavior.opaque,
              onTap: () => _send('click'),
              onLongPress: () => _send('right'),
              onScaleUpdate: _drag,
              child: Center(
                child: texture == null
                    ? const Padding(
                        padding: EdgeInsets.all(24),
                        child: Text(
                          'Waiting for the screen. On the computer, turn on '
                          '"Let the phone see and control this computer" and '
                          'stop showing the phone screen there.',
                          textAlign: TextAlign.center,
                          style: TextStyle(color: Colors.white),
                        ),
                      )
                    : AspectRatio(
                        aspectRatio: _ratio,
                        child: Texture(textureId: texture),
                      ),
              ),
            ),
          ),
          Positioned(
            top: 4,
            left: 4,
            child: IconButton.filledTonal(
              onPressed: () => Navigator.pop(context),
              icon: const Icon(Icons.close),
            ),
          ),
          Positioned(
            top: 4,
            right: 4,
            child: Row(
              children: [
                Text(
                  '$_fps fps  ',
                  style: const TextStyle(color: Colors.white70),
                ),
                IconButton.filledTonal(
                  onPressed: () => setState(() => _keys = !_keys),
                  icon: const Icon(Icons.keyboard),
                ),
              ],
            ),
          ),
          if (_keys)
            Positioned(left: 0, right: 0, bottom: 0, child: _keyboard()),
        ],
      ),
    );
  }
}
