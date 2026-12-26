// Live quest map: the setup preview card and the "Cast to TV" sheet
// (what the TV shows, Google Cast devices, browser display switch, QR code
// and address).
import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:qr_flutter/qr_flutter.dart';

import '../../app.dart';
import '../../model/game_kind.dart';
import '../../quest/quest.dart';
import '../../services/cast/cast.dart';
import '../../services/quest_display.dart';
import '../../theme/tokens.dart';
import '../widgets/common.dart';

/// Setup preview of the game's quest map with the TV display status.
class QuestMapCard extends StatelessWidget {
  const QuestMapCard({super.key, required this.game, required this.stops});
  final GameKind game;
  final int stops;

  @override
  Widget build(BuildContext context) {
    final display = AppScope.of(context).questDisplay;
    if (display == null || !display.supported) return const SizedBox.shrink();
    return FutureBuilder<QuestCatalog>(
      future: QuestCatalog.load(),
      builder: (context, snap) {
        final map = snap.data?.maps[game];
        if (map == null) return const SizedBox.shrink();
        return ListenableBuilder(
          listenable: display,
          builder: (context, _) =>
              _card(context, display, map, display.view == QuestView.scores),
        );
      },
    );
  }

  Widget _card(
    BuildContext context,
    QuestDisplayService display,
    QuestMapInfo map,
    bool scores,
  ) {
    final detail = scores
        ? 'Live scoreboard: every team’s points, round by round'
        : '$stops stops from ${map.start} to ${map.destination}';
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Eyebrow(scores ? 'On the TV' : 'Quest map'),
        const SizedBox(height: 8),
        Semantics(
          button: true,
          label: scores
              ? '${map.title} scoreboard. Cast to TV.'
              : '${map.title}, $stops-stop journey to ${map.destination}. Cast to TV.',
          excludeSemantics: true,
          onTap: () => showQuestDisplaySheet(context, game),
          child: GestureDetector(
            onTap: () => showQuestDisplaySheet(context, game),
            child: Container(
              decoration: BoxDecoration(
                color: Gn.surface1,
                borderRadius: BorderRadius.circular(Gn.rLg),
              ),
              clipBehavior: Clip.antiAlias,
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  AspectRatio(
                    aspectRatio: 16 / 9,
                    child: scores
                        ? MiniScoreboard(backdrop: map.thumbnailAsset)
                        : Image.asset(
                            map.thumbnailAsset,
                            fit: BoxFit.cover,
                            filterQuality: FilterQuality.medium,
                          ),
                  ),
                  Padding(
                    padding: const EdgeInsets.fromLTRB(14, 10, 10, 12),
                    child: Row(
                      children: [
                        Expanded(
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              Text(
                                map.title,
                                style: Gn.displayStyle(19, spacing: 0),
                              ),
                              const SizedBox(height: 3),
                              Text(
                                detail,
                                style: Gn.uiStyle(13, color: Gn.text2),
                              ),
                            ],
                          ),
                        ),
                        const SizedBox(width: 8),
                        QuestDisplayPill(display: display),
                      ],
                    ),
                  ),
                ],
              ),
            ),
          ),
        ),
      ],
    );
  }
}

/// Status pill for every TV transport: "Cast to TV", "Casting",
/// "Reconnecting…", or "On TV · 2" for browser displays.
class QuestDisplayPill extends StatelessWidget {
  const QuestDisplayPill({super.key, required this.display});
  final QuestDisplayService display;

  @override
  Widget build(BuildContext context) {
    final cast = display.cast;
    return ListenableBuilder(
      listenable: Listenable.merge([display, ?cast]),
      builder: (context, _) {
        final castStatus = cast?.status ?? CastStatus.idle;
        final browser = display.enabled;
        final (icon, text, on) = switch (castStatus) {
          CastStatus.connected => (
            Icons.cast_connected_rounded,
            'Casting',
            true,
          ),
          CastStatus.connecting => (Icons.cast_rounded, 'Connecting…', true),
          CastStatus.reconnecting => (
            Icons.cast_rounded,
            'Reconnecting…',
            true,
          ),
          CastStatus.idle when browser => (
            Icons.tv_rounded,
            display.viewers > 0 ? 'On TV · ${display.viewers}' : 'TV on',
            true,
          ),
          CastStatus.idle => (
            cast != null ? Icons.cast_rounded : Icons.tv_rounded,
            cast != null ? 'Cast to TV' : 'Show on TV',
            false,
          ),
        };
        return Pill(
          icon: icon,
          text: text,
          bg: on
              ? (castStatus == CastStatus.reconnecting
                    ? Gn.warning
                    : Gn.correct)
              : Gn.surface2,
          fg: on ? Gn.ink : Gn.text1,
          height: 34,
        );
      },
    );
  }
}

/// Home's TV button: opens Cast to TV, and lights up while a TV is showing
/// the map (cast connected or reconnecting, or the browser display on).
class QuestTvButton extends StatelessWidget {
  const QuestTvButton({super.key});

  @override
  Widget build(BuildContext context) {
    final display = AppScope.of(context).questDisplay;
    if (display == null || !display.supported) return const SizedBox.shrink();
    return ListenableBuilder(
      listenable: Listenable.merge([display, ?display.cast]),
      builder: (context, _) {
        final on = questDisplayActive(display);
        return IconSquare(
          icon: on ? Icons.connected_tv_rounded : Icons.tv_rounded,
          label: on
              ? '${display.view.label} on TV (on). Cast to TV'
              : 'Cast to TV',
          color: on ? Gn.correctDeep : Gn.surface2,
          onTap: () => showQuestDisplaySheet(
            context,
            AppScope.read(context).controller.session?.game,
          ),
        );
      },
    );
  }
}

/// True when any TV display is active, for menu labels.
bool questDisplayActive(QuestDisplayService display) =>
    display.enabled ||
    (display.cast?.status ?? CastStatus.idle) != CastStatus.idle;

/// Opens the Cast to TV sheet. Without a [game] (e.g. from Home), the TV
/// shows its waiting screen until a game is set up.
Future<void> showQuestDisplaySheet(BuildContext context, [GameKind? game]) {
  final scope = AppScope.of(context);
  final display = scope.questDisplay;
  if (display == null || !display.supported) {
    ScaffoldMessenger.of(context).showSnackBar(
      const SnackBar(
        content: Text('The TV quest map needs the Android or iOS app.'),
      ),
    );
    return Future.value();
  }
  return showModalBottomSheet<void>(
    context: context,
    isScrollControlled: true,
    backgroundColor: Gn.table,
    shape: const RoundedRectangleBorder(
      borderRadius: BorderRadius.vertical(top: Radius.circular(28)),
    ),
    builder: (ctx) => SafeArea(
      child: ConstrainedBox(
        constraints: BoxConstraints(
          maxHeight: MediaQuery.of(ctx).size.height * 0.92,
        ),
        child: SingleChildScrollView(
          padding: const EdgeInsets.fromLTRB(20, 16, 20, 16),
          child: _QuestDisplayPanel(display: display, game: game),
        ),
      ),
    ),
  );
}

class _QuestDisplayPanel extends StatelessWidget {
  const _QuestDisplayPanel({required this.display, required this.game});
  final QuestDisplayService display;
  final GameKind? game;

  @override
  Widget build(BuildContext context) => ListenableBuilder(
    listenable: display,
    builder: (context, _) => _build(context),
  );

  Widget _build(BuildContext context) {
    final cast = display.cast;
    final scores = display.view == QuestView.scores;
    final title = game == null ? '' : '${game!.title} ';
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Row(
          children: [
            IconSquare(
              icon: Icons.close_rounded,
              label: 'Close',
              onTap: () => Navigator.pop(context),
            ),
            const SizedBox(width: 12),
            Expanded(
              child: Text('Cast to TV', style: Gn.displayStyle(22, spacing: 0)),
            ),
          ],
        ),
        const SizedBox(height: 14),
        Text(
          scores
              ? 'Show a live ${title}scoreboard on a TV: every team’s points '
                    'round by round, the standings and who’s playing. Cards, '
                    'answers and controls stay on this phone.'
              : 'Show the ${title}quest map on a TV. Teams march along the '
                    'road as they score. Cards, answers and controls stay on '
                    'this phone.',
          style: Gn.uiStyle(14, color: Gn.text2, height: 1.4),
        ),
        const SizedBox(height: 18),
        const Eyebrow('On the TV'),
        const SizedBox(height: 8),
        _ViewPicker(display: display, game: game),
        if (cast != null) ...[
          const SizedBox(height: 20),
          const Eyebrow('Google Cast'),
          if (cast.note != null) ...[
            const SizedBox(height: 4),
            Text(
              cast.note!,
              style: Gn.uiStyle(13, color: Gn.text3, height: 1.35),
            ),
          ],
          const SizedBox(height: 8),
          _CastSection(cast: cast),
          const SizedBox(height: 24),
          const Eyebrow('Or open it in the TV’s web browser'),
        ],
        const SizedBox(height: 8),
        _BrowserSection(display: display, compact: cast != null),
      ],
    );
  }
}

/// Picks what every TV shows: the quest map or the scoreboard. Changes reach
/// connected screens straight away, mid-game too.
class _ViewPicker extends StatelessWidget {
  const _ViewPicker({required this.display, required this.game});
  final QuestDisplayService display;
  final GameKind? game;

  @override
  Widget build(BuildContext context) {
    // Without a game (opened from Home) any map illustrates the choice.
    final thumb = QuestMapInfo.thumbnailFor(game ?? GameKind.sprint);
    Widget tile(QuestView v, String detail, Widget preview) => Expanded(
      child: _ViewTile(
        label: v.label,
        detail: detail,
        selected: display.view == v,
        onTap: () => display.view = v,
        preview: preview,
      ),
    );
    return Row(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        tile(
          QuestView.map,
          'Pins race along the road',
          Image.asset(
            thumb,
            fit: BoxFit.cover,
            filterQuality: FilterQuality.medium,
          ),
        ),
        const SizedBox(width: 10),
        tile(
          QuestView.scores,
          'Points round by round',
          MiniScoreboard(backdrop: thumb),
        ),
      ],
    );
  }
}

class _ViewTile extends StatelessWidget {
  const _ViewTile({
    required this.label,
    required this.detail,
    required this.selected,
    required this.onTap,
    required this.preview,
  });
  final String label;
  final String detail;
  final bool selected;
  final VoidCallback onTap;
  final Widget preview;

  @override
  Widget build(BuildContext context) => Semantics(
    button: true,
    selected: selected,
    label: 'Show the $label on the TV. $detail',
    excludeSemantics: true,
    onTap: onTap,
    child: GestureDetector(
      onTap: onTap,
      child: AnimatedContainer(
        duration: Gn.quick,
        padding: const EdgeInsets.all(4),
        decoration: BoxDecoration(
          color: selected ? Gn.surface2 : Gn.surface1,
          borderRadius: BorderRadius.circular(Gn.rMd),
          border: Border.all(
            color: selected ? Gn.spark : Colors.transparent,
            width: 2,
          ),
        ),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            ClipRRect(
              borderRadius: BorderRadius.circular(Gn.rSm - 2),
              child: AspectRatio(aspectRatio: 16 / 9, child: preview),
            ),
            Padding(
              padding: const EdgeInsets.fromLTRB(6, 8, 4, 6),
              child: Row(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          label,
                          style: Gn.uiStyle(15, weight: FontWeight.w700),
                        ),
                        const SizedBox(height: 2),
                        Text(
                          detail,
                          style: Gn.uiStyle(12, color: Gn.text2, height: 1.3),
                        ),
                      ],
                    ),
                  ),
                  AnimatedOpacity(
                    duration: Gn.quick,
                    opacity: selected ? 1 : 0,
                    child: const Icon(
                      Icons.check_circle_rounded,
                      size: 20,
                      color: Gn.spark,
                    ),
                  ),
                ],
              ),
            ),
          ],
        ),
      ),
    ),
  );
}

/// A miniature of the TV scoreboard (assets/quest/web/scoreboard.js) for the
/// setup card and the view picker: ranked rows with medals, team colours,
/// round cells and gold totals over the darkened map.
class MiniScoreboard extends StatelessWidget {
  const MiniScoreboard({super.key, required this.backdrop});
  final String backdrop;

  static const _night = Color(0xFF14101C);
  static const _gold = Color(0xFFF2C94C);
  static const _paper = Color(0xFFFBF4E2);
  static const _medals = [
    Color(0xFFF2C94C),
    Color(0xFFD5D9E3),
    Color(0xFFE0A46B),
  ];
  // Sample rows: team palette index, points per round, playing now.
  static const _rows = [
    (0, [4, 3, 5], false),
    (1, [3, 5, 2], true),
    (2, [2, 4, 3], false),
  ];

  @override
  Widget build(BuildContext context) => ExcludeSemantics(
    child: LayoutBuilder(
      builder: (context, box) {
        final u = box.maxWidth / 100; // like the TV's --s
        Widget cell(String text, {Color? bg, Color fg = _paper, Border? b}) =>
            Container(
              width: u * 7,
              height: u * 7,
              margin: EdgeInsets.only(left: u * 1.2),
              alignment: Alignment.center,
              decoration: BoxDecoration(
                color: bg ?? _night.withValues(alpha: .7),
                borderRadius: BorderRadius.circular(u * 1.4),
                border: b,
              ),
              child: Text(
                text,
                style: TextStyle(
                  fontSize: u * 4.2,
                  height: 1,
                  fontWeight: FontWeight.w800,
                  color: fg,
                ),
              ),
            );
        return Stack(
          fit: StackFit.expand,
          children: [
            Image.asset(backdrop, fit: BoxFit.cover),
            DecoratedBox(
              decoration: BoxDecoration(
                gradient: LinearGradient(
                  begin: Alignment.topCenter,
                  end: Alignment.bottomCenter,
                  colors: [
                    _night.withValues(alpha: .62),
                    _night.withValues(alpha: .9),
                  ],
                ),
              ),
            ),
            Padding(
              padding: EdgeInsets.fromLTRB(u * 5, u * 4, u * 5, u * 3),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  // eyebrow and title, as on the TV
                  Align(
                    alignment: Alignment.centerLeft,
                    child: Container(
                      width: u * 22,
                      height: u * 1.8,
                      color: _gold.withValues(alpha: .85),
                    ),
                  ),
                  SizedBox(height: u * 1.6),
                  Align(
                    alignment: Alignment.centerLeft,
                    child: Container(
                      width: u * 34,
                      height: u * 4.6,
                      decoration: BoxDecoration(
                        color: _paper,
                        borderRadius: BorderRadius.circular(u),
                      ),
                    ),
                  ),
                  SizedBox(height: u * 2.4),
                  for (final (rank, (team, points, live)) in _rows.indexed) ...[
                    Container(
                      height: u * 10.4,
                      padding: EdgeInsets.symmetric(horizontal: u * 1.6),
                      decoration: BoxDecoration(
                        color: live
                            ? _gold.withValues(alpha: .14)
                            : _paper.withValues(alpha: .07),
                        borderRadius: BorderRadius.circular(u * 2),
                        border: Border.all(
                          color: live ? _gold : _paper.withValues(alpha: .14),
                          width: u * .4,
                        ),
                      ),
                      child: Row(
                        children: [
                          Container(
                            width: u * 6.6,
                            height: u * 6.6,
                            decoration: BoxDecoration(
                              color: _medals[rank],
                              shape: BoxShape.circle,
                            ),
                          ),
                          SizedBox(width: u * 1.6),
                          Container(
                            width: u * 6,
                            height: u * 6,
                            decoration: BoxDecoration(
                              color: teamStyles[team].color,
                              shape: BoxShape.circle,
                              border: Border.all(color: _paper, width: u * .5),
                            ),
                          ),
                          SizedBox(width: u * 1.6),
                          Expanded(
                            child: Align(
                              alignment: Alignment.centerLeft,
                              child: FractionallySizedBox(
                                widthFactor: .85 - rank * .12,
                                child: Container(
                                  height: u * 2.8,
                                  decoration: BoxDecoration(
                                    color: _paper.withValues(alpha: .85),
                                    borderRadius: BorderRadius.circular(u),
                                  ),
                                ),
                              ),
                            ),
                          ),
                          for (final (i, p) in points.indexed)
                            cell(
                              '$p',
                              bg: !live && p == 5
                                  ? _gold
                                  : (live && i == points.length - 1
                                        ? _gold.withValues(alpha: .2)
                                        : null),
                              fg: !live && p == 5 ? _night : _paper,
                              b: live && i == points.length - 1
                                  ? Border.all(color: _gold, width: u * .4)
                                  : null,
                            ),
                          SizedBox(width: u * 2.4),
                          Container(
                            width: u * 11,
                            height: u * 8,
                            alignment: Alignment.center,
                            decoration: BoxDecoration(
                              color: _night.withValues(alpha: .85),
                              borderRadius: BorderRadius.circular(u * 1.6),
                            ),
                            child: Text(
                              '${points.fold(0, (a, b) => a + b)}',
                              style: TextStyle(
                                fontSize: u * 5.4,
                                height: 1,
                                fontWeight: FontWeight.w900,
                                color: const Color(0xFFFFE9A8),
                              ),
                            ),
                          ),
                        ],
                      ),
                    ),
                    SizedBox(height: u * 1.6),
                  ],
                ],
              ),
            ),
          ],
        );
      },
    ),
  );
}

/// Google Cast devices on this network, and the current cast.
class _CastSection extends StatefulWidget {
  const _CastSection({required this.cast});
  final CastController cast;

  @override
  State<_CastSection> createState() => _CastSectionState();
}

class _CastSectionState extends State<_CastSection> {
  Timer? _slow;
  bool _searchedAWhile = false;

  @override
  void initState() {
    super.initState();
    widget.cast.startScan();
    _slow = Timer(const Duration(seconds: 8), () {
      if (mounted) setState(() => _searchedAWhile = true);
    });
  }

  @override
  void dispose() {
    _slow?.cancel();
    widget.cast.stopScan();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => ListenableBuilder(
    listenable: widget.cast,
    builder: (context, _) {
      final cast = widget.cast;
      final current = cast.status == CastStatus.idle ? null : cast.device;
      final others = [
        for (final d in cast.devices)
          if (d.id != current?.id) d,
      ];
      return Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          if (current != null) ...[
            _CurrentCast(cast: cast, device: current),
            const SizedBox(height: 8),
          ],
          if (cast.error != null) ...[
            Text(
              cast.error!,
              style: Gn.uiStyle(14, color: Gn.violation, height: 1.35),
            ),
            const SizedBox(height: 8),
          ],
          for (final d in others) ...[
            _DeviceRow(
              device: d,
              enabled: cast.status != CastStatus.connecting,
              onTap: () => unawaited(cast.connect(d)),
            ),
            const SizedBox(height: 6),
          ],
          if (others.isEmpty && current == null)
            Container(
              padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 14),
              decoration: BoxDecoration(
                color: Gn.surface1,
                borderRadius: BorderRadius.circular(Gn.rMd),
              ),
              child: Row(
                children: [
                  if (!_searchedAWhile) ...[
                    const SizedBox(
                      width: 18,
                      height: 18,
                      child: CircularProgressIndicator(
                        strokeWidth: 2,
                        color: Gn.text2,
                      ),
                    ),
                    const SizedBox(width: 12),
                  ],
                  Expanded(
                    child: Text(
                      _searchedAWhile
                          ? 'No Cast devices found. The Chromecast or Google '
                                'TV must be on the same Wi-Fi as this phone.'
                          : 'Looking for Chromecasts and Google TVs…',
                      style: Gn.uiStyle(14, color: Gn.text2, height: 1.35),
                    ),
                  ),
                ],
              ),
            ),
        ],
      );
    },
  );
}

class _CurrentCast extends StatelessWidget {
  const _CurrentCast({required this.cast, required this.device});
  final CastController cast;
  final CastDevice device;

  @override
  Widget build(BuildContext context) {
    final (detail, color) = switch (cast.status) {
      CastStatus.connected => ('Showing the quest map', Gn.correct),
      CastStatus.connecting => ('Opening the quest map on the TV…', Gn.text2),
      CastStatus.reconnecting => (
        'Connection lost. Reconnecting… The TV keeps the map on screen.',
        Gn.warning,
      ),
      CastStatus.idle => ('', Gn.text2),
    };
    return Container(
      padding: const EdgeInsets.fromLTRB(14, 12, 10, 12),
      decoration: BoxDecoration(
        color: Gn.surface1,
        borderRadius: BorderRadius.circular(Gn.rMd),
        border: Border.all(color: color.withValues(alpha: .6)),
      ),
      child: Row(
        children: [
          Icon(
            cast.status == CastStatus.connected
                ? Icons.cast_connected_rounded
                : Icons.cast_rounded,
            color: color,
          ),
          const SizedBox(width: 12),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  device.name,
                  style: Gn.uiStyle(15, weight: FontWeight.w700),
                ),
                const SizedBox(height: 2),
                Text(
                  detail,
                  style: Gn.uiStyle(13, color: Gn.text2, height: 1.3),
                ),
              ],
            ),
          ),
          const SizedBox(width: 8),
          if (cast.status == CastStatus.connecting)
            const SizedBox(
              width: 20,
              height: 20,
              child: CircularProgressIndicator(strokeWidth: 2, color: Gn.text2),
            )
          else
            TextButton(
              onPressed: () => unawaited(cast.disconnect()),
              style: TextButton.styleFrom(
                foregroundColor: Gn.text1,
                minimumSize: const Size(Gn.touchMin, Gn.touchMin),
              ),
              child: const Text('Stop'),
            ),
        ],
      ),
    );
  }
}

class _DeviceRow extends StatelessWidget {
  const _DeviceRow({
    required this.device,
    required this.enabled,
    required this.onTap,
  });
  final CastDevice device;
  final bool enabled;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) => Semantics(
    button: true,
    enabled: enabled,
    label: 'Cast to ${device.name}',
    excludeSemantics: true,
    child: Material(
      color: Gn.surface1,
      borderRadius: BorderRadius.circular(Gn.rMd),
      child: InkWell(
        borderRadius: BorderRadius.circular(Gn.rMd),
        onTap: enabled ? onTap : null,
        child: ConstrainedBox(
          constraints: const BoxConstraints(minHeight: 56),
          child: Padding(
            padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 8),
            child: Row(
              children: [
                const Icon(Icons.cast_rounded, size: 22, color: Gn.text2),
                const SizedBox(width: 12),
                Expanded(
                  child: Column(
                    mainAxisSize: MainAxisSize.min,
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        device.name,
                        style: Gn.uiStyle(15, weight: FontWeight.w700),
                      ),
                      if (device.model.isNotEmpty)
                        Text(
                          device.model,
                          style: Gn.uiStyle(12, color: Gn.text3),
                        ),
                    ],
                  ),
                ),
                const Icon(Icons.chevron_right_rounded, color: Gn.text3),
              ],
            ),
          ),
        ),
      ),
    ),
  );
}

/// The browser display: on/off switch, QR code and address.
class _BrowserSection extends StatelessWidget {
  const _BrowserSection({required this.display, required this.compact});
  final QuestDisplayService display;

  /// Shorter wording when shown under Google Cast.
  final bool compact;

  @override
  Widget build(BuildContext context) => ListenableBuilder(
    listenable: display,
    builder: (context, _) {
      final url = display.url;
      return Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Text(
            compact
                ? 'For smart TVs, laptops and tablets with a web browser. '
                      'Works without internet on the same Wi-Fi or this '
                      'phone’s hotspot.'
                : 'The screen opens this link in its web browser. It must be '
                      'on the same Wi-Fi or on this phone’s hotspot. No app or '
                      'internet needed.',
            style: Gn.uiStyle(14, color: Gn.text2, height: 1.4),
          ),
          const SizedBox(height: 12),
          Container(
            height: 56,
            padding: const EdgeInsets.only(left: 14, right: 8),
            decoration: BoxDecoration(
              color: Gn.surface1,
              borderRadius: BorderRadius.circular(Gn.rMd),
            ),
            child: Row(
              children: [
                const Icon(Icons.tv_rounded, size: 20, color: Gn.text2),
                const SizedBox(width: 10),
                Expanded(
                  child: Text(
                    display.starting ? 'Starting…' : 'Browser display',
                    style: Gn.uiStyle(15, weight: FontWeight.w700),
                  ),
                ),
                Switch.adaptive(
                  value: display.enabled || display.starting,
                  onChanged: display.starting
                      ? null
                      : (on) =>
                            unawaited(on ? display.start() : display.stop()),
                ),
              ],
            ),
          ),
          if (display.error != null) ...[
            const SizedBox(height: 10),
            Text(display.error!, style: Gn.uiStyle(14, color: Gn.violation)),
          ],
          if (url != null) ...[
            const SizedBox(height: 18),
            Center(
              child: Container(
                decoration: BoxDecoration(
                  color: Gn.card,
                  borderRadius: BorderRadius.circular(Gn.rLg),
                ),
                child: QrImageView(
                  data: url,
                  size: 220,
                  padding: const EdgeInsets.all(14),
                  backgroundColor: Gn.card,
                  eyeStyle: const QrEyeStyle(
                    eyeShape: QrEyeShape.circle,
                    color: Gn.ink,
                  ),
                  dataModuleStyle: const QrDataModuleStyle(
                    dataModuleShape: QrDataModuleShape.circle,
                    color: Gn.ink,
                  ),
                  semanticsLabel: 'QR code for the quest display address',
                ),
              ),
            ),
            const SizedBox(height: 12),
            Text(
              'Or type this into the TV’s browser:',
              textAlign: TextAlign.center,
              style: Gn.uiStyle(13, color: Gn.text3),
            ),
            const SizedBox(height: 4),
            GestureDetector(
              onLongPress: () {
                Clipboard.setData(ClipboardData(text: url));
                ScaffoldMessenger.of(
                  context,
                ).showSnackBar(const SnackBar(content: Text('Address copied')));
              },
              child: SelectableText(
                url.replaceFirst('http://', '').replaceFirst(RegExp(r'/$'), ''),
                textAlign: TextAlign.center,
                style: Gn.displayStyle(26, color: Gn.spark, spacing: 0),
              ),
            ),
            const SizedBox(height: 12),
            Center(
              child: Pill(
                icon: display.viewers > 0
                    ? Icons.check_circle_rounded
                    : Icons.hourglass_empty_rounded,
                text: switch (display.viewers) {
                  0 => 'Waiting for a screen to connect',
                  1 => '1 screen connected',
                  final n => '$n screens connected',
                },
                bg: display.viewers > 0 ? Gn.correct : Gn.surface2,
                fg: display.viewers > 0 ? Gn.ink : Gn.text2,
                height: 34,
              ),
            ),
            const SizedBox(height: 14),
            Text(
              'Screens can join at any time and catch up straight away. Keep '
              'Game Night open on this phone: if it locks, the TV waits and '
              'resumes when you come back.',
              textAlign: TextAlign.center,
              style: Gn.uiStyle(13, color: Gn.text3, height: 1.4),
            ),
          ],
        ],
      );
    },
  );
}
