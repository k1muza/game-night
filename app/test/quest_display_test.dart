import 'dart:convert';
import 'dart:io';

import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:game_night/model/game_kind.dart';
import 'package:game_night/quest/quest.dart';
import 'package:game_night/quest/quest_feed.dart';
import 'package:game_night/services/quest_display_io.dart';
import 'package:game_night/session/session.dart';

import 'helpers.dart';

/// Reads assets straight from the project, so server tests can use real
/// sockets without the Flutter test binding (which stubs out HttpClient).
class _FileBundle extends CachingAssetBundle {
  @override
  Future<ByteData> load(String key) async {
    final f = File(key);
    if (!f.existsSync()) throw StateError('missing $key');
    return ByteData.sublistView(f.readAsBytesSync());
  }
}

void main() {
  group('journey length', () {
    int stops(GameKind g, {int rounds = 5, int? seconds, int questions = 5}) =>
        journeyStopsFor(
          GameConfig(
            game: g,
            rounds: rounds,
            seconds: seconds,
            questionsPerTurn: questions,
          ),
        );

    test('fits the best-case top score on a baked route', () {
      expect(stops(GameKind.sprint), 30); // 5 x 5 = 25
      expect(stops(GameKind.sprint, rounds: 10), 50);
      expect(stops(GameKind.trivia, questions: 7, rounds: 6), 50); // 42
      expect(stops(GameKind.forbidden), 40); // 7.5 x 5
      expect(stops(GameKind.charades, seconds: 90, rounds: 10), 60);
      expect(stops(GameKind.trivia, questions: 7, rounds: 10), 60); // capped
      expect(stops(GameKind.sprint, rounds: 1), 30);
    });

    test('is persisted with the session config', () {
      const c = GameConfig(game: GameKind.sprint, rounds: 10);
      final back = GameConfig.fromJson(
        jsonDecode(jsonEncode(c.toJson())) as Map<String, dynamic>,
      );
      expect(back.journeyStops, 50);
      expect(back.questStops, 50);
    });

    test('older saved sessions without it fall back to the formula', () {
      final j = const GameConfig(game: GameKind.forbidden).toJson()
        ..remove('qs');
      expect(GameConfig.fromJson(j).journeyStops, 40);
    });
  });

  group('snapshot', () {
    test('idle, lobby and game', () {
      expect(questSnapshot(), {'status': 'idle'});
      expect(questSnapshot(lobbyGame: GameKind.trivia), {
        'status': 'lobby',
        'view': 'map',
        'map': 'trivia',
        'game': 'Trivia Challenge',
      });

      final h = Harness()..start(GameKind.sprint, teams: 3);
      final snap = questSnapshot(session: h.s);
      expect(snap['status'], 'game');
      expect(snap['map'], 'sprint');
      expect(snap['stops'], 30);
      expect(snap['activeTeam'], 't0');
      expect(snap['phase'], 'ready');
      final teams = snap['teams'] as List;
      expect(teams, hasLength(3));
      expect(teams.first, {
        'id': 't0',
        'name': 'Team A',
        'color': '#2bb3a8',
        'shape': 'circle',
        'letter': 'A',
        'score': 0,
        'byRound': [null, null, null, null, null],
      });
      // Lobby wins while the host is setting up a new game.
      expect(
        questSnapshot(session: h.s, lobbyGame: GameKind.charades)['status'],
        'lobby',
      );
    });

    test('scores, last turn and winners follow the game', () {
      final h = Harness()..start(GameKind.sprint, rounds: 1);
      final c = h.controller;
      expect(c.startTurn(), isTrue);
      c.toggleTerm(0);
      c.toggleTerm(1);
      c.finishTurn();
      var snap = questSnapshot(session: h.s);
      expect(snap['phase'], 'turnResults');
      expect(snap['lastTurn'], {'team': 't0', 'points': 2});
      expect((snap['teams'] as List).first['score'], 2);
      expect(snap['finished'], isFalse);

      c.nextTurn();
      c.startTurn();
      c.finishTurn();
      c.nextTurn();
      snap = questSnapshot(session: h.s);
      expect(snap['finished'], isTrue);
      expect(snap['winners'], ['t0']);
      expect(snap['activeTeam'], isNull);
    });

    test(
      'Trivia: the live question is shown, the answer only once revealed',
      () {
        final h = Harness()..start(GameKind.trivia);
        final c = h.controller;
        Map<String, Object?>? trivia() =>
            questSnapshot(
                  session: h.s,
                  library: c.library,
                  remainingMs: c.remainingMs(),
                )['trivia']
                as Map<String, Object?>?;

        expect(trivia(), isNull, reason: 'no question before the turn starts');
        c.startTurn();
        final t = h.s.turn!;
        final q = c.library.trivia[t.cardId]!;
        var snap = trivia()!;
        expect(snap['question'], q.question);
        expect(snap['number'], 1);
        expect(snap['of'], t.slots.length);
        expect(snap['options'], [for (final o in t.optionOrder) q.options[o]]);
        expect(snap['revealed'], isFalse);
        expect(snap['selected'], isNull);
        expect(snap['totalMs'], h.s.config.effectiveSeconds * 1000);
        expect(snap.keys, isNot(contains('correct')));
        expect(snap.keys, isNot(contains('explanation')));
        expect(
          questSnapshot(session: h.s)['trivia'],
          isNull,
          reason: 'no question without the library',
        );

        final wrong = t.optionOrder.indexWhere((o) => o != 0);
        c.selectOption(wrong);
        expect(trivia()!['selected'], wrong);
        expect(trivia()!.keys, isNot(contains('correct')));

        c.lockAnswer();
        snap = trivia()!;
        expect(snap['revealed'], isTrue);
        expect(snap['correct'], t.optionOrder.indexOf(0));
        expect(snap['picked'], wrong);
        expect(snap['outcome'], 'wrong');
        expect(snap['explanation'], q.explanation);
        expect(snap.keys, isNot(contains('remainingMs')));

        c.finishTurn();
        expect(trivia(), isNull, reason: 'the question leaves with the turn');
      },
    );

    group('markers move as points are won, not at the end of the turn', () {
      List<int> scores(Harness h) => [
        for (final t in questSnapshot(session: h.s)['teams'] as List)
          t['score'] as int,
      ];

      test('Sprint: ticking a term moves now, unticking moves back', () {
        final h = Harness()..start(GameKind.sprint);
        final c = h.controller;
        c.startTurn();
        expect(scores(h), [0, 0]);
        c.toggleTerm(0);
        expect(scores(h), [1, 0]);
        c.toggleTerm(3);
        expect(scores(h), [2, 0]);
        c.toggleTerm(0);
        expect(scores(h), [1, 0]);
        c.finishTurn();
        expect(scores(h), [1, 0], reason: 'banking the turn changes nothing');
        c.nextTurn();
        c.startTurn();
        c.toggleTerm(2);
        expect(scores(h), [1, 1], reason: 'the second team moves live too');
      });

      test('Charades: a correct guess moves now, undo moves back', () {
        final h = Harness()..start(GameKind.charades);
        final c = h.controller;
        c.startTurn();
        c.mark(Outcome.correct);
        c.mark(Outcome.correct);
        expect(scores(h), [2, 0]);
        c.mark(Outcome.pass);
        expect(scores(h), [2, 0]);
        c.undoLast();
        c.undoLast();
        expect(scores(h), [1, 0]);
      });

      test('Tabuu: a violation steps back immediately', () {
        final h = Harness()..start(GameKind.forbidden);
        final c = h.controller;
        c.startTurn();
        c.mark(Outcome.correct);
        c.mark(Outcome.correct);
        c.mark(Outcome.violation);
        expect(scores(h), [1, 0]);
        c.undoLast();
        expect(scores(h), [2, 0]);
      });

      test('Trivia: a correct locked answer moves now', () {
        final h = Harness()..start(GameKind.trivia);
        final c = h.controller;
        c.startTurn();
        c.selectOption(h.s.turn!.optionOrder.indexOf(0));
        expect(scores(h), [0, 0], reason: 'selecting is not answering');
        c.lockAnswer();
        expect(scores(h), [1, 0]);
        c.nextQuestion();
        c.selectOption(h.s.turn!.optionOrder.indexOf(1)); // a wrong option
        c.lockAnswer();
        expect(scores(h), [1, 0]);
      });

      test(
        'referee review: the pending result shows, corrections included',
        () {
          final h = Harness()..start(GameKind.sprint, mode: PlayMode.referee);
          final c = h.controller..setRefereeConnectionReady(true);
          c.startTurn();
          // In referee mode the referee phone rules on each term.
          final card = h.s.turn!.cardInstanceId!;
          c.setSprintTerm(0, card, correct: true);
          c.setSprintTerm(1, card, correct: true);
          expect(scores(h), [2, 0]);
          c.setSprintTerm(1, card, correct: false);
          expect(scores(h), [1, 0]);
          c.setSprintTerm(1, card, correct: true);
          c.finishTurn();
          expect(h.s.phase, Phase.turnReview);
          expect(scores(h), [2, 0]);
          c.reviewSprintTerm(1, Outcome.disqualified);
          expect(scores(h), [1, 0]);
          c.confirmReview();
          expect(scores(h), [1, 0]);
        },
      );
    });
  });

  group('scoreboard', () {
    List<List<int?>> byRound(Harness h) => [
      for (final t in questSnapshot(session: h.s)['teams'] as List)
        (t['byRound'] as List).cast<int?>(),
    ];

    test('points per round fill in live, turn by turn', () {
      final h = Harness()..start(GameKind.forbidden, rounds: 3);
      final c = h.controller;
      expect(byRound(h), [
        [null, null, null],
        [null, null, null],
      ]);
      c.startTurn();
      expect(byRound(h)[0], [0, null, null], reason: 'playing: shown at 0');
      c.mark(Outcome.correct);
      c.mark(Outcome.correct);
      expect(byRound(h)[0], [2, null, null]);
      c.mark(Outcome.violation);
      expect(byRound(h)[0], [1, null, null], reason: 'a penalty counts');
      c.finishTurn();
      c.nextTurn();
      c.startTurn();
      c.mark(Outcome.violation);
      c.finishTurn();
      c.nextTurn();
      expect(byRound(h), [
        [1, null, null],
        [-1, null, null],
      ]);
      c.startTurn();
      c.mark(Outcome.correct);
      expect(byRound(h)[0], [1, 1, null], reason: 'round 2 has its own cell');
      // Totals always match the rounds.
      final teams = questSnapshot(session: h.s)['teams'] as List;
      for (final t in teams) {
        final sum = (t['byRound'] as List).fold<int>(
          0,
          (a, v) => a + ((v as int?) ?? 0),
        );
        expect(t['score'], sum);
      }
    });

    test('a turn awaiting the host’s review is counted once', () {
      final h = Harness()..start(GameKind.sprint, mode: PlayMode.referee);
      final c = h.controller..setRefereeConnectionReady(true);
      c.startTurn();
      final card = h.s.turn!.cardInstanceId!;
      c.setSprintTerm(0, card, correct: true);
      c.setSprintTerm(1, card, correct: true);
      c.finishTurn();
      expect(h.s.phase, Phase.turnReview);
      expect(byRound(h)[0].first, 2);
      c.confirmReview();
      expect(byRound(h)[0].first, 2);
    });

    test('the host’s choice of view goes to every display and is kept', () {
      final h = Harness()..start(GameKind.sprint);
      expect(questSnapshot(session: h.s)['view'], 'map');
      expect(
        questSnapshot(session: h.s, view: QuestView.scores)['view'],
        'scores',
      );
      expect(
        questSnapshot(lobbyGame: GameKind.sprint, view: QuestView.scores),
        containsPair('view', 'scores'),
      );
      expect(questSnapshot(view: QuestView.scores), {'status': 'idle'});

      final feed = QuestFeed(h.controller, coalesce: Duration.zero)..retain();
      addTearDown(feed.dispose);
      expect(feed.view, QuestView.map);
      final rev = feed.revision;
      feed.view = QuestView.scores;
      expect((jsonDecode(feed.state) as Map)['view'], 'scores');
      expect(h.store.value(QuestFeed.viewKey), 'scores');

      // A new launch remembers it.
      final again = QuestFeed(h.controller);
      addTearDown(again.dispose);
      expect(again.view, QuestView.scores);
      expect(QuestView.parse('nonsense'), QuestView.map);
      return Future<void>.delayed(Duration.zero, () {
        expect(feed.revision, greaterThan(rev), reason: 'displays are woken');
      });
    });
  });

  group('server', () {
    late Harness h;
    late IoQuestDisplayService display;
    late HttpClient http;

    setUp(() async {
      h = Harness();
      display = IoQuestDisplayService(
        h.controller,
        bundle: _FileBundle(),
        loopbackForTesting: true,
        preferredPorts: const [],
        holdFor: const Duration(seconds: 2),
      );
      http = HttpClient();
      await display.start();
    });

    tearDown(() async {
      http.close(force: true);
      await display.stop();
    });

    Future<HttpClientResponse> get(
      String path, {
      String? etag,
      String method = 'GET',
    }) async {
      final req = await http.openUrl(
        method,
        Uri.parse('http://127.0.0.1:${display.port}$path'),
      );
      if (etag != null) req.headers.set(HttpHeaders.ifNoneMatchHeader, etag);
      return req.close();
    }

    Future<Map<String, dynamic>> state(int rev) async {
      final res = await get('/api/state?rev=$rev&c=test');
      return jsonDecode(await utf8.decodeStream(res)) as Map<String, dynamic>;
    }

    test('serves the page, the art and nothing else', () async {
      expect(display.enabled, isTrue);
      expect(display.url, 'http://127.0.0.1:${display.port}/');

      final page = await get('/');
      expect(page.statusCode, 200);
      expect(page.headers.contentType?.mimeType, 'text/html');
      expect(await utf8.decodeStream(page), contains('display.js'));
      final table = await get('/scoreboard.js');
      expect(table.statusCode, 200);
      expect(await utf8.decodeStream(table), contains('questScoreboard'));

      final art = await get('/maps/trivia@2x.webp');
      expect(art.statusCode, 200);
      expect(art.headers.contentType?.mimeType, 'image/webp');
      final etag = art.headers.value(HttpHeaders.etagHeader);
      await art.drain<void>();
      final again = await get('/maps/trivia@2x.webp', etag: etag);
      expect(again.statusCode, 304);
      await again.drain<void>();

      for (final bad in [
        '/maps/../../pubspec.yaml',
        '/maps/x.png',
        '/lib/main.dart',
      ]) {
        final r = await get(bad);
        expect(r.statusCode, 404, reason: bad);
        await r.drain<void>();
      }
      final post = await get('/api/state', method: 'POST');
      expect(post.statusCode, 405);
      await post.drain<void>();
    });

    test(
      'long poll answers on change and catches up reconnecting screens',
      () async {
        final first = await state(-1);
        final rev = first['rev'] as int;
        expect(first['state'], {'status': 'idle'});

        final held = state(rev);
        await Future<void>.delayed(const Duration(milliseconds: 100));
        h.start(GameKind.trivia, teams: 2);
        final next = await held.timeout(const Duration(seconds: 1));
        expect(next['rev'], greaterThan(rev));
        expect((next['state'] as Map)['map'], 'trivia');
        expect(display.viewers, 1);

        // A screen that missed updates gets the current state immediately.
        final caughtUp = await state(
          rev,
        ).timeout(const Duration(milliseconds: 500));
        expect(caughtUp['rev'], next['rev']);

        // Unchanged state: the poll is held, then answered with the same rev.
        final quiet = await state(next['rev'] as int);
        expect(quiet['rev'], next['rev']);
      },
    );

    test('stopping releases screens with "ended"', () async {
      final rev = (await state(-1))['rev'] as int;
      final held = state(rev);
      await Future<void>.delayed(const Duration(milliseconds: 100));
      await display.stop();
      expect(await held, {'rev': -1, 'ended': true});
      expect(display.url, isNull);
    });
  });

  test('catalog has one map per game, titled after the game', () async {
    final catalog = await QuestCatalog.load(_FileBundle());
    expect(catalog.maps.keys.toSet(), GameKind.values.toSet());
    expect(catalog.maps[GameKind.trivia]!.title, 'Trivia Quest');
    expect(catalog.maps[GameKind.forbidden]!.title, 'Tabuu Quest');
    for (final g in GameKind.values) {
      expect(File('assets/quest/maps/${g.name}.webp').existsSync(), isTrue);
      expect(File('assets/quest/maps/${g.name}@2x.webp').existsSync(), isTrue);
      final route = jsonDecode(
        File('assets/quest/maps/${g.name}.route.json').readAsStringSync(),
      );
      for (final n in questStopOptions) {
        expect((route['stops'] as Map)['$n'], hasLength(n + 1));
      }
    }
  });
}
