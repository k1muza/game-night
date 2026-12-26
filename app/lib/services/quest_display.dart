import 'package:flutter/foundation.dart';

import '../model/game_kind.dart';
import '../quest/quest.dart';
import '../quest/quest_feed.dart';
import '../session/session_controller.dart';
import 'cast/cast.dart';
import 'quest_display_stub.dart'
    if (dart.library.io) 'quest_display_io.dart'
    as platform;

/// Shows the live quest map on TVs, laptops and tablets. Two transports share
/// one display engine (assets/quest/web) and one [QuestFeed]:
///
/// * the browser display: a read-only web server on the local network that
///   any browser opens, offline included;
/// * Google Cast ([cast]): a Custom Web Receiver launched on a Cast device.
///
/// Displays are read-only; the app stays authoritative and gameplay never
/// depends on a display being connected.
abstract class QuestDisplayService extends ChangeNotifier {
  QuestDisplayService(this.controller, {QuestFeed? feed})
    : feed = feed ?? QuestFeed(controller);

  final SessionController controller;

  /// Public game state shared by every display transport.
  final QuestFeed feed;

  /// Google Cast, or null when this build has no Cast receiver configured
  /// (see [castAppId]) or the platform can't cast.
  CastController? get cast => null;

  /// False on the web build, which cannot run a server.
  bool get supported;
  bool get enabled;
  bool get starting;

  /// Address to open on the display, e.g. http://192.168.1.20:8090/.
  String? get url;
  String? get error;

  /// Browser displays that polled within the last ~35 s.
  int get viewers;

  /// The game being set up, shown on displays before the session starts.
  GameKind? get lobbyGame => feed.lobbyGame;
  set lobbyGame(GameKind? game) => feed.lobbyGame = game;

  /// The quest map or the scoreboard, on every display.
  QuestView get view => feed.view;
  set view(QuestView v) {
    if (feed.view == v) return;
    feed.view = v;
    notifyListeners();
  }

  Future<void> start();

  /// Ends the display session; connected screens show "display ended".
  Future<void> stop();

  /// Re-opens the server and re-checks the Cast link after the OS suspended
  /// the app.
  Future<void> resumeFromBackground();

  @override
  void dispose() {
    feed.dispose();
    super.dispose();
  }
}

QuestDisplayService createQuestDisplayService(SessionController controller) =>
    platform.createQuestDisplayService(controller);
