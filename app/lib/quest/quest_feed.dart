import 'dart:async';
import 'dart:convert';

import 'package:flutter/foundation.dart';

import '../model/game_kind.dart';
import '../session/session_controller.dart';
import 'quest.dart';

/// The public quest state every TV display renders, shared by all display
/// transports (the local web server and Google Cast).
///
/// [state] is the JSON of [questSnapshot]; [revision] goes up each time it
/// changes. Bursts of controller notifications are coalesced into one update.
/// The feed only follows the game while at least one display has called
/// [retain], so an unused TV feature costs nothing during play.
class QuestFeed extends ChangeNotifier {
  QuestFeed(
    this.controller, {
    this.coalesce = const Duration(milliseconds: 60),
  });

  final SessionController controller;
  final Duration coalesce;

  GameKind? _lobbyGame;
  late QuestView _view = QuestView.parse(controller.store.value(viewKey));
  String _key = '';
  int _revision = 0;
  int _holds = 0;
  Timer? _pending;

  /// The game being set up, shown on displays before the session starts.
  GameKind? get lobbyGame => _lobbyGame;
  set lobbyGame(GameKind? game) {
    if (_lobbyGame == game) return;
    _lobbyGame = game;
    _schedule();
  }

  /// Store key of the host's last choice of [view].
  static const viewKey = 'quest.view';

  /// What every display shows: the quest map or the scoreboard. Remembered
  /// across launches.
  QuestView get view => _view;
  set view(QuestView v) {
    if (_view == v) return;
    _view = v;
    controller.store.setValue(viewKey, v == QuestView.map ? null : v.name);
    _schedule();
  }

  /// Current snapshot as JSON. Up to date whenever the feed is retained.
  ///
  /// Built on every read so a running Trivia clock is read now: a display
  /// that is sent an unchanged state again (a long-poll timing out, a Cast
  /// sync) must not jump back to the time left at the last change.
  String get state {
    if (_holds == 0) _refresh(notify: false);
    return jsonEncode(
      _snapshot(controller.remainingMs(), controller.countdownRemainingMs),
    );
  }

  int get revision {
    if (_holds == 0) _refresh(notify: false);
    return _revision;
  }

  /// Starts following the game for one display. Pair with [release].
  void retain() {
    if (_holds++ == 0) {
      controller.addListener(_schedule);
      _refresh(notify: false);
    }
  }

  void release() {
    if (_holds == 0) return;
    if (--_holds == 0) {
      controller.removeListener(_schedule);
      _pending?.cancel();
      _pending = null;
    }
  }

  void _schedule() {
    if (_holds == 0) return;
    _pending ??= Timer(coalesce, () {
      _pending = null;
      _refresh();
    });
  }

  Map<String, Object?> _snapshot(int remainingMs, int countdownMs) =>
      questSnapshot(
    session: controller.session,
    lobbyGame: _lobbyGame,
    view: _view,
    library: controller.library,
    remainingMs: remainingMs,
    prep: controller.prep,
    countdownMs: countdownMs,
  );

  /// Moves [revision] on when the state changes. The time left changes every
  /// millisecond, so it is left out of the comparison; the clock's settings
  /// (its deadline, or the time held while paused) stand in for it.
  void _refresh({bool notify = true}) {
    final t = controller.session?.turn;
    final next =
        '${jsonEncode(_snapshot(0, 0))}|${t?.deadlineMs}|${t?.pausedRemainingMs}'
        '|${controller.countdownEndsMs}';
    if (next == _key) return;
    _key = next;
    _revision++;
    if (notify) notifyListeners();
  }

  @override
  void dispose() {
    _pending?.cancel();
    if (_holds > 0) controller.removeListener(_schedule);
    _holds = 0;
    super.dispose();
  }
}
