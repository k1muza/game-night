// Head Rush: tilt detection, turn rules, what the TV may see, and the whole
// journey on the phone with a simulated motion sensor.
import 'dart:async';
import 'dart:convert';
import 'dart:math';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:game_night/app.dart';
import 'package:game_night/model/cards.dart';
import 'package:game_night/model/game_kind.dart';
import 'package:game_night/quest/quest.dart';
import 'package:game_night/services/fx.dart';
import 'package:game_night/services/motion.dart';
import 'package:game_night/session/session.dart';
import 'package:game_night/session/session_controller.dart';
import 'package:game_night/session/tilt_detector.dart';
import 'package:game_night/ui/screens/play_headrush.dart';
import 'package:game_night/ui/widgets/big_term.dart';

import 'helpers.dart';

MotionSample lean(double deg, int ms, {double side = 1, double g = 9.81}) {
  final a = deg * pi / 180;
  return MotionSample(side * g * cos(a), 0, g * sin(a), ms);
}

/// Feeds a detector a posture held, or moved to, at 50 Hz.
class Head {
  Head([this.side = 1]);
  final double side;
  final d = TiltDetector();
  final fired = <Tilt>[];
  int ms = 0;
  double at = 0;

  void move(double to, int over) {
    final from = at;
    for (var t = 20; t <= over; t += 20) {
      ms += 20;
      final hit = d.add(lean(from + (to - from) * t / over, ms, side: side));
      if (hit != null) fired.add(hit);
    }
    at = to;
  }

  void hold(int forMs) => move(at, forMs);
}

class FakeMotion implements MotionSource {
  final ctrl = StreamController<MotionSample>.broadcast(sync: true);
  int ms = 0;
  @override
  Stream<MotionSample> get samples => ctrl.stream;
}

void main() {
  group('tilt detector', () {
    Head ready([double side = 1, double rest = 0]) {
      final h = Head(side)
        ..at = rest
        ..hold(200);
      h.d.calibrate();
      return h..hold(300);
    }

    test('down is got it, up is skip, held either way round', () {
      for (final side in [1.0, -1.0]) {
        final h = ready(side)
          ..move(-70, 250)
          ..hold(300)
          ..move(0, 250)
          ..hold(300)
          ..move(70, 250)
          ..move(0, 250);
        expect(h.fired, [Tilt.down, Tilt.up]);
      }
    });

    test('holding a tilt, or wobbling at the edge of it, answers once', () {
      final h = ready()
        ..move(-60, 200)
        ..hold(5000);
      for (var i = 0; i < 10; i++) {
        h
          ..move(-34, 120)
          ..move(-55, 120);
      }
      expect(h.fired, [Tilt.down]);
    });

    test('swinging past upright on the way back is not a skip', () {
      final h = ready()
        ..move(-70, 200)
        ..move(50, 260)
        ..hold(200)
        ..move(0, 150)
        ..hold(400);
      expect(h.fired, [Tilt.down]);
    });

    test('small nods, a brief jolt and shaking do nothing', () {
      final h = ready();
      for (var i = 0; i < 8; i++) {
        h
          ..move(-28, 180)
          ..move(26, 180);
      }
      h
        ..move(0, 100)
        ..hold(200);
      // one 40 ms knock, as from a finger tap
      h.d.add(MotionSample(9.8, 0, -25, h.ms += 20));
      h.d.add(MotionSample(9.8, 0, 20, h.ms += 20));
      h.hold(300);
      // laughing: ±8 m/s² along gravity
      for (var i = 0; i < 100; i++) {
        final hit = h.d.add(
          MotionSample(9.8 + 8 * sin(i.toDouble()), 0, 1.5, h.ms += 20),
        );
        if (hit != null) h.fired.add(hit);
      }
      expect(h.fired, isEmpty);
    });

    test('quick successive answers all count', () {
      final h = ready();
      for (var i = 0; i < 12; i++) {
        h
          ..move(i.isEven ? -65 : 65, 180)
          ..hold(60)
          ..move(0, 180)
          ..hold(220);
      }
      expect(h.fired, hasLength(12));
    });

    test('works from a tilted resting angle', () {
      final h = ready(1, 18)
        ..hold(2000)
        ..move(-45, 250)
        ..move(18, 250)
        ..hold(300);
      expect(h.fired, [Tilt.down]);
    });

    test('dipped as the round starts: the dip is not taken as resting', () {
      final h = ready(1, -80)
        ..move(0, 200)
        ..hold(300)
        ..move(28, 200) // a nod, not a skip
        ..move(0, 200)
        ..hold(200)
        ..move(-50, 200) // past 40 degrees from upright
        ..hold(140)
        ..move(0, 200)
        ..hold(200);
      expect(h.fired, [Tilt.down]);
    });

    test('a phone lying on a table never becomes ready', () {
      final h = Head()..at = 90;
      h
        ..hold(100)
        ..d.calibrate()
        ..hold(3000);
      expect(h.fired, isEmpty);
      expect(h.d.raised(), isFalse);
    });
  });

  group('rules', () {
    Harness rush({
      int teams = 2,
      int rounds = 2,
      Set<String>? categories,
      ContentLibrary? library,
    }) {
      final h = Harness(library: library);
      h.controller.newSession(
        GameConfig(
          game: GameKind.headrush,
          rounds: rounds,
          categories: categories,
        ),
        [for (var i = 0; i < teams; i++) Team('Team ${'ABCDEF'[i]}', i)],
      );
      return h;
    }

    test('phone up, 3-2-1, play; lowering it stops the countdown', () {
      final h = rush();
      final c = h.controller;
      expect(c.beginPrep(), isTrue);
      expect(c.prep, PrepStage.position);
      c.beginCountdown();
      h.clock.advance(const Duration(milliseconds: 2000));
      c.interruptCountdown();
      h.clock.advance(const Duration(seconds: 5));
      c.tickPrep();
      expect(h.s.phase, Phase.ready, reason: 'interrupted');
      c.beginCountdown();
      h.clock.advance(const Duration(milliseconds: 3000));
      c.tickPrep();
      expect(h.s.phase, Phase.playing);
      expect(c.remainingMs(), 60000);
    });

    test('pausing holds the clock, and coming back counts down again', () {
      final h = rush();
      final c = h.controller..startTurn();
      h.clock.advance(const Duration(seconds: 20));
      c.pause();
      c.beginPrep();
      c.beginCountdown();
      h.clock.advance(const Duration(seconds: 3));
      c.tickPrep();
      expect(c.remainingMs(), 40000);
      expect(h.s.turn!.paused, isFalse);
    });

    test('nothing scores after the buzzer; the last word is listed', () {
      final h = rush();
      final c = h.controller..startTurn();
      c.mark(Outcome.correct);
      final onScreen = h.s.turn!.cardId;
      h.clock.advance(const Duration(seconds: 60));
      c.mark(Outcome.correct);
      expect(h.s.scores, [1, 0]);
      expect(h.s.history.last.events.last.cardId, onScreen);
      expect(h.s.history.last.events.last.outcome, Outcome.timeout);
    });

    test('a word dealt too late to be seen is not listed', () {
      final h = rush();
      final c = h.controller..startTurn();
      h.clock.advance(const Duration(milliseconds: 59700));
      c.mark(Outcome.correct);
      h.clock.advance(const Duration(milliseconds: 300));
      c.tick();
      expect(h.s.history.last.events, hasLength(1));
    });

    test('a wrong tilt can be fixed until the next team plays', () {
      final h = rush();
      final c = h.controller..startTurn();
      c.mark(Outcome.correct);
      c.mark(Outcome.pass);
      h.clock.advance(const Duration(seconds: 60));
      c.tick();
      expect(c.toggleResult(1), isTrue);
      expect(h.s.scores, [2, 0]);
      expect(c.toggleResult(2), isTrue, reason: 'the shout on the buzzer');
      expect(h.s.scores, [3, 0]);
      c.toggleResult(2);
      expect(h.s.history.last.events[2].outcome, Outcome.timeout);
      c.toggleResult(0);
      expect(h.s.scores, [1, 0]);
      expect(h.reload().session!.scores, [1, 0]);
      c.nextTurn();
      expect(c.toggleResult(0), isFalse);
    });

    test('only the chosen categories are dealt, and they survive a reload', () {
      final h = rush(categories: {'animals', 'professions'});
      final c = h.controller..startTurn();
      for (var i = 0; i < 60; i++) {
        expect({
          'animals',
          'professions',
        }, contains(c.library.headrush[h.s.turn!.cardId]!.category));
        c.mark(Outcome.pass);
      }
      expect(h.reload().session!.config.categories, {'animals', 'professions'});
    });

    test('a small mix recycles between turns but never within one', () {
      final lib = ContentLibrary(
        sprint: [],
        charades: [],
        trivia: [],
        forbidden: [],
        headrush: [
          for (var i = 0; i < 6; i++)
            HeadRushCard('c$i', 'Term $i', 'animals', Difficulty.easy),
        ],
      );
      final h = rush(library: lib);
      final c = h.controller;
      for (var turn = 0; turn < 3; turn++) {
        expect(c.startTurn(), isTrue);
        final seen = <String>{};
        while (h.s.phase == Phase.playing) {
          expect(seen.add(h.s.turn!.cardId!), isTrue);
          c.mark(Outcome.correct);
        }
        expect(seen, hasLength(6));
        expect(h.s.turn!.ended, EndReason.finished);
        c.nextTurn();
      }
    });

    test('three teams, two rounds: turns, totals and winner', () {
      final h = rush(teams: 3);
      final c = h.controller;
      final points = [3, 5, 2, 4, 1, 2];
      for (final (i, n) in points.indexed) {
        expect(h.s.teamIndex, i % 3);
        c.startTurn();
        for (var k = 0; k < n; k++) {
          c.mark(Outcome.correct);
        }
        c.finishTurn();
        c.nextTurn();
      }
      expect(h.s.phase, Phase.gameResults);
      expect(h.s.scores, [7, 6, 4]);
      expect(c.winners, [0]);
    });

    test('the TV never receives anything about the term in play', () {
      final h = rush();
      final c = h.controller;
      Map<String, Object?> tv() => questSnapshot(
        session: h.s,
        library: c.library,
        remainingMs: c.remainingMs(),
        prep: c.prep,
        countdownMs: c.countdownRemainingMs,
      );
      void clean() {
        final json = jsonEncode(tv());
        for (final id in [h.s.turn!.cardId!, ...h.s.used]) {
          final card = c.library.headrush[id]!;
          expect(json, isNot(contains(id)));
          expect(json, isNot(contains('"${card.headline}"')));
          expect(json, isNot(contains(card.category)));
        }
        expect(json, isNot(contains('recap')));
      }

      c.beginPrep();
      expect((tv()['rush'] as Map)['stage'], 'position');
      c.startTurn();
      for (var i = 0; i < 5; i++) {
        clean();
        c.mark(i == 2 ? Outcome.pass : Outcome.correct);
      }
      final live = tv()['rush'] as Map;
      expect(live['marks'], 'ccscc');
      expect(live['correct'], 4);
      expect(live['skipped'], 1);
      c.pause();
      clean();
      c.beginPrep();
      clean();
      c.beginCountdown();
      clean();
      h.clock.advance(const Duration(seconds: 3));
      c.tickPrep();
      final buzzer = c.library.headrush[h.s.turn!.cardId]!;
      h.clock.advance(const Duration(seconds: 60));
      c.tick();
      final over = tv()['rush'] as Map;
      expect(over['stage'], 'results');
      expect(over['recap'], hasLength(5));
      expect(jsonEncode(over), isNot(contains(buzzer.headline)));
    });
  });

  group('big term', () {
    setUpAll(loadAppFonts);
    // The space left for the term on a small, a common and a tablet screen.
    for (final box in const [Size(528, 210), Size(770, 290), Size(1200, 620)]) {
      testWidgets('every term in the deck fits $box, whole words', (t) async {
        for (final c in realLibrary().headrush.values) {
          final fit = fitTerm(c.headline, box);
          expect(
            fit.lines.join(' '),
            c.headline.trim().replaceAll(RegExp(r'\s+'), ' '),
          );
          // At least a fifth of the box height: about 10 mm on a small phone.
          expect(fit.size, greaterThan(box.height * 0.2), reason: c.term);
        }
      });
    }
  });

  group('on the phone', () {
    setUpAll(loadAppFonts);
    late FakeMotion motion;
    late Harness h;
    late SilentFx fx;

    Future<void> pose(WidgetTester t, double deg, int forMs) async {
      for (var i = 0; i < forMs; i += 20) {
        motion.ctrl.add(lean(deg, motion.ms += 20));
        h.clock.advance(const Duration(milliseconds: 20));
        await t.pump(const Duration(milliseconds: 20));
      }
    }

    Future<void> open(WidgetTester t, {bool tap = false}) async {
      t.view.physicalSize = const Size(844, 390);
      t.view.devicePixelRatio = 1;
      addTearDown(t.view.reset);
      motion = FakeMotion();
      h = Harness();
      fx = SilentFx();
      h.store.setFlag(headRushTapFlag, tap);
      h.controller.newSession(
        const GameConfig(game: GameKind.headrush, rounds: 1),
        [Team('Lions', 0), Team('Eagles', 2)],
      );
      await t.pumpWidget(
        GameNightApp(
          controller: h.controller,
          fx: fx,
          store: h.store,
          motion: motion,
        ),
      );
      await t.pump(const Duration(milliseconds: 800));
      await t.ensureVisible(find.text('Resume'));
      await t.tap(find.text('Resume'));
      await t.pump(const Duration(milliseconds: 100));
      await t.pump(const Duration(milliseconds: 1000)); // past the tap guard
      await t.tap(find.text('I’m ready'));
      await t.pump(const Duration(milliseconds: 300));
      expect(find.text('Phone up!'), findsOneWidget);
    }

    testWidgets('raise, count, answer by tilting, buzzer, fix, next team', (
      t,
    ) async {
      await open(t);
      await pose(t, 70, 1500); // still reading it in the hand
      expect(h.controller.prep, PrepStage.position);
      await pose(t, 5, 1100);
      expect(h.controller.prep, PrepStage.countdown);
      await pose(t, 5, 3100);
      expect(h.s.phase, Phase.playing);
      expect(fx.played, contains(Cue.start));

      await pose(t, 5, 400);
      await pose(t, -65, 500);
      expect(find.text('Got it!'), findsOneWidget);
      expect(
        t.getSize(find.byKey(const ValueKey<Outcome?>(Outcome.correct))),
        const Size(844, 390),
        reason: 'the next term must not show around the answer',
      );
      expect(h.s.turn!.points, 1);
      expect(fx.played.last, Cue.rushCorrect);
      await pose(t, -65, 1500); // held: still one answer
      expect(h.s.turn!.events, hasLength(1));
      await pose(t, 5, 700);
      expect(find.text('Got it!'), findsNothing);
      await pose(t, 70, 400);
      expect(find.text('Skip'), findsOneWidget);
      expect(fx.played.last, Cue.rushSkip);
      await pose(t, 5, 700);

      // Ten seconds, last five, buzzer.
      while (h.controller.remainingMs() > 100) {
        await pose(t, 5, 200);
      }
      expect(fx.played.where((c) => c == Cue.rushTen), hasLength(1));
      await pose(t, 5, 400);
      expect(find.text('Time!'), findsOneWidget);
      expect(fx.played, contains(Cue.timeUp));
      await t.pump(const Duration(milliseconds: 1000));
      await t.tap(find.text('See the words'));
      await t.pump();
      await t.pump(const Duration(milliseconds: 900));
      final skipped = h.controller.library.labelOf(
        GameKind.headrush,
        h.s.history.last.events[1].cardId,
      );
      await t.scrollUntilVisible(find.text(skipped), 60);
      await t.pump();
      await t.tap(find.text(skipped));
      await t.pump();
      expect(find.text('0 skipped'), findsNothing);
      expect(
        find.bySemanticsLabel('$skipped: got it. Tap to change to not got'),
        findsOneWidget,
        reason: 'the correction must show, not only count',
      );
      expect(h.s.scores, [2, 0]);
      await t.tap(find.text('Next team'));
      await t.pump();
      await t.pump(const Duration(milliseconds: 900));
      expect(h.s.activeTeam.name, 'Eagles');
      expect(find.text('I’m ready'), findsOneWidget);
      await t.pumpWidget(const SizedBox());
    });

    testWidgets('lowering the phone in the 3-2-1 waits for it again', (
      t,
    ) async {
      await open(t);
      await pose(t, 0, 1200);
      expect(h.controller.prep, PrepStage.countdown);
      await pose(t, 80, 800);
      expect(h.controller.prep, PrepStage.position);
      await t.pumpWidget(const SizedBox());
    });

    testWidgets('no motion sensor: a teammate starts and taps', (t) async {
      await open(t);
      await t.pump(const Duration(milliseconds: 1600)); // nothing heard
      await t.pump();
      await t.tap(find.text('Start'));
      for (var i = 0; i < 32; i++) {
        h.clock.advance(const Duration(milliseconds: 100));
        await t.pump(const Duration(milliseconds: 100));
      }
      expect(h.s.phase, Phase.playing);
      await t.tap(find.text('Got it'));
      await t.pump(const Duration(milliseconds: 50));
      await t.tap(find.text('Got it'), warnIfMissed: false); // double tap
      await t.pump(const Duration(milliseconds: 600));
      expect(h.s.turn!.events, hasLength(1));
      await t.pumpWidget(const SizedBox());
    });

    testWidgets('started by hand: pads show, and tilting still works', (
      t,
    ) async {
      await open(t);
      await pose(t, -85, 900); // face down: never counts as raised
      await t.tap(find.text('Not starting? Tap here'));
      await pose(t, -85, 3300);
      expect(h.s.phase, Phase.playing);
      expect(h.s.turn!.events, isEmpty, reason: 'lying there is not a tilt');
      await t.tap(find.text('Got it'));
      await pose(t, -85, 700);
      expect(h.s.turn!.points, 1);
      await pose(t, 0, 700); // picked up after all
      await pose(t, -70, 500);
      expect(h.s.turn!.points, 2);
      await t.pumpWidget(const SizedBox());
    });

    testWidgets('leaving the app holds the clock and hides the term', (
      t,
    ) async {
      await open(t, tap: true);
      h.controller.startTurn();
      await t.pump(const Duration(milliseconds: 100));
      t.binding.handleAppLifecycleStateChanged(AppLifecycleState.inactive);
      t.binding.handleAppLifecycleStateChanged(AppLifecycleState.hidden);
      expect(h.s.turn!.paused, isTrue);
      t.binding.handleAppLifecycleStateChanged(AppLifecycleState.inactive);
      t.binding.handleAppLifecycleStateChanged(AppLifecycleState.resumed);
      await t.pump(const Duration(milliseconds: 100));
      expect(find.text('Paused'), findsOneWidget);
      expect(find.byType(BigTerm), findsNothing);
      await t.tap(find.text('Resume'));
      await t.pump();
      expect(h.controller.prep, PrepStage.position);
      await t.pumpWidget(const SizedBox());
    });
  });
}
