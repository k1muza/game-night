// Runtime decks: right counts, playable shape, no editorial metadata.
import 'dart:convert';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:game_night/model/cards.dart';

import 'helpers.dart';

void main() {
  final manifest =
      jsonDecode(File('../content/manifest.json').readAsStringSync())
          as Map<String, dynamic>;
  int expected(String game) =>
      ([
                ...manifest['datasets'] as List,
                ...manifest['standaloneDatasets'] as List,
              ].firstWhere((d) => d['game'] == game)
              as Map)['cardCount']
          as int;

  test('decks match the canonical manifest (2,500 cards)', () {
    final lib = realLibrary();
    expect(lib.sprint.length, expected('thirty-seconds'));
    expect(lib.charades.length, expected('charades'));
    expect(lib.trivia.length, expected('trivia'));
    expect(lib.forbidden.length, expected('forbidden-words'));
    expect(lib.headrush.length, expected('head-rush'));
    expect(
      lib.sprint.length +
          lib.charades.length +
          lib.trivia.length +
          lib.forbidden.length,
      manifest['totalCards'],
    );
  });

  test('card IDs are preserved from the canonical decks', () {
    final canonical = File('../content/trivia/cards.jsonl')
        .readAsLinesSync()
        .where((l) => l.trim().isNotEmpty)
        .map((l) => (jsonDecode(l) as Map)['cardId'])
        .toSet();
    expect(realLibrary().trivia.keys.toSet(), canonical);
  });

  test(
    'editorial, verification and hint fields never reach the runtime decks',
    () {
      const banned = [
        'editorialNotes',
        'mimeHints',
        'sampleValidClues',
        'solvabilityCheck',
        'sourceSearchHint',
        'verification',
        'qualityAssessment',
        'editorialAssessment',
        'factCheckStatus',
        'revision',
        'balanceMetrics',
        'editorialMetadata',
        'pathways',
        'descriptionPathways',
        'acceptableAnswers',
        'sourceReferences',
      ];
      // Check object keys, not raw text: card content may legitimately contain
      // these words (e.g. the forbidden clue "verification").
      Set<String> keysOf(Object? node) => switch (node) {
        Map m => {
          ...m.keys.cast<String>(),
          for (final v in m.values) ...keysOf(v),
        },
        List l => {for (final v in l) ...keysOf(v)},
        _ => <String>{},
      };
      for (final f in [
        'sprint',
        'charades',
        'trivia',
        'forbidden',
        'headrush',
      ]) {
        final keys = keysOf(
          jsonDecode(File('assets/decks/$f.json').readAsStringSync()),
        );
        for (final b in banned) {
          expect(keys.contains(b), isFalse, reason: '$b leaked into $f.json');
        }
        expect(
          keys.length,
          lessThanOrEqualTo(8),
          reason: 'runtime cards stay slim: $keys',
        );
      }
    },
  );

  test('every playable card has the fields its game needs', () {
    final lib = realLibrary();
    for (final c in lib.sprint.values) {
      expect(c.terms.length, 5);
    }
    for (final c in lib.trivia.values) {
      expect(c.options.toSet().length, 4, reason: c.id);
      expect(c.explanation, isNotEmpty);
    }
    for (final c in lib.forbidden.values) {
      expect(c.clues.length, 5);
    }
    for (final c in lib.charades.values) {
      expect(c.prompt, isNotEmpty);
    }
  });

  test('Trivia hardness is 1–10 and every band has questions', () {
    expect(
      [for (var h = 1; h <= 10; h++) Difficulty.fromHardness(h).name],
      [
        ...List.filled(3, 'easy'),
        ...List.filled(2, 'medium'),
        ...List.filled(2, 'hard'),
        ...List.filled(3, 'expert'),
      ],
    );
    final cards = realLibrary().trivia.values;
    expect(cards.length, 1000);
    expect(cards.where((c) => c.difficulty == Difficulty.easy).length, 491);
    for (final c in cards) {
      expect(c.hardness, inInclusiveRange(1, 10), reason: c.id);
    }
    for (final d in Difficulty.values) {
      expect(
        cards.where((c) => c.difficulty == d).length,
        greaterThanOrEqualTo(50),
        reason: '$d needs enough questions for a full game',
      );
    }
  });
}
