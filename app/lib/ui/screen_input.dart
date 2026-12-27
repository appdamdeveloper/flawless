import 'dart:async';

import 'package:flutter/gestures.dart';
import 'package:material_ui/material_ui.dart';

import '../protocol/messages.dart';

/// Turns the mouse over the picture into touches. A gesture is sent when the
/// button is released. A right click goes back; the wheel and two fingers on
/// the touchpad swipe in any direction.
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
  Offset _scrolled = Offset.zero;

  /// Where a two finger swipe started, inside the picture.
  Offset? _panFrom;
  Offset _pan = Offset.zero;
  final _panClock = Stopwatch();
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

  /// A swipe from [from] by [move], in parts of the picture. It starts further
  /// back when the edge would cut it short.
  void _swipe(Offset from, Offset move, int ms) {
    // Away from the edges, where Android reads a swipe as "back".
    double start(double at, double by) => by > 0
        ? at.clamp(0.08, 0.92 - by)
        : at.clamp(0.08 - by, 0.92);
    // One direction only: fingers never move in a straight line.
    final sideways = move.dx.abs() > move.dy.abs();
    final dx = sideways ? move.dx.clamp(-0.7, 0.7) : 0.0;
    final dy = sideways ? 0.0 : move.dy.clamp(-0.7, 0.7);
    // From the very top down: the notifications.
    if (dy > 0 && from.dy < 0.15) {
      return _send([Offset(from.dx, 0), Offset(from.dx, 0.7)], 250);
    }
    final begin = Offset(
      dx == 0 ? from.dx : start(from.dx, dx),
      dy == 0 ? from.dy : start(from.dy, dy),
    );
    _send([begin, begin + Offset(dx, dy)], ms);
  }

  Offset _part(Offset pixels) {
    final size = context.size!;
    return Offset(pixels.dx / size.width, pixels.dy / size.height);
  }

  void _panStart(PointerPanZoomStartEvent event) {
    _panFrom = _place(event.localPosition);
    _pan = Offset.zero;
    _panClock
      ..reset()
      ..start();
  }

  void _panUpdate(PointerPanZoomUpdateEvent event) => _pan = event.pan;

  void _panEnd(PointerPanZoomEndEvent event) {
    final from = _panFrom;
    _panFrom = null;
    // A tiny movement is a resting finger, not a swipe.
    if (from == null || _pan.distance < 8) return;
    // From the very bottom up: home, with any kind of navigation bar.
    if (from.dy > 0.85 && -_pan.dy > _pan.dx.abs()) {
      return widget.onInput(const RemoteInput('home'));
    }
    // The fingers travel less on a touchpad than on the phone itself.
    _swipe(from, _part(_pan) * 1.5, _panClock.elapsedMilliseconds.clamp(60, 300));
  }

  // Many small wheel steps become one swipe.
  void _scroll(PointerSignalEvent event) {
    if (event is! PointerScrollEvent) return;
    _scrolled += event.scrollDelta;
    _wheelAt = _place(event.localPosition);
    _wheel ??= Timer(const Duration(milliseconds: 120), () {
      _wheel = null;
      if (!mounted) return;
      final move = _part(-_scrolled);
      _scrolled = Offset.zero;
      _swipe(
        _wheelAt,
        Offset(move.dx.clamp(-0.4, 0.4), move.dy.clamp(-0.4, 0.4)),
        100,
      );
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
      onPointerPanZoomStart: _panStart,
      onPointerPanZoomUpdate: _panUpdate,
      onPointerPanZoomEnd: _panEnd,
      child: widget.child,
    );
  }
}
