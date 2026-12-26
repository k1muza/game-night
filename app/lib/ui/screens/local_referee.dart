import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:qr_flutter/qr_flutter.dart';

import '../../app.dart';
import '../../model/cards.dart';
import '../../model/game_kind.dart';
import '../../services/local_referee.dart';
import '../../session/session.dart';
import '../../theme/tokens.dart';
import '../widgets/common.dart';

/// "Host Referee": shows the QR code and address that open the referee page
/// in the second phone's browser. Starts hosting if it isn't already.
class HostRefereeScreen extends StatefulWidget {
  const HostRefereeScreen({super.key});

  @override
  State<HostRefereeScreen> createState() => _HostRefereeScreenState();
}

class _HostRefereeScreenState extends State<HostRefereeScreen> {
  late final LocalRefereeService _service = AppScope.read(context).referee;
  bool _starting = false;

  @override
  void initState() {
    super.initState();
    _service.addListener(_changed);
    if (_service.supported && !_service.hosting) {
      _starting = true;
      unawaited(_host());
    }
  }

  @override
  void dispose() {
    _service.removeListener(_changed);
    super.dispose();
  }

  void _changed() {
    if (mounted) setState(() {});
  }

  Future<void> _retry() async {
    setState(() => _starting = true);
    await _host();
  }

  Future<void> _host() async {
    try {
      await _service.startHost();
    } catch (_) {
      // The service keeps the reason in connectionError, shown below.
    }
    if (mounted) setState(() => _starting = false);
  }

  Future<void> _classic() async {
    final nav = AppScope.read(context).nav;
    await _service.takeOverClassic();
    if (mounted) nav.session();
  }

  @override
  Widget build(BuildContext context) {
    final scope = AppScope.of(context);
    final url = _service.url;
    final connected = _service.isHostConnected;
    final game = scope.controller.session?.game;
    final error = _service.connectionError;
    return PageFrame(
      maxWidth: 820,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          SizedBox(
            height: 52,
            child: Row(
              children: [
                IconSquare(
                  icon: Icons.chevron_left_rounded,
                  label: 'Back',
                  onTap: scope.nav.session,
                ),
                const SizedBox(width: 12),
                Expanded(
                  child: Text(
                    'Host Referee',
                    style: Gn.displayStyle(23, spacing: 0),
                  ),
                ),
                if (game != null) GameChip(game),
              ],
            ),
          ),
          const SizedBox(height: 8),
          Expanded(
            child: SingleChildScrollView(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  Text(
                    'Scan on the referee’s phone',
                    style: Gn.displayStyle(28),
                  ),
                  const SizedBox(height: 6),
                  Text(
                    'It opens in their browser: no app needed. Both phones must '
                    'be on the same Wi-Fi or hotspot. Internet isn’t needed.',
                    style: Gn.uiStyle(
                      15,
                      color: Gn.text2,
                      weight: FontWeight.w500,
                    ),
                  ),
                  const SizedBox(height: 18),
                  Container(
                    padding: const EdgeInsets.all(16),
                    decoration: BoxDecoration(
                      color: Gn.surface1,
                      borderRadius: BorderRadius.circular(Gn.rXl),
                    ),
                    child: Column(
                      children: [
                        if (url != null) ...[
                          RefereeQrCode(url: url),
                          const SizedBox(height: 12),
                          Text(
                            'Or open this address in their browser:',
                            textAlign: TextAlign.center,
                            style: Gn.uiStyle(13, color: Gn.text3),
                          ),
                          const SizedBox(height: 4),
                          GestureDetector(
                            onLongPress: () {
                              Clipboard.setData(ClipboardData(text: url));
                              ScaffoldMessenger.of(context).showSnackBar(
                                const SnackBar(content: Text('Address copied')),
                              );
                            },
                            child: SelectableText(
                              url
                                  .replaceFirst('http://', '')
                                  .replaceFirst(RegExp(r'/$'), ''),
                              textAlign: TextAlign.center,
                              style: Gn.displayStyle(
                                24,
                                color: Gn.spark,
                                spacing: 0,
                              ),
                            ),
                          ),
                          const SizedBox(height: 14),
                          _RefereeStatus(
                            status: _service.status,
                            connected: connected,
                          ),
                        ] else if (_starting || !_service.supported) ...[
                          SizedBox(
                            height: 220,
                            child: Center(
                              child: _service.supported
                                  ? const CircularProgressIndicator()
                                  : Text(
                                      'Hosting a referee needs the Android or iOS app.',
                                      textAlign: TextAlign.center,
                                      style: Gn.uiStyle(15, color: Gn.text2),
                                    ),
                            ),
                          ),
                        ] else ...[
                          const Icon(
                            Icons.wifi_off_rounded,
                            size: 44,
                            color: Gn.warning,
                          ),
                          const SizedBox(height: 10),
                          Text(
                            error ?? 'The referee page isn’t running.',
                            textAlign: TextAlign.center,
                            style: Gn.uiStyle(15, color: Gn.text1),
                          ),
                          const SizedBox(height: 12),
                          GnButton(
                            label: 'Try again',
                            icon: Icons.refresh_rounded,
                            outline: true,
                            foreground: Gn.text1,
                            onPressed: _retry,
                          ),
                        ],
                      ],
                    ),
                  ),
                  if (url != null && error != null) ...[
                    const SizedBox(height: 10),
                    Text(
                      error,
                      textAlign: TextAlign.center,
                      style: Gn.uiStyle(13, color: Gn.warning),
                    ),
                  ],
                ],
              ),
            ),
          ),
          const SizedBox(height: 8),
          GnButton(
            label: connected
                ? 'Continue to the game'
                : 'Waiting for the referee…',
            icon: Icons.chevron_right_rounded,
            onPressed: connected ? scope.nav.session : null,
          ),
          const SizedBox(height: 8),
          TextButton(
            onPressed: _classic,
            child: const Text('Play without a referee (Classic Mode)'),
          ),
        ],
      ),
    );
  }
}

class _RefereeStatus extends StatelessWidget {
  const _RefereeStatus({required this.status, required this.connected});
  final RefereeConnectionStatus status;
  final bool connected;

  @override
  Widget build(BuildContext context) {
    final (text, icon, color) = connected
        ? ('Referee connected', Icons.wifi_rounded, Gn.correct)
        : status == RefereeConnectionStatus.disconnected
        ? (
            'Referee disconnected: waiting for them to come back',
            Icons.wifi_off_rounded,
            Gn.warning,
          )
        : ('Waiting for the referee', Icons.wifi_find_rounded, Gn.warning);
    return Semantics(
      liveRegion: true,
      child: Row(
        mainAxisAlignment: MainAxisAlignment.center,
        children: [
          Icon(icon, color: color),
          const SizedBox(width: 8),
          Flexible(
            child: Text(
              text,
              textAlign: TextAlign.center,
              style: Gn.uiStyle(16, weight: FontWeight.w800),
            ),
          ),
        ],
      ),
    );
  }
}

class RefereeQrCode extends StatelessWidget {
  const RefereeQrCode({super.key, required this.url});

  final String url;

  @override
  Widget build(BuildContext context) => RepaintBoundary(
    key: const ValueKey('referee-qr'),
    child: Container(
      decoration: BoxDecoration(
        color: Gn.card,
        borderRadius: BorderRadius.circular(Gn.rLg),
        boxShadow: const [
          BoxShadow(
            color: Color(0x26110E22),
            offset: Offset(0, 5),
            blurRadius: 16,
          ),
        ],
      ),
      child: QrImageView(
        data: url,
        size: 240,
        padding: const EdgeInsets.all(14),
        backgroundColor: Gn.card,
        errorCorrectionLevel: QrErrorCorrectLevel.M,
        eyeStyle: const QrEyeStyle(eyeShape: QrEyeShape.circle, color: Gn.ink),
        dataModuleStyle: const QrDataModuleStyle(
          dataModuleShape: QrDataModuleShape.circle,
          color: Gn.ink,
        ),
        semanticsLabel: 'QR code that opens the referee page',
      ),
    ),
  );
}

class RefereeHostReviewScreen extends StatelessWidget {
  const RefereeHostReviewScreen({super.key});

  @override
  Widget build(BuildContext context) {
    final scope = AppScope.of(context);
    final controller = scope.controller;
    final session = controller.session!;
    final record = session.history.last;
    final connected = scope.referee.isHostConnected;
    final library = controller.library;
    return PageFrame(
      maxWidth: 820,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Row(
            children: [
              Expanded(
                child: Text(
                  'TURN REVIEW',
                  style: Gn.eyebrow(session.game.palette.accent),
                ),
              ),
              Pill(
                text: connected ? 'Referee connected' : 'Referee disconnected',
                icon: connected ? Icons.wifi_rounded : Icons.wifi_off_rounded,
                fg: connected ? Gn.correct : Gn.warning,
              ),
            ],
          ),
          const SizedBox(height: 12),
          TeamBadge(session.teams[record.team]),
          const SizedBox(height: 8),
          Text(
            '${record.points >= 0 ? '+' : '−'}${record.points.abs()} points',
            textAlign: TextAlign.center,
            style: Gn.displayStyle(
              56,
              color: record.points < 0
                  ? Gn.violation
                  : session.game.palette.accent,
            ),
          ),
          if (scope.referee.correctionRequested ||
              controller.refereeCorrectionPending) ...[
            const Padding(
              padding: EdgeInsets.only(bottom: 8),
              child: Pill(
                text: 'Referee requested a correction',
                icon: Icons.flag_rounded,
                fg: Gn.warning,
              ),
            ),
            OutlinedButton.icon(
              onPressed: scope.referee.acknowledgeCorrection,
              icon: const Icon(Icons.task_alt_rounded),
              label: const Text('Acknowledge correction'),
            ),
            const SizedBox(height: 8),
          ],
          Expanded(
            child: ListView(
              children: [
                if (session.game == GameKind.sprint)
                  for (var i = 0; i < 5; i++)
                    _HostSprintReviewTerm(
                      term: library.sprint[session.turn!.cardId]!.terms[i],
                      outcome: record.events
                          .firstWhere((event) => event.term == i)
                          .outcome,
                      onChanged: (outcome) =>
                          controller.reviewSprintTerm(i, outcome),
                    )
                else
                  for (var i = 0; i < record.events.length; i++) ...[
                    _HostTabuuReviewEvent(
                      label: library.forbidden[record.events[i].cardId]!.target,
                      outcome: record.events[i].outcome,
                      enabled: scope.referee.correctionRequested,
                      onChanged: (outcome) =>
                          controller.reviewTabuuEvent(i, outcome),
                    ),
                    const SizedBox(height: 8),
                  ],
              ],
            ),
          ),
          const SizedBox(height: 8),
          Text(
            controller.refereeCorrectionPending
                ? 'Acknowledge the correction request to confirm the score.'
                : 'Score is held until you confirm the review.',
            textAlign: TextAlign.center,
            style: Gn.uiStyle(13, color: Gn.text2, weight: FontWeight.w600),
          ),
          const SizedBox(height: 8),
          GnButton(
            label: 'Confirm turn result',
            icon: Icons.check_rounded,
            color: session.game.palette.accent,
            lip: session.game.palette.deep,
            onPressed: controller.refereeCorrectionPending
                ? null
                : controller.confirmReview,
          ),
        ],
      ),
    );
  }
}

class _HostSprintReviewTerm extends StatelessWidget {
  const _HostSprintReviewTerm({
    required this.term,
    required this.outcome,
    required this.onChanged,
  });

  final SprintTerm term;
  final Outcome outcome;
  final ValueChanged<Outcome> onChanged;

  @override
  Widget build(BuildContext context) => Container(
    margin: const EdgeInsets.only(bottom: 8),
    padding: const EdgeInsets.all(12),
    decoration: BoxDecoration(
      color: Gn.surface1,
      borderRadius: BorderRadius.circular(Gn.rMd),
    ),
    child: Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Text(term.text, style: Gn.displayStyle(20)),
        if (term.context != null)
          Text(term.context!, style: Gn.uiStyle(12, color: Gn.text2)),
        const SizedBox(height: 6),
        Wrap(
          spacing: 6,
          children: [
            _ReviewButton(
              label: 'Correct',
              selected: outcome == Outcome.correct,
              onTap: () => onChanged(Outcome.correct),
            ),
            _ReviewButton(
              label: 'Disqualify',
              selected: outcome == Outcome.disqualified,
              onTap: () => onChanged(Outcome.disqualified),
            ),
            _ReviewButton(
              label: 'Unanswered',
              selected: outcome == Outcome.pass,
              onTap: () => onChanged(Outcome.pass),
            ),
          ],
        ),
      ],
    ),
  );
}

class _HostTabuuReviewEvent extends StatelessWidget {
  const _HostTabuuReviewEvent({
    required this.label,
    required this.outcome,
    required this.enabled,
    required this.onChanged,
  });

  final String label;
  final Outcome outcome;
  final bool enabled;
  final ValueChanged<Outcome> onChanged;

  @override
  Widget build(BuildContext context) => Container(
    padding: const EdgeInsets.all(12),
    decoration: BoxDecoration(
      color: Gn.surface1,
      borderRadius: BorderRadius.circular(Gn.rMd),
    ),
    child: Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Text(label, style: Gn.displayStyle(19)),
        if (enabled) ...[
          const SizedBox(height: 6),
          Wrap(
            spacing: 6,
            children: [
              _ReviewButton(
                label: 'Got it',
                selected: outcome == Outcome.correct,
                onTap: () => onChanged(Outcome.correct),
              ),
              _ReviewButton(
                label: 'Pass',
                selected: outcome == Outcome.pass,
                onTap: () => onChanged(Outcome.pass),
              ),
              _ReviewButton(
                label: 'Buzz',
                selected: outcome == Outcome.violation,
                onTap: () => onChanged(Outcome.violation),
              ),
            ],
          ),
        ] else
          Text(
            'Result: ${outcome.name}',
            style: Gn.uiStyle(13, color: Gn.text2),
          ),
      ],
    ),
  );
}

class _ReviewButton extends StatelessWidget {
  const _ReviewButton({
    required this.label,
    required this.selected,
    required this.onTap,
  });

  final String label;
  final bool selected;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) => OutlinedButton(
    onPressed: onTap,
    style: OutlinedButton.styleFrom(
      foregroundColor: selected ? Gn.ink : Gn.text1,
      backgroundColor: selected ? Gn.correct : null,
      minimumSize: const Size(0, 40),
    ),
    child: Text(label),
  );
}
