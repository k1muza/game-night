import 'package:flutter/foundation.dart';
import 'package:sensors_plus/sensors_plus.dart';

/// One accelerometer reading in m/s², axes as on Android: x to the right and
/// y to the top of the device in its natural orientation, z out of the screen.
/// At rest the axis pointing up reads about +9.8.
@immutable
class MotionSample {
  const MotionSample(this.x, this.y, this.z, this.ms);
  final double x, y, z;
  final int ms;
}

/// Where Head Rush reads the phone's movement from. Tests supply their own.
abstract class MotionSource {
  Stream<MotionSample> get samples;
}

class DeviceMotionSource implements MotionSource {
  const DeviceMotionSource();

  @override
  Stream<MotionSample> get samples {
    final clock = Stopwatch()..start();
    return accelerometerEventStream(
      samplingPeriod: SensorInterval.gameInterval,
    ).map((e) => MotionSample(e.x, e.y, e.z, clock.elapsedMilliseconds));
  }
}
