# Trivia answer accuracy audit

26 December 2026

## Summary

The current 800-card deck received a question-by-question editorial screening of its stems, keyed answers, three distractors and explanations. A separately selected sample of 40 cards (two per production category) received external source checks or direct logical calculation. All 40 keyed answers were supported. An additional targeted investigation covered selected contemporary results, Zimbabwean cultural and music facts, and potentially ambiguous questions.

The deck appears broadly accurate. Two scoring ambiguities and one conflicting date in the question stem warrant particular attention. This is a screening and sample audit. A source-by-source assessment of every card is outstanding, and the sample result cannot establish a precise accuracy rate for the whole deck.

| Measure | Result |
|---|---:|
| Cards screened | 800 |
| Categories | 20 |
| Sampled keyed answers confirmed | 40/40 (100%) |
| Cards with active source-supported answer metadata | 114/800 (14.25%) |
| Cards with pending answer evidence | 686/800 (85.75%) |
| Cards with completed full-card verification in the existing metadata | 0/800 |
| Source/runtime content mismatches | 0 |
| Content and session controller tests | 57 passed |

The existing fact-check report contains the same questions, answers and explanations as the canonical deck for all 800 IDs. All 800 have draft editorial status and plausible-unverified fact-check status. There are 450 records carrying legacy source provenance, which still requires review. The current v2 structural validator passes.

Deck fingerprint (SHA-256) is `bf882f8f671c9c70dcaaee04d55fa28bb1d71a5af67ba9755bfff77878fb9e47`.

## Findings to address

| Card | Existing keyed answer | Finding and proposed wording |
|---|---|---|
| TR-PROD-0156 | Reuben | **Two defensible options.** Both Reuben and Judah opposed killing Joseph in Genesis 37. Ask “Which brother suggested throwing Joseph into a pit so he could later rescue him?” Reuben is then uniquely correct. [Genesis 37:20–28](https://www.biblegateway.com/passage/?search=Genesis+37%3A20-28&version=NRSVUE) |
| TR-REV-0196 | Portal | **Potential scoring dispute.** Aperture Science is the central setting of Portal, and Half-Life (a distractor) also references the company and its Borealis project. Ask “Which game franchise centres on solving puzzle chambers at Aperture Science Laboratories?” [Valve's Portal description](https://store.steampowered.com/app/400/Portal), [Half-Life 2: Episode Two dialogue](https://www.imdb.com/title/tt0853117/characters/nm0654516/) |
| TR-PROD-0093 | Thomas Mapfumo | **Disputed year.** The artist's identity is supported, but the stem specifies 1976. Apple Music lists 1976, while AllMusic and a release listing identify 1978. Ask “Which Zimbabwean musician released the early Chimurenga album Hokoyo!?” [Apple Music](https://music.apple.com/us/album/hokoyo/1750117763), [AllMusic](https://www.allmusic.com/album/hokoyo-mw0000808623), [release listing](https://globalpressmusic.bandcamp.com/album/hokoyo) |
| TR-PROD-0047 | Gervinho | **Precision.** The keyed answer is supported. Drogba also missed a penalty during regulation, and Kolo Touré missed in the shootout. Ask “Which Côte d’Ivoire player missed their team's final kick in the 2012 AFCON final penalty shootout?” [Associated Press report](https://english.sun.mv/1366) |
| TR-PROD-0006 | Solomon Mutswairo | **Precision.** Mutswairo wrote the lyrics, and Fred Changundega composed the music. Ask “Who wrote the lyrics to Zimbabwe's national anthem adopted in 1994?” [Zimbabwe Presidential Communications](https://deptcomms.org.zw/national-symbols/) |
| TR-PROD-0523 | Dug | **Precision.** Dug is the only correct listed option, but several dogs in Up have speech-translating collars. Ask “What is the name of the golden retriever who befriends Carl and Russell in Up?” [Pixar](https://www.pixar.com/upfilm) |
| TR-REV-0267 | 15 | **Missing unit.** The calculation is correct. Ask how many kilometres are travelled so the four numeric choices have a stated unit. |

## Independently checked sample

The reproducible selection groups cards by productionCategory, iterates categories in alphabetical order and selects two cards per category with Python's `random.Random(20261226).sample(group, 2)`, using their original deck order. Every listed keyed answer was supported. The sample includes one wording improvement (TR-PROD-0523).

| Card ID | Answer | Supporting evidence |
|---|---|---|
| TR-PROD-0045 | Sébastien Haller | [CAF final report](https://www.cafonline.com/caf-africa-cup-of-nations/news/sebastian-haller-inspires-elephants-to-glorious-afcon-triumph/) |
| TR-REV-0056 | Kenenisa Bekele | [World Athletics](https://www.worldathletics.org/news/news/2008-end-of-year-review-long-distance-tra) |
| TR-PROD-0690 | Pretoria | [South African Government](https://www.gov.za/about-sa/south-africa-glance-1) |
| TR-PROD-0743 | Trade within Africa | [African Union](https://www.au.int/en/african-continental-free-trade-area) |
| TR-PROD-0457 | Selena Gomez | [Associated Press](https://apnews.com/article/62bd15be2e1ec6d95b88deefd63f422f) |
| TR-REV-2475 | Lagos | [Disney+](https://www.disneyplus.com/whats-on/entity-94130e77-14b6-4b45-978e-5eaccdd60831) |
| TR-PROD-0162 | Third hour | [Acts 2:14–15](https://www.biblegateway.com/passage/?search=Acts+2%3A14-15&version=KJV%3BNIV%3BNKJV%3BESV) |
| TR-PROD-0146 | Carmel | [1 Kings 18](https://www.biblegateway.com/passage/?search=1+Kings+18%3A16-19%3A18&version=NIV) |
| TR-PROD-0385 | Reserve Bank of Zimbabwe | [RBZ mandate](https://www.rbz.co.zw/documents/publications/RBZ_Publications/2025/Reserve_Bank_Of_Zimbabwe_5-Year_Strategy_Plan_Review_2026-2030.pdf#page=20) |
| TR-PROD-0651 | ZIMRA | [Zimbabwe Revenue Authority](https://www.zimra.co.zw/domestic-taxes/individual/paye-explained) |
| TR-REV-0194 | Mojang | [Microsoft acquisition announcement](https://news.microsoft.com/source/2014/09/15/minecraft-to-join-microsoft/) |
| TR-REV-0211 | Harry Potter | [Official encyclopedia](https://www.harrypotter.com/fact-file/magical-miscellany/quidditch) |
| TR-REV-0075 | Toronto Raptors | [NBA](https://www.nba.com/nba-teams-that-joined-championship-club) |
| TR-PROD-0215 | Spain | [FIFA World Cup champions](https://www.fifa.com/en/tournaments/mens/worldcup/articles/world-cup-champions-1982-2026-italy-argentina-germany-brazil-france-spain) |
| TR-PROD-0532 | Emma Stone | [Academy Awards](https://www.oscars.org/oscars/ceremonies/2024) |
| TR-PROD-0523 | Dug | [Pixar](https://www.pixar.com/upfilm) |
| TR-REV-0114 | Eminem | [Academy Awards](https://www.oscars.org/oscars/ceremonies/2003/0--9) |
| TR-REV-0116 | Rihanna | [Recording Academy – Umbrella](https://www.grammy.com/songs/umbrella/), [label credits – Diamonds](https://www.youtube.com/watch?v=gcglTcjsYQ0) |
| TR-REV-0252 | 6 | Four players form 4 × 3 ÷ 2 = 6 unique pairs. |
| TR-REV-0269 | AND | Both operands must be true for the conjunction to be true. |
| TR-PROD-0199 | Silver | [Royal Society of Chemistry](https://edu.rsc.org/elements/silver/2020023.article) |
| TR-REV-0153 | Transpiration | [US Geological Survey](https://www.usgs.gov/water-science-school/science/evapotranspiration-and-water-cycle?page=1&qt-science_center_objects=0) |
| TR-PROD-0571 | Disappearing messages | [WhatsApp Help Centre](https://faq.whatsapp.com/673193694148537/) |
| TR-REV-0134 | Twitch | [Twitch emote documentation](https://help.twitch.tv/s/article/legendary-emotes?language=en_US) |
| TR-REV-2212 | Senegal | [Senegal government](https://www.geosenegal.gouv.sn/le-senegal-lance-son-premier-satellite-gaindesat-1a.html) |
| TR-REV-0161 | Multi-factor authentication | [NIST](https://pages.nist.gov/800-63-4/sp800-63.html) |
| TR-PROD-0688 | Rome | [Colosseum Archaeological Park](https://colosseo.it/en/area/the-colosseum/) |
| TR-PROD-0723 | Basin without an outlet to the sea | [National Geographic education](https://media.nationalgeographic.org/assets/reference/assets/continental-divide-1.pdf#page=2) |
| TR-PROD-0381 | Zezuru | [UNESCO](https://ich.unesco.org/doc/src/00010-EN.pdf#page=50) |
| TR-PROD-0343 | Pumpkin leaves | [WHO traditional African leafy vegetables](https://iris.who.int/bitstream/handle/10665/353365/WHO-AF-UHP-04-2022-eng.pdf?sequence=1#page=3) |
| TR-REV-0010 | Limpopo | [Southern African Research and Documentation Centre](https://www.sardc.net/en/wp-content/uploads/Limpopo/en/Limpopo1.pdf#page=1) |
| TR-REV-0009 | Mount Nyangani | [Nyanga Rural District Council](https://nyangardc.org/documents/Nyanga%20District%20Report%20of%20Study%20%28Ver%205%20Ammended%202024.10.14%29.pdf#page=24) |
| TR-PROD-0016 | Shona | [UNESCO Great Zimbabwe](https://whc.unesco.org/en/list/00364) |
| TR-PROD-0010 | Lancaster House Agreement | [Agreement text](https://atjhub.csvr.org.za/wp-content/uploads/2025/08/Lancaster-House-Agreement.pdf#page=1) |
| TR-PROD-0058 | Winky D | [Disappear credits](https://music.apple.com/us/song/1528372727), [Njema release](https://www.reggaeville.com/artist-details/winky-d/releases/release/winky-d-njema/) |
| TR-PROD-0106 | Gemma Griffiths | [Official artist release](https://www.youtube.com/watch?v=2ZPaiTBZw5U) |
| TR-PROD-0597 | Fine or all good | [Zimbabwe Tourism Authority](https://zimbabwetourism.net/zimbho/) |
| TR-REV-0032 | Morning versus daytime or afternoon | [Shona phrase guide](https://tkp.tourism.gov.za/Documents/UP%20Final%20Tourist%20Guiding%20Cross%20report.pdf#page=101) |
| TR-PROD-0027 | Knowledge Musona | [Kaizer Chiefs interview](https://www.kaizerchiefs.com/news/thank-you-musona) |
| TR-REV-1237 | Brian Bennett | [ICC](https://www.icc-cricket.com/tournaments/mens-t20-world-cup-2026/news/india-s-road-to-the-men-s-t20-world-cup-2026-final) |

## Additional selected confirmations

- The 2026 FIFA World Cup winner and the Golden Ball, Golden Boot, Golden Glove and best young player answers agree with FIFA's tournament awards record. [FIFA](https://www.fifa.com/en/tournaments/mens/worldcup/canadamexicousa2026/articles/award-winners)
- Zimbabwe's 23-run win over Australia at the 2026 T20 World Cup is confirmed by the ICC. [ICC](https://www.icc-cricket.com/tournaments/mens-t20-world-cup-2026/news/live-australia-look-to-stay-unbeaten-at-t20-world-cup)
- Leonida is confirmed as GTA VI's setting and its November 2026 release is supported by Rockstar. [Rockstar Games](https://www.rockstargames.com/newswire/article/39akk424a9oo53/grand-theft-auto-vi-now-available)
- Evan Stewart's 1998 Commonwealth gold is confirmed by World Aquatics. [World Aquatics](https://www.worldaquatics.com/athletes/1051833/evan-stewart/medals)
- The 13,000-year minimum age given for Matobo rock art agrees with UNESCO. [UNESCO](https://whc.unesco.org/en/list/306/)
- The Zimbabwean music credits checked for Dzamutsana, Muchengeti, Under Pressure, Success, Two Chete, Izwi, Shamwari, Misodzi and Proud Father agreed with the deck. [Jah Prayzah](https://www.youtube.com/watch?v=4hzaGrEawqE), [NewsDay](https://newsday.co.zw/article/manyowa-suluma-in-collabo), [Holy Ten](https://audiomack.com/holytenmusic/song/under-pressure), [Success credits](https://music.apple.com/us/song/1586181690), [Two Chete credits](https://music.apple.com/us/artist/leonard-mapfumo/649436138), [Izwi credits](https://music.apple.com/us/album/izwi/1627238543), [Shamwari credits](https://music.apple.com/us/song/1803559475), [Misodzi credits](https://music.apple.com/us/album/misodzi-feat-dorcas-moyo-single/1633425796), [Proud Father credits](https://audiomack.com/holytenmusic/album/proud-father)

## Runtime checks

The canonical questions, answers, distractors and explanations match the generated app deck for every card. The current Trivia validator passed with 800 unique IDs, unique stems and canonical fact IDs, and four distinct answer strings on each card. The content and session controller tests passed, including the existing Trivia answer shuffling and scoring tests.

The audit documents findings without modifying the question bank or verification records.
