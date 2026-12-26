import 'dart:convert';

import 'package:flutter/services.dart' show AssetBundle;

import 'game_kind.dart';

enum Difficulty {
  easy,
  medium,
  hard,
  expert;

  static Difficulty parse(String s) => Difficulty.values.byName(s);

  /// The band a Trivia hardness rating (1–10) falls in. Bands drive the
  /// setup filter and the per-team difficulty mix.
  static Difficulty fromHardness(int h) => h <= 3
      ? easy
      : h <= 5
      ? medium
      : h <= 7
      ? hard
      : expert;

  String get label => '${name[0].toUpperCase()}${name.substring(1)}';
}

class SprintTerm {
  const SprintTerm(this.text, this.difficulty, [this.context]);
  final String text;
  final Difficulty difficulty;

  /// Optional disambiguation label supplied by the dataset (e.g. "Biblical king").
  final String? context;
}

class SprintCard {
  const SprintCard(this.id, this.terms);
  final String id;
  final List<SprintTerm> terms;
}

class CharadesCard {
  const CharadesCard(this.id, this.prompt, this.category, this.difficulty);
  final String id;
  final String prompt;
  final String category;
  final Difficulty difficulty;
}

class TriviaCard {
  const TriviaCard(
    this.id,
    this.question,
    this.answer,
    this.distractors,
    this.explanation,
    this.hardness,
    this.category,
  );
  final String id;
  final String question;
  final String answer;
  final List<String> distractors;
  final String explanation;

  /// 1 (nearly everyone gets it) to 10 (a guess), rated for an average
  /// Zimbabwean adult with the four options in front of them.
  final int hardness;
  final String category;

  Difficulty get difficulty => Difficulty.fromHardness(hardness);

  /// Option 0 is always the correct answer; display order is shuffled per question.
  List<String> get options => [answer, ...distractors];
}

class ForbiddenCard {
  const ForbiddenCard(
    this.id,
    this.target,
    this.clues,
    this.difficulty,
    this.category,
  );
  final String id;
  final String target;
  final List<String> clues;
  final Difficulty difficulty;
  final String category;
}

class HeadRushCard {
  const HeadRushCard(this.id, this.term, this.category, this.difficulty);
  final String id;

  /// The term as authored, e.g. "Sadza" or "Steam (gaming platform)".
  final String term;

  /// Category slug from the dataset, e.g. "food-drinks".
  final String category;
  final Difficulty difficulty;

  static final _note = RegExp(r'^(.+?)\s*\(([^()]+)\)$');

  /// The words teammates read across the room, without the bracketed note.
  String get headline => _note.firstMatch(term)?.group(1) ?? term;

  /// The bracketed note that tells two meanings apart, shown small.
  String? get note => _note.firstMatch(term)?.group(2);
}

/// A Head Rush category that can be switched on or off in setup.
class HeadRushCategory {
  const HeadRushCategory(this.slug, this.count);
  final String slug;
  final int count;

  /// Short names for the setup chips. A category added to the dataset later
  /// works without a change here: its name is made from the slug.
  static const _labels = {
    'animals': 'Animals',
    'everyday-objects': 'Everyday things',
    'actions': 'Actions',
    'culture': 'Zim & Africa',
    'personalities': 'Famous people',
    'characters': 'Characters',
    'internet-slang': 'Internet & slang',
    'professions': 'Jobs',
    'food-drinks': 'Food & drink',
    'entertainment-sports': 'Shows & sport',
    'places-geography': 'Places',
    'places': 'Places',
    'technology-brands': 'Tech & brands',
  };

  String get label {
    final known = _labels[slug];
    if (known != null) return known;
    final words = slug.replaceAll('-', ' ').trim();
    return words.isEmpty
        ? 'Other'
        : '${words[0].toUpperCase()}${words.substring(1)}';
  }
}

/// Runtime card library built from the slim decks produced by
/// `tool/build_content.dart`. Contains no editorial metadata.
class ContentLibrary {
  ContentLibrary({
    required List<SprintCard> sprint,
    required List<CharadesCard> charades,
    required List<TriviaCard> trivia,
    required List<ForbiddenCard> forbidden,
    List<HeadRushCard> headrush = const [],
  }) : sprint = {for (final c in sprint) c.id: c},
       charades = {for (final c in charades) c.id: c},
       trivia = {for (final c in trivia) c.id: c},
       forbidden = {for (final c in forbidden) c.id: c},
       headrush = {for (final c in headrush) c.id: c};

  final Map<String, SprintCard> sprint;
  final Map<String, CharadesCard> charades;
  final Map<String, TriviaCard> trivia;
  final Map<String, ForbiddenCard> forbidden;
  final Map<String, HeadRushCard> headrush;
  Map<String, dynamic>? manifest;

  static Future<ContentLibrary> load(AssetBundle bundle) async {
    Future<String> read(String n) => bundle.loadString('assets/decks/$n.json');
    final parts = await Future.wait([
      read('sprint'),
      read('charades'),
      read('trivia'),
      read('forbidden'),
      read('headrush'),
    ]);
    final library = ContentLibrary.fromJson(
      sprint: parts[0],
      charades: parts[1],
      trivia: parts[2],
      forbidden: parts[3],
      headrush: parts[4],
    );
    library.manifest =
        jsonDecode(await bundle.loadString('assets/decks/meta.json'))
            as Map<String, dynamic>;
    return library;
  }

  factory ContentLibrary.fromJson({
    required String sprint,
    required String charades,
    required String trivia,
    required String forbidden,
    String headrush = '[]',
  }) {
    List<Map<String, dynamic>> rows(String s) =>
        (jsonDecode(s) as List).cast<Map<String, dynamic>>();
    return ContentLibrary(
      sprint: [
        for (final r in rows(sprint))
          SprintCard(r['id'], [
            for (final t in (r['terms'] as List).cast<Map<String, dynamic>>())
              SprintTerm(t['t'], Difficulty.parse(t['d']), t['c'] as String?),
          ]),
      ],
      charades: [
        for (final r in rows(charades))
          CharadesCard(r['id'], r['p'], r['c'], Difficulty.parse(r['d'])),
      ],
      trivia: [
        for (final r in rows(trivia))
          TriviaCard(
            r['id'],
            r['q'],
            r['a'],
            (r['x'] as List).cast<String>(),
            r['e'],
            r['h'] as int,
            r['c'],
          ),
      ],
      forbidden: [
        for (final r in rows(forbidden))
          ForbiddenCard(
            r['id'],
            r['t'],
            (r['f'] as List).cast<String>(),
            Difficulty.parse(r['d']),
            r['c'],
          ),
      ],
      headrush: [
        for (final r in rows(headrush))
          HeadRushCard(r['id'], r['p'], r['c'], Difficulty.parse(r['d'])),
      ],
    );
  }

  /// Head Rush categories present in the deck, biggest first.
  late final List<HeadRushCategory> headrushCategories = () {
    final counts = <String, int>{};
    for (final c in headrush.values) {
      counts.update(c.category, (n) => n + 1, ifAbsent: () => 1);
    }
    return [for (final e in counts.entries) HeadRushCategory(e.key, e.value)]
      ..sort(
        (a, b) => a.count != b.count
            ? b.count - a.count
            : a.slug.compareTo(b.slug),
      );
  }();

  List<String> ids(GameKind g) => switch (g) {
    GameKind.sprint => sprint.keys.toList(),
    GameKind.charades => charades.keys.toList(),
    GameKind.trivia => trivia.keys.toList(),
    GameKind.forbidden => forbidden.keys.toList(),
    GameKind.headrush => headrush.keys.toList(),
  };

  int count(GameKind g) => switch (g) {
    GameKind.sprint => sprint.length,
    GameKind.charades => charades.length,
    GameKind.trivia => trivia.length,
    GameKind.forbidden => forbidden.length,
    GameKind.headrush => headrush.length,
  };

  /// Sprint cards are pre-balanced (2 easy / 2 medium / 1 hard), so they report medium.
  Difficulty difficultyOf(GameKind g, String id) => switch (g) {
    GameKind.sprint => Difficulty.medium,
    GameKind.charades => charades[id]!.difficulty,
    GameKind.trivia => trivia[id]!.difficulty,
    GameKind.forbidden => forbidden[id]!.difficulty,
    GameKind.headrush => headrush[id]!.difficulty,
  };

  String categoryOf(GameKind g, String id) => switch (g) {
    GameKind.sprint => '',
    GameKind.charades => charades[id]!.category,
    GameKind.trivia => trivia[id]!.category,
    GameKind.forbidden => forbidden[id]!.category,
    GameKind.headrush => headrush[id]!.category,
  };

  /// Short text used in turn summaries.
  String labelOf(GameKind g, String id) => switch (g) {
    GameKind.sprint => sprint[id]!.terms.map((t) => t.text).join(' · '),
    GameKind.charades => charades[id]!.prompt,
    GameKind.trivia => trivia[id]!.question,
    GameKind.forbidden => forbidden[id]!.target,
    GameKind.headrush => headrush[id]!.term,
  };
}
