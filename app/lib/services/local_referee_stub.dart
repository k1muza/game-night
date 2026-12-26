import '../session/session_controller.dart';
import 'local_referee_types.dart';

LocalRefereeService createLocalRefereeService(SessionController controller) =>
    _UnsupportedLocalRefereeService(controller);

class _UnsupportedLocalRefereeService extends LocalRefereeService {
  _UnsupportedLocalRefereeService(super.controller);

  @override
  bool get supported => false;
  @override
  bool get hosting => false;
  @override
  bool get isHostConnected => false;
  @override
  bool get correctionRequested => false;
  @override
  RefereeConnectionStatus get status => RefereeConnectionStatus.unsupported;
  @override
  String? get url => null;
  @override
  String? get connectionError => null;

  @override
  Future<void> startHost() => Future.error(
    UnsupportedError('Hosting a referee is unavailable on this platform.'),
  );
  @override
  Future<void> stop() async {}
  @override
  Future<void> takeOverClassic() async {
    controller.switchToClassic();
    if (controller.session?.turn?.paused == true) controller.resume();
  }

  @override
  void acknowledgeCorrection() {}
  @override
  void pauseForBackground() {}
  @override
  Future<void> resumeFromBackground() async {}
}
