import 'package:flutter/foundation.dart';

import '../model/game_kind.dart';
import '../session/session_controller.dart';
import 'quest_display_stub.dart'
    if (dart.library.io) 'quest_display_io.dart'
    as platform;

/// Serves the live quest map to TVs, laptops and tablets on the local
/// network. Displays are read-only browsers; the app stays authoritative and
/// gameplay never depends on a display being connected.
abstract class QuestDisplayService extends ChangeNotifier {
  QuestDisplayService(this.controller);

  final SessionController controller;

  /// False on the web build, which cannot run a server.
  bool get supported;
  bool get enabled;
  bool get starting;

  /// Address to open on the display, e.g. http://192.168.1.20:8090/.
  String? get url;
  String? get error;

  /// Displays that polled within the last ~35 s.
  int get viewers;

  /// The game being set up, shown on displays before the session starts.
  GameKind? get lobbyGame;
  set lobbyGame(GameKind? game);

  Future<void> start();

  /// Ends the display session; connected screens show "display ended".
  Future<void> stop();

  /// Re-opens the server after the OS suspended the app, if it was enabled.
  Future<void> resumeFromBackground();
}

QuestDisplayService createQuestDisplayService(SessionController controller) =>
    platform.createQuestDisplayService(controller);
