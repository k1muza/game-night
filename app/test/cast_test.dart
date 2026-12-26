import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:game_night/model/game_kind.dart';
import 'package:game_night/quest/quest_feed.dart';
import 'package:game_night/services/cast/cast.dart';
import 'package:game_night/services/cast/cast_channel.dart';
import 'package:game_night/services/cast/cast_discovery.dart';
import 'package:game_night/services/cast/cast_session_io.dart';

import 'fake_cast_device.dart';
import 'helpers.dart';

class FakeDiscovery implements CastDiscovery {
  final _controller = StreamController<List<CastDevice>>.broadcast();
  int starts = 0, stops = 0;
  bool get running => starts > stops;

  @override
  Stream<List<CastDevice>> get devices => _controller.stream;
  @override
  Future<void> start() async => starts++;
  @override
  Future<void> stop() async => stops++;

  void emit(List<CastDevice> list) => _controller.add(list);
}

/// Stands in for the browser display that DashCast opens.
class FakePage extends ChangeNotifier implements CastPage {
  String? _url = 'http://192.168.1.20:8090/';
  int opens = 0, releases = 0;
  String? failWith;

  @override
  String? get url => _url;

  @override
  Future<String> open() async {
    opens++;
    if (failWith != null) throw StateError(failWith!);
    return _url ??= 'http://192.168.1.20:8090/';
  }

  @override
  Future<void> release() async => releases++;

  void move(String? url, {bool notify = true}) {
    _url = url;
    if (notify) notifyListeners();
  }
}

/// Polls [condition] until it holds (real sockets and timers run meanwhile).
Future<void> until(
  bool Function() condition, {
  Duration timeout = const Duration(seconds: 5),
  String? reason,
}) async {
  final deadline = DateTime.now().add(timeout);
  while (!condition()) {
    if (DateTime.now().isAfter(deadline)) {
      fail('Timed out waiting${reason == null ? '' : ' for $reason'}');
    }
    await Future<void>.delayed(const Duration(milliseconds: 10));
  }
}

void main() {
  group('Cast v2 framing', () {
    const msg = CastMessage(
      source: 'sender-1',
      destination: 'receiver-0',
      namespace: nsReceiver,
      payload:
          '{"type":"GET_STATUS","requestId":1,"text":"Zimbabwe — Ålesund"}',
    );

    test('encodes and decodes a message', () {
      final frame = msg.frame();
      expect(ByteData.sublistView(frame).getUint32(0), frame.length - 4);
      final back = CastFrameDecoder().add(frame).single;
      expect(back.source, 'sender-1');
      expect(back.destination, 'receiver-0');
      expect(back.namespace, nsReceiver);
      expect(back.payload, msg.payload);
      expect(back.json?['text'], 'Zimbabwe — Ålesund');
    });

    test('reassembles frames split at any byte and batched together', () {
      final bytes = [...msg.frame(), ...msg.frame(), ...msg.frame()];
      final decoder = CastFrameDecoder();
      final out = <CastMessage>[];
      for (final b in bytes) {
        out.addAll(decoder.add([b]));
      }
      expect(out, hasLength(3));
      expect(CastFrameDecoder().add(bytes), hasLength(3));
    });

    test('skips unknown fields and reads binary payload type', () {
      // field 15 (varint), field 14 (fixed32), field 13 (fixed64), payload_type=BINARY
      final body = Uint8List.fromList([
        0x08, 0x00, // protocol_version
        0x12, 0x01, 0x61, // source "a"
        0x78, 0x05, // field 15 varint
        0x75, 1, 2, 3, 4, // field 14 fixed32
        0x69, 1, 2, 3, 4, 5, 6, 7, 8, // field 13 fixed64
        0x28, 0x01, // payload_type BINARY
        0x3a, 0x02, 0xff, 0xfe, // payload_binary
      ]);
      final m = CastMessage.decode(body);
      expect(m.source, 'a');
      expect(m.binary, isTrue);
      expect(m.json, isNull);
    });

    test('rejects truncated and oversized frames', () {
      expect(
        () => CastMessage.decode(Uint8List.fromList([0x12, 0x05, 0x61])),
        throwsFormatException,
      );
      expect(
        () => CastFrameDecoder().add([0x00, 0x10, 0x00, 0x01]),
        throwsFormatException,
      );
    });
  });

  test('discovery keeps well-formed devices and flags audio-only ones', () {
    final list = PlatformCastDiscovery.parseDevices([
      {
        'id': 'a',
        'name': ' Lounge TV ',
        'model': 'Google TV',
        'host': '192.168.1.5',
        'port': 8009,
        'ca': 201221,
      },
      {
        'id': 'b',
        'name': 'Kitchen speaker',
        'host': '192.168.1.6',
        'port': 8009,
        'ca': 2052,
      },
      {'id': 'c', 'name': '', 'host': '192.168.1.7', 'port': 8009},
      {'id': '', 'host': '192.168.1.8', 'port': 8009},
      {'id': 'd', 'host': '192.168.1.9', 'port': 70000},
      'junk',
    ]);
    expect(list.map((d) => d.id), ['a', 'b', 'c']);
    expect(list[0].name, 'Lounge TV');
    expect(list[0].video, isTrue);
    expect(list[1].video, isFalse);
    expect(list[2].name, 'Cast device');
    expect(PlatformCastDiscovery.parseDevices(null), isEmpty);
  });

  group('quest feed', () {
    test('coalesces bursts and only follows the game while retained', () async {
      final h = Harness();
      final feed = QuestFeed(
        h.controller,
        coalesce: const Duration(milliseconds: 20),
      );
      var notified = 0;
      feed.addListener(() => notified++);
      final idleRev = feed.revision;
      expect(jsonDecode(feed.state), {'status': 'idle'});

      // Not retained: reads are fresh, but nobody is notified.
      h.start(GameKind.sprint);
      await Future<void>.delayed(const Duration(milliseconds: 50));
      expect(notified, 0);
      expect(jsonDecode(feed.state)['status'], 'game');
      expect(feed.revision, idleRev + 1);

      feed.retain();
      h.controller.startTurn();
      h.controller.toggleTerm(0);
      h.controller.toggleTerm(1);
      await Future<void>.delayed(const Duration(milliseconds: 60));
      expect(notified, 1, reason: 'one notification for the burst');

      feed.lobbyGame = GameKind.trivia;
      await Future<void>.delayed(const Duration(milliseconds: 60));
      expect(notified, 2);
      expect(jsonDecode(feed.state)['status'], 'lobby');

      feed.release();
      feed.lobbyGame = null;
      await Future<void>.delayed(const Duration(milliseconds: 60));
      expect(notified, 2);
      feed.dispose();
    });

    test('a resent state carries the Trivia clock as it is now', () async {
      // A long-poll that times out, or a Cast sync, resends the state with
      // no change; the TV resets its countdown from it, so the time left must
      // be read now, not taken from the last change.
      final h = Harness()..start(GameKind.trivia);
      final feed = QuestFeed(h.controller, coalesce: Duration.zero)..retain();
      int left() => jsonDecode(feed.state)['trivia']['remainingMs'] as int;
      h.controller.startTurn();
      await Future<void>.delayed(const Duration(milliseconds: 10));
      final rev = feed.revision;
      final full = h.s.config.effectiveSeconds * 1000;
      expect(left(), full);

      h.clock.advance(const Duration(seconds: 7));
      expect(left(), full - 7000);
      expect(feed.revision, rev, reason: 'the clock running is not a change');

      h.controller.pause();
      await Future<void>.delayed(const Duration(milliseconds: 10));
      expect(feed.revision, greaterThan(rev));
      h.clock.advance(const Duration(seconds: 5));
      expect(left(), full - 7000, reason: 'paused, the clock holds');
      feed.dispose();
    });
  });

  group('Google Cast session', () {
    late Harness h;
    late QuestFeed feed;
    late FakeCastDevice tv;
    late FakeDiscovery discovery;
    final controllers = <IoCastController>[];

    IoCastController make({
      Duration giveUpAfter = const Duration(seconds: 3),
      Harness? phone,
      QuestFeed? phoneFeed,
    }) {
      final c = IoCastController(
        feed: phoneFeed ?? feed,
        discovery: discovery,
        store: (phone ?? h).store,
        appId: 'APP1',
        connector: (host, port) => Socket.connect(host, port),
        pingEvery: const Duration(milliseconds: 100),
        deadAfter: const Duration(milliseconds: 450),
        retryDelays: const [
          Duration(milliseconds: 50),
          Duration(milliseconds: 100),
          Duration(milliseconds: 200),
        ],
        giveUpAfter: giveUpAfter,
        launchTimeout: const Duration(seconds: 2),
        recoverScanFor: const Duration(milliseconds: 600),
      );
      controllers.add(c);
      return c;
    }

    setUp(() async {
      h = Harness();
      feed = QuestFeed(
        h.controller,
        coalesce: const Duration(milliseconds: 10),
      );
      tv = await FakeCastDevice.start();
      discovery = FakeDiscovery();
    });

    tearDown(() async {
      for (final c in controllers) {
        c.dispose();
      }
      controllers.clear();
      await tv.close();
      feed.dispose();
    });

    test('launches the receiver and mirrors the public game state', () async {
      final cast = make();
      final statuses = <CastStatus>[];
      cast.addListener(() => statuses.add(cast.status));
      final first = tv.nextState();
      await cast.connect(tv.device);
      expect(cast.status, CastStatus.connected);
      expect(statuses.first, CastStatus.connecting);
      expect(tv.launches, 1);
      expect(await first, {'status': 'idle'});

      // Setup screen: the TV previews the map.
      var next = tv.nextState();
      feed.lobbyGame = GameKind.trivia;
      expect((await next)['status'], 'lobby');

      // Game progress, scores and turn results follow.
      next = tv.nextState(where: (s) => s['status'] == 'game');
      feed.lobbyGame = null;
      h.start(GameKind.sprint, teams: 3);
      final game = await next;
      expect(game['map'], 'sprint');
      expect(game['activeTeam'], 't0');
      expect(game['teams'], hasLength(3));

      next = tv.nextState(where: (s) => s['phase'] == 'turnResults');
      h.controller.startTurn();
      h.controller.toggleTerm(0);
      h.controller.toggleTerm(1);
      h.controller.finishTurn();
      final results = await next;
      expect(results['lastTurn'], {'team': 't0', 'points': 2});
      expect((results['teams'] as List).first['score'], 2);
      expect(h.store.value(IoCastController.storeKey), isNotNull);
    });

    test('picking the same TV again rejoins its own receiver', () async {
      final cast = make();
      await cast.connect(tv.device);
      tv.dropConnections();
      await until(() => cast.status == CastStatus.reconnecting);
      // The user taps the TV again instead of waiting.
      await cast.connect(tv.device);
      expect(cast.status, CastStatus.connected);
      expect(tv.launches, 1);
      expect(tv.requests, isNot(contains('STOP')));
    });

    test('takes over a TV showing another phone\'s map', () async {
      final phoneA = make();
      await phoneA.connect(tv.device);
      expect(tv.launches, 1);

      final b = Harness()..start(GameKind.trivia);
      final bFeed = QuestFeed(b.controller);
      addTearDown(bFeed.dispose);
      final phoneB = make(phone: b, phoneFeed: bFeed);
      final bState = tv.nextState(where: (s) => s['map'] == 'trivia');
      await phoneB.connect(tv.device);
      expect(phoneB.status, CastStatus.connected);
      expect(tv.requests, contains('STOP'));
      expect(tv.launches, 2, reason: 'a fresh receiver session for phone B');
      await bState;

      await until(() => phoneA.status == CastStatus.idle);
      expect(phoneA.error, 'Another phone started casting to this TV.');
      // Phone A's game no longer reaches the TV.
      final count = tv.received.length;
      h.start(GameKind.charades);
      await Future<void>.delayed(const Duration(milliseconds: 150));
      expect(tv.received.length, count);
    });

    test('reconnecting never adopts another phone\'s receiver', () async {
      final cast = make();
      await cast.connect(tv.device);
      await until(() => tv.received.isNotEmpty);
      final count = tv.received.length;
      tv.dropConnections();
      tv.runReceiver(); // another phone cast while this one was away
      await until(() => cast.status == CastStatus.idle);
      expect(cast.error, 'Another phone started casting to this TV.');
      expect(tv.received.length, count, reason: 'sent nothing to it');
      expect(tv.launches, 1);
    });

    test('waits for the receiver page to start listening', () async {
      tv.readyAfter = const Duration(milliseconds: 500);
      final cast = make();
      final sent = tv.nextState();
      await cast.connect(tv.device);
      expect(cast.status, CastStatus.connected);
      expect(await sent, {'status': 'idle'});
    });

    test(
      'answers the receiver\'s sync request with the current state',
      () async {
        final cast = make();
        await cast.connect(tv.device);
        await until(() => tv.received.isNotEmpty);
        final count = tv.received.length;
        tv.requestSync();
        await until(() => tv.received.length > count, reason: 'resent state');
        expect(tv.lastState, {'status': 'idle'});
      },
    );

    test(
      'a dropped connection reconnects to the same receiver and catches up',
      () async {
        final cast = make();
        await cast.connect(tv.device);
        final session = tv.apps.single['sessionId'];

        tv.dropConnections();
        await until(
          () => cast.status == CastStatus.reconnecting,
          reason: 'reconnecting',
        );
        expect(discovery.running, isTrue, reason: 'looks for a new address');
        // The game moves on while the TV is unreachable.
        h.start(GameKind.charades);

        final caughtUp = tv.nextState(where: (s) => s['status'] == 'game');
        await until(
          () => cast.status == CastStatus.connected,
          reason: 'reconnected',
        );
        expect((await caughtUp)['map'], 'charades');
        expect(tv.launches, 1, reason: 'rejoined, not relaunched');
        expect(tv.apps.single['sessionId'], session);
        expect(discovery.running, isFalse);
      },
    );

    test('a silent link is detected by heartbeat and recovered', () async {
      final cast = make();
      await cast.connect(tv.device);
      tv.silent = true;
      await until(
        () => cast.status == CastStatus.reconnecting,
        timeout: const Duration(seconds: 2),
        reason: 'heartbeat timeout',
      );
      tv.silent = false;
      await until(
        () => cast.status == CastStatus.connected,
        reason: 'reconnected',
      );
      expect(tv.launches, 1);
    });

    test('relaunches if the TV went back to idle while unreachable', () async {
      final cast = make();
      await cast.connect(tv.device);
      await until(() => tv.received.isNotEmpty);
      final before = tv.received.length;
      tv.dropConnections();
      tv.apps.clear();
      await until(
        () => cast.status == CastStatus.connected && tv.launches == 2,
      );
      // The relaunched receiver (a fresh page) gets the state again.
      await until(() => tv.received.length > before, reason: 'state resent');
    });

    test('does not take the TV back from another app after a drop', () async {
      final cast = make();
      await cast.connect(tv.device);
      tv.dropConnections();
      tv.switchToOtherApp();
      await until(() => cast.status == CastStatus.idle);
      expect(cast.error, contains('another app'));
      expect(tv.launches, 1);
      expect(h.store.value(IoCastController.storeKey), isNull);
    });

    test('stopping from the TV ends casting', () async {
      final cast = make();
      await cast.connect(tv.device);
      tv.stopApp();
      await until(() => cast.status == CastStatus.idle);
      expect(cast.error, 'Casting stopped on the TV.');
      expect(cast.device, isNotNull);
      // The phone does not reconnect on its own.
      await Future<void>.delayed(const Duration(milliseconds: 300));
      expect(cast.status, CastStatus.idle);
    });

    test(
      'opening the TV in another app while connected ends casting',
      () async {
        final cast = make();
        await cast.connect(tv.device);
        tv.switchToOtherApp();
        await until(() => cast.status == CastStatus.idle);
        expect(cast.error, contains('another app'));
      },
    );

    test('gives up when the TV stays unreachable', () async {
      final cast = make(giveUpAfter: const Duration(milliseconds: 800));
      await cast.connect(tv.device);
      await tv.close();
      await until(() => cast.status == CastStatus.reconnecting);
      await until(
        () => cast.status == CastStatus.idle,
        timeout: const Duration(seconds: 3),
        reason: 'gave up',
      );
      expect(cast.error, 'Lost the connection to Living Room TV.');
      expect(discovery.running, isFalse);
    });

    test('follows the TV to a new address found by discovery', () async {
      final cast = make();
      await cast.connect(tv.device);
      final moved = await FakeCastDevice.start();
      moved.apps.addAll(tv.apps); // same receiver, new IP after a Wi-Fi change
      await tv.close();
      await until(() => cast.status == CastStatus.reconnecting);
      discovery.emit([moved.device]);
      await until(() => cast.status == CastStatus.connected, reason: 'moved');
      expect(cast.device!.port, moved.port);
      expect(moved.launches, 0);
      await until(() => moved.lastState != null, reason: "state sent");
      await moved.close();
    });

    test('Stop closes the receiver and forgets the session', () async {
      final cast = make();
      await cast.connect(tv.device);
      await cast.disconnect();
      expect(cast.status, CastStatus.idle);
      expect(cast.error, isNull);
      expect(tv.received.last, {'type': 'ended'});
      expect(tv.requests, contains('STOP'));
      expect(tv.apps.single['isIdleScreen'], isTrue);
      expect(h.store.value(IoCastController.storeKey), isNull);
      // Nothing else is sent afterwards.
      final count = tv.received.length;
      h.start(GameKind.sprint);
      await Future<void>.delayed(const Duration(milliseconds: 100));
      expect(tv.received.length, count);
    });

    test('switching TVs stops the first one', () async {
      final cast = make();
      await cast.connect(tv.device);
      final other = await FakeCastDevice.start();
      final second = CastDevice(
        id: 'tv-2',
        name: 'Bedroom TV',
        host: '127.0.0.1',
        port: other.port,
      );
      await cast.connect(second);
      expect(cast.device, second);
      expect(cast.status, CastStatus.connected);
      expect(tv.requests, contains('STOP'));
      expect(other.launches, 1);
      await other.close();
    });

    test('recovers the cast after the app restarts', () async {
      final first = make();
      await first.connect(tv.device);
      // App killed: the receiver keeps running and shows "reconnecting".
      first.dispose();
      controllers.remove(first);
      expect(tv.requests, isNot(contains('STOP')));

      h.start(GameKind.trivia);
      final restarted = make();
      final state = tv.nextState(where: (s) => s['status'] == 'game');
      await restarted.recoverLastSession();
      expect(restarted.status, CastStatus.connected);
      expect((await state)['map'], 'trivia');
      expect(tv.launches, 1);
    });

    test('recovery finds a TV that changed address', () async {
      final first = make();
      await first.connect(tv.device);
      first.dispose();
      controllers.remove(first);
      final moved = await FakeCastDevice.start();
      moved.apps.addAll(tv.apps);
      await tv.close();

      final restarted = make();
      final recovering = restarted.recoverLastSession();
      await until(() => discovery.running);
      discovery.emit([moved.device]);
      await recovering;
      expect(restarted.status, CastStatus.connected);
      expect(moved.launches, 0);
      await moved.close();
    });

    test('recovery leaves the TV alone if the map was closed there', () async {
      final first = make();
      await first.connect(tv.device);
      first.dispose();
      controllers.remove(first);
      tv.stopApp();

      final restarted = make();
      await restarted.recoverLastSession();
      expect(restarted.status, CastStatus.idle);
      expect(restarted.error, isNull);
      expect(tv.launches, 1);
      expect(h.store.value(IoCastController.storeKey), isNull);
    });

    test('recovery ignores stale or corrupt saved sessions', () async {
      h.store.setValue(
        IoCastController.storeKey,
        jsonEncode({
          ...tv.device.toJson(),
          'at': DateTime.now()
              .subtract(const Duration(hours: 3))
              .millisecondsSinceEpoch,
        }),
      );
      final cast = make();
      await cast.recoverLastSession();
      expect(tv.accepted, 0);
      expect(h.store.value(IoCastController.storeKey), isNull);

      h.store.setValue(IoCastController.storeKey, '{"nope":');
      await cast.recoverLastSession();
      expect(cast.status, CastStatus.idle);
      expect(h.store.value(IoCastController.storeKey), isNull);
    });

    test(
      'an unregistered receiver explains test-device registration',
      () async {
        tv.launchError = 'NOT_FOUND';
        final cast = make();
        await cast.connect(tv.device);
        expect(cast.status, CastStatus.idle);
        expect(cast.error, contains('test devices'));
      },
    );

    test('an unreachable TV reports a helpful error', () async {
      final port = tv.port;
      await tv.close();
      final cast = make();
      await cast.connect(
        CastDevice(id: 'x', name: 'Den TV', host: '127.0.0.1', port: port),
      );
      expect(cast.status, CastStatus.idle);
      expect(cast.error, startsWith('Couldn’t reach Den TV'));
    });

    test(
      'resume re-checks a link that died while the app was suspended',
      () async {
        final cast = make();
        await cast.connect(tv.device);
        tv.silent = true;
        await cast.resumeFromBackground();
        expect(cast.status, CastStatus.reconnecting);
        tv.silent = false;
        await until(() => cast.status == CastStatus.connected);
      },
    );

    test('scanning lists video devices and stops when released', () async {
      final cast = make();
      cast.startScan();
      cast.startScan();
      expect(discovery.starts, 1);
      discovery.emit([
        tv.device,
        const CastDevice(
          id: 's',
          name: 'Speaker',
          host: '10.0.0.2',
          port: 8009,
          video: false,
        ),
        const CastDevice(
          id: 'a',
          name: 'attic TV',
          host: '10.0.0.3',
          port: 8009,
        ),
      ]);
      await Future<void>.delayed(Duration.zero);
      expect(cast.devices.map((d) => d.name), ['attic TV', 'Living Room TV']);
      cast.stopScan();
      expect(discovery.stops, 0);
      cast.stopScan();
      expect(discovery.stops, 1);
      expect(cast.devices, isEmpty);
    });
  });

  group('DashCast (no registered receiver)', () {
    late Harness h;
    late QuestFeed feed;
    late FakeCastDevice tv;
    late FakePage page;
    late FakeDiscovery discovery;
    final controllers = <IoCastController>[];

    IoCastController make() {
      final c = IoCastController(
        feed: feed,
        discovery: discovery,
        store: h.store,
        appId: dashCastAppId,
        namespace: dashCastNamespace,
        page: page,
        connector: (host, port) => Socket.connect(host, port),
        pingEvery: const Duration(milliseconds: 100),
        deadAfter: const Duration(milliseconds: 450),
        retryDelays: const [Duration(milliseconds: 50)],
        giveUpAfter: const Duration(seconds: 3),
        launchTimeout: const Duration(seconds: 2),
        recoverScanFor: const Duration(milliseconds: 300),
      );
      controllers.add(c);
      return c;
    }

    List<Map<String, dynamic>> loads() =>
        tv.received.where((m) => m.containsKey('url')).toList();

    setUp(() async {
      h = Harness();
      feed = QuestFeed(h.controller);
      tv = await FakeCastDevice.start(
        appId: dashCastAppId,
        namespace: dashCastNamespace,
      );
      page = FakePage();
      discovery = FakeDiscovery();
    });

    tearDown(() async {
      for (final c in controllers) {
        c.dispose();
      }
      controllers.clear();
      await tv.close();
      feed.dispose();
    });

    test('opens this phone\'s browser display on the TV', () async {
      final cast = make();
      expect(cast.note, contains('DashCast'));
      await cast.connect(tv.device);
      expect(cast.status, CastStatus.connected);
      expect(page.opens, 1, reason: 'browser display started on demand');
      expect(tv.launches, 1);
      await until(() => loads().isNotEmpty, reason: 'load sent');
      expect(loads().single, {
        'url': 'http://192.168.1.20:8090/',
        'force': true,
        'reload': false,
        'reload_time': 0,
      });
      // State reaches the TV through the browser display, not Cast messages.
      h.start(GameKind.sprint);
      await Future<void>.delayed(const Duration(milliseconds: 200));
      expect(tv.received.where((m) => m['type'] == 'state'), isEmpty);
    });

    test('keeps casting after DashCast navigates to the page', () async {
      final cast = make();
      await cast.connect(tv.device);
      await until(() => loads().isNotEmpty, reason: "load sent");
      tv.navigate(); // DashCast follows the load to the page
      await Future<void>.delayed(const Duration(milliseconds: 2000));
      expect(cast.status, CastStatus.connected);
      expect(cast.error, isNull);
    });

    test('a dropped link rejoins without reloading the page', () async {
      final cast = make();
      await cast.connect(tv.device);
      await until(() => loads().isNotEmpty, reason: "load sent");
      tv.navigate(); // DashCast follows the load to the page
      tv.dropConnections();
      await until(() => cast.status == CastStatus.reconnecting);
      await until(() => cast.status == CastStatus.connected);
      expect(tv.launches, 1);
      expect(loads(), hasLength(1));
    });

    test('a new phone address reopens DashCast on it', () async {
      final cast = make();
      await cast.connect(tv.device);
      await until(() => loads().isNotEmpty, reason: "load sent");
      tv.navigate(); // DashCast follows the load to the page
      page.move('http://10.0.0.7:8090/');
      await until(
        () => tv.launches == 2 && cast.status == CastStatus.connected,
      );
      await until(() => loads().length == 2);
      expect(loads().last['url'], 'http://10.0.0.7:8090/');
      expect(tv.requests, contains('STOP'));
    });

    test('turning the browser display off ends casting', () async {
      final cast = make();
      await cast.connect(tv.device);
      page.move(null);
      await until(() => cast.status == CastStatus.idle);
      expect(cast.error, contains('browser display was turned off'));
      expect(tv.requests, contains('STOP'));
    });

    test('Stop closes DashCast and stops the page it started', () async {
      final cast = make();
      await cast.connect(tv.device);
      await cast.disconnect();
      expect(cast.status, CastStatus.idle);
      expect(tv.requests, contains('STOP'));
      expect(page.releases, 1);
      expect(tv.received.where((m) => m['type'] == 'ended'), isEmpty);
    });

    test('recovers after an app restart without reloading the TV', () async {
      final first = make();
      await first.connect(tv.device);
      await until(() => loads().isNotEmpty, reason: "load sent");
      tv.navigate(); // DashCast follows the load to the page
      first.dispose();
      controllers.remove(first);

      final restarted = make();
      await restarted.recoverLastSession();
      expect(restarted.status, CastStatus.connected);
      expect(page.opens, 2, reason: 'serves the page again');
      expect(tv.launches, 1);
      expect(loads(), hasLength(1));
    });

    test('recovery reopens DashCast if the phone\'s address changed', () async {
      final first = make();
      await first.connect(tv.device);
      await until(() => loads().isNotEmpty, reason: "load sent");
      tv.navigate(); // DashCast follows the load to the page
      first.dispose();
      controllers.remove(first);
      page.move('http://10.0.0.7:8090/', notify: false);

      final restarted = make();
      await restarted.recoverLastSession();
      expect(restarted.status, CastStatus.connected);
      expect(tv.launches, 2);
      await until(() => loads().length == 2);
      expect(loads().last['url'], 'http://10.0.0.7:8090/');
    });

    test('explains when the page can\'t be served', () async {
      page.failWith = 'No Wi-Fi address found.';
      final cast = make();
      await cast.connect(tv.device);
      expect(cast.status, CastStatus.idle);
      expect(cast.error, 'No Wi-Fi address found.');
      expect(tv.launches, 0);
    });
  });

  group('privacy', () {
    // The one exception: the live Trivia question and its options are shown
    // on the TV (the whole room plays along), but never which option is
    // correct or the explanation before the phone reveals the answer.
    test('the TV state never contains card content', () async {
      final library = realLibrary();
      for (final game in GameKind.values) {
        final h = Harness(library: library);
        h.start(game, teams: 2);
        final c = h.controller;
        expect(c.startTurn(), isTrue);
        final secrets = <String>{};
        void collect({required bool live}) {
          final id = h.s.turn?.cardId;
          if (id == null) return;
          switch (game) {
            case GameKind.sprint:
              secrets.addAll(library.sprint[id]!.terms.map((t) => t.text));
            case GameKind.charades:
              secrets.add(library.charades[id]!.prompt);
            case GameKind.trivia:
              final t = library.trivia[id]!;
              secrets.addAll([
                if (!live) ...[t.question, t.answer, ...t.distractors],
                t.explanation,
              ]);
            case GameKind.forbidden:
              final f = library.forbidden[id]!;
              secrets.addAll([f.target, ...f.clues]);
            case GameKind.headrush:
              secrets.addAll([
                library.headrush[id]!.term,
                library.headrush[id]!.headline,
              ]);
          }
        }

        collect(live: true);
        expect(secrets, isNotEmpty, reason: '$game has a card in play');
        // Not retained: each read is a fresh snapshot, not a coalesced one.
        final feed = QuestFeed(h.controller);
        final during = feed.state;
        final duringSecrets = {...secrets};
        c.finishTurn();
        collect(live: false);
        final after = feed.state;
        for (final (json, words) in [
          (during, duringSecrets),
          (after, secrets),
        ]) {
          for (final s in words.where((s) => s.length > 3)) {
            // Compare against decoded strings so JSON escaping can't hide a leak.
            expect(
              _strings(jsonDecode(json)),
              isNot(contains(s)),
              reason: '$game leaked "$s"',
            );
          }
        }
        final trivia = (jsonDecode(during) as Map)['trivia'] as Map?;
        expect(trivia != null, game == GameKind.trivia);
        if (trivia != null) {
          expect(trivia.keys, isNot(contains('correct')));
          expect(trivia.keys, isNot(contains('picked')));
        }
        expect((jsonDecode(after) as Map).containsKey('trivia'), isFalse);
        expect(
          (jsonDecode(during) as Map).keys.toSet(),
          containsAll(['status', 'map', 'teams', 'phase']),
        );
        expect(
          (jsonDecode(during) as Map).keys.toSet().difference(_allowedKeys),
          isEmpty,
        );
        feed.dispose();
      }
    });
  });

  test('the Cast receiver page is built from the browser display', () async {
    final out = Directory.systemTemp.createTempSync('cast_receiver');
    try {
      final r = await Process.run('dart', [
        'run',
        'tool/build_cast_receiver.dart',
        out.path,
      ], runInShell: true);
      expect(r.exitCode, 0, reason: '${r.stdout}${r.stderr}');
      final page = File('${out.path}/index.html').readAsStringSync();
      final caf = page.indexOf('cast_receiver_framework.js');
      final receiver = page.indexOf('receiver.js"');
      final display = page.indexOf('display.js');
      expect(caf, greaterThan(0));
      expect(receiver, greaterThan(caf));
      expect(display, greaterThan(receiver));
      for (final f in [
        'board.js',
        'scoreboard.js',
        'display.js',
        'display.css',
        'receiver.js',
        'fonts/Cinzel.ttf',
        for (final g in GameKind.values) ...[
          'maps/${g.name}.webp',
          'maps/${g.name}.route.json',
        ],
      ]) {
        expect(File('${out.path}/$f').existsSync(), isTrue, reason: f);
      }
      expect(
        File('${out.path}/display.js').readAsStringSync(),
        File('assets/quest/web/display.js').readAsStringSync(),
      );
      expect(
        File('${out.path}/receiver.js').readAsStringSync(),
        contains(questCastNamespace),
      );
    } finally {
      out.deleteSync(recursive: true);
    }
  });

  test('the receiver namespace matches the app', () {
    expect(
      File('cast_receiver/receiver.js').readAsStringSync(),
      contains("var NS = '$questCastNamespace';"),
    );
  });

  test('a build without a Cast app ID hides Google Cast', () {
    expect(castAppId, isEmpty);
  });

  test('platform discovery tolerates a missing native side', () async {
    TestWidgetsFlutterBinding.ensureInitialized();
    final d = PlatformCastDiscovery(
      channel: const MethodChannel('test/cast_discovery_missing'),
    );
    await d.start();
    await d.stop();
  });
}

const _allowedKeys = {
  'status',
  'view', // map or scoreboard, the host's choice
  'session',
  'map',
  'game',
  'stops',
  'phase',
  'round',
  'rounds',
  'turnsPlayed',
  'totalTurns',
  'activeTeam',
  'lastTurn',
  'finished',
  'endedEarly',
  'winners',
  'teams',
  'trivia',
  'rush',
};

Iterable<String> _strings(Object? v) sync* {
  if (v is String) {
    yield v;
  } else if (v is Map) {
    for (final e in v.entries) {
      yield e.key.toString();
      yield* _strings(e.value);
    }
  } else if (v is List) {
    for (final e in v) {
      yield* _strings(e);
    }
  }
}
