# Game Night

Mobile-first party games for Zimbabwean youth aged 16–30, with African and global appeal. Original content, family-friendly tone, one phone per team by default. The native Flutter app also offers optional local referee phones for Sprint and Tabuu; see [the app guide](app/README.md#local-referee-mode) and the [implementation and validation report](docs/local-referee-mode-report.md).

## Content library

| Game | Cards | Dataset |
|---|---:|---|
| 30-Second Sprint | 400 | [cards](content/thirty-seconds/cards.jsonl) |
| Charades | 600 | [cards](content/charades/cards.jsonl) |
| Trivia Challenge | 1,000 | [cards](content/trivia/cards.jsonl) |
| Tabuu | 500 | [cards](content/forbidden-words/cards.jsonl) |
| Head Rush | 1,500 | [cards](content/head-rush/cards.jsonl) |
| **Total** | **4,000** | |

All five candidate libraries are present. Counts do not imply editorial approval, verified facts or production readiness. See [content documentation](content/README.md) for layout, provenance, schema compatibility and release gates.

Foundational design: [research.md](research.md).

The application implementation remains out of scope for the content integration.
