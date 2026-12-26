// The "Cast to TV" sheet and status pill, with a scripted Cast controller.
import 'dart:ui' show Tristate;

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:game_night/app.dart';
import 'package:game_night/model/game_kind.dart';
import 'package:game_night/quest/quest.dart';
import 'package:game_night/quest/quest_feed.dart';
import 'package:game_night/services/cast/cast.dart';
import 'package:game_night/services/fx.dart';
import 'package:game_night/services/quest_display.dart';
import 'package:game_night/session/session_controller.dart';
import 'package:game_night/ui/screens/quest_display.dart';

import 'helpers.dart';

class ScriptedCast extends CastController {
  @override
  List<CastDevice> devices = [];
  @override
  CastDevice? device;
  @override
  CastStatus status = CastStatus.idle;
  @override
  String? error;
  int scans = 0;
  final connects = <CastDevice>[];
  int disconnects = 0;

  @override
  bool get scanning => scans > 0;
  @override
  void startScan() => scans++;
  @override
  void stopScan() => scans--;
  @override
  Future<void> connect(CastDevice d) async {
    connects.add(d);
    device = d;
    status = CastStatus.connected;
    notifyListeners();
  }

  @override
  Future<void> disconnect() async {
    disconnects++;
    status = CastStatus.idle;
    notifyListeners();
  }

  @override
  Future<void> resumeFromBackground() async {}
  @override
  Future<void> recoverLastSession() async {}

  void set(void Function(ScriptedCast c) change) {
    change(this);
    notifyListeners();
  }
}

class ScriptedDisplay extends QuestDisplayService {
  ScriptedDisplay(super.controller, this._cast);
  final CastController? _cast;
  bool on = false;

  @override
  CastController? get cast => _cast;
  @override
  bool get supported => true;
  @override
  bool get enabled => on;
  @override
  bool get starting => false;
  @override
  String? get url => on ? 'http://192.168.1.20:8090/' : null;
  @override
  String? get error => null;
  @override
  int get viewers => 0;
  @override
  Future<void> start() async {
    on = true;
    notifyListeners();
  }

  @override
  Future<void> stop() async {
    on = false;
    notifyListeners();
  }

  @override
  Future<void> resumeFromBackground() async {}
}

/// Like the web build: no TV display.
class UnsupportedDisplay extends ScriptedDisplay {
  UnsupportedDisplay(SessionController controller) : super(controller, null);
  @override
  bool get supported => false;
}

const tv = CastDevice(
  id: 'tv-1',
  name: 'Living Room TV',
  model: 'Chromecast with Google TV',
  host: '192.168.1.30',
  port: 8009,
);

void main() {
  late Harness h;

  Future<void> openSheet(WidgetTester t, QuestDisplayService display) async {
    t.view.physicalSize = const Size(390, 844);
    t.view.devicePixelRatio = 1;
    addTearDown(t.view.reset);
    await t.pumpWidget(
      GameNightApp(
        controller: h.controller,
        fx: SilentFx(),
        store: h.store,
        questDisplay: display,
      ),
    );
    await t.pump();
    final context = t.element(find.byType(Scaffold).first);
    showQuestDisplaySheet(context, GameKind.sprint);
    await t.pump();
    await t.pump(const Duration(milliseconds: 400));
  }

  setUp(() => h = Harness());

  testWidgets('lists Cast devices, casts, and stops', (t) async {
    final cast = ScriptedCast();
    final display = ScriptedDisplay(h.controller, cast);
    await openSheet(t, display);

    expect(find.text('Cast to TV'), findsOneWidget);
    expect(find.text('GOOGLE CAST'), findsOneWidget);
    expect(
      find.text('Looking for Chromecasts and Google TVs…'),
      findsOneWidget,
    );
    expect(cast.scans, 1, reason: 'scans while the sheet is open');

    cast.set((c) => c.devices = [tv]);
    await t.pump();
    expect(find.text('Living Room TV'), findsOneWidget);
    expect(find.text('Chromecast with Google TV'), findsOneWidget);

    await t.tap(find.bySemanticsLabel('Cast to Living Room TV'));
    await t.pump();
    expect(cast.connects, [tv]);
    expect(find.text('Showing the quest map'), findsOneWidget);

    cast.set((c) => c.status = CastStatus.reconnecting);
    await t.pump();
    expect(find.textContaining('Reconnecting…'), findsOneWidget);

    cast.set((c) => c.status = CastStatus.connected);
    await t.pump();
    await t.tap(find.text('Stop'));
    await t.pump();
    expect(cast.disconnects, 1);
    expect(find.text('Showing the quest map'), findsNothing);

    cast.set((c) => c.error = 'Casting stopped on the TV.');
    await t.pump();
    expect(find.text('Casting stopped on the TV.'), findsOneWidget);

    await t.tap(find.bySemanticsLabel('Close'));
    await t.pump();
    await t.pump(const Duration(seconds: 1));
    await t.pump();
    expect(find.text('Cast to TV'), findsNothing);
    expect(cast.scans, 0, reason: 'stops scanning when the sheet closes');
  });

  testWidgets('explains when no Cast device is found', (t) async {
    final cast = ScriptedCast();
    await openSheet(t, ScriptedDisplay(h.controller, cast));
    await t.pump(const Duration(seconds: 9));
    expect(find.textContaining('No Cast devices found'), findsOneWidget);
  });

  testWidgets('browser display works alongside, and alone without Cast', (
    t,
  ) async {
    final display = ScriptedDisplay(h.controller, null);
    await openSheet(t, display);
    expect(find.text('GOOGLE CAST'), findsNothing);
    expect(find.text('Browser display'), findsOneWidget);
    await t.tap(find.byType(Switch));
    await t.pump();
    expect(display.on, isTrue);
    expect(find.text('192.168.1.20:8090'), findsOneWidget);
  });

  testWidgets('picks the map or the scoreboard for every TV', (t) async {
    final display = ScriptedDisplay(h.controller, ScriptedCast());
    await openSheet(t, display);
    expect(find.text('ON THE TV'), findsOneWidget);
    expect(display.view, QuestView.map);
    expect(find.textContaining('Teams march along the road'), findsOneWidget);
    expect(
      find.bySemanticsLabel(RegExp('^Show the Quest map on the TV')),
      findsOneWidget,
    );

    await t.tap(find.text('Scoreboard'));
    await t.pump();
    expect(display.view, QuestView.scores);
    expect(h.store.value(QuestFeed.viewKey), 'scores');
    expect(find.textContaining('live 30-Second Sprint scoreboard'), findsOne);
    expect(find.byType(MiniScoreboard), findsOneWidget);
    final selected = t.getSemantics(
      find.bySemanticsLabel(RegExp('^Show the Scoreboard on the TV')),
    );
    expect(selected.flagsCollection.isSelected, Tristate.isTrue);

    await t.tap(find.text('Quest map'));
    await t.pump();
    expect(display.view, QuestView.map);
    expect(h.store.value(QuestFeed.viewKey), isNull);
  });

  testWidgets('Home has a TV button left of the sound button', (t) async {
    t.view.physicalSize = const Size(390, 844);
    t.view.devicePixelRatio = 1;
    addTearDown(t.view.reset);
    final cast = ScriptedCast();
    await t.pumpWidget(
      GameNightApp(
        controller: h.controller,
        fx: SilentFx(),
        store: h.store,
        questDisplay: ScriptedDisplay(h.controller, cast),
      ),
    );
    await t.pump();

    final tv = find.bySemanticsLabel('Cast to TV');
    final sound = find.bySemanticsLabel(RegExp('^Sound (on|off)'));
    expect(tv, findsOneWidget);
    expect(t.getCenter(tv).dx, lessThan(t.getCenter(sound).dx));
    expect(t.getCenter(tv).dy, t.getCenter(sound).dy);
    expect(find.byIcon(Icons.tv_rounded), findsOneWidget);

    // Lights up while a TV shows the map.
    cast.set((c) => c.status = CastStatus.connected);
    await t.pump();
    expect(find.byIcon(Icons.connected_tv_rounded), findsOneWidget);

    await t.tap(find.bySemanticsLabel(RegExp('Cast to TV')));
    await t.pump();
    await t.pump(const Duration(milliseconds: 400));
    expect(find.text('Cast to TV'), findsOneWidget, reason: 'sheet title');
    expect(find.textContaining('Show the quest map on a TV'), findsOneWidget);
  });

  testWidgets('Home has no TV button where the TV map is unsupported', (
    t,
  ) async {
    await t.pumpWidget(
      GameNightApp(
        controller: h.controller,
        fx: SilentFx(),
        store: h.store,
        questDisplay: UnsupportedDisplay(h.controller),
      ),
    );
    await t.pump();
    expect(find.byIcon(Icons.tv_rounded), findsNothing);
    expect(find.bySemanticsLabel(RegExp('^Sound (on|off)')), findsOneWidget);
  });

  testWidgets('status pill reflects every transport', (t) async {
    final cast = ScriptedCast();
    final display = ScriptedDisplay(h.controller, cast);
    await t.pumpWidget(
      MaterialApp(
        home: Scaffold(body: QuestDisplayPill(display: display)),
      ),
    );
    expect(find.text('Cast to TV'), findsOneWidget);
    for (final (status, label) in [
      (CastStatus.connecting, 'Connecting…'),
      (CastStatus.connected, 'Casting'),
      (CastStatus.reconnecting, 'Reconnecting…'),
    ]) {
      cast.set((c) => c.status = status);
      await t.pump();
      expect(find.text(label), findsOneWidget);
    }
    cast.set((c) => c.status = CastStatus.idle);
    await display.start();
    await t.pump();
    expect(find.text('TV on'), findsOneWidget);
    expect(questDisplayActive(display), isTrue);
  });
}
