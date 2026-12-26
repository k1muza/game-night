# Trivia easy-question expansion

26 December 2026

The deck now contains 1,000 questions across 30 production categories. All 200 added cards have a hardness rating between 1 and 3 for an average Zimbabwean adult playing with four answer options. The additional subjects focus on familiar everyday facts, popular culture and recognisable places.

## Difficulty distribution

| Difficulty | Before | After |
|---|---:|---:|
| Easy | 291 (36.4%) | 491 (49.1%) |
| Medium | 257 | 257 |
| Hard | 181 | 181 |
| Expert | 71 | 71 |
| Total | 800 | 1,000 |

The expansion includes 20 easy questions in each of the ten new categories.

| Category | Example answer |
|---|---|
| Popular brands and products | Mazoe |
| Food, drinks and snacks | Chickpeas |
| Animals and wildlife | Cheetah |
| Childhood nostalgia and cartoons | The Powerpuff Girls |
| Transport and vehicles | Mercedes-Benz |
| Sports rules and equipment | 11 football players |
| Fashion and lifestyle | Denim |
| Festivals and celebrations | New Year's Eve |
| Everyday inventions | Thermometer |
| Zimbabwean landmarks and famous places | Bulawayo, host city of ZITF |

Seventeen direct Shona or slang vocabulary questions were replaced with contextual Zimbabwean knowledge, preserving their difficulty ratings. Nine additional traditional-food stems were reworded around ingredients, preparation or culinary context. The [revision log](easy-expansion-revision-log.jsonl) records each change.

## Gameplay

Mixed-mode turns now scale the approachable difficulty mix to the selected turn length.

| Questions | Easy | Medium | Hard |
|---|---:|---:|---:|
| 3 | 1 | 1 | 1 |
| 5 | 2 | 2 | 1 |
| 7 | 3 | 3 | 1 |

The explicit difficulty filter continues to support expert questions. The mixed turn pattern stays consistent between teams, and cards are still selected with categories varied within a turn.

## Evidence and validation

- The 200 individually authored additions were screened for factual plausibility, distinct question stems and four unique answer options. A same-answer similarity check was used to examine potentially overlapping questions.
- External source evidence was recorded for 56 new answers and 16 replacement answers. Source research prioritised named local facts and sports rules, including [Zimbabwe Tourism and local institutions](https://www.acz.co.zw/airports/details/1), [Simbisa Brands](https://www.simbisabrands.com/our-brands/index.html), [IFAB](https://www.theifab.com/laws/latest/the-players/) and [World Rugby](https://passport.world.rugby/laws-of-the-game/laws-by-number/8-scoring/).
- Across the 1,000 cards, 186 have recorded source-supported answer evidence and 814 have pending answer evidence. Difficulty ratings are editorial estimates. Independent full-card factual verification and human playtesting are outstanding.
- Both Trivia validator entry points check the current v2 deck, its fact-check and hardness records, and the expansion inventory.
- Full JSON Schema Draft 2020-12 validation completed for all 1,000 records with zero errors.
- The generated Flutter deck contains all 1,000 cards and matches the canonical IDs, questions, answers, distractors, explanations, difficulty ratings and categories.
- All 187 Flutter tests passed, including mixed difficulty allocation, explicit expert selection, answer scoring and content loading.

The canonical questions and evidence are in [cards.jsonl](cards.jsonl) and [fact-check-report.jsonl](fact-check-report.jsonl). The expansion retains draft editorial status.
