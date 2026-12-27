import 'dart:async';
import 'dart:typed_data';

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
  Uint8List? _picture;
  Offset _at = const Offset(.5, .5);
  double _dragged = 0;

  @override
  void initState() {
    super.initState();
    _watch();
  }

  /// One picture at a time, so that a slow network is never flooded.
  Future<void> _watch() async {
    while (mounted) {
      final state = WidgetsBinding.instance.lifecycleState;
      if (state != null && state != AppLifecycleState.resumed) {
        await Future<void>.delayed(const Duration(seconds: 1));
        continue;
      }
      final next = await widget.session.computerShot();
      if (!mounted) return;
      setState(() => _picture = next.isEmpty ? null : next);
      await Future<void>.delayed(Duration(milliseconds: next.isEmpty ? 1000 : 60));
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
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final picture = _picture;
    return Scaffold(
      appBar: AppBar(title: const Text('Computer screen')),
      body: SafeArea(
        child: Column(
          children: [
            Expanded(
              child: Center(
                child: picture == null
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
                          child: Image.memory(picture, gaplessPlayback: true),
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
