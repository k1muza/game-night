import 'dart:math';

import 'package:flutter/foundation.dart';

import '../model/cards.dart';
import '../model/game_kind.dart';
import 'deck_planner.dart';
import 'session.dart';
import 'store.dart';

typedef NowMs = int Function();

int systemNow() => DateTime.now().millisecondsSinceEpoch;

/// Head Rush: what the phone waits for before the clock starts (or restarts
/// after a pause).
enum PrepStage {
  /// Waiting for the phone to be held up to the player's forehead.
  position,

  /// 3-2-1.
  countdown,
}

/// Owns the single local game session: team rotation, rounds, decks, the turn
/// clock and scoring. UI code calls these methods; every method validates the
/// current phase, so invalid transitions and duplicate scoring are impossible.
///
/// The clock is an absolute deadline (epoch ms), never a decrementing counter:
/// refreshing or backgrounding the browser can't add time, and every scoring
/// action first checks whether the deadline has already passed.
class SessionController extends ChangeNotifier {
  SessionController({
    required this.library,
    required this.store,
    NowMs? now,
    Random? random,
  }) : now = now ?? systemNow,
       _random = random ?? Random();

  final ContentLibrary library;
  final SessionStore store;
  final NowMs now;
  final Random _random;

  Session? _session;
  Session? get session => _session;
  bool _refereeReady = false;
  bool _refereeCorrectionPending = false;

  bool get refereeReady => _refereeReady;

  /// The networking service enables referee control only after a valid snapshot
  /// has been acknowledged by the paired device.
  void setRefereeConnectionReady(bool ready) {
    final next =
        ready &&
        _session?.config.mode == PlayMode.referee &&
        _session?.phase != Phase.gameResults;
    if (_refereeReady == next) return;
    _refereeReady = next;
    notifyListeners();
  }

  bool get refereeCorrectionPending => _refereeCorrectionPending;

  void setRefereeCorrectionPending(bool pending) {
    final next =
        pending &&
        _session?.config.mode == PlayMode.referee &&
        _session?.phase == Phase.turnReview;
    if (_refereeCorrectionPending == next) return;
    _refereeCorrectionPending = next;
    notifyListeners();
  }

  /// Explicitly resolves or acknowledges a pending referee correction request
  /// so the host can confirm the turn result.
  void resolveRefereeCorrection() {
    if (!_refereeCorrectionPending) return;
    _refereeCorrectionPending = false;
    notifyListeners();
  }

  // ---------------------------------------------------------- Head Rush prep

  static const prepCountdownMs = 3000;

  PrepStage? _prep;
  int? _countdownEndsMs;

  /// Head Rush only: the phone is being raised, or the 3-2-1 is running. Kept
  /// here rather than in the screen so TVs can show the same countdown. Not
  /// saved: after a restart the player simply gets ready again.
  PrepStage? get prep => _prep;
  int? get countdownEndsMs => _countdownEndsMs;

  int get countdownRemainingMs =>
      _countdownEndsMs == null ? 0 : max(0, _countdownEndsMs! - now());

  /// Asks the player to raise the phone, before a turn or after a pause.
  bool beginPrep() {
    final s = _session;
    if (s == null || s.game != GameKind.headrush) return false;
    final before = s.phase == Phase.ready && canStartTurn;
    final paused = s.phase == Phase.playing && s.turn?.paused == true;
    if (!before && !paused) return false;
    _prep = PrepStage.position;
    _countdownEndsMs = null;
    notifyListeners();
    return true;
  }

  void beginCountdown() {
    if (_prep != PrepStage.position) return;
    _prep = PrepStage.countdown;
    _countdownEndsMs = now() + prepCountdownMs;
    notifyListeners();
  }

  /// The phone came down during the 3-2-1: wait for it again, so the first
  /// term can't appear in front of the player.
  void interruptCountdown() {
    if (_prep != PrepStage.countdown) return;
    _prep = PrepStage.position;
    _countdownEndsMs = null;
    notifyListeners();
  }

  void cancelPrep() {
    if (_prep == null) return;
    _clearPrep();
    notifyListeners();
  }

  void _clearPrep() {
    _prep = null;
    _countdownEndsMs = null;
  }

  /// Starts or resumes the turn once the 3-2-1 is over. Safe to call every
  /// frame.
  void tickPrep() {
    if (_prep != PrepStage.countdown || countdownRemainingMs > 0) return;
    _clearPrep();
    if (_session?.phase == Phase.ready) {
      startTurn();
    } else {
      resume();
    }
  }

  /// Number of milliseconds input stays locked after a turn ends, so late taps
  /// from the clue-giver aren't mistaken for anything else.
  static const lateTapGuardMs = 900;

  // ---------------------------------------------------------------- lifecycle

  /// Restores an unfinished session (e.g. after a refresh). An expired clock is
  /// settled immediately; no extra time is granted.
  void restore() {
    _refereeReady = false;
    _refereeCorrectionPending = false;
    _clearPrep();
    _session = store.loadSession();
    var needsCommit = false;
    for (final game in GameKind.values) {
      _reconcilePersistentDeck(game);
    }
    if (_session != null) {
      if (!_cardsExist(_session!) || !_contentMatches(_session!)) {
        _session = null;
        store.saveSession(null);
      } else {
        _sanitizeSessionCards(_session!);
        final turn = _session!.turn;
        if (turn != null) {
          if (turn.turnId == null) {
            turn.turnId = _newId();
            needsCommit = true;
          }
          if (turn.cardId != null && turn.cardInstanceId == null) {
            turn.cardInstanceId = _newId();
            needsCommit = true;
          }
          if (_session!.config.mode == PlayMode.referee &&
              _session!.phase == Phase.playing &&
              turn.deadlineMs != null) {
            turn.pausedRemainingMs = max(0, turn.deadlineMs! - now());
            turn.deadlineMs = null;
            needsCommit = true;
          }
        }
      }
    }
    if (needsCommit) _commit();
    tick();
    notifyListeners();
  }

  void _reconcilePersistentDeck(GameKind game) {
    final canonical = library.ids(game);
    final seen = store.seen(game);
    final existing = store.loadDeck(game);
    final reconciled = existing.isEmpty
        ? DeckPlanner.initialise(library, game, _random, seen)
        : DeckPlanner.reconcile(existing, canonical, _random);
    store.saveDeck(game, reconciled);
  }

  void _syncSessionQueue(Session s) {
    s.queues
      ..clear()
      ..addAll({'main': store.loadDeck(s.game)});
  }

  void _sanitizeSessionCards(Session s) {
    final known = library.ids(s.game).toSet();
    s.used.removeWhere((id) => !known.contains(id));
    s.queues
      ..clear()
      ..addAll({
        'main': store
            .loadDeck(s.game)
            .where((id) => known.contains(id))
            .toList(),
      });
    final t = s.turn;
    if (t != null) {
      if (t.cardId != null && !known.contains(t.cardId)) t.cardId = null;
      t.events.removeWhere((event) => !known.contains(event.cardId));
    }
    s.history.removeWhere(
      (record) => record.events.every((event) => !known.contains(event.cardId)),
    );
    for (final record in s.history) {
      record.events.removeWhere((event) => !known.contains(event.cardId));
    }
  }

  bool _contentMatches(Session s) {
    final fingerprints = s.contentFingerprints;
    if (fingerprints == null) return true;
    final games = library.manifest?['games'] as Map<String, dynamic>?;
    if (games == null) return fingerprints.isEmpty;
    final runtimeName = s.game.name;
    final current = games[runtimeName] as Map<String, dynamic>?;
    return current != null &&
        fingerprints[runtimeName] == current['runtimeFingerprint'];
  }

  Map<String, String> _currentFingerprints() {
    final games = library.manifest?['games'] as Map<String, dynamic>? ?? {};
    return {
      for (final e in games.entries)
        if (e.value is Map && e.value['runtimeFingerprint'] is String)
          e.key: e.value['runtimeFingerprint'] as String,
    };
  }

  bool _cardsExist(Session s) {
    final known = library.ids(s.game).toSet();
    final t = s.turn;
    final ids = <String>[
      ...s.queues.values.expand((q) => q),
      ...s.used,
      ...s.history.expand((h) => h.events.map((e) => e.cardId)),
      if (t?.cardId != null) t!.cardId!,
      ...?t?.events.map((e) => e.cardId),
    ];
    return ids.every(known.contains);
  }

  bool get hasUnfinished =>
      _session != null && _session!.phase != Phase.gameResults;

  void newSession(GameConfig config, List<Team> teams) {
    assert(teams.length >= 2 && teams.length <= 6);
    _refereeReady = false;
    _refereeCorrectionPending = false;
    _clearPrep();
    final seed = _random.nextInt(1 << 31);
    _reconcilePersistentDeck(config.game);
    _session = Session(
      config: config,
      teams: teams,
      queues: {'main': store.loadDeck(config.game)},
      seed: seed,
      createdAt: now(),
      contentFingerprints: _currentFingerprints(),
    );
    _commit();
  }

  /// Same teams and settings, scores reset, fresh cards.
  void rematch() {
    final s = _session;
    if (s == null) return;
    newSession(s.config, [
      for (final t in s.teams) Team(t.name, t.paletteIndex),
    ]);
  }

  void discard() {
    _refereeReady = false;
    _refereeCorrectionPending = false;
    _clearPrep();
    _session = null;
    store.saveSession(null);
    notifyListeners();
  }

  /// Stops remote control while preserving all local session progress.
  void switchToClassic() {
    final s = _session;
    if (s == null || s.config.mode == PlayMode.classic) return;
    _refereeReady = false;
    _refereeCorrectionPending = false;
    if (s.phase == Phase.turnReview) confirmReview();
    s.config = GameConfig(
      game: s.config.game,
      rounds: s.config.rounds,
      seconds: s.config.seconds,
      questionsPerTurn: s.config.questionsPerTurn,
      difficulty: s.config.difficulty,
      mode: PlayMode.classic,
      questStops: s.config.questStops ?? s.config.journeyStops,
      categories: s.config.categories,
    );
    _commit();
  }

  /// Teams have had unequal numbers of turns (the game stopped mid-round).
  bool get unequalTurns {
    final s = _session;
    if (s == null) return false;
    final counts = List.filled(s.teams.length, 0);
    for (final h in s.history) {
      counts[h.team]++;
    }
    return counts.toSet().length > 1;
  }

  /// Ends the game now and shows standings. A game with no turns played is
  /// simply discarded.
  void endGame() {
    final s = _session;
    if (s == null || s.phase == Phase.gameResults) return;
    _refereeCorrectionPending = false;
    _clearPrep();
    if (s.phase == Phase.playing) _endTurn(EndReason.finished);
    if (s.phase == Phase.turnReview) confirmReview();
    if (s.history.isEmpty) {
      discard();
      return;
    }
    s.endedEarly = s.history.length < s.totalTurns;
    s.turn = null;
    s.phase = Phase.gameResults;
    _commit();
  }

  // -------------------------------------------------------------------- turns

  /// Cards still available to deal without repeating.
  int get remainingCards => _session == null
      ? 0
      : store
            .loadDeck(_session!.game)
            .where((id) => !_session!.used.contains(id))
            .length;

  bool get canStartTurn {
    final s = _session;
    if (s == null ||
        s.phase != Phase.ready ||
        (s.config.mode == PlayMode.referee && !_refereeReady)) {
      return false;
    }
    final q = store.loadDeck(s.game);
    if (s.game == GameKind.trivia) {
      final slots = DeckPlanner.triviaSlots(
        s.config.questionsPerTurn,
        s.round,
        s.config.difficulty,
      );
      final selected = <String>{};
      for (final slot in slots) {
        final id = _firstEligibleTrivia(q, slot, selected);
        if (id == null) return false;
        selected.add(id);
      }
      return true;
    }
    return q.any(
      // Head Rush reuses its oldest cards when a small category runs out.
      (id) =>
          (s.game == GameKind.headrush || !s.used.contains(id)) &&
          _inMix(s, id),
    );
  }

  /// Whether a card belongs to the difficulty and categories chosen in setup.
  bool _inMix(Session s, String id) {
    final d = s.config.difficulty;
    if (s.game == GameKind.sprint) return true;
    if (d != null && library.difficultyOf(s.game, id) != d) return false;
    final cats = s.config.categories;
    return cats == null ||
        s.game != GameKind.headrush ||
        cats.contains(library.headrush[id]!.category);
  }

  String? _firstEligibleTrivia(
    List<String> queue,
    Difficulty slot,
    Set<String> excluded,
  ) {
    final used = _session?.used ?? const <String>{};
    final difficulties = _session?.config.difficulty == null
        ? DeckPlanner.nearest(slot)
        : [slot];
    for (final difficulty in difficulties) {
      for (final id in queue) {
        if (!used.contains(id) &&
            !excluded.contains(id) &&
            library.trivia[id]!.difficulty == difficulty) {
          return id;
        }
      }
    }
    return null;
  }

  /// Starts the clock. Only valid from [Phase.ready] — the timer never runs
  /// during handover.
  bool startTurn() {
    final s = _session;
    if (s == null || s.phase != Phase.ready || !canStartTurn) return false;
    _clearPrep();
    final t = Turn(turnId: _newId());
    _lastMarkMs = null;
    s.turn = t;
    s.phase = Phase.playing;
    if (s.game == GameKind.trivia) {
      t.slots.addAll(
        DeckPlanner.triviaSlots(
          s.config.questionsPerTurn,
          s.round,
          s.config.difficulty,
        ),
      );
      _presentQuestion();
    } else {
      t.cardId = _draw();
      t.cardInstanceId = _newId();
      t.deadlineMs = now() + s.config.effectiveSeconds * 1000;
    }
    _commit();
    return true;
  }

  /// Remaining clock time for the current turn / question.
  int remainingMs() {
    final t = _session?.turn;
    if (t == null || _session!.phase != Phase.playing) return 0;
    if (t.pausedRemainingMs != null) return t.pausedRemainingMs!;
    if (t.deadlineMs == null) return 0;
    return max(0, t.deadlineMs! - now());
  }

  int get durationMs => (_session?.config.effectiveSeconds ?? 0) * 1000;

  /// Settles the clock. Safe to call repeatedly (e.g. every animation frame):
  /// expiry is processed exactly once because it changes the phase/reveal state.
  void tick() {
    final s = _session;
    final t = s?.turn;
    if (s == null || t == null || s.phase != Phase.playing) return;
    if (t.deadlineMs == null || now() < t.deadlineMs!) return;
    if (s.game == GameKind.trivia) {
      if (!t.revealed) _reveal(timeout: true);
    } else {
      _endTurn(EndReason.time);
    }
  }

  /// True when the clock is running and accepting scoring actions.
  bool get _live {
    tick();
    final s = _session;
    final t = s?.turn;
    return s != null &&
        s.phase == Phase.playing &&
        t != null &&
        !t.paused &&
        t.deadlineMs != null;
  }

  void pause({String? expectedTurnId}) {
    final t = _session?.turn;
    if (!_live ||
        t == null ||
        (expectedTurnId != null && t.turnId != expectedTurnId)) {
      return;
    }
    t.pausedRemainingMs = max(0, t.deadlineMs! - now());
    t.deadlineMs = null;
    _commit();
  }

  void resume({String? expectedTurnId}) {
    final s = _session;
    final t = s?.turn;
    if (s == null ||
        t == null ||
        s.phase != Phase.playing ||
        t.pausedRemainingMs == null ||
        (expectedTurnId != null && t.turnId != expectedTurnId) ||
        (s.config.mode == PlayMode.referee && !_refereeReady))
      return;
    if (t.pausedRemainingMs! <= 0) {
      _endTurn(EndReason.time);
      return;
    }
    t.deadlineMs = now() + t.pausedRemainingMs!;
    t.pausedRemainingMs = null;
    _commit();
  }

  /// Ends the current turn early (Finish Turn / End turn).
  void finishTurn({String? expectedTurnId}) {
    final s = _session;
    if (s == null ||
        s.phase != Phase.playing ||
        (expectedTurnId != null && s.turn?.turnId != expectedTurnId)) {
      return;
    }
    tick();
    if (s.phase != Phase.playing) return;
    _endTurn(EndReason.finished);
  }

  void nextTurn() {
    final s = _session;
    if (s == null || s.phase != Phase.turnResults) return;
    _refereeCorrectionPending = false;
    s.turn = null;
    s.teamIndex++;
    if (s.teamIndex >= s.teams.length) {
      s.teamIndex = 0;
      s.round++;
    }
    s.phase = s.round > s.config.rounds ? Phase.gameResults : Phase.ready;
    _commit();
  }

  /// Confirms a referee-mode review and posts its score exactly once.
  bool confirmReview({String? expectedTurnId}) {
    final s = _session;
    if (s == null ||
        s.phase != Phase.turnReview ||
        s.history.isEmpty ||
        _refereeCorrectionPending ||
        (expectedTurnId != null && s.turn?.turnId != expectedTurnId)) {
      return false;
    }
    final record = s.history.last;
    s.scores[record.team] += record.points;
    s.phase = Phase.turnResults;
    _commit();
    return true;
  }

  /// Corrects a Sprint term during the referee review window only.
  bool reviewSprintTerm(int index, Outcome outcome) {
    final s = _session;
    if (s == null ||
        s.phase != Phase.turnReview ||
        s.game != GameKind.sprint ||
        index < 0 ||
        index >= 5 ||
        (outcome != Outcome.correct &&
            outcome != Outcome.disqualified &&
            outcome != Outcome.pass)) {
      return false;
    }
    final record = s.history.last;
    final eventIndex = record.events.indexWhere((event) => event.term == index);
    if (eventIndex < 0) return false;
    final events = List<TurnEvent>.of(record.events);
    events[eventIndex] = TurnEvent(
      events[eventIndex].cardId,
      outcome,
      term: index,
      cardInstanceId: events[eventIndex].cardInstanceId,
      origin: events[eventIndex].origin,
    );
    s.history[s.history.length - 1] = TurnRecord(
      team: record.team,
      round: record.round,
      points: events.fold(0, (total, event) => total + event.outcome.points),
      events: events,
    );
    final turn = s.turn!;
    turn.marked.remove(index);
    turn.disqualified.remove(index);
    if (outcome == Outcome.correct) turn.marked.add(index);
    if (outcome == Outcome.disqualified) turn.disqualified.add(index);
    _commit();
    return true;
  }

  /// Corrects a Tabuu result before the host settles its referee review.
  bool reviewTabuuEvent(int index, Outcome outcome) {
    final s = _session;
    if (s == null ||
        s.phase != Phase.turnReview ||
        s.game != GameKind.forbidden ||
        index < 0 ||
        index >= s.history.last.events.length ||
        (outcome != Outcome.correct &&
            outcome != Outcome.pass &&
            outcome != Outcome.violation)) {
      return false;
    }
    final record = s.history.last;
    final events = List<TurnEvent>.of(record.events);
    final previous = events[index];
    events[index] = TurnEvent(
      previous.cardId,
      outcome,
      cardInstanceId: previous.cardInstanceId,
      origin: previous.origin,
    );
    s.history[s.history.length - 1] = TurnRecord(
      team: record.team,
      round: record.round,
      points: events.fold(0, (total, event) => total + event.outcome.points),
      events: events,
    );
    if (s.turn!.events.length > index) s.turn!.events[index] = events[index];
    _commit();
    return true;
  }

  // ------------------------------------------------------------------- Sprint

  /// Marks or un-marks a term. Corrections are allowed while the clock runs.
  void toggleTerm(int index, {String? expectedCardInstanceId}) {
    final s = _session;
    if (s?.game != GameKind.sprint ||
        s?.config.mode == PlayMode.referee ||
        !_live) {
      return;
    }
    final t = s!.turn!;
    if (t.cardId == null ||
        (expectedCardInstanceId != null &&
            t.cardInstanceId != expectedCardInstanceId) ||
        index < 0 ||
        index >= 5) {
      return;
    }
    if (!t.marked.remove(index)) t.marked.add(index);
    t.disqualified.remove(index);
    if (t.marked.length + t.disqualified.length == 5) {
      _endTurn(EndReason.allFound);
    } else {
      _commit();
    }
  }

  /// Applies an authorised referee decision to one Sprint term.
  ///
  /// Returns false without mutation when the turn, card or term is stale.
  bool setSprintTerm(
    int index,
    String cardInstanceId, {
    required bool correct,
    bool disqualified = false,
  }) {
    final s = _session;
    if (s?.game != GameKind.sprint ||
        s?.config.mode != PlayMode.referee ||
        !_refereeReady ||
        !_live) {
      return false;
    }
    final t = s!.turn!;
    if (t.cardId == null ||
        t.cardInstanceId != cardInstanceId ||
        index < 0 ||
        index >= 5 ||
        (correct && disqualified)) {
      return false;
    }
    t.marked.remove(index);
    t.disqualified.remove(index);
    if (correct) t.marked.add(index);
    if (disqualified) t.disqualified.add(index);
    if (t.marked.length + t.disqualified.length == 5) {
      _endTurn(EndReason.allFound);
    } else {
      _commit();
    }
    return true;
  }

  // ------------------------------------------------------ Charades / Forbidden

  /// When the last card was marked, to tell whether players had time to see
  /// the one after it.
  int? _lastMarkMs;

  /// A Head Rush term shown for less than this at the buzzer (hidden behind
  /// the last answer's green or orange screen) isn't listed in the results.
  static const unseenMs = 1000;

  /// Records the on-screen card and immediately deals the next one.
  void mark(Outcome outcome, {String? expectedCardInstanceId}) {
    final s = _session;
    if (s == null ||
        (s.config.mode == PlayMode.referee && !_refereeReady) ||
        !_live) {
      return;
    }
    _recordCardOutcome(
      outcome,
      expectedCardInstanceId: expectedCardInstanceId,
      origin: ActionOrigin.host,
    );
  }

  bool markRefereeViolation(String expectedCardInstanceId) {
    final s = _session;
    if (s == null ||
        s.config.mode != PlayMode.referee ||
        !_refereeReady ||
        s.game != GameKind.forbidden ||
        !_live) {
      return false;
    }
    return _recordCardOutcome(
      Outcome.violation,
      expectedCardInstanceId: expectedCardInstanceId,
      origin: ActionOrigin.referee,
    );
  }

  bool _recordCardOutcome(
    Outcome outcome, {
    required String? expectedCardInstanceId,
    required ActionOrigin origin,
  }) {
    final s = _session;
    if (s == null) return false;
    final allowed = switch (s.game) {
      GameKind.charades || GameKind.headrush =>
        outcome == Outcome.correct || outcome == Outcome.pass,
      GameKind.forbidden =>
        outcome == Outcome.correct ||
            outcome == Outcome.pass ||
            outcome == Outcome.violation,
      _ => false,
    };
    final t = s.turn!;
    if (!allowed ||
        t.cardId == null ||
        (expectedCardInstanceId != null &&
            t.cardInstanceId != expectedCardInstanceId)) {
      return false;
    }
    t.events.add(
      TurnEvent(
        t.cardId!,
        outcome,
        cardInstanceId: t.cardInstanceId,
        origin: origin,
      ),
    );
    _lastMarkMs = now();
    t.cardId = _draw();
    t.cardInstanceId = _newId();
    if (t.cardId == null && s.game == GameKind.headrush) {
      // A mix smaller than one turn, all played: the turn is complete.
      _endTurn(EndReason.finished);
      return true;
    }
    _commit();
    return true;
  }

  /// Head Rush: fixes a mis-tilt on the results screen, before the next team
  /// plays. Swaps one term between got and not got, and moves the team's score
  /// by the difference.
  bool toggleResult(int index) {
    final s = _session;
    if (s == null ||
        s.game != GameKind.headrush ||
        s.phase != Phase.turnResults ||
        s.history.isEmpty ||
        index < 0 ||
        index >= s.history.last.events.length) {
      return false;
    }
    final record = s.history.last;
    final events = List<TurnEvent>.of(record.events);
    final was = events[index];
    // The buzzer term only ever takes the last place; switched off again, it
    // goes back to being the one time ran out on.
    final unanswered =
        s.turn?.ended == EndReason.time &&
        index == events.length - 1 &&
        _buzzerCard == was.cardId;
    events[index] = TurnEvent(
      was.cardId,
      was.outcome == Outcome.correct
          ? (unanswered ? Outcome.timeout : Outcome.pass)
          : Outcome.correct,
      cardInstanceId: was.cardInstanceId,
      origin: was.origin,
    );
    final points = events.fold(0, (n, e) => n + e.outcome.points);
    s.scores[record.team] += points - record.points;
    s.history[s.history.length - 1] = TurnRecord(
      team: record.team,
      round: record.round,
      points: points,
      events: events,
    );
    _commit();
    return true;
  }

  /// The card that was on screen when the last turn's time ran out.
  String? get _buzzerCard => _session?.turn?.cardId;

  /// Undoes the most recent Correct/Pass/Violation and returns that card to the
  /// screen. Only while the clock is still running.
  bool get canUndoLast {
    final s = _session;
    final t = s?.turn;
    if (s == null ||
        (s.game != GameKind.charades && s.game != GameKind.forbidden) ||
        s.phase != Phase.playing ||
        t == null ||
        t.events.isEmpty ||
        t.paused ||
        t.deadlineMs == null ||
        now() >= t.deadlineMs!) {
      return false;
    }
    return !(s.config.mode == PlayMode.referee &&
        t.events.last.origin == ActionOrigin.referee);
  }

  bool undoLast({String? expectedCardInstanceId}) {
    final s = _session;
    if (s == null ||
        (s.game != GameKind.charades && s.game != GameKind.forbidden) ||
        !_live)
      return false;
    final t = s.turn!;
    if (t.events.isEmpty) return false;
    final last = t.events.last;
    if ((expectedCardInstanceId != null &&
            last.cardInstanceId != expectedCardInstanceId) ||
        (s.config.mode == PlayMode.referee &&
            last.origin == ActionOrigin.referee)) {
      return false;
    }
    t.events.removeLast();
    t.cardId = last.cardId;
    t.cardInstanceId = _newId();
    _commit();
    return true;
  }

  /// Manually shuffles the persistent deck.
  void reshuffle() {
    final s = _session;
    if (s == null) return;
    final q = store.loadDeck(s.game);
    if (q.isEmpty) q.addAll(library.ids(s.game));
    q.shuffle(Random(s.seed ^ now()));
    if (DeckPlanner.mixedWeights.containsKey(s.game)) {
      final buckets = <Difficulty, List<String>>{};
      for (final id in q) {
        buckets.putIfAbsent(library.difficultyOf(s.game, id), () => []).add(id);
      }
      final balanced = DeckPlanner.stratified(
        buckets,
        DeckPlanner.mixedWeights[s.game]!,
      );
      store.saveDeck(s.game, balanced);
    } else {
      store.saveDeck(s.game, q);
    }
    _syncSessionQueue(s);
    final t = s.turn;
    if (s.phase == Phase.playing && t != null && t.cardId == null) {
      t.cardId = _draw();
      t.cardInstanceId = _newId();
    }
    _commit();
  }

  // ------------------------------------------------------------------- Trivia

  void selectOption(int display) {
    final s = _session;
    if (s?.game != GameKind.trivia || !_live) return;
    final t = s!.turn!;
    if (t.revealed || display < 0 || display >= t.optionOrder.length) return;
    t.selected = display;
    _commit();
  }

  void lockAnswer() {
    final s = _session;
    if (s?.game != GameKind.trivia || !_live) return;
    final t = s!.turn!;
    if (t.revealed || t.selected == null) return;
    _reveal(timeout: false);
  }

  /// Option index (0 = correct) chosen for the current question, if any.
  int? get lockedChoice {
    final t = _session?.turn;
    if (t == null || !t.revealed || t.events.isEmpty) return null;
    return t.events.last.choice;
  }

  void nextQuestion() {
    final s = _session;
    final t = s?.turn;
    if (s?.game != GameKind.trivia ||
        s!.phase != Phase.playing ||
        t == null ||
        !t.revealed)
      return;
    if (t.qIndex + 1 >= t.slots.length) {
      _endTurn(EndReason.questionsDone);
      return;
    }
    t.qIndex++;
    _presentQuestion();
    if (s.phase == Phase.playing) _commit();
  }

  void _presentQuestion() {
    final s = _session!;
    final t = s.turn!;
    final id = _drawTrivia(t.slots[t.qIndex], {
      for (final e in t.events) library.trivia[e.cardId]!.category,
    });
    if (id == null) {
      // Deck exhausted mid-turn: end the turn with what was answered.
      t.cardId = null;
      _endTurn(EndReason.questionsDone);
      return;
    }
    t.cardId = id;
    t.cardInstanceId = _newId();
    t.optionOrder = [0, 1, 2, 3]..shuffle(_random);
    t.selected = null;
    t.revealed = false;
    t.deadlineMs = now() + s.config.effectiveSeconds * 1000;
    t.pausedRemainingMs = null;
  }

  /// Locks the selection, or records a timeout, and reveals the answer. Only a
  /// locked answer counts: a tentative tap during the team's argument that
  /// wasn't locked in when time ran out is recorded as unanswered.
  void _reveal({required bool timeout}) {
    final t = _session!.turn!;
    final choice = timeout || t.selected == null
        ? null
        : t.optionOrder[t.selected!];
    final outcome = choice == null
        ? Outcome.timeout
        : (choice == 0 ? Outcome.correct : Outcome.wrong);
    t.events.add(
      TurnEvent(
        t.cardId!,
        outcome,
        choice: choice,
        cardInstanceId: t.cardInstanceId,
      ),
    );
    t.revealed = true;
    t.deadlineMs = null;
    t.pausedRemainingMs = null;
    _commit();
  }

  String? _drawTrivia(Difficulty slot, Set<String> avoidCategories) {
    final s = _session!;
    final q = store.loadDeck(s.game);
    final difficulties = s.config.difficulty == null
        ? DeckPlanner.nearest(slot)
        : [slot];
    for (final d in difficulties) {
      var candidates = <int>[
        for (var i = 0; i < q.length; i++)
          if (!s.used.contains(q[i]) && library.trivia[q[i]]!.difficulty == d)
            i,
      ];
      if (candidates.isEmpty) continue;
      candidates.sort((a, b) {
        final ac = avoidCategories.contains(library.trivia[q[a]]!.category);
        final bc = avoidCategories.contains(library.trivia[q[b]]!.category);
        return ac == bc ? a.compareTo(b) : (ac ? 1 : -1);
      });
      final index = candidates.first;
      final id = q.removeAt(index);
      q.add(id);
      store.saveDeck(s.game, q);
      s.queues
        ..clear()
        ..addAll({'main': q});
      s.used.add(id);
      return id;
    }
    return null;
  }

  // ------------------------------------------------------------------ helpers

  String? _draw() {
    final s = _session!;
    final q = store.loadDeck(s.game);
    if (q.isEmpty) return null;
    var index = q.indexWhere((id) => !s.used.contains(id) && _inMix(s, id));
    if (index < 0 && s.game == GameKind.headrush) {
      // A small category ran out. Nobody can tap "reshuffle" with the phone on
      // someone's forehead, so bring back the card played longest ago (drawn
      // cards go to the back of the queue), but never one from this turn.
      final thisTurn = {for (final e in s.turn!.events) e.cardId};
      index = q.indexWhere((id) => !thisTurn.contains(id) && _inMix(s, id));
    }
    if (index < 0) return null;
    final id = q.removeAt(index);
    q.add(id);
    store.saveDeck(s.game, q);
    s.used.add(id);
    _syncSessionQueue(s);
    return id;
  }

  /// Ends the live turn; referee sessions hold the score until review is confirmed.
  void _endTurn(EndReason reason) {
    final s = _session!;
    final t = s.turn!;
    if (s.phase != Phase.playing) return;
    if (s.game == GameKind.sprint && t.cardId != null) {
      t.events
        ..clear()
        ..addAll([
          for (var i = 0; i < 5; i++)
            TurnEvent(
              t.cardId!,
              t.marked.contains(i)
                  ? Outcome.correct
                  : (t.disqualified.contains(i)
                        ? Outcome.disqualified
                        : Outcome.pass),
              term: i,
              cardInstanceId: t.cardInstanceId,
              origin: s.config.mode == PlayMode.referee
                  ? ActionOrigin.referee
                  : ActionOrigin.host,
            ),
        ]);
    }
    if (s.game == GameKind.headrush &&
        reason == EndReason.time &&
        t.cardId != null &&
        (_lastMarkMs == null || now() - _lastMarkMs! >= unseenMs)) {
      // Listed in the results so a shout right on the buzzer can be allowed.
      t.events.add(
        TurnEvent(
          t.cardId!,
          Outcome.timeout,
          cardInstanceId: t.cardInstanceId,
        ),
      );
    }
    t.ended = reason;
    t.deadlineMs = null;
    t.pausedRemainingMs = null;
    final points = t.points;
    s.history.add(
      TurnRecord(
        team: s.teamIndex,
        round: s.round,
        points: points,
        events: List.of(t.events),
      ),
    );
    if (s.config.mode == PlayMode.referee &&
        (s.game == GameKind.sprint || s.game == GameKind.forbidden)) {
      s.phase = Phase.turnReview;
    } else {
      s.scores[s.teamIndex] += points;
      s.phase = Phase.turnResults;
    }
    _commit();
  }

  void _commit() {
    final s = _session;
    if (s != null) {
      s.updatedAt = now();
      s.stateVersion++;
    }
    store.saveSession(s);
    notifyListeners();
  }

  // ------------------------------------------------------------- read models

  /// Live score for the turn in progress.
  int get turnScore {
    final s = _session;
    final t = s?.turn;
    if (s == null || t == null) return 0;
    if (s.game == GameKind.sprint && t.ended == null) return t.marked.length;
    return t.points;
  }

  List<Standing> get standings => standingsFor(_session?.scores ?? const []);

  List<int> get winners {
    final s = _session;
    if (s == null || s.scores.isEmpty) return const [];
    final top = s.scores.reduce(max);
    return [
      for (var i = 0; i < s.scores.length; i++)
        if (s.scores[i] == top) i,
    ];
  }

  bool get isFinalTurn {
    final s = _session;
    return s != null &&
        s.round == s.config.rounds &&
        s.teamIndex == s.teams.length - 1;
  }

  /// Team index that plays after the current one, or null if the game ends.
  int? get nextTeamIndex {
    final s = _session;
    if (s == null || isFinalTurn) return null;
    return (s.teamIndex + 1) % s.teams.length;
  }

  String _newId() => List.generate(
    16,
    (_) => _random.nextInt(256).toRadixString(16).padLeft(2, '0'),
  ).join();
}
