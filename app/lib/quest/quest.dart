// Live quest maps: each game has an illustrated map (assets/quest/, packaged
// by tool/import_quest_maps.py) that a TV or laptop shows through the quest
// display server. This file holds the map catalog and the read-only snapshot
// of game state that the display renders. The app stays authoritative.
import 'dart:convert';
import 'dart:math';

import 'package:flutter/services.dart';

import '../model/game_kind.dart';
import '../session/session.dart';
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

  String get thumbnailAsset => 'assets/quest/maps/${game.name}-thumb.webp';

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

String _hex(int argb) =>
    '#${(argb & 0xFFFFFF).toRadixString(16).padLeft(6, '0')}';

/// What every quest display shows. Contains no card content, only what the
/// whole room can already see: teams, scores, whose turn it is.
///
/// * `idle`: no game (the display shows a waiting screen).
/// * `lobby`: the host is setting up [lobbyGame]; the map is shown empty.
/// * `game`: a session exists; positions are scores clamped to the route.
///
/// Team scores are live: during a turn the active team's score already
/// includes the points it has earned so far (a ticked Sprint term, a correct
/// Charades or Trivia answer, a Tabuu violation), so markers move the moment
/// a point is won and step back when it is undone.
Map<String, Object?> questSnapshot({Session? session, GameKind? lobbyGame}) {
  if (lobbyGame != null) {
    return {'status': 'lobby', 'map': lobbyGame.name, 'game': lobbyGame.title};
  }
  final s = session;
  if (s == null) return {'status': 'idle'};
  final finished = s.phase == Phase.gameResults;
  final top = s.scores.isEmpty ? 0 : s.scores.reduce(max);
  String id(int i) => 't$i';
  final last = s.history.isEmpty ? null : s.history.last;
  final (liveTeam, livePoints) = _unbanked(s);
  return {
    'status': 'game',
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
          'score': s.scores[i] + (i == liveTeam ? livePoints : 0),
        },
    ],
  };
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
      s.game == GameKind.sprint && t.ended == null
          ? t.marked.length
          : t.points,
    ),
    Phase.turnReview when s.history.isNotEmpty => (
      s.history.last.team,
      s.history.last.points,
    ),
    _ => (-1, 0),
  };
}
