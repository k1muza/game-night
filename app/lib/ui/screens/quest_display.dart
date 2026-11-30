// Live quest map: the setup preview card and the "Show on a TV" sheet
// (switch, QR code, address, connected screens).
import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:qr_flutter/qr_flutter.dart';

import '../../app.dart';
import '../../model/game_kind.dart';
import '../../quest/quest.dart';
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
        return Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            const Eyebrow('Quest map'),
            const SizedBox(height: 8),
            Semantics(
              button: true,
              label:
                  '${map.title}, $stops-stop journey to ${map.destination}. Show on a TV.',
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
                        child: Image.asset(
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
                                    '$stops stops from ${map.start} to ${map.destination}',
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
      },
    );
  }
}

/// "TV off" / "TV on · 2" status pill that tracks the service.
class QuestDisplayPill extends StatelessWidget {
  const QuestDisplayPill({super.key, required this.display});
  final QuestDisplayService display;

  @override
  Widget build(BuildContext context) => ListenableBuilder(
    listenable: display,
    builder: (context, _) {
      final on = display.enabled;
      return Pill(
        icon: Icons.tv_rounded,
        text: on
            ? (display.viewers > 0 ? 'On TV · ${display.viewers}' : 'TV on')
            : 'Show on TV',
        bg: on ? Gn.correct : Gn.surface2,
        fg: on ? Gn.ink : Gn.text1,
        height: 34,
      );
    },
  );
}

Future<void> showQuestDisplaySheet(BuildContext context, GameKind game) {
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
  final GameKind game;

  @override
  Widget build(BuildContext context) => ListenableBuilder(
    listenable: display,
    builder: (context, _) {
      final url = display.url;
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
                child: Text(
                  'Quest map on a TV',
                  style: Gn.displayStyle(22, spacing: 0),
                ),
              ),
            ],
          ),
          const SizedBox(height: 14),
          Text(
            'Show the ${game.title} quest map on a smart TV, laptop or tablet. '
            'Teams march along the road as they score. '
            'The screen opens this link in its web browser. '
            'It must be on the same Wi-Fi or on this phone’s hotspot. '
            'No app or internet needed.',
            style: Gn.uiStyle(14, color: Gn.text2, height: 1.4),
          ),
          const SizedBox(height: 14),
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
                    display.starting ? 'Starting…' : 'TV display',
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
