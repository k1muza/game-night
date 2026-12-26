// Head Rush: the phone on a player's forehead, screen facing their team.
//
// One landscape stage covers raising the phone, the 3-2-1 and the turn, so the
// motion sensor is followed without a break. The player can't see any of it:
// for them, sounds and vibration carry the game (see Cue.rush*). Everything
// drawn here is for teammates a few metres away.
import 'dart:async';
import 'dart:math';

import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:flutter/scheduler.dart';
import 'package:flutter/services.dart';

import '../../app.dart';
import '../../model/cards.dart';
import '../../model/game_kind.dart';
import '../../services/fx.dart';
import '../../services/motion.dart';
import '../../session/session.dart';
import '../../session/session_controller.dart';
import '../../session/tilt_detector.dart';
import '../../theme/tokens.dart';
import '../widgets/big_term.dart';
import '../widgets/common.dart';
import '../widgets/glyphs.dart';
import '../widgets/tilt_guide.dart';
import 'sheets.dart';

/// Store flag: answer with buttons a teammate taps, instead of tilting.
const headRushTapFlag = 'headrush.tap';

/// Keeps the screen in landscape and full screen while any is mounted. Screens
/// overlap briefly when they cross-fade, so the count decides, not one screen.
class LandscapeLock extends StatefulWidget {
  const LandscapeLock({super.key, required this.child});
  final Widget child;

  static int _held = 0;
  static int _full = 0;

  /// Hides the system bars. The handover screen asks first, so Android's
  /// one-time "Viewing full screen" tip is out of the way before the clock
  /// runs; left to the stage, it would cover a new player's first term.
  static void enterFullScreen() {
    if (_full++ == 0) {
      SystemChrome.setEnabledSystemUIMode(SystemUiMode.immersiveSticky);
    }
  }

  static void leaveFullScreen() {
    if (--_full == 0) {
      SystemChrome.setEnabledSystemUIMode(SystemUiMode.edgeToEdge);
    }
  }

  static const _both = [
    DeviceOrientation.landscapeLeft,
    DeviceOrientation.landscapeRight,
  ];

  /// Pins the way round the phone is being held, so a nod can't flip the
  /// screen. Android only: there the reading maps to one known orientation.
  /// iOS doesn't rotate for a phone that is merely leaning.
  static void pin(int sign) {
    if (_held == 0 || sign == 0) return;
    SystemChrome.setPreferredOrientations([sign > 0 ? _both[0] : _both[1]]);
  }

  @override
  State<LandscapeLock> createState() => _LandscapeLockState();
}

class _LandscapeLockState extends State<LandscapeLock> {
  @override
  void initState() {
    super.initState();
    LandscapeLock.enterFullScreen();
    if (LandscapeLock._held++ == 0) {
      SystemChrome.setPreferredOrientations(LandscapeLock._both);
    }
  }

  @override
  void dispose() {
    if (--LandscapeLock._held == 0) {
      SystemChrome.setPreferredOrientations(const []);
    }
    LandscapeLock.leaveFullScreen();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => LayoutBuilder(
    builder: (context, box) {
      // Phone browsers can't be locked to landscape: turn the page instead.
      final turn = kIsWeb && box.maxHeight > box.maxWidth && box.maxWidth < 600;
      return turn
          ? RotatedBox(quarterTurns: 1, child: widget.child)
          : widget.child;
    },
  );
}

class HeadRushStage extends StatefulWidget {
  const HeadRushStage({super.key});
  @override
  State<HeadRushStage> createState() => _HeadRushStageState();
}

class _HeadRushStageState extends State<HeadRushStage>
    with SingleTickerProviderStateMixin {
  /// How long the phone must be held up before the 3-2-1 starts, and how long
  /// it must be down to stop it.
  static const _raiseMs = 700;
  static const _lowerMs = 500;

  /// A sensor that has said nothing for this long isn't there.
  static const _silent = Duration(milliseconds: 1500);

  late final AppScope _scope = AppScope.read(context);
  SessionController get _c => _scope.controller;

  final _tilt = TiltDetector();
  StreamSubscription<MotionSample>? _sub;
  late final Ticker _ticker = createTicker(_onTick);
  late final Timer _watchdog;
  Timer? _floodTimer;

  late final bool _tapChosen = _scope.store.flag(headRushTapFlag);
  bool _heard = false; // a reading since the last watchdog check
  bool _noSensor = false;

  /// Started by hand: don't wait for the phone to rise, and show the tap pads
  /// in case tilting isn't being picked up. Tilts still count.
  bool _manual = false;
  int? _raisedSince, _loweredSince;
  int _pinned = 0;
  int _digit = 0;

  /// The answer just given, covering the screen until the phone is back up.
  Outcome? _flood;
  bool _floodHeld = false;

  bool get _tapping => _tapChosen || _noSensor || _manual;

  bool get _tablet => MediaQuery.of(context).size.shortestSide >= 600 || kIsWeb;

  @override
  void initState() {
    super.initState();
    _c.addListener(_onController);
    if (!_tapChosen) {
      try {
        _sub = _scope.motion.samples.listen(
          _onSample,
          onError: (Object _) => _lostSensor(),
          cancelOnError: true,
        );
      } catch (_) {
        _noSensor = true;
      }
    }
    _watchdog = Timer.periodic(_silent, (_) {
      if (_tapChosen) return;
      if (!_heard) _lostSensor();
      _heard = false;
    });
    _syncTicker();
  }

  @override
  void dispose() {
    _c.removeListener(_onController);
    _sub?.cancel();
    _watchdog.cancel();
    _floodTimer?.cancel();
    _ticker.dispose();
    super.dispose();
  }

  void _lostSensor() {
    if (mounted && !_noSensor) setState(() => _noSensor = true);
  }

  void _onController() {
    if (!mounted) return;
    _syncTicker();
    setState(() {});
  }

  void _syncTicker() {
    final counting = _c.prep == PrepStage.countdown;
    if (counting && !_ticker.isActive) {
      _digit = 0;
      _ticker.start();
    } else if (!counting && _ticker.isActive) {
      _ticker.stop();
    }
  }

  void _onTick(Duration _) {
    final digit = (_c.countdownRemainingMs / 1000).ceil();
    if (digit > 0) {
      if (digit != _digit) {
        setState(() => _digit = digit);
        _scope.fx.play(Cue.tick);
        _scope.fx.pulse(1);
      }
      return;
    }
    _tilt.calibrate();
    _flood = null;
    _scope.fx.play(Cue.start);
    _scope.fx.pulse(2);
    _c.tickPrep();
  }

  // --------------------------------------------------------------- movement

  void _onSample(MotionSample s) {
    if (!mounted) return;
    _heard = true;
    if (_noSensor) setState(() => _noSensor = false);
    final tilt = _tilt.add(s);
    final prep = _c.prep;

    if (prep != null) {
      final up = _tilt.raised(anyRotation: _tablet);
      if (up) {
        _loweredSince = null;
        _raisedSince ??= s.ms;
      } else {
        _raisedSince = null;
        _loweredSince ??= s.ms;
      }
      if (!_tablet && defaultTargetPlatform == TargetPlatform.android) {
        final sign = _tilt.landscapeSign;
        if (sign != 0 && sign != _pinned) {
          _pinned = sign;
          LandscapeLock.pin(sign);
        }
      }
      if (prep == PrepStage.position &&
          up &&
          s.ms - _raisedSince! >= _raiseMs) {
        _manual = false;
        _c.beginCountdown();
      } else if (prep == PrepStage.countdown &&
          !_manual &&
          !up &&
          s.ms - _loweredSince! >= _lowerMs) {
        _c.interruptCountdown();
      }
      return;
    }

    if (_floodHeld && _tilt.armed) {
      setState(() {
        _flood = null;
        _floodHeld = false;
      });
    }
    if (tilt != null) {
      _answer(tilt == Tilt.down ? Outcome.correct : Outcome.pass, hold: true);
    }
  }

  /// Records an answer. The colour stays up until the phone is upright again
  /// ([hold], for tilts) or for a moment (for taps), which also swallows a
  /// second tap.
  void _answer(Outcome outcome, {required bool hold}) {
    if (_flood != null) return;
    final t = _c.session?.turn;
    if (t == null) return;
    final before = t.events.length;
    _c.mark(outcome, expectedCardInstanceId: t.cardInstanceId);
    // Refused when time has just run out or the turn is paused.
    if (!mounted || t.events.length != before + 1) return;
    setState(() {
      _flood = outcome;
      _floodHeld = hold;
    });
    _floodTimer?.cancel();
    if (!hold) {
      _floodTimer = Timer(const Duration(milliseconds: 380), () {
        if (mounted) setState(() => _flood = null);
      });
    }
  }

  void _startByHand() {
    _scope.fx.unlock();
    _manual = true;
    _c.beginCountdown();
  }

  // ----------------------------------------------------------------- build

  @override
  Widget build(BuildContext context) {
    final s = _c.session;
    if (s == null) return const SizedBox.shrink();
    final prep = _c.prep;
    final Widget child;
    if (prep == PrepStage.position) {
      child = _Position(
        key: const ValueKey('position'),
        team: s.activeTeam,
        resuming: s.phase == Phase.playing,
        tapping: _tapping,
        onStart: _startByHand,
        onCancel: _c.cancelPrep,
      );
    } else if (prep == PrepStage.countdown) {
      child = _CountdownDigit(
        key: const ValueKey('countdown'),
        digit: max(1, _digit == 0 ? 3 : _digit),
      );
    } else if (s.phase != Phase.playing || s.turn == null) {
      // One frame between phases while the shell swaps screens.
      child = const ColoredBox(color: Gn.table, child: SizedBox.expand());
    } else if (s.turn!.paused) {
      child = _Paused(
        key: const ValueKey('paused'),
        remainingMs: _c.remainingMs(),
        onResume: _c.beginPrep,
      );
    } else {
      child = TurnClock(
        key: const ValueKey('play'),
        builder: (context, rem, total) => _Play(
          session: s,
          card: _c.library.headrush[s.turn!.cardId],
          remainingMs: rem,
          totalMs: total,
          flood: _flood,
          tapping: _tapping,
          onAnswer: _tapping && _flood == null
              ? (o) => _answer(o, hold: false)
              : null,
          onPause: () => _c.pause(expectedTurnId: s.turn?.turnId),
        ),
      );
    }
    return LandscapeLock(child: child);
  }
}

/// Equal insets left and right of the camera cut-out, so big type is centred
/// on the glass whichever way round the phone is held.
EdgeInsets _stageInsets(BuildContext context, {double gutter = 20}) {
  final p = MediaQuery.of(context).viewPadding;
  final side = max(max(p.left, p.right), gutter);
  return EdgeInsets.fromLTRB(side, max(p.top, 12), side, max(p.bottom, 12));
}

class _Position extends StatelessWidget {
  const _Position({
    super.key,
    required this.team,
    required this.resuming,
    required this.tapping,
    required this.onStart,
    required this.onCancel,
  });
  final Team team;
  final bool resuming;
  final bool tapping;
  final VoidCallback onStart;
  final VoidCallback onCancel;

  @override
  Widget build(BuildContext context) {
    final pal = GameKind.headrush.palette;
    final st = teamStyles[team.paletteIndex];
    return Container(
      color: pal.soft,
      padding: _stageInsets(context),
      child: Row(
        children: [
          Expanded(
            flex: 11,
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Row(
                  children: [
                    IconSquare(
                      icon: Icons.close_rounded,
                      label: resuming ? 'Back to pause' : 'Not ready yet',
                      onTap: onCancel,
                    ),
                    const SizedBox(width: 12),
                    TeamMark(team.paletteIndex, size: 18),
                    const SizedBox(width: 8),
                    Flexible(
                      child: Text(
                        team.name,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: Gn.uiStyle(
                          17,
                          color: st.color,
                          weight: FontWeight.w800,
                        ),
                      ),
                    ),
                  ],
                ),
                Expanded(
                  child: Center(
                    child: FittedBox(
                      fit: BoxFit.scaleDown,
                      alignment: Alignment.centerLeft,
                      child: Column(
                        mainAxisSize: MainAxisSize.min,
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text('Phone up!', style: Gn.displayStyle(60)),
                          const SizedBox(height: 8),
                          SizedBox(
                            width: 340,
                            child: Text(
                              tapping
                                  ? 'Hold it to your forehead, screen facing your team. A teammate taps Start.'
                                  : 'Hold it to your forehead, screen facing your team. It starts by itself.',
                              style: Gn.uiStyle(
                                18,
                                color: Gn.text1,
                                height: 1.35,
                              ),
                            ),
                          ),
                        ],
                      ),
                    ),
                  ),
                ),
                if (tapping)
                  ConstrainedBox(
                    constraints: const BoxConstraints(maxWidth: 340),
                    child: GnButton(
                      label: 'Start',
                      icon: Icons.play_arrow_rounded,
                      color: pal.accent,
                      lip: pal.deep,
                      onPressed: onStart,
                    ),
                  )
                else
                  TextButton(
                    onPressed: onStart,
                    style: TextButton.styleFrom(
                      padding: EdgeInsets.zero,
                      minimumSize: const Size(48, 48),
                    ),
                    child: Text(
                      'Not starting? Tap here',
                      style: Gn.uiStyle(
                        15,
                        color: Gn.text2,
                        weight: FontWeight.w700,
                      ),
                    ),
                  ),
              ],
            ),
          ),
          const SizedBox(width: 20),
          Expanded(
            flex: 10,
            child: Center(
              child: tapping
                  ? const _TapGuide()
                  : LayoutBuilder(
                      builder: (context, box) =>
                          TiltGuide(height: min(box.maxHeight, 250)),
                    ),
            ),
          ),
        ],
      ),
    );
  }
}

class _TapGuide extends StatelessWidget {
  const _TapGuide();
  @override
  Widget build(BuildContext context) => Container(
    padding: const EdgeInsets.all(20),
    decoration: BoxDecoration(
      color: Gn.surface1,
      borderRadius: BorderRadius.circular(Gn.rXl),
    ),
    child: Column(
      mainAxisSize: MainAxisSize.min,
      children: [
        const Icon(Icons.touch_app_rounded, size: 44, color: Gn.text1),
        const SizedBox(height: 10),
        Text(
          'A teammate taps the answers',
          textAlign: TextAlign.center,
          style: Gn.displayStyle(22, spacing: 0),
        ),
        const SizedBox(height: 6),
        Text(
          'Right side for “Got it”, left side for “Skip”.',
          textAlign: TextAlign.center,
          style: Gn.uiStyle(15, color: Gn.text2, height: 1.35),
        ),
      ],
    ),
  );
}

class _CountdownDigit extends StatelessWidget {
  const _CountdownDigit({super.key, required this.digit});
  final int digit;

  @override
  Widget build(BuildContext context) {
    final reduce = MediaQuery.of(context).disableAnimations;
    return Container(
      color: GameKind.headrush.palette.accent,
      alignment: Alignment.center,
      child: Semantics(
        liveRegion: true,
        label: 'Starting in $digit',
        excludeSemantics: true,
        child: LayoutBuilder(
          builder: (context, box) => TweenAnimationBuilder<double>(
            key: ValueKey(digit),
            tween: Tween(begin: reduce ? 1 : 1.35, end: 1),
            duration: Gn.base,
            curve: Gn.easeOut,
            builder: (_, v, child) => Transform.scale(scale: v, child: child),
            child: Text(
              '$digit',
              textScaler: TextScaler.noScaling,
              style: Gn.displayStyle(
                box.maxHeight * 0.86,
                color: Gn.ink,
                height: 1,
              ),
            ),
          ),
        ),
      ),
    );
  }
}

class _Play extends StatelessWidget {
  const _Play({
    required this.session,
    required this.card,
    required this.remainingMs,
    required this.totalMs,
    required this.flood,
    required this.tapping,
    required this.onAnswer,
    required this.onPause,
  });
  final Session session;
  final HeadRushCard? card;
  final int remainingMs, totalMs;
  final Outcome? flood;
  final bool tapping;
  final void Function(Outcome)? onAnswer;
  final VoidCallback onPause;

  @override
  Widget build(BuildContext context) {
    final secs = (remainingMs / 1000).ceil();
    final last = secs <= 5;
    final got = session.turn!.count(Outcome.correct);
    final reduce = MediaQuery.of(context).disableAnimations;
    final h = MediaQuery.of(context).size.shortestSide;
    // The strip along the top scales with the screen, within reason.
    final strip = (h * 0.15).clamp(48.0, 84.0);
    final note = card?.note;
    final clockColor = last ? Gn.violationDeep : Gn.ink;

    return Stack(
      fit: StackFit.expand,
      children: [
        // The whole phone is one card from the Game Night table: near-black on
        // cream, about 17:1, readable across a dim room.
        ColoredBox(
          color: Gn.card,
          child: Padding(
            padding: _stageInsets(context).copyWith(bottom: 0),
            child: Column(
              children: [
                SizedBox(
                  height: strip,
                  child: Row(
                    children: [
                      Expanded(
                        child: Align(
                          alignment: Alignment.centerLeft,
                          child: Semantics(
                            label: '$got got',
                            excludeSemantics: true,
                            child: Row(
                              mainAxisSize: MainAxisSize.min,
                              children: [
                                TeamMark(
                                  session.activeTeam.paletteIndex,
                                  size: strip * 0.5,
                                  stroke: Gn.ink,
                                ),
                                SizedBox(width: strip * 0.2),
                                Text(
                                  '$got',
                                  textScaler: TextScaler.noScaling,
                                  style: Gn.displayStyle(
                                    strip * 0.8,
                                    color: Gn.ink,
                                    height: 1,
                                    spacing: 0,
                                  ),
                                ),
                              ],
                            ),
                          ),
                        ),
                      ),
                      _HoldToPause(onPause: onPause, onTap: tapping),
                      Expanded(
                        child: Align(
                          alignment: Alignment.centerRight,
                          child: Semantics(
                            liveRegion: last,
                            label: '$secs seconds left',
                            excludeSemantics: true,
                            child: Text(
                              '$secs',
                              textScaler: TextScaler.noScaling,
                              style:
                                  Gn.displayStyle(
                                    strip * (last ? 1.0 : 0.8),
                                    color: clockColor,
                                    height: 1,
                                    spacing: 0,
                                  ).copyWith(
                                    fontFeatures: const [
                                      FontFeature.tabularFigures(),
                                    ],
                                  ),
                            ),
                          ),
                        ),
                      ),
                    ],
                  ),
                ),
                Expanded(
                  child: card == null
                      ? const SizedBox.shrink()
                      // A screen reader would say the answer out loud to the
                      // player, so it only hears that a term is showing.
                      : Semantics(
                          label: 'A term is showing to your team',
                          excludeSemantics: true,
                          child: TweenAnimationBuilder<double>(
                            key: ValueKey(card!.id),
                            tween: Tween(begin: reduce ? 1 : 0.94, end: 1),
                            duration: Gn.quick,
                            curve: Gn.easeOut,
                            builder: (_, v, child) =>
                                Transform.scale(scale: v, child: child),
                            child: Column(
                              children: [
                                Expanded(child: BigTerm(card!.headline)),
                                if (note != null)
                                  Text(
                                    note,
                                    maxLines: 1,
                                    overflow: TextOverflow.ellipsis,
                                    textScaler: TextScaler.noScaling,
                                    style: Gn.uiStyle(
                                      strip * 0.42,
                                      color: Gn.onCardMuted,
                                      weight: FontWeight.w800,
                                    ),
                                  ),
                              ],
                            ),
                          ),
                        ),
                ),
                if (tapping) ...[
                  const SizedBox(height: 12),
                  SizedBox(
                    height: (h * 0.24).clamp(76.0, 130.0),
                    child: Row(
                      crossAxisAlignment: CrossAxisAlignment.stretch,
                      children: [
                        _pad(Outcome.pass, 2),
                        const SizedBox(width: 12),
                        _pad(Outcome.correct, 3),
                      ],
                    ),
                  ),
                  const SizedBox(height: 8),
                ],
                _TimeBar(
                  fraction: totalMs == 0 ? 0 : remainingMs / totalMs,
                  last: last,
                  height: (h * 0.045).clamp(14.0, 26.0),
                ),
              ],
            ),
          ),
        ),
        IgnorePointer(
          child: AnimatedSwitcher(
            // Edge to edge: the next term is already dealt underneath.
            layoutBuilder: (current, previous) =>
                Stack(fit: StackFit.expand, children: [...previous, ?current]),
            duration: Duration.zero, // the answer shows at once...
            reverseDuration: reduce
                ? Duration.zero
                : const Duration(milliseconds: 140), // ...and fades out
            child: flood == null
                ? const SizedBox.shrink()
                : _Flood(key: ValueKey(flood), outcome: flood!, got: got),
          ),
        ),
      ],
    );
  }

  Widget _pad(Outcome o, int flex) {
    final got = o == Outcome.correct;
    return Expanded(
      flex: flex,
      child: Semantics(
        button: true,
        label: got ? 'Got it' : 'Skip',
        excludeSemantics: true,
        onTap: onAnswer == null ? null : () => onAnswer!(o),
        child: GestureDetector(
          behavior: HitTestBehavior.opaque,
          onTapDown: onAnswer == null ? null : (_) => onAnswer!(o),
          child: Container(
            decoration: BoxDecoration(
              color: got ? Rush.got : Rush.skip,
              borderRadius: BorderRadius.circular(Gn.rXl),
            ),
            alignment: Alignment.center,
            padding: const EdgeInsets.symmetric(horizontal: 12),
            child: FittedBox(
              child: Row(
                children: [
                  Icon(
                    got
                        ? Icons.check_rounded
                        : Icons.keyboard_double_arrow_right_rounded,
                    size: 36,
                    color: Gn.ink,
                  ),
                  const SizedBox(width: 6),
                  Text(
                    got ? 'Got it' : 'Skip',
                    style: Gn.displayStyle(30, color: Gn.ink, spacing: 0),
                  ),
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }
}

class _TimeBar extends StatelessWidget {
  const _TimeBar({
    required this.fraction,
    required this.last,
    required this.height,
  });
  final double fraction;
  final bool last;
  final double height;

  @override
  Widget build(BuildContext context) => Padding(
    padding: EdgeInsets.only(bottom: height * 0.6, top: 4),
    child: Container(
      height: height,
      decoration: BoxDecoration(
        color: Gn.cardPressed,
        borderRadius: BorderRadius.circular(999),
      ),
      // Drains towards the middle, so it reads the same from any seat.
      alignment: Alignment.center,
      child: FractionallySizedBox(
        widthFactor: fraction.clamp(0.02, 1.0),
        child: DecoratedBox(
          decoration: BoxDecoration(
            color: last ? Gn.violationDeep : GameKind.headrush.palette.deep,
            borderRadius: BorderRadius.circular(999),
          ),
          child: const SizedBox.expand(),
        ),
      ),
    ),
  );
}

/// Fills the screen the moment an answer counts. Colour, icon and word all
/// say the same thing.
class _Flood extends StatelessWidget {
  const _Flood({super.key, required this.outcome, required this.got});
  final Outcome outcome;
  final int got;

  @override
  Widget build(BuildContext context) {
    final correct = outcome == Outcome.correct;
    return Container(
      color: correct ? Rush.got : Rush.skip,
      padding: _stageInsets(context, gutter: 32),
      child: Semantics(
        liveRegion: true,
        label: correct ? 'Got it. $got so far' : 'Skipped',
        excludeSemantics: true,
        child: FittedBox(
          child: Row(
            children: [
              Icon(
                correct
                    ? Icons.check_circle_rounded
                    : Icons.keyboard_double_arrow_right_rounded,
                size: 190,
                color: Gn.ink,
              ),
              const SizedBox(width: 18),
              Text(
                correct ? 'Got it!' : 'Skip',
                textScaler: TextScaler.noScaling,
                style: Gn.displayStyle(170, color: Gn.ink, height: 1),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

/// Fingers rest near the edges of a phone held to a forehead, so pausing takes
/// a short hold. With tap controls the phone is in view, and a tap is enough.
class _HoldToPause extends StatefulWidget {
  const _HoldToPause({required this.onPause, required this.onTap});
  final VoidCallback onPause;
  final bool onTap;

  @override
  State<_HoldToPause> createState() => _HoldToPauseState();
}

class _HoldToPauseState extends State<_HoldToPause>
    with SingleTickerProviderStateMixin {
  late final _hold =
      AnimationController(
        vsync: this,
        duration: const Duration(milliseconds: 450),
      )..addStatusListener((s) {
        if (s == AnimationStatus.completed) widget.onPause();
      });
  bool _hint = false;
  Timer? _hintTimer;

  @override
  void dispose() {
    _hintTimer?.cancel();
    _hold.dispose();
    super.dispose();
  }

  void _release() {
    if (_hold.isCompleted) return;
    _hold.reverse();
    setState(() => _hint = true);
    _hintTimer?.cancel();
    _hintTimer = Timer(const Duration(milliseconds: 1400), () {
      if (mounted) setState(() => _hint = false);
    });
  }

  @override
  Widget build(BuildContext context) => Semantics(
    button: true,
    label: 'Pause',
    excludeSemantics: true,
    onTap: widget.onPause,
    child: GestureDetector(
      behavior: HitTestBehavior.opaque,
      onTap: widget.onTap ? widget.onPause : null,
      onTapDown: widget.onTap ? null : (_) => _hold.forward(),
      onTapUp: widget.onTap ? null : (_) => _release(),
      onTapCancel: widget.onTap ? null : _release,
      child: AnimatedBuilder(
        animation: _hold,
        builder: (_, _) => Container(
          height: 44,
          padding: const EdgeInsets.symmetric(horizontal: 14),
          decoration: BoxDecoration(
            color: Color.lerp(Gn.cardRow, Gn.cardLip, _hold.value),
            borderRadius: BorderRadius.circular(999),
          ),
          child: Row(
            mainAxisSize: MainAxisSize.min,
            children: [
              const Icon(Icons.pause_rounded, color: Gn.onCardMuted, size: 24),
              if (_hint) ...[
                const SizedBox(width: 6),
                Text(
                  'Hold to pause',
                  textScaler: TextScaler.noScaling,
                  style: Gn.uiStyle(
                    14,
                    color: Gn.onCardMuted,
                    weight: FontWeight.w800,
                  ),
                ),
              ],
            ],
          ),
        ),
      ),
    ),
  );
}

class _Paused extends StatelessWidget {
  const _Paused({super.key, required this.remainingMs, required this.onResume});
  final int remainingMs;
  final VoidCallback onResume;

  @override
  Widget build(BuildContext context) {
    final scope = AppScope.of(context);
    final c = scope.controller;
    final turnId = c.session?.turn?.turnId;
    final secs = (remainingMs / 1000).ceil();
    return Container(
      color: Gn.sheet, // opaque: the term must not show through
      padding: _stageInsets(context, gutter: 28),
      child: Row(
        children: [
          Expanded(
            child: FittedBox(
              fit: BoxFit.scaleDown,
              alignment: Alignment.centerLeft,
              child: Column(
                mainAxisSize: MainAxisSize.min,
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text('Paused', style: Gn.displayStyle(56)),
                  const SizedBox(height: 6),
                  SizedBox(
                    width: 300,
                    child: Text(
                      '$secs seconds left. The term is hidden, and you get a 3-2-1 before the clock restarts.',
                      style: Gn.uiStyle(17, color: Gn.text2, height: 1.35),
                    ),
                  ),
                ],
              ),
            ),
          ),
          const SizedBox(width: 24),
          Expanded(
            child: Center(
              child: SingleChildScrollView(
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    GnButton(
                      label: 'Resume',
                      icon: Icons.play_arrow_rounded,
                      color: GameKind.headrush.palette.accent,
                      lip: GameKind.headrush.palette.deep,
                      onPressed: onResume,
                    ),
                    const SizedBox(height: 10),
                    GnButton(
                      label: 'End this turn now',
                      outline: true,
                      foreground: Gn.text1,
                      height: 52,
                      onPressed: () async {
                        if (await confirm(
                          context,
                          title: 'End this turn?',
                          body:
                              'Points scored so far count. The remaining time is lost.',
                          yes: 'End turn',
                        )) {
                          c.finishTurn(expectedTurnId: turnId);
                        }
                      },
                    ),
                    TextButton(
                      onPressed: scope.nav.home,
                      child: Text(
                        'Home (game saved)',
                        style: Gn.uiStyle(15, color: Gn.text2),
                      ),
                    ),
                  ],
                ),
              ),
            ),
          ),
        ],
      ),
    );
  }
}

/// The buzzer. Still landscape: the phone is on its way down from a forehead
/// and the team is the first to see it.
class HeadRushTimeUp extends StatelessWidget {
  const HeadRushTimeUp({
    super.key,
    required this.session,
    required this.onNext,
  });
  final Session session;
  final VoidCallback? onNext;

  @override
  Widget build(BuildContext context) {
    final rec = session.history.last;
    final got = rec.count(Outcome.correct);
    final team = session.teams[rec.team];
    return LandscapeLock(
      child: Container(
        color: GameKind.headrush.palette.accent,
        padding: _stageInsets(context, gutter: 32),
        child: Row(
          children: [
            Expanded(
              flex: 5,
              child: Semantics(
                liveRegion: true,
                label: 'Time! ${team.name} got $got',
                excludeSemantics: true,
                child: FittedBox(
                  child: Column(
                    children: [
                      Text(
                        '$got',
                        textScaler: TextScaler.noScaling,
                        style: Gn.displayStyle(200, color: Gn.ink, height: 0.9),
                      ),
                      Text(
                        'got it',
                        textScaler: TextScaler.noScaling,
                        style: Gn.displayStyle(44, color: Gn.ink, spacing: 0),
                      ),
                    ],
                  ),
                ),
              ),
            ),
            const SizedBox(width: 24),
            Expanded(
              flex: 6,
              child: Column(
                mainAxisAlignment: MainAxisAlignment.center,
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  Flexible(
                    child: FittedBox(
                      fit: BoxFit.scaleDown,
                      alignment: Alignment.centerLeft,
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text(
                            'Time!',
                            style: Gn.displayStyle(
                              96,
                              color: Gn.ink,
                              height: 1,
                            ),
                          ),
                          const SizedBox(height: 4),
                          Row(
                            children: [
                              TeamMark(
                                team.paletteIndex,
                                size: 22,
                                stroke: Gn.ink,
                              ),
                              const SizedBox(width: 8),
                              Text(
                                '${team.name}, phone down.',
                                style: Gn.uiStyle(
                                  20,
                                  color: Gn.ink,
                                  weight: FontWeight.w800,
                                ),
                              ),
                            ],
                          ),
                        ],
                      ),
                    ),
                  ),
                  const SizedBox(height: 18),
                  GnButton(
                    label: 'See the words',
                    icon: Icons.chevron_right_rounded,
                    color: Gn.ink,
                    lip: Colors.black.withValues(alpha: 0.35),
                    foreground: Gn.text1,
                    onPressed: onNext,
                  ),
                ],
              ),
            ),
          ],
        ),
      ),
    );
  }
}
