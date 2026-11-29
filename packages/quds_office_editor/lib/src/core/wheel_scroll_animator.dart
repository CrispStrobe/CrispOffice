import 'dart:math' as math;
import 'dart:ui';

import 'package:flutter/scheduler.dart';
import 'package:flutter/semantics.dart';

/// Spreads coarse wheel steps across frames while leaving precise input direct.
final class WheelScrollAnimator {
  WheelScrollAnimator(this._pan, this._currentOrigin);

  final Offset Function(Offset delta) _pan;
  final Offset Function() _currentOrigin;
  static const double _coarseStep = 20;
  Ticker? _ticker;
  Offset _pending = Offset.zero;
  Offset _expectedOrigin = Offset.zero;
  Duration _elapsed = Duration.zero;

  void scroll(Offset delta, {required bool precise}) {
    if (delta == Offset.zero) return;
    final active = _ticker?.isActive ?? false;
    if (precise ||
        SemanticsBinding.instance.disableAnimations ||
        (!active && delta.distanceSquared < _coarseStep * _coarseStep)) {
      stop();
      _pan(delta);
      return;
    }

    double accumulate(double pending, double next) =>
        next != 0 && pending.sign != next.sign ? next : pending + next;
    _pending = Offset(
      accumulate(_pending.dx, delta.dx),
      accumulate(_pending.dy, delta.dy),
    );
    if (!active) {
      _elapsed = Duration.zero;
      _expectedOrigin = _currentOrigin();
      (_ticker ??= Ticker(_tick)).start();
    }
  }

  void _tick(Duration elapsed) {
    if (_expectedOrigin != _currentOrigin()) {
      stop();
      return;
    }
    final micros = (elapsed - _elapsed).inMicroseconds.clamp(8000, 32000);
    _elapsed = elapsed;
    final fraction = 1 - math.exp(-micros / 24000);
    double step(double pending) =>
        pending.abs() <= 0.35 ? pending : pending * fraction;
    final delta = Offset(step(_pending.dx), step(_pending.dy));
    final moved = _pan(delta);
    _expectedOrigin = _currentOrigin();
    // Stop accumulating motion along an axis when the viewport hits its edge.
    _pending = Offset(
      (moved.dx - delta.dx).abs() < 0.0001 ? _pending.dx - delta.dx : 0,
      (moved.dy - delta.dy).abs() < 0.0001 ? _pending.dy - delta.dy : 0,
    );
    if (_pending == Offset.zero) stop();
  }

  void stop() {
    _pending = Offset.zero;
    _ticker?.stop();
  }

  void dispose() {
    stop();
    _ticker?.dispose();
  }
}
