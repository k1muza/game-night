# Head Rush editorial and validation report

**Places and Geography expansion · 26 December 2026 · Schema 1.0.0**

The standalone deck contains 1,500 unique, individually authored prompts, 3,000 term-specific description pathways and 401 additional accepted answers. It is intended primarily for Zimbabwean players aged 16–30 and for wider African and international groups, including church youth and family gatherings. Each card has a stable identifier, category, difficulty, regional and audience metadata, and an editorial source status.

## Category distribution

| Category | Previous deck | Expanded target and final | Change | Existing-library matches |
|---|---:|---:|---:|---:|
| Animals | 100 | 115 | +15 | 39 |
| Everyday objects | 205 | 215 | +10 | 24 |
| Actions and activities | 155 | 170 | +15 | 8 |
| Zimbabwean and African culture | 112 | 150 | +38 | 74 |
| Famous personalities | 86 | 102 | +16 | 86 |
| Fictional characters | 97 | 115 | +18 | 65 |
| Internet culture and slang | 74 | 94 | +20 | 30 |
| Professions | 65 | 85 | +20 | 14 |
| Food and drinks | 148 | 148 | 0 | 39 |
| Entertainment and sports | 74 | 114 | +40 | 47 |
| Places and Geography | 42 | 125 | +83 | 106 |
| Technology and brands | 42 | 67 | +25 | 37 |
| **Total** | **1,200** | **1,500** | **+300** | **569** |

The geography category replaces Places and Landmarks. The other 217 additional slots strengthen the dedicated culture category, diversify sports and entertainment beyond football and athletics, expand digital culture and technology, and add familiar occupations, characters, personalities, animals, objects and physical activities. Food and drinks already had 148 prompts and remains at that allocation.

### Places and Geography

| Subcategory | Target | Final | Zimbabwe-national | Wider African | Global |
|---|---:|---:|---:|---:|---:|
| Countries | 60 | 60 | 1 | 26 | 33 |
| Cities | 25 | 25 | 6 | 8 | 11 |
| Famous landmarks | 25 | 25 | 10 | 4 | 11 |
| Geographical features | 15 | 15 | 5 | 4 | 6 |
| **Total** | **125** | **125** | **22** | **42** | **61** |

The 60 countries include 27 in Africa, with Zimbabwe and its immediate neighbours represented. The 25 cities cover Harare, Bulawayo, Mutare, Masvingo, Gweru and Kwekwe alongside regional centres such as Nairobi, Lagos and Cape Town, and internationally recognisable cities such as London, Paris, Dubai and Tokyo. Landmarks mix historic buildings, monuments, natural tourist attractions and wildlife parks. Geographical features include named rivers, mountains, deserts, oceans and other major natural formations. A place is assigned to one subcategory according to its primary association in the deck. Victoria Falls is a landmark, for example, while the Zambezi River is a geographical feature. The distribution gives 64 of 125 geography cards (51.2%) Zimbabwean or wider African relevance.

Country selection favours associations through football and rugby, food, music, wildlife, well-known capitals and history. Examples illustrate the independent description routes:

- **Jamaica** — Caribbean island with Kingston as capital; reggae, jerk chicken and Usain Bolt.
- **Nigeria** — Abuja and West Africa; Nollywood, Afrobeats and the Super Eagles.
- **Cape Town** — South African coastal city; Table Mountain and its harbour.
- **Great Zimbabwe** — ancient stone-walled city near Masvingo; its conical tower.
- **Machu Picchu** — Inca ruins in the Peruvian Andes; stone terraces high above a valley.
- **Mount Kilimanjaro** — Africa's highest mountain; volcanic summit in Tanzania.

All four subcategories were checked for intended answer specificity, familiar associations and suitability for timed description. The geography category contains 70 easy, 49 medium and 6 hard cards. Four lower-recognition or less distinctive landmark candidates from the prior deck were replaced in their existing draft slots: Beitbridge with National Heroes' Acre (HR-0262), Mukuvisi Woodlands with Kruger National Park (HR-1025), First Street with Machu Picchu (HR-1027), and Sam Levy's Village with the Leaning Tower of Pisa (HR-1028). This keeps internationally familiar landmarks in the mix while preserving important Zimbabwean heritage, wildlife and city references. Nyanga National Park, Chimanimani Mountains and Epworth Balancing Rocks clarify the intended destinations of earlier prompts. Lake Kariba's accepted answers distinguish the reservoir from the dam. Pyramids of Giza is classified as African. The original card-ID sequence is retained, with HR-1201 through HR-1500 appended.

## Difficulty and regional relevance

| Difficulty | Cards | Share | Editorial timing estimate |
|---|---:|---:|---|
| Easy | 811 | 54.1% | 3–7 seconds |
| Medium | 576 | 38.4% | 6–12 seconds |
| Hard | 113 | 7.5% | 10–18 seconds |
| **Total** | **1,500** | **100%** | |

The difficulty guardrails scale the previous 1,200-card allocation proportionally to 688–812 easy, 538–662 medium and 113–187 hard cards. The expanded deck emphasises quick associations and restricts more specialised references to smaller allocations.

Regional relevance is global for 1,148 cards, Zimbabwe-national for 146, and wider African for 206. The 352 specifically regional entries (23.5%) include geography, traditional food, local languages, school life, music and sport. The tags describe cultural association and likely recognition for the intended audience.

## Editorial process and originality

The four existing canonical game libraries were inspected for structure, accepted-answer handling and duplication. Head Rush prompts and their independent clue pathways were authored for this mechanic. The expansion used the existing dataset to check candidate answers and retained the original audience, provenance and review-status fields. Each addition received two usable clue routes with concrete visual, functional, behavioural or cultural anchors. The single-editor review considered recognisability, cultural relevance, guessability, description pathways, entertainment value, clarity and originality. Candidates selected only for coverage, close synonyms, arbitrary phrases and invented scenarios were excluded.

The original development refined duplicate skipping-related answers, homonyms, local-language aliases and narrow workplace references. The expansion also distinguishes a specific sport from its common relatives (beach volleyball and volleyball), a landmark from the associated country or city, and a named brand or fictional character from ordinary language. Display qualifiers disambiguate Black Coffee (DJ), Puma (brand), Steam (gaming platform) and Zoom (video calls). An existing malformed display term, Bowling a bow, was corrected to Bowing, using its prior accepted answer and the same intended gesture.

### Cross-game overlap

The validator compares every prompt and accepted alias with the 30-Second Sprint term library, Charades prompts and acceptable answers, Trivia correct answers, and Tabuu target words and aliases. It finds 569 matches (37.9%) and 931 prompts (62.1%) with no normalized answer match in those four sources.

| Existing library | Matched Head Rush cards |
|---|---:|
| 30-Second Sprint | 442 |
| Charades | 204 |
| Trivia | 130 |
| Tabuu | 191 |

Cards may match multiple libraries. Normalization ignores case, diacritics, whitespace and punctuation. This is an exact/alias comparison and a lower bound for conceptual overlap. Use `--list-overlap` to enumerate matches.

The previous 1,200-term deck had 418 matches (34.8%). The increase is driven by the dedicated geography allocation, where 106 of 125 iconic places match a prior answer. Among the remaining 1,375 prompts, 463 (33.7%) match a prior answer, close to the baseline non-geography rate (389 of 1,158, or 33.6%). Of the 217 non-geography additions, 143 have no normalized legacy answer match. Familiar terms such as Zimbabwe, South Africa, Victoria Falls and the Eiffel Tower are appropriate anchors for the requested category. The corresponding Head Rush records carry independently authored clues and metadata.

The lexical near-match pass surfaced 285 pairs for review. Examples include Bowing and Bowling, North Korea and South Korea, Great Zimbabwe and Zimbabwe, the named Zimbabwean national parks, and ocean and river pairs. The new or geography-related candidates were checked for separate intended answers and distinct clues. Semantic and spoken-answer ambiguity still require editorial judgement beyond lexical screening.

## Research and factual review

Research focuses on stable cultural identity, achievement, terminology and geographical associations. Source references support relevant identity or clue facts. The dataset contains 114 distinct source URLs, including the research retained from the original editorial pass. The source-supported identities added or revised in the expansion include:

- Zimbabwean heritage, major natural features and city history. [National Heroes' Acre — National Museums and Monuments of Zimbabwe](https://www.nmmz.co.zw/national-heroes-acre/), [Nyanga National Park](https://www.zimparks.org.zw/nyanga-national-park-2/), [Chimanimani National Park](https://www.zimparks.org.zw/chimanimani-national-park/), [Matobo Hills — UNESCO](https://whc.unesco.org/en/list/306/), [Kwekwe City Council](https://kwekwecity.org.zw/about-us/).
- International landmarks and African wildlife destinations. [Historic Sanctuary of Machu Picchu — UNESCO](https://whc.unesco.org/en/list/274/), [Piazza del Duomo, Pisa — UNESCO](https://whc.unesco.org/en/list/395), [Kruger National Park — SANParks](https://www.sanparks.org/parks/kruger).
- Regional traditions, music and textile heritage. [Mukwerera research — University of KwaZulu-Natal](https://researchspace.ukzn.ac.za/server/api/core/bitstreams/42529966-b113-4b8a-a449-6917e17e705c/content#page=53), [Umembeso ceremony](https://theweddingdirectory.co.za/wedding-blog/umembeso-south-africa), [Gengetone music](https://newsroom.spotify.com/2021-08-31/for-kenyan-artists-the-emerging-gengetone-genre-is-a-way-of-life/), [Adire — Smithsonian](https://africa.si.edu/collection/object/nmafa_64-6-1), [Adinkra — Metropolitan Museum of Art](https://www.metmuseum.org/art/collection/search/687569), [Black Coffee's Grammy award](https://www.grammy.com/awards/categories/best-dance-electronic-music-album/2022/).

The original research includes local musicians, athletes, traditions and products, with references such as [UNESCO Mbende Jerusarema](https://ich.unesco.org/en/RL/mbende-jerusarema-dance-00169), [UNESCO mbira/sansi](https://ich.unesco.org/en/RL/art-of-crafting-and-playing-mbira-sansi-the-finger-plucking-traditional-musical-instrument-in-malawi-and-zimbabwe-01541?RL=01541), [UNESCO Great Zimbabwe](https://whc.unesco.org/en/list/364), [World Athletics Letsile Tebogo](https://www.worldathletics.org/athletes/_/14883897), [ICC Sikandar Raza](https://www.icc-cricket.com/news/raza-reaches-milestone-mark-as-zimbabwe-downed-by-bangladesh) and [Schweppes Mazoe](https://schweppes.co.zw/mazoe-story/). The original fictional-character references include DreamWorks, Pixar, Nintendo and Nickelodeon.

Source status is recorded per card. The 142 `source-supported-identity` cards carry supporting links; the 578 `editorial-reference-review` cards use stable references assessed through editorial knowledge; and the 780 `editorial-common-knowledge` cards cover familiar activities, objects, animals and comparable concepts. Individually attached citations and editorial judgement represent different evidence levels. Independent source checking of every clue remains outstanding. Time-sensitive rankings, officeholders and short-lived follower counts were avoided. Review cadence remains twelve months for personalities, technology/brands and internet culture, twenty-four months for other named or regional references, and evergreen for generic terms.

## Answer adjudication and data contract

Each record is one complete UTF-8 JSONL object. `cardId` (HR-0001 to HR-1500), `gameType` (`head-rush`), `schemaVersion` (`1.0.0`) and `version` identify the record. `prompt` is the display answer. `acceptableAnswers` lists the canonical display answer first, followed by approved translations, established short forms or alternative spellings. `category` is a machine-readable slug and `productionCategory` is its display label. The expanded geography cards use `places-geography`, the display label `Places and Geography`, and a required `subcategory` of `countries`, `cities`, `famous-landmarks` or `geographical-features`. Geography cards also carry their subcategory as a tag. The manifest includes the exact `geographySubcategoryCounts` and total category, difficulty and regional counts. Other cards use their existing schema fields.

The human adjudication policy accepts the same entity or established equivalent, disregarding ordinary capitalization, punctuation, accent marks, and harmless grammatical inflection or minor hesitation. A qualified character title may have an accepted short name. Named entities require the intended answer, as illustrated by New York City versus the United States, Lake Kariba versus Kariba Dam, and Lion versus Alex the Lion. The validator's `matches_answer` helper uses exact normalized accepted answers. Minor presentation variants already equivalent under normalization are omitted from alias lists.

The sole intended display payload in future gameplay is the term. Description pathways, timing estimates, source references and statuses are editorial metadata for QA. The standalone dataset and validator are independent of the Flutter content adapter.

## Automated QA and round simulations

Run from the repository root with the following command.

```sh
python content/head-rush/validate_cards.py --near-matches --simulate
```

The validator checks 1,500 records, ordered unique IDs, exact geography subcategory allocations, manifest counts and Git blob hash, category labels and tags, valid audience, region, provenance, time and source metadata, two distinct description pathways per card, canonical-first answers and normalized answer ownership. The structural run passed with zero ID, prompt or normalized alias collisions. The Git blob hash also matched `git hash-object`.

Negative checks confirmed that removing a card, duplicating an accepted answer, changing a geography subcategory distribution, removing a required geography subcategory, using the old category, or drifting from the manifest geography counts cause validation to fail. CRLF-normalized checkout content passed the hash check.

The deterministic simulation uses 1,000 independent sixty-second rounds drawn randomly from the full deck (seed 5567), one second to change cards, sampled solve durations inside the editorial timing range, and a pass at twelve seconds. The less-familiar model adds three seconds for named references (including the expanded geography category) and three seconds for regional references.

| Model | Mean solves | Mean passes | Distinct categories | Regional prompts encountered |
|---|---:|---:|---:|---:|
| Editorial baseline | 6.66 | 0.36 | 5.37 | 1.55 |
| Less-familiar audience | 4.95 | 1.17 | 4.80 | 1.38 |

Representative modelled rounds include:

- Netflix → Jah Prayzah → Accra → Stitch → Rolling pin → Judge → Clapping.
- Letsile Tebogo → Makhadzi → Khama Billiat → Projector → Lesotho → Doll → Kwekwe.
- Spider → Blocking → Christ the Redeemer → Batiks → Kirsty Coventry → Kikoi → Moonwalking → Amapiano.

These modeled outcomes estimate variety and timing sensitivity using assigned editorial difficulty. Actual solve rates, enjoyment, fairness and recognition across cohorts and language backgrounds remain unmeasured.

## Readiness and outstanding concerns

**Editorial and structural QA passed.** The expanded standalone deck is available for future integration. The four live-game datasets and their inventory are preserved. The largest overlap concern is the concentration of iconic geography and personality answers already present in earlier games. The single-editor difficulty estimates and some narrower cultural and named references retain uncertainty. Future independent source checking and human playtesting should concentrate on the 113 hard prompts, the 578 editorial-reference-review cards and recognition across audience groups. Human playtesting remains recorded as false throughout the deck.
