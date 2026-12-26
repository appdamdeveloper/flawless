import 'dart:async';

import 'package:flutter/gestures.dart';
import 'package:material_ui/material_ui.dart';

import '../protocol/messages.dart';

/// Turns the mouse over the picture into touches. A gesture is sent when the
/// button is released. A right click goes back, the wheel swipes.
class ScreenInput extends StatefulWidget {
  const ScreenInput({super.key, required this.onInput, required this.child});

  final void Function(RemoteInput input) onInput;
  final Widget child;

  @override
  State<ScreenInput> createState() => _ScreenInputState();
}

class _ScreenInputState extends State<ScreenInput> {
  final _points = <Offset>[];
  final _clock = Stopwatch();
  Timer? _wheel;
  double _scrolled = 0;
  Offset _wheelAt = Offset.zero;

  /// From 0 to 1 inside the picture.
  Offset _place(Offset local) {
    final size = context.size!;
    return Offset(
      (local.dx / size.width).clamp(0.0, 1.0),
      (local.dy / size.height).clamp(0.0, 1.0),
    );
  }

  void _send(List<Offset> points, int ms) {
    widget.onInput(
      RemoteInput(
        'gesture',
        points: [for (final p in points) ...[p.dx, p.dy]],
        ms: ms,
      ),
    );
  }

  void _down(PointerDownEvent event) {
    if (event.buttons == kSecondaryMouseButton) {
      return widget.onInput(const RemoteInput('back'));
    }
    if (event.buttons != kPrimaryButton) return;
    _points
      ..clear()
      ..add(_place(event.localPosition));
    _clock
      ..reset()
      ..start();
  }

  void _move(PointerMoveEvent event) => _add(event.localPosition);

  void _add(Offset local) {
    if (_points.isEmpty) return;
    // Keeps the shape of a long path within the limit.
    if (_points.length >= RemoteInput.maxPoints) {
      for (var i = _points.length - 2; i > 0; i -= 2) {
        _points.removeAt(i);
      }
    }
    _points.add(_place(local));
  }

  void _up(PointerUpEvent event) {
    if (_points.isEmpty) return;
    _add(event.localPosition);
    _send(_points, _clock.elapsedMilliseconds);
    _points.clear();
  }

  // Many small wheel steps become one swipe.
  void _scroll(PointerSignalEvent event) {
    if (event is! PointerScrollEvent) return;
    _scrolled += event.scrollDelta.dy;
    _wheelAt = _place(event.localPosition);
    _wheel ??= Timer(const Duration(milliseconds: 120), () {
      _wheel = null;
      if (!mounted) return;
      final move = (-_scrolled / context.size!.height).clamp(-0.4, 0.4);
      _scrolled = 0;
      final end = Offset(_wheelAt.dx, (_wheelAt.dy + move).clamp(0.0, 1.0));
      _send([_wheelAt, end], 100);
    });
  }

  @override
  void dispose() {
    _wheel?.cancel();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return Listener(
      behavior: HitTestBehavior.opaque,
      onPointerDown: _down,
      onPointerMove: _move,
      onPointerUp: _up,
      onPointerCancel: (_) => _points.clear(),
      onPointerSignal: _scroll,
      child: widget.child,
    );
  }
}
