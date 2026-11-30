import '../model/game_kind.dart';
import '../session/session_controller.dart';
import 'quest_display.dart';

QuestDisplayService createQuestDisplayService(SessionController controller) =>
    _UnsupportedQuestDisplay(controller);

/// Browsers can't accept connections, so the web build has no quest display.
class _UnsupportedQuestDisplay extends QuestDisplayService {
  _UnsupportedQuestDisplay(super.controller);

  @override
  bool get supported => false;
  @override
  bool get enabled => false;
  @override
  bool get starting => false;
  @override
  String? get url => null;
  @override
  String? get error => null;
  @override
  int get viewers => 0;
  @override
  GameKind? lobbyGame;

  @override
  Future<void> start() async =>
      throw UnsupportedError('The quest display needs the Game Night app.');
  @override
  Future<void> stop() async {}
  @override
  Future<void> resumeFromBackground() async {}
}
