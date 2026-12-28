import 'dart:async';
import 'dart:collection';
import 'dart:typed_data';

import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';

import '../client/connection_session.dart';
import '../protocol/messages.dart';

/// The computer's screen, full screen. Touch mode works like a touch laptop (tap
/// where you want to click, swipe to scroll). Touchpad mode moves the cursor with
/// a swipe. In both, two taps are a double click a long press right
/// clicks, and a long press followed by a move drags.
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
  static bool _touch = true;
  bool _gpu = false;
  final _screen = GlobalKey();
  Offset? _tapped;
  Offset? _held; // Where a long press started.
  Offset _last = Offset.zero;
  bool _dragging = false; // The left button is down.
  DateTime _tappedAt = DateTime(0);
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
        final key = data[0] & 1 != 0;
        if (data.length > 5) _gpu = data[0] & 2 != 0;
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

  /// Puts the cursor under the finger. False outside the picture.
  bool _point(Offset global) {
    final box = _screen.currentContext?.findRenderObject() as RenderBox?;
    if (box == null) return false;
    final at = box.globalToLocal(global);
    final x = at.dx / box.size.width;
    final y = at.dy / box.size.height;
    if (x < 0 || x > 1 || y < 0 || y > 1) return false;
    _send('to', Offset(x, y));
    return true;
  }

  void _tap(TapUpDetails details) {
    if (!_touch) return _send('click');
    final now = DateTime.now();
    final last = _tapped;
    // A second tap close by stays on the same spot, so Windows sees a double
    // click.
    final again =
        last != null &&
        now.difference(_tappedAt) < const Duration(milliseconds: 400) &&
        (details.globalPosition - last).distance < 40;
    _tappedAt = now;
    if (!again) {
      if (!_point(details.globalPosition)) return;
      _tapped = details.globalPosition;
    }
    _send('click');
  }

  void _hold(LongPressStartDetails details) {
    if (_touch && !_point(details.globalPosition)) return;
    _held = _last = details.globalPosition;
    HapticFeedback.mediumImpact();
  }

  /// Moving after a long press holds the left button down.
  void _holdMove(LongPressMoveUpdateDetails details) {
    final held = _held;
    if (held == null) return;
    final at = details.globalPosition;
    if (!_dragging) {
      if ((at - held).distance < 12) return;
      _send('down');
      _dragging = true;
    }
    if (_touch) {
      _point(at);
    } else {
      final size = MediaQuery.sizeOf(context);
      final delta = at - _last;
      _send(
        'move',
        Offset(delta.dx / size.width, delta.dy / size.height) * 1.5,
      );
    }
    _last = at;
  }

  void _holdEnd(LongPressEndDetails details) {
    if (_held == null) return;
    // A long press that did not move is a right click.
    if (!_dragging) _send('right');
    _release();
  }

  void _release() {
    if (_dragging) _send('up');
    _dragging = false;
    _held = null;
  }

  /// Two fingers scroll. One finger scrolls in touch mode and moves the cursor
  /// in touchpad mode.
  void _drag(ScaleUpdateDetails details) {
    final delta = details.focalPointDelta;
    if (details.pointerCount == 1 && !_touch) {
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
    _release();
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
              onTapUp: _tap,
              onLongPressStart: _hold,
              onLongPressMoveUpdate: _holdMove,
              onLongPressEnd: _holdEnd,
              onLongPressCancel: _release,
              // In touch mode the wheel turns where the finger is.
              onScaleStart: (details) {
                if (_touch) _point(details.focalPoint);
              },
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
                        key: _screen,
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
            child: Column(
              children: [
                IconButton.filledTonal(
                  iconSize: 18,
                  visualDensity: VisualDensity.compact,
                  onPressed: () => setState(() => _keys = !_keys),
                  icon: const Icon(Icons.keyboard),
                ),
                IconButton.filledTonal(
                  iconSize: 18,
                  visualDensity: VisualDensity.compact,
                  tooltip: _touch ? 'Touch' : 'Touchpad',
                  onPressed: () {
                    _release();
                    setState(() => _touch = !_touch);
                    ScaffoldMessenger.of(context).showSnackBar(
                      SnackBar(
                        duration: const Duration(seconds: 1),
                        content: Text(_touch ? 'Touch' : 'Touchpad'),
                      ),
                    );
                  },
                  icon: Icon(_touch ? Icons.touch_app : Icons.mouse),
                ),
                Text(
                  '$_fps fps\n${_gpu ? 'GPU' : 'CPU'}',
                  textAlign: TextAlign.center,
                  style: const TextStyle(color: Colors.white54, fontSize: 10),
                ),
              ],
            ),
          ),
          if (_keys)
            Positioned(left: 0, right: 56, top: 56, child: _keyboard()),
        ],
      ),
    );
  }
}
