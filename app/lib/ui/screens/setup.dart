// Game setup (prototype "Quick play" + S06 game details). Accept the defaults
// and start in one tap; everything else is optional and collapsed.
import 'dart:convert';

import 'package:flutter/material.dart';

import '../../app.dart';
import '../../model/cards.dart';
import '../../model/game_kind.dart';
import '../../services/quest_display.dart';
import '../../session/session.dart';
import '../../theme/tokens.dart';
import '../widgets/common.dart';
import '../widgets/glyphs.dart';
import 'play_headrush.dart';
import 'quest_display.dart';
import 'sheets.dart';

class SetupScreen extends StatefulWidget {
  const SetupScreen({super.key, required this.game});
  final GameKind game;

  @override
  State<SetupScreen> createState() => _SetupScreenState();
}

class _SetupScreenState extends State<SetupScreen> {
  final List<(int palette, TextEditingController name)> _teams = [];
  int _rounds = 5;
  late int _seconds = widget.game.defaultSeconds;
  int _questions = 5;
  Difficulty? _difficulty;
  PlayMode _mode = PlayMode.classic;

  /// Head Rush: the chosen categories. null = everything.
  Set<String>? _categories;
  QuestDisplayService? _display;

  @override
  void initState() {
    super.initState();
    _addTeam();
    _addTeam();
    _loadSettings();
  }

  String get _settingsKey => 'setup.${widget.game.name}';

  bool get _referee => _modeAvailable && _mode == PlayMode.referee;

  bool get _modeAvailable =>
      widget.game == GameKind.sprint || widget.game == GameKind.forbidden;

  /// Restores the last settings chosen for this game. Values that are no
  /// longer valid (e.g. a removed timer option) fall back to the defaults.
  void _loadSettings() {
    final scope = AppScope.read(context);
    final raw = scope.store.value(_settingsKey);
    if (raw == null) return;
    try {
      final j = jsonDecode(raw) as Map<String, dynamic>;
      final g = widget.game;
      final r = j['r'];
      if (r is int && r >= 1 && r <= 10) _rounds = r;
      final s = j['s'];
      if (s is int && g.timerOptions.contains(s)) _seconds = s;
      final q = j['q'];
      if (q is int && const [3, 5, 7].contains(q)) _questions = q;
      final d = j['d'];
      if (d is String) {
        final parsed = Difficulty.values.asNameMap()[d];
        if (parsed != null && g.difficulties.contains(parsed)) {
          _difficulty = parsed;
        }
      }
      final cats = j['c'];
      if (cats is List && g == GameKind.headrush) {
        final known = {
          for (final c in scope.controller.library.headrushCategories) c.slug,
        };
        final kept = {...cats.whereType<String>().where(known.contains)};
        _categories = kept.isEmpty || kept.length == known.length ? null : kept;
      }
      if (j['m'] == PlayMode.referee.name &&
          _modeAvailable &&
          scope.referee.supported) {
        _mode = PlayMode.referee;
      }
    } catch (_) {
      scope.store.setValue(_settingsKey, null); // corrupt: start fresh
    }
  }

  void _saveSettings() {
    AppScope.read(context).store.setValue(
      _settingsKey,
      jsonEncode({
        'r': _rounds,
        's': _seconds,
        'q': _questions,
        'd': _difficulty?.name,
        'm': _mode.name,
        if (_categories != null) 'c': _categories!.toList(),
      }),
    );
  }

  /// Applies a settings change, persists it and refreshes the screen.
  void _update(VoidCallback change) {
    setState(change);
    _saveSettings();
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    // Connected TVs preview this game's map while teams are set up.
    _display ??= AppScope.read(context).questDisplay;
    _display?.lobbyGame = widget.game;
  }

  int get _journeyStops => journeyStopsFor(
    GameConfig(
      game: widget.game,
      rounds: _rounds,
      seconds: _seconds,
      questionsPerTurn: _questions,
    ),
  );

  @override
  void dispose() {
    _display?.lobbyGame = null;
    for (final t in _teams) {
      t.$2.dispose();
    }
    super.dispose();
  }

  void _addTeam() {
    final used = _teams.map((t) => t.$1).toSet();
    final p = List.generate(
      teamStyles.length,
      (i) => i,
    ).firstWhere((i) => !used.contains(i));
    _teams.add((p, TextEditingController()));
  }

  Future<void> _start() async {
    final scope = AppScope.of(context);
    final c = scope.controller;
    if (c.hasUnfinished) {
      final ok = await confirm(
        context,
        title: 'Start a new game?',
        body:
            'Your unfinished ${c.session!.game.title} game will be discarded.',
        yes: 'Start new',
        danger: true,
      );
      if (!ok || !mounted) return;
    }
    scope.fx.unlock();
    restoreFullscreen(scope);
    // Duplicate names would make the standings ambiguous: number repeats.
    final seen = <String, int>{};
    final teams = [
      for (final (p, ctrl) in _teams)
        () {
          final base = ctrl.text.trim().isEmpty
              ? teamStyles[p].defaultName
              : ctrl.text.trim();
          final n = seen.update(
            base.toLowerCase(),
            (v) => v + 1,
            ifAbsent: () => 1,
          );
          return Team(n == 1 ? base : '$base $n', p);
        }(),
    ];
    c.newSession(
      GameConfig(
        game: widget.game,
        rounds: _rounds,
        seconds: _seconds,
        questionsPerTurn: _questions,
        difficulty: _difficulty,
        mode: _referee ? PlayMode.referee : PlayMode.classic,
        questStops: _journeyStops,
        categories: _categories,
      ),
      teams,
    );
    // Host Referee shows the QR code for the referee's phone first; that
    // screen starts the referee page and explains any network problem.
    if (_referee) {
      scope.nav.hostReferee();
    } else {
      scope.nav.session();
    }
  }

  Future<void> _showSettings(BuildContext context) async {
    await showModalBottomSheet<void>(
      context: context,
      isScrollControlled: true,
      backgroundColor: Gn.table,
      shape: const RoundedRectangleBorder(
        borderRadius: BorderRadius.vertical(top: Radius.circular(28)),
      ),
      builder: (ctx) {
        final scope = AppScope.of(context);
        final g = widget.game;
        return SafeArea(
          child: StatefulBuilder(
            builder: (ctx, setSheet) => ConstrainedBox(
              constraints: BoxConstraints(
                maxHeight: MediaQuery.of(ctx).size.height * 0.92,
              ),
              child: SingleChildScrollView(
                padding: const EdgeInsets.fromLTRB(20, 16, 20, 16),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    Row(
                      children: [
                        IconSquare(
                          icon: Icons.close_rounded,
                          label: 'Close settings',
                          onTap: () => Navigator.pop(ctx),
                        ),
                        const SizedBox(width: 12),
                        Expanded(
                          child: Text(
                            'Game setup',
                            style: Gn.displayStyle(22, spacing: 0),
                          ),
                        ),
                      ],
                    ),
                    const SizedBox(height: 18),
                    const Eyebrow('Rounds'),
                    const SizedBox(height: 8),
                    _Stepper(
                      label: 'Rounds per team',
                      value: _rounds,
                      min: 1,
                      max: 10,
                      onChanged: (v) => _update(() {
                        _rounds = v;
                        setSheet(() {});
                      }),
                    ),
                    if (g.perQuestionTimer) ...[
                      const SizedBox(height: 16),
                      Text(
                        'Time per question',
                        style: Gn.uiStyle(
                          14,
                          color: Gn.text2,
                          weight: FontWeight.w700,
                        ),
                      ),
                      const SizedBox(height: 8),
                      _Segmented(
                        options: [for (final s in g.timerOptions) ('${s}s', s)],
                        value: _seconds,
                        onChanged: (v) => _update(() {
                          _seconds = v;
                          setSheet(() {});
                        }),
                      ),
                    ] else ...[
                      const SizedBox(height: 16),
                      Text(
                        'Turn length',
                        style: Gn.uiStyle(
                          14,
                          color: Gn.text2,
                          weight: FontWeight.w700,
                        ),
                      ),
                      const SizedBox(height: 8),
                      _Segmented(
                        options: [for (final s in g.timerOptions) ('${s}s', s)],
                        value: _seconds,
                        onChanged: (v) => _update(() {
                          _seconds = v;
                          setSheet(() {});
                        }),
                      ),
                    ],
                    if (g == GameKind.trivia) ...[
                      const SizedBox(height: 16),
                      Text(
                        'Questions per turn',
                        style: Gn.uiStyle(
                          14,
                          color: Gn.text2,
                          weight: FontWeight.w700,
                        ),
                      ),
                      const SizedBox(height: 8),
                      _Segmented(
                        options: const [('3', 3), ('5', 5), ('7', 7)],
                        value: _questions,
                        onChanged: (v) => _update(() {
                          _questions = v;
                          setSheet(() {});
                        }),
                      ),
                    ],
                    if (g.difficulties.isNotEmpty) ...[
                      const SizedBox(height: 16),
                      Text(
                        'Cards',
                        style: Gn.uiStyle(
                          14,
                          color: Gn.text2,
                          weight: FontWeight.w700,
                        ),
                      ),
                      const SizedBox(height: 8),
                      Wrap(
                        spacing: 8,
                        runSpacing: 8,
                        children: [
                          _ChoiceChip(
                            label: 'Mixed',
                            selected: _difficulty == null,
                            onTap: () => _update(() {
                              _difficulty = null;
                              setSheet(() {});
                            }),
                          ),
                          for (final d in g.difficulties)
                            _ChoiceChip(
                              label: d.label,
                              selected: _difficulty == d,
                              onTap: () => _update(() {
                                _difficulty = d;
                                setSheet(() {});
                              }),
                            ),
                        ],
                      ),
                    ],
                    const SizedBox(height: 16),
                    const Eyebrow('Play mode'),
                    const SizedBox(height: 8),
                    Text(
                      _mode == PlayMode.classic
                          ? 'Classic: one phone, no network.'
                          : 'Host Referee: a second phone referees in its browser. No app needed there.',
                      style: Gn.uiStyle(
                        14,
                        color: Gn.text2,
                        weight: FontWeight.w600,
                      ),
                    ),
                    const SizedBox(height: 16),
                    const Eyebrow('Feedback'),
                    const SizedBox(height: 8),
                    _SettingsSwitch(
                      icon: Icons.volume_up_rounded,
                      label: 'Sound effects',
                      value: !scope.fx.muted,
                      onChanged: (v) {
                        scope.fx.muted = !v;
                        scope.store.setFlag('muted', scope.fx.muted);
                        setSheet(() {});
                      },
                    ),
                    const SizedBox(height: 8),
                    _SettingsSwitch(
                      icon: Icons.vibration_rounded,
                      label: 'Haptic feedback',
                      value: scope.fx.hapticsEnabled,
                      onChanged: (v) {
                        scope.fx.hapticsEnabled = v;
                        scope.store.setFlag('hapticsDisabled', !v);
                        setSheet(() {});
                      },
                    ),
                    const SizedBox(height: 16),
                    GnButton(
                      label: 'How to play',
                      icon: Icons.help_outline_rounded,
                      outline: true,
                      foreground: Gn.text1,
                      onPressed: () {
                        Navigator.pop(ctx);
                        showHowToPlay(context, g);
                      },
                    ),
                  ],
                ),
              ),
            ),
          ),
        );
      },
    );
  }

  @override
  Widget build(BuildContext context) {
    final g = widget.game;
    final pal = g.palette;
    final turns = _rounds * _teams.length;
    final perTurn = g == GameKind.trivia
        ? _questions * (_seconds * 0.7 + 12)
        : _seconds + 30;
    final minutes = (turns * perTurn / 60).round();
    return PageFrame(
      maxWidth: 1040,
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
                  onTap: AppScope.of(context).nav.home,
                ),
                const SizedBox(width: 12),
                Expanded(
                  child: FittedBox(
                    fit: BoxFit.scaleDown,
                    alignment: Alignment.centerLeft,
                    child: Text(
                      'Game setup',
                      style: Gn.displayStyle(24, spacing: 0),
                    ),
                  ),
                ),
                IconSquare(
                  icon: Icons.settings_rounded,
                  label: 'Game setup settings',
                  onTap: () => _showSettings(context),
                ),
              ],
            ),
          ),
          const SizedBox(height: 12),
          Expanded(
            child: LayoutBuilder(
              builder: (context, constraints) {
                final modeAvailable = _modeAvailable;
                if (constraints.maxWidth >= GnBreakpoints.tablet) {
                  return Row(
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    children: [
                      Expanded(
                        child: ListView(
                          padding: EdgeInsets.zero,
                          children: [
                            _Hero(game: g),
                            if (modeAvailable) ...[
                              const SizedBox(height: 14),
                              _modeSection(context),
                            ],
                            const SizedBox(height: 22),
                            if (g == GameKind.headrush) ...[
                              _rushSection(),
                              const SizedBox(height: 22),
                            ],
                            QuestMapCard(game: g, stops: _journeyStops),
                            const SizedBox(height: 14),
                            _summary(turns, minutes),
                          ],
                        ),
                      ),
                      const SizedBox(width: 24),
                      Expanded(
                        child: ListView(
                          padding: EdgeInsets.zero,
                          children: [_teamsSection()],
                        ),
                      ),
                    ],
                  );
                }
                return ListView(
                  padding: EdgeInsets.zero,
                  children: [
                    _Hero(game: g),
                    if (modeAvailable) ...[
                      const SizedBox(height: 14),
                      _modeSection(context),
                    ],
                    const SizedBox(height: 22),
                    _teamsSection(),
                    const SizedBox(height: 22),
                    if (g == GameKind.headrush) ...[
                      _rushSection(),
                      const SizedBox(height: 22),
                    ],
                    QuestMapCard(game: g, stops: _journeyStops),
                    const SizedBox(height: 14),
                    _summary(turns, minutes),
                    const SizedBox(height: 20),
                  ],
                );
              },
            ),
          ),
          const SizedBox(height: 8),
          Center(
            child: ConstrainedBox(
              constraints: const BoxConstraints(maxWidth: 560),
              child: GnButton(
                label: _referee ? 'Host Referee' : 'Start game',
                icon: _referee
                    ? Icons.qr_code_2_rounded
                    : Icons.play_arrow_rounded,
                color: pal.accent,
                lip: pal.deep,
                onPressed: g == GameKind.headrush && _mixCount == 0
                    ? null
                    : _start,
              ),
            ),
          ),
        ],
      ),
    );
  }

  /// Head Rush terms left in after the category and difficulty choices.
  int get _mixCount => AppScope.read(context).controller.library.headrush.values
      .where(
        (c) =>
            (_categories?.contains(c.category) ?? true) &&
            (_difficulty == null || c.difficulty == _difficulty),
      )
      .length;

  void _toggleCategory(String slug, int total) => _update(() {
    // From "Everything", the first tap picks just that one.
    final next = {...?_categories};
    if (!next.remove(slug)) next.add(slug);
    _categories = next.isEmpty || next.length == total ? null : next;
  });

  Widget _rushSection() {
    final scope = AppScope.read(context);
    final all = scope.controller.library.headrushCategories;
    final mix = _mixCount;
    final need = _rounds * _teams.length * _seconds / 6;
    final tap = scope.store.flag(headRushTapFlag);
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Row(
          children: [
            const Eyebrow('Categories'),
            const Spacer(),
            Text('$mix terms', style: Gn.uiStyle(13, color: Gn.text3)),
          ],
        ),
        const SizedBox(height: 10),
        Wrap(
          spacing: 8,
          runSpacing: 8,
          children: [
            _ChoiceChip(
              label: 'Everything',
              selected: _categories == null,
              onTap: () => _update(() => _categories = null),
            ),
            for (final c in all)
              _ChoiceChip(
                label: c.label,
                selected: _categories?.contains(c.slug) ?? false,
                onTap: () => _toggleCategory(c.slug, all.length),
              ),
          ],
        ),
        if (mix < need) ...[
          const SizedBox(height: 10),
          Text(
            mix == 0
                ? 'No ${_difficulty?.label.toLowerCase() ?? ''} terms here. Add a category or change the difficulty.'
                : 'A small mix for this many turns: some terms will come back.',
            style: Gn.uiStyle(13, color: Gn.warning),
          ),
        ],
        const SizedBox(height: 22),
        const Eyebrow('Controls'),
        const SizedBox(height: 7),
        _Segmented<bool>(
          options: const [('Tilt', false), ('Tap', true)],
          value: tap,
          onChanged: (v) =>
              setState(() => scope.store.setFlag(headRushTapFlag, v)),
        ),
        const SizedBox(height: 7),
        Text(
          tap
              ? 'A teammate taps the answers. No tilting needed.'
              : 'Tilt down for got it, up to skip.',
          style: Gn.uiStyle(13, color: Gn.text3, weight: FontWeight.w600),
        ),
      ],
    );
  }

  Widget _modeSection(BuildContext context) => Column(
    crossAxisAlignment: CrossAxisAlignment.stretch,
    children: [
      const Eyebrow('Play mode'),
      const SizedBox(height: 7),
      _Segmented<PlayMode>(
        options: const [
          ('Classic', PlayMode.classic),
          ('Host Referee', PlayMode.referee),
        ],
        value: _mode,
        onChanged: (v) {
          if (v == PlayMode.referee &&
              !AppScope.of(context).referee.supported) {
            ScaffoldMessenger.of(context).showSnackBar(
              const SnackBar(
                content: Text(
                  'Hosting a referee needs the Android or iOS app.',
                ),
              ),
            );
            return;
          }
          _update(() => _mode = v);
        },
      ),
      const SizedBox(height: 7),
      Text(
        _mode == PlayMode.classic
            ? 'Classic: One phone.'
            : 'Host Referee: a second phone referees in its browser. No app needed there.',
        style: Gn.uiStyle(13, color: Gn.text3, weight: FontWeight.w600),
      ),
    ],
  );

  Widget _teamsSection() => Column(
    crossAxisAlignment: CrossAxisAlignment.stretch,
    children: [
      Row(
        children: [
          const Eyebrow('Teams'),
          const Spacer(),
          Text('Names optional', style: Gn.uiStyle(13, color: Gn.text3)),
        ],
      ),
      const SizedBox(height: 10),
      for (final (i, (p, ctrl)) in _teams.indexed) ...[
        _TeamRow(
          palette: p,
          controller: ctrl,
          onRemove: _teams.length > 2
              ? () => setState(() {
                  _teams.removeAt(i).$2.dispose();
                })
              : null,
        ),
        const SizedBox(height: 8),
      ],
      if (_teams.length < 6)
        _DashedButton(label: 'Add a team', onTap: () => setState(_addTeam)),
    ],
  );

  Widget _summary(int turns, int minutes) => Text(
    '$_rounds rounds · $turns turns · about $minutes min',
    style: Gn.uiStyle(13, color: Gn.text3, weight: FontWeight.w600),
  );
}

class _Hero extends StatelessWidget {
  const _Hero({required this.game});
  final GameKind game;
  @override
  Widget build(BuildContext context) {
    final pal = game.palette;
    // Min height, not fixed: with large system text the title + tagline
    // need more than 128px, so the card grows instead of overflowing.
    return Container(
      decoration: BoxDecoration(
        color: pal.accent,
        borderRadius: BorderRadius.circular(Gn.r2xl - 4),
        boxShadow: [BoxShadow(color: pal.deep, offset: const Offset(0, 5))],
      ),
      clipBehavior: Clip.antiAlias,
      child: Stack(
        children: [
          Positioned.fill(child: GameMotif(game)),
          ConstrainedBox(
            constraints: const BoxConstraints(minHeight: 128),
            child: IntrinsicHeight(
              child: Padding(
                padding: const EdgeInsets.all(14),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    GlyphTile(game, size: 38),
                    const Spacer(),
                    const SizedBox(height: 6),
                    Text(
                      game.title,
                      style: Gn.displayStyle(34, color: Gn.ink, height: 1.0),
                    ),
                    const SizedBox(height: 6),
                    Text(
                      game.tagline,
                      style: Gn.uiStyle(
                        15,
                        color: Gn.ink,
                        weight: FontWeight.w700,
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

class _TeamRow extends StatelessWidget {
  const _TeamRow({
    required this.palette,
    required this.controller,
    this.onRemove,
  });
  final int palette;
  final TextEditingController controller;
  final VoidCallback? onRemove;

  @override
  Widget build(BuildContext context) {
    final st = teamStyles[palette];
    return Container(
      height: 52,
      padding: const EdgeInsets.only(left: 16, right: 6),
      decoration: BoxDecoration(
        color: Gn.surface1,
        borderRadius: BorderRadius.circular(18),
      ),
      child: Row(
        children: [
          TeamMark(palette, size: 22),
          const SizedBox(width: 12),
          Expanded(
            child: TextField(
              controller: controller,
              maxLength: 18,
              textCapitalization: TextCapitalization.words,
              style: Gn.uiStyle(17, weight: FontWeight.w700),
              decoration: InputDecoration(
                hintText: st.defaultName,
                hintStyle: Gn.uiStyle(
                  17,
                  color: Gn.text2,
                  weight: FontWeight.w700,
                ),
                border: InputBorder.none,
                counterText: '',
                isDense: true,
              ),
            ),
          ),
          if (onRemove != null)
            IconButton(
              onPressed: onRemove,
              tooltip:
                  'Remove ${controller.text.isEmpty ? st.defaultName : controller.text}',
              icon: const Icon(Icons.close_rounded, color: Gn.text3),
            )
          else
            const Padding(
              padding: EdgeInsets.only(right: 10),
              child: Icon(Icons.edit_rounded, color: Gn.text3, size: 18),
            ),
        ],
      ),
    );
  }
}

class _DashedButton extends StatelessWidget {
  const _DashedButton({required this.label, required this.onTap});
  final String label;
  final VoidCallback onTap;
  @override
  Widget build(BuildContext context) => Semantics(
    button: true,
    label: label,
    excludeSemantics: true,
    onTap: onTap,
    child: GestureDetector(
      onTap: onTap,
      child: Container(
        height: 52,
        decoration: BoxDecoration(
          borderRadius: BorderRadius.circular(18),
          border: Border.all(color: Gn.border, width: 2),
        ),
        child: Row(
          mainAxisAlignment: MainAxisAlignment.center,
          children: [
            const Icon(Icons.add_rounded, color: Gn.text2),
            const SizedBox(width: 6),
            Text(
              label,
              style: Gn.uiStyle(15, color: Gn.text2, weight: FontWeight.w700),
            ),
          ],
        ),
      ),
    ),
  );
}

class _SettingsSwitch extends StatelessWidget {
  const _SettingsSwitch({
    required this.icon,
    required this.label,
    required this.value,
    required this.onChanged,
  });

  final IconData icon;
  final String label;
  final bool value;
  final ValueChanged<bool> onChanged;

  @override
  Widget build(BuildContext context) => Container(
    height: 52,
    padding: const EdgeInsets.only(left: 14, right: 8),
    decoration: BoxDecoration(
      color: Gn.surface1,
      borderRadius: BorderRadius.circular(Gn.rMd),
    ),
    child: Row(
      children: [
        Icon(icon, size: 20, color: Gn.text2),
        const SizedBox(width: 10),
        Expanded(
          child: Text(label, style: Gn.uiStyle(15, weight: FontWeight.w700)),
        ),
        Switch.adaptive(value: value, onChanged: onChanged),
      ],
    ),
  );
}

class _Stepper extends StatelessWidget {
  const _Stepper({
    required this.label,
    required this.value,
    required this.min,
    required this.max,
    required this.onChanged,
  });
  final String label;
  final int value, min, max;
  final ValueChanged<int> onChanged;

  @override
  Widget build(BuildContext context) => Container(
    height: 60,
    padding: const EdgeInsets.only(left: 16, right: 6),
    decoration: BoxDecoration(
      color: Gn.surface1,
      borderRadius: BorderRadius.circular(18),
    ),
    child: Row(
      children: [
        Text(label, style: Gn.uiStyle(16, weight: FontWeight.w700)),
        const Spacer(),
        _round(
          Icons.remove_rounded,
          'Fewer turns',
          value > min ? () => onChanged(value - 1) : null,
        ),
        SizedBox(
          width: 44,
          child: Semantics(
            value: '$value',
            label: label,
            child: Text(
              '$value',
              textAlign: TextAlign.center,
              style: Gn.displayStyle(24, spacing: 0),
            ),
          ),
        ),
        _round(
          Icons.add_rounded,
          'More turns',
          value < max ? () => onChanged(value + 1) : null,
        ),
      ],
    ),
  );

  Widget _round(IconData i, String label, VoidCallback? onTap) => Semantics(
    button: true,
    enabled: onTap != null,
    label: label,
    excludeSemantics: true,
    onTap: onTap,
    child: GestureDetector(
      onTap: onTap,
      child: Container(
        width: 48,
        height: 48,
        decoration: BoxDecoration(
          color: Gn.surface2,
          borderRadius: BorderRadius.circular(14),
        ),
        child: Icon(
          i,
          color: onTap == null ? Gn.text3.withValues(alpha: 0.4) : Gn.text1,
        ),
      ),
    ),
  );
}

class _Segmented<T> extends StatelessWidget {
  const _Segmented({
    required this.options,
    required this.value,
    required this.onChanged,
  });
  final List<(String, T)> options;
  final T value;
  final ValueChanged<T> onChanged;

  @override
  Widget build(BuildContext context) => Container(
    height: 52,
    padding: const EdgeInsets.all(4),
    decoration: BoxDecoration(
      color: Gn.surface1,
      borderRadius: BorderRadius.circular(Gn.rMd),
    ),
    child: Row(
      children: [
        for (final (label, v) in options)
          Expanded(
            child: Semantics(
              button: true,
              selected: v == value,
              label: label,
              excludeSemantics: true,
              onTap: () => onChanged(v),
              child: GestureDetector(
                onTap: () => onChanged(v),
                child: AnimatedContainer(
                  duration: Gn.quick,
                  alignment: Alignment.center,
                  decoration: BoxDecoration(
                    color: v == value ? Gn.card : Colors.transparent,
                    borderRadius: BorderRadius.circular(Gn.rSm),
                  ),
                  child: Text(
                    label,
                    style: Gn.uiStyle(
                      15,
                      color: v == value ? Gn.ink : Gn.text2,
                      weight: FontWeight.w700,
                    ),
                  ),
                ),
              ),
            ),
          ),
      ],
    ),
  );
}

class _ChoiceChip extends StatelessWidget {
  const _ChoiceChip({
    required this.label,
    required this.selected,
    required this.onTap,
  });
  final String label;
  final bool selected;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) => Semantics(
    button: true,
    selected: selected,
    label: label,
    excludeSemantics: true,
    onTap: onTap,
    child: GestureDetector(
      onTap: onTap,
      child: Container(
        height: 44,
        padding: const EdgeInsets.symmetric(horizontal: 16),
        decoration: BoxDecoration(
          color: selected ? Gn.card : Gn.surface1,
          borderRadius: BorderRadius.circular(999),
        ),
        child: Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            if (selected) ...[
              const Icon(Icons.check_rounded, size: 16, color: Gn.ink),
              const SizedBox(width: 4),
            ],
            Text(
              label,
              style: Gn.uiStyle(
                14,
                color: selected ? Gn.ink : Gn.text1,
                weight: FontWeight.w700,
              ),
            ),
          ],
        ),
      ),
    ),
  );
}
