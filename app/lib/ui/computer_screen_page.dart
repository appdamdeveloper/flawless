import 'dart:async';
import 'dart:collection';
import 'dart:typed_data';

import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';

import '../client/connection_session.dart';
import '../protocol/messages.dart';

/// The computer's screen on the phone. A tap clicks, a long press is a right
/// click, a drag up or down scrolls.
class ComputerScreenPage extends StatefulWidget {
  const ComputerScreenPage({super.key, required this.session});

  final ConnectionSession session;

  @override
  State<ComputerScreenPage> createState() => _ComputerScreenPageState();
}

class _ComputerScreenPageState extends State<ComputerScreenPage> {
  final _text = TextEditingController();
  static const _video = MethodChannel('flawless/pcvideo');
  int? _texture;
  double _ratio = 16 / 9;
  Offset _at = const Offset(.5, .5);
  double _dragged = 0;

  @override
  void initState() {
    super.initState();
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

  void _send(String action, [Offset? at]) {
    final point = at ?? _at;
    widget.session.sendToComputer(
      RemoteInput(action, points: [point.dx, point.dy]),
    );
  }

  Offset _part(BuildContext context, Offset local) {
    final size = context.size!;
    return Offset(
      (local.dx / size.width).clamp(0.0, 1.0),
      (local.dy / size.height).clamp(0.0, 1.0),
    );
  }

  void _type() {
    if (_text.text.isEmpty) return _send('key:enter');
    _send('text:${_text.text}');
    _text.clear();
  }

  @override
  void dispose() {
    _text.dispose();
    _video.invokeMethod<void>('close').catchError((Object _) {});
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final texture = _texture;
    return Scaffold(
      appBar: AppBar(title: const Text('Computer screen')),
      body: SafeArea(
        child: Column(
          children: [
            Expanded(
              child: Center(
                child: texture == null
                    ? const Padding(
                        padding: EdgeInsets.all(24),
                        child: Text(
                          'Waiting for the screen. On the computer, turn on '
                          '"Let the phone see and control this computer".',
                          textAlign: TextAlign.center,
                        ),
                      )
                    : Builder(
                        builder: (context) => GestureDetector(
                          onTapUp: (d) {
                            _at = _part(context, d.localPosition);
                            _send('click');
                          },
                          onLongPressStart: (d) {
                            _at = _part(context, d.localPosition);
                            _send('right');
                          },
                          onVerticalDragStart: (d) =>
                              _at = _part(context, d.localPosition),
                          onVerticalDragUpdate: (d) {
                            _dragged += d.delta.dy;
                            if (_dragged.abs() < 30) return;
                            // The page follows the finger.
                            _send(_dragged > 0 ? 'scrollup' : 'scrolldown');
                            _dragged = 0;
                          },
                          child: AspectRatio(
                            aspectRatio: _ratio,
                            child: Texture(textureId: texture),
                          ),
                        ),
                      ),
              ),
            ),
            Padding(
              padding: const EdgeInsets.all(8),
              child: Column(
                children: [
                  TextField(
                    controller: _text,
                    onSubmitted: (_) => _type(),
                    decoration: InputDecoration(
                      hintText: 'Type here, then send',
                      suffixIcon: IconButton(
                        onPressed: _type,
                        icon: const Icon(Icons.send),
                      ),
                    ),
                  ),
                  Wrap(
                    spacing: 8,
                    children: [
                      for (final (label, key) in const [
                        ('Enter', 'key:enter'),
                        ('⌫', 'key:backspace'),
                        ('Esc', 'key:escape'),
                        ('Windows', 'key:windows'),
                      ])
                        TextButton(
                          onPressed: () => _send(key),
                          child: Text(label),
                        ),
                    ],
                  ),
                ],
              ),
            ),
          ],
        ),
      ),
    );
  }
}
