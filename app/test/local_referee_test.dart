// The browser referee host: a real server on loopback, driven by a fake
// referee page that speaks the page's WebSocket protocol (referee.js).
import 'dart:convert';
import 'dart:io';

import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:game_night/model/game_kind.dart';
import 'package:game_night/services/local_referee.dart';
import 'package:game_night/services/local_referee_io.dart';
import 'package:game_night/session/session.dart';

import 'helpers.dart';

/// Reads assets straight from the project, so the server serves the real page.
class _FileBundle extends CachingAssetBundle {
  @override
  Future<ByteData> load(String key) async {
    final f = File(key);
    if (!f.existsSync()) throw StateError('missing $key');
    return ByteData.sublistView(f.readAsBytesSync());
  }
}

/// A referee page: what referee.js sends and receives.
class _Page {
  _Page._(this.socket) {
    socket.listen(
      (raw) => messages.add(jsonDecode(raw as String) as Map<String, dynamic>),
      onDone: () => closed = true,
    );
  }

  static Future<_Page> open(
    IoLocalRefereeService host, {
    bool hello = true,
  }) async {
    final page = _Page._(
      await WebSocket.connect('ws://127.0.0.1:${host.port}/ws'),
    );
    if (hello) page.hello();
    return page;
  }

  final WebSocket socket;
  final messages = <Map<String, dynamic>>[];
  bool closed = false;
  int _ids = 0;

  int? get closeCode => socket.closeCode;
  void send(Map<String, dynamic> message) => socket.add(jsonEncode(message));
  void hello([int v = IoLocalRefereeService.protocolVersion]) =>
      send({'type': 'hello', 'v': v});

  Map<String, dynamic>? get state =>
      messages.lastWhere((m) => m['type'] == 'state', orElse: () => {})
          as Map<String, dynamic>?;
  bool get hasState => messages.any((m) => m['type'] == 'state');
  Map<String, dynamic>? result(String id) =>
      messages.where((m) => m['type'] == 'result' && m['id'] == id).lastOrNull;
  bool got(String type) => messages.any((m) => m['type'] == type);

  /// Sends an action for the card this page currently shows (or [from]).
  String act(
    String action, {
    int? term,
    Map<String, dynamic>? from,
    String? id,
  }) {
    final shown = from ?? state!;
    final messageId = id ?? 'a${_ids++}';
    send({
      'type': 'action',
      'id': messageId,
      'action': action,
      'term': ?term,
      'turnId': shown['turnId'],
      'cardId': shown['cardId'],
      'cardInstanceId': shown['cardInstanceId'],
      'stateVersion': shown['stateVersion'],
    });
    return messageId;
  }

  Future<void> close() => socket.close();
}

IoLocalRefereeService _host(
  Harness h, {
  Duration heartbeat = const Duration(seconds: 30),
  List<int> ports = const [0],
}) {
  final service = IoLocalRefereeService(
    h.controller,
    bundle: _FileBundle(),
    loopbackForTesting: true,
    preferredPorts: ports,
    heartbeatTimeout: heartbeat,
  );
  addTearDown(service.stop);
  return service;
}

Future<void> _waitUntil(bool Function() condition, [String? what]) async {
  final deadline = DateTime.now().add(const Duration(seconds: 10));
  while (!condition()) {
    if (DateTime.now().isAfter(deadline)) {
      fail('Timed out waiting for ${what ?? 'the referee state'}.');
    }
    await Future<void>.delayed(const Duration(milliseconds: 10));
  }
}

Future<(int, String)> _get(int port, String path) async {
  final client = HttpClient();
  try {
    final request = await client.get('127.0.0.1', port, path);
    final response = await request.close();
    final bytes = await response.fold<List<int>>(
      [],
      (all, b) => all..addAll(b),
    );
    final body = utf8.decode(bytes, allowMalformed: true);
    return (response.statusCode, body);
  } finally {
    client.close(force: true);
  }
}

void main() {
  group('serving the referee page', () {
    test(
      'serves the page, its script, style and fonts; nothing else',
      () async {
        final h = Harness()..start(GameKind.forbidden, mode: PlayMode.referee);
        final host = _host(h);
        await host.startHost();
        expect(host.hosting, isTrue);
        expect(host.status, RefereeConnectionStatus.waiting);
        expect(host.url, 'http://127.0.0.1:${host.port}/');

        final (status, html) = await _get(host.port!, '/');
        expect(status, 200);
        expect(html, contains('referee.js'));
        expect((await _get(host.port!, '/referee.js')).$1, 200);
        expect((await _get(host.port!, '/referee.css')).$1, 200);
        expect((await _get(host.port!, '/fonts/Inter-Bold.ttf')).$1, 200);
        expect((await _get(host.port!, '/session')).$1, 404);
        expect((await _get(host.port!, '/../pubspec.yaml')).$1, 404);
        expect((await _get(host.port!, '/ws')).$1, 400); // not an upgrade
      },
    );

    test('only hosts Sprint or Tabuu games in referee mode', () async {
      final classic = Harness()..start(GameKind.sprint);
      await expectLater(_host(classic).startHost(), throwsStateError);
      final trivia = Harness()..start(GameKind.trivia, mode: PlayMode.referee);
      await expectLater(_host(trivia).startHost(), throwsStateError);
    });

    test('starting again for the same game keeps the connected page', () async {
      final h = Harness()..start(GameKind.forbidden, mode: PlayMode.referee);
      final host = _host(h);
      await host.startHost();
      final page = await _Page.open(host);
      await _waitUntil(() => host.isHostConnected);
      await host.startHost();
      expect(host.isHostConnected, isTrue);
      expect(page.closed, isFalse);
    });
  });

  group('referee page connection', () {
    test(
      'hello makes the referee ready; the card stays hidden until the turn',
      () async {
        final h = Harness()..start(GameKind.forbidden, mode: PlayMode.referee);
        final host = _host(h);
        await host.startHost();
        expect(h.controller.canStartTurn, isFalse);

        final page = await _Page.open(host);
        await _waitUntil(() => host.isHostConnected && page.hasState);
        expect(h.controller.refereeReady, isTrue);
        expect(h.controller.canStartTurn, isTrue);
        final ready = page.state!;
        expect(ready['phase'], Phase.ready.name);
        expect(ready['game'], GameKind.forbidden.name);
        expect(ready['card'], isNull);
        expect(ready['teams'], hasLength(2));
        expect(ready['scores'], [0, 0]);

        h.controller.startTurn();
        await _waitUntil(() => page.state!['phase'] == Phase.playing.name);
        final card = page.state!['card'] as Map;
        expect(card['target'], isA<String>());
        expect(card['clues'], hasLength(5));
      },
    );

    test(
      'a page that has not said hello cannot act or unlock the turn',
      () async {
        final h = Harness()..start(GameKind.forbidden, mode: PlayMode.referee);
        final host = _host(h);
        await host.startHost();
        final page = await _Page.open(host, hello: false);
        await Future<void>.delayed(const Duration(milliseconds: 150));
        expect(host.isHostConnected, isFalse);
        expect(h.controller.canStartTurn, isFalse);
        expect(page.hasState, isFalse);
      },
    );

    test('an outdated page is told to reload', () async {
      final h = Harness()..start(GameKind.sprint, mode: PlayMode.referee);
      final host = _host(h);
      await host.startHost();
      final page = await _Page.open(host, hello: false);
      page.hello(IoLocalRefereeService.protocolVersion + 1);
      await _waitUntil(() => page.got('reload') && page.closed);
      expect(host.isHostConnected, isFalse);
    });

    test(
      'closing the page pauses the turn; reopening it resynchronises',
      () async {
        final h = Harness()..start(GameKind.forbidden, mode: PlayMode.referee);
        final host = _host(h);
        await host.startHost();
        var page = await _Page.open(host);
        await _waitUntil(() => host.isHostConnected);
        h.controller.startTurn();
        await _waitUntil(() => page.state!['phase'] == Phase.playing.name);

        await page.close();
        await _waitUntil(
          () => host.status == RefereeConnectionStatus.disconnected,
        );
        expect(h.s.turn!.paused, isTrue);
        expect(h.controller.refereeReady, isFalse);
        expect(host.connectionError, contains('disconnected'));

        page = await _Page.open(host);
        await _waitUntil(() => host.isHostConnected && page.hasState);
        expect(page.state!['paused'], isTrue);
        expect(page.state!['cardId'], h.s.turn!.cardId);
        h.controller.resume();
        await _waitUntil(() => page.state!['paused'] == false);
      },
    );

    test('a hidden page pauses the turn until it says hello again', () async {
      final h = Harness()..start(GameKind.sprint, mode: PlayMode.referee);
      final host = _host(h);
      await host.startHost();
      final page = await _Page.open(host);
      await _waitUntil(() => host.isHostConnected);
      h.controller.startTurn();

      page.send({'type': 'away'});
      await _waitUntil(() => !host.isHostConnected);
      expect(h.s.turn!.paused, isTrue);
      final hidden = page.act('mark_term_correct', term: 0);
      await _waitUntil(() => page.result(hidden) != null);
      expect(page.result(hidden)!['accepted'], isFalse);

      page.hello();
      await _waitUntil(() => host.isHostConnected);
      h.controller.resume();
      await _waitUntil(() => page.state!['paused'] == false);
      final shown = page.act('mark_term_correct', term: 0);
      await _waitUntil(() => page.result(shown) != null);
      expect(page.result(shown)!['accepted'], isTrue);
      expect(h.s.turn!.marked, {0});
    });

    test('a silent page is dropped after the heartbeat timeout', () async {
      final h = Harness()..start(GameKind.forbidden, mode: PlayMode.referee);
      final host = _host(h, heartbeat: const Duration(milliseconds: 600));
      await host.startHost();
      final page = await _Page.open(host);
      await _waitUntil(() => host.isHostConnected);
      h.controller.startTurn();

      // Pings keep it alive...
      for (var i = 0; i < 4; i++) {
        await Future<void>.delayed(const Duration(milliseconds: 300));
        page.send({'type': 'ping', 'seq': i});
      }
      expect(host.isHostConnected, isTrue);
      expect(page.got('pong'), isTrue);
      // ...silence does not.
      await _waitUntil(() => page.closed, 'the host to drop the page');
      expect(host.status, RefereeConnectionStatus.disconnected);
      expect(h.s.turn!.paused, isTrue);
    });

    test('a newer page replaces the previous one', () async {
      final h = Harness()..start(GameKind.forbidden, mode: PlayMode.referee);
      final host = _host(h);
      await host.startHost();
      final first = await _Page.open(host);
      await _waitUntil(() => host.isHostConnected);
      h.controller.startTurn();

      final second = await _Page.open(host);
      await _waitUntil(() => first.closed && second.hasState);
      expect(first.got('replaced'), isTrue);
      expect(first.closeCode, 4000);
      expect(host.isHostConnected, isTrue);
      expect(h.s.turn!.paused, isFalse, reason: 'a takeover is not a dropout');
    });
  });

  group('referee decisions', () {
    test(
      'Tabuu BUZZ scores the live card; a late BUZZ for an old card is refused',
      () async {
        final h = Harness()..start(GameKind.forbidden, mode: PlayMode.referee);
        final host = _host(h);
        await host.startHost();
        final page = await _Page.open(host);
        await _waitUntil(() => host.isHostConnected);
        h.controller.startTurn();
        await _waitUntil(() => page.state!['phase'] == Phase.playing.name);

        final first = page.state!;
        final buzz = page.act('buzz');
        await _waitUntil(() => page.result(buzz) != null);
        expect(page.result(buzz)!['accepted'], isTrue);
        expect(h.s.turn!.events.single.outcome, Outcome.violation);
        expect(h.s.turn!.events.single.origin, ActionOrigin.referee);
        await _waitUntil(() => page.state!['cardId'] != first['cardId']);

        // The same message again is answered, not applied twice.
        page.act('buzz', from: first, id: buzz);
        await Future<void>.delayed(const Duration(milliseconds: 100));
        expect(h.s.turn!.events, hasLength(1));

        // A BUZZ meant for the previous card arrives after it moved on.
        final late = page.act('buzz', from: first);
        await _waitUntil(() => page.result(late) != null);
        expect(page.result(late)!['accepted'], isFalse);
        expect(page.result(late)!['reason'], 'stale_state');
        expect(h.s.turn!.events, hasLength(1));
      },
    );

    test(
      'Sprint scoring, a deadline race, the held score and a correction',
      () async {
        final h = Harness()..start(GameKind.sprint, mode: PlayMode.referee);
        final host = _host(h);
        await host.startHost();
        final page = await _Page.open(host);
        await _waitUntil(() => host.isHostConnected);
        h.controller.startTurn();
        await _waitUntil(() => page.state!['phase'] == Phase.playing.name);
        expect((page.state!['card'] as Map)['terms'], hasLength(5));

        page.act('mark_term_correct', term: 0);
        page.act('disqualify_term', term: 1);
        await _waitUntil(
          () =>
              h.s.turn!.marked.contains(0) &&
              h.s.turn!.disqualified.contains(1),
        );

        h.clock.advance(const Duration(milliseconds: 29999));
        page.act('mark_term_correct', term: 2);
        await _waitUntil(() => h.s.turn!.marked.contains(2));

        h.clock.advance(const Duration(milliseconds: 1));
        final late = page.act('mark_term_correct', term: 3);
        await _waitUntil(() => page.result(late) != null);
        expect(page.result(late)!['accepted'], isFalse);
        expect(page.result(late)!['reason'], 'turn_not_active');
        await _waitUntil(() => page.state!['phase'] == Phase.turnReview.name);
        expect(h.s.scores, [0, 0], reason: 'referee scores wait for review');
        expect(h.s.history.single.points, 2);
        final review = page.state!['review'] as Map;
        expect(review['points'], 2);
        expect((review['events'] as List).first['term'], isA<int>());

        // Corrections are refused until one is requested.
        final early = page.act('review_term_correct', term: 1);
        await _waitUntil(() => page.result(early) != null);
        expect(page.result(early)!['accepted'], isFalse);

        page.act('request_correction');
        await _waitUntil(() => host.correctionRequested);
        expect(h.controller.refereeCorrectionPending, isTrue);
        expect(h.controller.confirmReview(), isFalse);
        await _waitUntil(() => page.state!['correctionRequested'] == true);

        page.act('review_term_correct', term: 1);
        await _waitUntil(() => h.s.history.single.points == 3);
        host.acknowledgeCorrection();
        expect(h.controller.refereeCorrectionPending, isFalse);
        expect(h.controller.confirmReview(), isTrue);
        expect(h.s.scores, [3, 0]);
        await _waitUntil(() => page.state!['phase'] == Phase.turnResults.name);
        expect(page.state!['correctionRequested'], isFalse);
      },
    );

    test('Tabuu review corrections change the recorded result', () async {
      final h = Harness()..start(GameKind.forbidden, mode: PlayMode.referee);
      final host = _host(h);
      await host.startHost();
      final page = await _Page.open(host);
      await _waitUntil(() => host.isHostConnected);
      h.controller.startTurn();
      await _waitUntil(() => page.state!['phase'] == Phase.playing.name);
      final buzz = page.act('buzz');
      await _waitUntil(() => page.result(buzz) != null);
      h.clock.advance(const Duration(seconds: 61));
      h.controller.tick();
      await _waitUntil(() => page.state!['phase'] == Phase.turnReview.name);
      expect(page.state!['card'], isNull, reason: 'no next card in review');
      expect(page.state!['cardInstanceId'], h.s.turn!.turnId);

      page.act('request_correction');
      await _waitUntil(() => host.correctionRequested);
      page.act('review_tabuu_pass', term: 0);
      await _waitUntil(
        () => h.s.history.single.events.single.outcome == Outcome.pass,
      );
      expect(h.s.history.single.points, 0);
    });
  });

  group('ending', () {
    test('Classic Mode tells the page and stops hosting', () async {
      final h = Harness()..start(GameKind.forbidden, mode: PlayMode.referee);
      final host = _host(h);
      await host.startHost();
      final page = await _Page.open(host);
      await _waitUntil(() => host.isHostConnected);
      h.controller.startTurn();

      await host.takeOverClassic();
      await _waitUntil(() => page.closed);
      expect(
        page.messages.where((m) => m['type'] == 'ended').single['reason'],
        'classic',
      );
      expect(h.s.config.mode, PlayMode.classic);
      expect(h.s.turn!.paused, isFalse);
      expect(host.hosting, isFalse);
      expect(host.url, isNull);
    });

    test(
      'game over sends the final scores, then the next game reuses the port',
      () async {
        final h = Harness()
          ..start(GameKind.forbidden, mode: PlayMode.referee, rounds: 1);
        final host = _host(h, ports: const [0]);
        await host.startHost();
        final port = host.port;
        final page = await _Page.open(host);
        await _waitUntil(() => host.isHostConnected);
        h.controller.startTurn();
        h.clock.advance(const Duration(seconds: 61));
        h.controller.tick();
        expect(h.controller.confirmReview(), isTrue);
        h.controller.endGame();
        await _waitUntil(() => page.closed);
        expect(page.state!['phase'], Phase.gameResults.name);
        expect(page.got('ended'), isTrue);
        await _waitUntil(() => !host.hosting);

        // An open page reconnects to the same address for the next game.
        h.start(GameKind.sprint, mode: PlayMode.referee);
        await host.startHost();
        expect(host.port, port);
        final next = await _Page.open(host);
        await _waitUntil(() => host.isHostConnected && next.hasState);
        expect(next.state!['game'], GameKind.sprint.name);
      },
    );

    test('Classic Mode backgrounding does not pause gameplay', () {
      final h = Harness()..start(GameKind.forbidden);
      h.controller.startTurn();
      final host = _host(h);
      final deadline = h.s.turn!.deadlineMs;
      host.pauseForBackground();
      expect(h.s.turn!.deadlineMs, deadline);
      expect(h.s.turn!.paused, isFalse);
    });

    test('correction state resets between sessions', () {
      final h = Harness()..start(GameKind.sprint, mode: PlayMode.referee);
      h.controller.setRefereeConnectionReady(true);
      h.controller.startTurn();
      h.clock.advance(const Duration(seconds: 35));
      h.controller.tick();
      expect(h.s.phase, Phase.turnReview);
      h.controller.setRefereeCorrectionPending(true);
      expect(h.controller.confirmReview(), isFalse);
      h.start(GameKind.sprint, mode: PlayMode.referee);
      expect(h.controller.refereeCorrectionPending, isFalse);
    });
  });
}
