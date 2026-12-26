// The Host Referee screen: QR code, address and connection status.
// (Separate from local_referee_test.dart: widget tests install an HTTP stub
// that would break that file's real-socket requests.)
import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:game_night/app.dart';
import 'package:game_night/model/game_kind.dart';
import 'package:game_night/services/fx.dart';
import 'package:game_night/services/local_referee.dart';
import 'package:game_night/session/session.dart';
import 'package:game_night/ui/screens/local_referee.dart';
import 'package:game_night/ui/widgets/common.dart';

import 'helpers.dart';

void main() {
  setUpAll(loadAppFonts);

  group('Host Referee screen', () {
    testWidgets('shows the QR code and address, and continues once connected', (
      t,
    ) async {
      final h = Harness()..start(GameKind.forbidden, mode: PlayMode.referee);
      final fake = _FakeReferee(h)..urlValue = 'http://192.168.1.20:8095/';
      t.view.physicalSize = const Size(390, 844);
      t.view.devicePixelRatio = 1;
      addTearDown(t.view.reset);
      await t.pumpWidget(
        GameNightApp(
          controller: h.controller,
          fx: SilentFx(),
          store: h.store,
          referee: fake,
        ),
      );
      final nav = t.widget<AppScope>(find.byType(AppScope)).nav;
      nav.hostReferee();
      await t.pump(const Duration(milliseconds: 300));

      expect(find.byType(HostRefereeScreen), findsOneWidget);
      expect(find.byType(RefereeQrCode), findsOneWidget);
      expect(find.text('192.168.1.20:8095'), findsOneWidget);
      expect(find.text('Waiting for the referee'), findsOneWidget);
      expect(find.text('Waiting for the referee…'), findsOneWidget);

      fake
        ..statusValue = RefereeConnectionStatus.connected
        ..connected = true
        ..notify();
      await t.pump();
      expect(find.text('Referee connected'), findsOneWidget);
      await t.tap(find.text('Continue to the game'));
      await t.pump(const Duration(milliseconds: 300));
      expect(nav.route, AppRoute.session);
      await t.pump(const Duration(seconds: 1)); // let the screen guard lapse
    });

    testWidgets(
      'Setup: choosing Host Referee starts the game on the QR screen',
      (t) async {
        final h = Harness();
        h.store.flags.addAll({
          for (final g in GameKind.values) 'rules.${g.name}': true,
        });
        final fake = _FakeReferee(h);
        t.view.physicalSize = const Size(390, 844);
        t.view.devicePixelRatio = 1;
        addTearDown(t.view.reset);
        await t.pumpWidget(
          GameNightApp(
            controller: h.controller,
            fx: SilentFx(),
            store: h.store,
            referee: fake,
          ),
        );
        await t.pump();
        await t.tap(find.text('Tabuu'));
        await t.pump(const Duration(milliseconds: 400));
        await t.tap(find.text('Host Referee'));
        await t.pump(const Duration(milliseconds: 200));
        expect(
          find.textContaining('Host Referee: a second phone'),
          findsOneWidget,
        );
        final start = find.widgetWithText(GnButton, 'Host Referee');
        await t.ensureVisible(start);
        await t.tap(start);
        await t.pump(const Duration(milliseconds: 400));
        await t.pump();
        expect(h.s.config.mode, PlayMode.referee);
        expect(find.byType(HostRefereeScreen), findsOneWidget);
        expect(fake.starts, 1);
        await t.pump(const Duration(seconds: 1));
      },
    );

    testWidgets('a hosting failure explains itself and offers a retry', (
      t,
    ) async {
      final h = Harness()..start(GameKind.forbidden, mode: PlayMode.referee);
      final fake = _FakeReferee(h)
        ..failStart = true
        ..errorValue = 'Connect to Wi-Fi or a hotspot.';
      await t.pumpWidget(
        GameNightApp(
          controller: h.controller,
          fx: SilentFx(),
          store: h.store,
          referee: fake,
        ),
      );
      t.widget<AppScope>(find.byType(AppScope)).nav.hostReferee();
      await t.pump(const Duration(milliseconds: 300));
      await t.pump();
      expect(find.text('Connect to Wi-Fi or a hotspot.'), findsOneWidget);
      expect(find.text('Try again'), findsOneWidget);
      expect(fake.starts, 1);
    });
  });
}

class _FakeReferee extends LocalRefereeService {
  _FakeReferee(Harness h) : super(h.controller);

  String? urlValue;
  String? errorValue;
  bool failStart = false;
  bool connected = false;
  int starts = 0;
  RefereeConnectionStatus statusValue = RefereeConnectionStatus.waiting;

  void notify() => notifyListeners();

  @override
  bool get supported => true;
  @override
  bool get hosting => urlValue != null;
  @override
  bool get isHostConnected => connected;
  @override
  bool get correctionRequested => false;
  @override
  RefereeConnectionStatus get status => statusValue;
  @override
  String? get url => urlValue;
  @override
  String? get connectionError => errorValue;
  @override
  Future<void> startHost() async {
    starts++;
    if (failStart) throw const SocketException('no network');
  }

  @override
  Future<void> stop() async {}
  @override
  Future<void> takeOverClassic() async => controller.switchToClassic();
  @override
  void acknowledgeCorrection() {}
  @override
  void pauseForBackground() {}
  @override
  Future<void> resumeFromBackground() async {}
}
