// Live quest maps: each game has an illustrated map (assets/quest/, packaged
// by tool/import_quest_maps.py) that a TV or laptop shows through the quest
// display server. This file holds the map catalog and the read-only snapshot
// of game state that the display renders. The app stays authoritative.
import 'dart:convert';
import 'dart:math';

import 'package:flutter/services.dart';

import '../model/cards.dart';
import '../model/game_kind.dart';
import '../session/session.dart';
import '../session/session_controller.dart';
import '../theme/tokens.dart';

class QuestMapInfo {
  const QuestMapInfo({
    required this.game,
    required this.title,
    required this.subtitle,
    required this.start,
    required this.destination,
  });

  final GameKind game;
  final String title;
  final String subtitle;
  final String start;
  final String destination;

  String get thumbnailAsset => thumbnailFor(game);

  static String thumbnailFor(GameKind game) =>
      'assets/quest/maps/${game.name}-thumb.webp';

  factory QuestMapInfo.fromJson(Map<String, dynamic> j) => QuestMapInfo(
    game: GameKind.values.byName(j['game'] as String),
    title: j['title'] as String,
    subtitle: j['subtitle'] as String? ?? '',
    start: j['start'] as String? ?? '',
    destination: j['destination'] as String? ?? '',
  );
}

/// The maps packaged with the app, one per game.
class QuestCatalog {
  QuestCatalog(this.maps);
  final Map<GameKind, QuestMapInfo> maps;

  static const path = 'assets/quest/maps.json';
  static Future<QuestCatalog>? _cached;

  static Future<QuestCatalog> load([AssetBundle? bundle]) =>
      _cached ??= _load(bundle ?? rootBundle);

  static Future<QuestCatalog> _load(AssetBundle bundle) async {
    final j = jsonDecode(await bundle.loadString(path)) as Map<String, dynamic>;
    final maps = <GameKind, QuestMapInfo>{};
    for (final m in j['maps'] as List) {
      try {
        final info = QuestMapInfo.fromJson(m as Map<String, dynamic>);
        maps[info.game] = info;
      } on ArgumentError {
        // A map for a game this build doesn't know; ignore it.
      }
    }
    return QuestCatalog(maps);
  }
}

/// What the TV shows: the illustrated quest map, or a scoreboard table with
/// every team's points round by round. Chosen by the host; every display
/// (browser and Cast) follows it.
enum QuestView {
  map('Quest map'),
  scores('Scoreboard');

  const QuestView(this.label);
  final String label;

  static QuestView parse(String? name) => QuestView.values.firstWhere(
    (v) => v.name == name,
    orElse: () => QuestView.map,
  );
}

String _hex(int argb) =>
    '#${(argb & 0xFFFFFF).toRadixString(16).padLeft(6, '0')}';

/// What every quest display shows: only what the whole room can already see.
/// Teams, scores, whose turn it is, and for Trivia the question on the table
/// (see [_triviaSnapshot]). No other card content: Sprint terms, Charades
/// prompts and Tabuu words stay on the phone.
///
/// * `idle`: no game (the display shows a waiting screen).
/// * `lobby`: the host is setting up [lobbyGame]; the map is shown empty.
/// * `game`: a session exists; positions are scores clamped to the route.
///
/// Team scores are live: during a turn the active team's score already
/// includes the points it has earned so far (a ticked Sprint term, a correct
/// Charades or Trivia answer, a Tabuu violation), so markers move the moment
/// a point is won and step back when it is undone.
///
/// Each team's `byRound` lists its points per round (null for a round it
/// has not played yet), live like its score.
///
/// Head Rush adds `rush`, the live turn (see [_rushSnapshot]): the clock and
/// how many terms were got or skipped, never which.
///
/// [view] picks the map or the scoreboard on every display.
/// [library] supplies the Trivia question and [remainingMs] its clock;
/// without a library no question is included.
Map<String, Object?> questSnapshot({
  Session? session,
  GameKind? lobbyGame,
  ContentLibrary? library,
  int remainingMs = 0,
  QuestView view = QuestView.map,
  PrepStage? prep,
  int countdownMs = 0,
}) {
  if (lobbyGame != null) {
    return {
      'status': 'lobby',
      'view': view.name,
      'map': lobbyGame.name,
      'game': lobbyGame.title,
    };
  }
  final s = session;
  if (s == null) return {'status': 'idle'};
  final finished = s.phase == Phase.gameResults;
  final top = s.scores.isEmpty ? 0 : s.scores.reduce(max);
  String id(int i) => 't$i';
  final last = s.history.isEmpty ? null : s.history.last;
  final (liveTeam, livePoints) = _unbanked(s);
  final trivia = library == null
      ? null
      : _triviaSnapshot(s, library, remainingMs);
  final byRound = _pointsByRound(s, liveTeam, livePoints);
  return {
    'status': 'game',
    'view': view.name,
    'session': '${s.createdAt}-${s.seed}',
    'map': s.game.name,
    'game': s.game.title,
    'stops': s.config.journeyStops,
    'phase': s.phase.name,
    'round': min(s.round, s.config.rounds),
    'rounds': s.config.rounds,
    'turnsPlayed': s.history.length,
    'totalTurns': s.totalTurns,
    'activeTeam': finished ? null : id(s.teamIndex),
    if (s.phase == Phase.turnResults && last != null)
      'lastTurn': {'team': id(last.team), 'points': last.points},
    'trivia': ?trivia,
    if (s.game == GameKind.headrush && !finished)
      'rush': _rushSnapshot(s, library, remainingMs, prep, countdownMs),
    'finished': finished,
    'endedEarly': s.endedEarly,
    'winners': [
      if (finished)
        for (var i = 0; i < s.scores.length; i++)
          if (s.scores[i] == top) id(i),
    ],
    'teams': [
      for (final (i, t) in s.teams.indexed)
        {
          'id': id(i),
          'name': t.name,
          'color': _hex(teamStyles[t.paletteIndex].color.toARGB32()),
          'shape': teamStyles[t.paletteIndex].shape.name,
          // Pins and chips show the team's letter: A for the first colour,
          // matching the default names (Team A, Team B, ...).
          'letter': String.fromCharCode(65 + t.paletteIndex),
          'score': s.scores[i] + (i == liveTeam ? livePoints : 0),
          'byRound': byRound[i],
        },
    ],
  };
}

/// The Head Rush turn, for the TV's arena.
///
/// The player holding the phone may be looking straight at the TV, so nothing
/// here may hint at the term in play: no term, no category, no difficulty, no
/// card ID. Terms are listed only in `recap`, once the turn is over, and only
/// those that were answered (the one on screen at the buzzer stays private).
Map<String, Object?> _rushSnapshot(
  Session s,
  ContentLibrary? library,
  int remainingMs,
  PrepStage? prep,
  int countdownMs,
) {
  final t = s.turn;
  final over = s.phase == Phase.turnResults && s.history.isNotEmpty;
  final playing = s.phase == Phase.playing && t != null;
  final events = [
    for (final e in over ? s.history.last.events : (t?.events ?? const []))
      if (e.outcome != Outcome.timeout) e,
  ];
  int count(Outcome o) => events.where((e) => e.outcome == o).length;
  return {
    'stage': over
        ? 'results'
        : prep != null
        ? prep.name
        : !playing
        ? 'ready'
        : t.paused
        ? 'paused'
        : 'playing',
    // Changes with every turn, so the TV knows when to start afresh.
    'turn': over ? s.history.length - 1 : s.history.length,
    'midTurn': playing,
    'totalMs': s.config.effectiveSeconds * 1000,
    'remainingMs': playing
        ? remainingMs
        : (over ? 0 : s.config.effectiveSeconds * 1000),
    if (prep == PrepStage.countdown) 'countdownMs': countdownMs,
    'correct': count(Outcome.correct),
    'skipped': count(Outcome.pass),
    // One letter per answer in order: c got it, s skipped.
    'marks': [
      for (final e in events) e.outcome == Outcome.correct ? 'c' : 's',
    ].join(),
    if (over && library != null)
      'recap': [
        for (final e in events)
          if (library.headrush[e.cardId] case final card?)
            {'term': card.headline, 'got': e.outcome == Outcome.correct},
      ],
  };
}

/// The Trivia question being played, for the TV's quiz panel. Options are in
/// the phone's display order, so A–D match on both screens. Which option is
/// correct, what the team locked in and the explanation are included only
/// once the phone reveals the answer.
Map<String, Object?>? _triviaSnapshot(
  Session s,
  ContentLibrary library,
  int remainingMs,
) {
  final t = s.turn;
  final id = t?.cardId;
  if (s.game != GameKind.trivia || s.phase != Phase.playing || id == null) {
    return null;
  }
  final q = library.trivia[id];
  if (q == null || t!.optionOrder.length != q.options.length) return null;
  final ev = t.revealed && t.events.isNotEmpty ? t.events.last : null;
  final picked = ev?.choice;
  return {
    'number': t.qIndex + 1,
    'of': t.slots.length,
    'category': q.category,
    'difficulty': q.difficulty.label,
    'question': q.question,
    'options': [for (final o in t.optionOrder) q.options[o]],
    'selected': ev == null ? t.selected : null,
    'revealed': ev != null,
    if (ev == null) ...{
      'remainingMs': remainingMs,
      'totalMs': s.config.effectiveSeconds * 1000,
      'paused': t.paused,
    } else ...{
      'correct': t.optionOrder.indexOf(0),
      'picked': picked == null ? null : t.optionOrder.indexOf(picked),
      'outcome': ev.outcome.name,
      'explanation': q.explanation,
    },
  };
}

/// Each team's points per round, null where it has not played yet. The turn
/// being played counts as it goes, as in the live score. (A turn awaiting
/// review is already in the history.)
List<List<int?>> _pointsByRound(Session s, int liveTeam, int livePoints) {
  final rounds = s.config.rounds;
  final table = [
    for (var i = 0; i < s.teams.length; i++) List<int?>.filled(rounds, null),
  ];
  void add(int team, int round, int points) {
    if (team < 0 || team >= table.length) return;
    if (round < 1 || round > rounds) return;
    table[team][round - 1] = (table[team][round - 1] ?? 0) + points;
  }

  for (final h in s.history) {
    add(h.team, h.round, h.points);
  }
  if (s.phase == Phase.playing) add(liveTeam, s.round, livePoints);
  return table;
}

/// Points earned in the current turn that are not in [Session.scores] yet:
/// the running total while the turn is played, and a referee-mode result
/// while it awaits the host's review (corrections included). Same rules as
/// [SessionController.turnScore].
(int team, int points) _unbanked(Session s) {
  final t = s.turn;
  return switch (s.phase) {
    Phase.playing when t != null => (
      s.teamIndex,
      s.game == GameKind.sprint && t.ended == null ? t.marked.length : t.points,
    ),
    Phase.turnReview when s.history.isNotEmpty => (
      s.history.last.team,
      s.history.last.points,
    ),
    _ => (-1, 0),
  };
}
