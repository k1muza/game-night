import 'dart:math';

import '../services/motion.dart';

/// Down is "got it", up is "skip".
enum Tilt { down, up }

/// Turns accelerometer readings from a phone held on a forehead, screen
/// facing out, into deliberate down and up tilts. Pure logic; no Flutter.
///
/// What counts as one answer:
///  * the screen leans at least [triggerDeg] past the player's own resting
///    angle and stays there for [dwellMs] (a bump or a laugh doesn't);
///  * then nothing else counts until the phone has been back upright for
///    [rearmMs], and at least [refractoryMs] has passed. So holding the tilt,
///    wobbling at the edge, or swinging past upright on the way back can't
///    answer twice.
///
/// Which way round the phone is held doesn't matter: only the angle of the
/// screen towards the floor or ceiling is used.
class TiltDetector {
  static const triggerDeg = 40.0;
  static const neutralDeg = 20.0;
  static const dwellMs = 60;
  static const rearmMs = 100;
  static const refractoryMs = 450;

  /// People rest the phone a little forwards or back; the resting angle is
  /// learnt, but never beyond this.
  static const maxRestDeg = 25.0;

  double _x = 0, _y = 0, _z = 0;
  int? _last;
  double _rest = 0;
  bool _armed = false;
  int? _neutralSince, _beyondSince, _firedAt;
  Tilt? _beyond;

  /// Lean of the screen in degrees: 0 upright, −90 facing the floor, +90
  /// facing the ceiling.
  double get pitch => atan2(_z, sqrt(_x * _x + _y * _y)) * 180 / pi;

  double get _g => sqrt(_x * _x + _y * _y + _z * _z);

  /// Not mid-shake or mid-fall, so the angle can be trusted.
  bool get steady => _last != null && _g > 5 && _g < 16;

  /// Ready for the next answer: the phone is upright again.
  bool get armed => _armed;

  /// Upright, long edge down: held up to a forehead. [anyRotation] is for
  /// tablets, whose natural orientation may already be landscape.
  bool raised({bool anyRotation = false}) =>
      steady && pitch.abs() < 35 && (anyRotation || _x.abs() > _y.abs() * 1.3);

  /// +1 or −1 for the two ways a phone can be held in landscape, 0 if unsure.
  int get landscapeSign => _x.abs() > 6 && _y.abs() < 5 ? _x.sign.toInt() : 0;

  /// Takes the current angle as the player's resting angle and starts clean.
  /// A phone caught mid-dip (or lying down) says nothing about how it is held,
  /// so upright is assumed instead.
  void calibrate() {
    _rest = pitch.abs() < 35 ? pitch.clamp(-maxRestDeg, maxRestDeg) : 0;
    _armed = false;
    _neutralSince = _beyondSince = _firedAt = null;
    _beyond = null;
  }

  Tilt? add(MotionSample s) {
    final last = _last;
    if (last == null) {
      _x = s.x;
      _y = s.y;
      _z = s.z;
    } else {
      // Low-pass (about 60 ms): takes out the jolt of the movement itself.
      final dt = (s.ms - last).clamp(0, 200);
      final k = dt / (60 + dt);
      _x += (s.x - _x) * k;
      _y += (s.y - _y) * k;
      _z += (s.z - _z) * k;
    }
    _last = s.ms;
    if (!steady) {
      _neutralSince = _beyondSince = null;
      return null;
    }

    final lean = pitch - _rest;
    if (!_armed) {
      final rested = _firedAt == null || s.ms - _firedAt! >= refractoryMs;
      if (lean.abs() < neutralDeg) {
        _neutralSince ??= s.ms;
        if (rested && s.ms - _neutralSince! >= rearmMs) {
          _armed = true;
          _beyondSince = null;
        }
      } else {
        _neutralSince = null;
      }
      return null;
    }

    final side = lean <= -triggerDeg
        ? Tilt.down
        : lean >= triggerDeg
        ? Tilt.up
        : null;
    if (side == null) {
      _beyondSince = null;
      // Follow slow changes of posture during the minute, not tilts.
      if (lean.abs() < 12 && last != null) {
        final k = (s.ms - last).clamp(0, 200) / 4000;
        _rest = (_rest + lean * k).clamp(-maxRestDeg, maxRestDeg);
      }
      return null;
    }
    if (_beyond != side) _beyondSince = null;
    _beyond = side;
    _beyondSince ??= s.ms;
    if (s.ms - _beyondSince! < dwellMs) return null;
    _armed = false;
    _firedAt = s.ms;
    _neutralSince = _beyondSince = null;
    return side;
  }
}
