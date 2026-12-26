# Game Night — Flutter mobile and web app

Five party games for a group: 30-Second Sprint, Charades, Trivia Challenge, Tabuu and Head Rush. Classic play remains one phone passed around the room. Sprint and Tabuu optionally support a referee on a second phone, in its web browser (no app needed there). There are no accounts or cloud backend.

The card decks are **candidate drafts** (see `../content/README.md`). The app is suitable for development and private playtesting, not release.

## Run it

```sh
cd app
flutter pub get
dart run tool/build_content.dart     # validate ../content and write assets/decks/*.json
flutter run -d chrome                # development

dart run tool/build_web.dart         # release build + offline service worker → build/web
```

## Responsive layout

Layout breakpoints use Flutter logical pixels. At 720 px, setup becomes a two-column form and Trivia answers switch to a 2 × 2 grid; the home screen uses two, three, or four game cards per row at narrow, tablet, and desktop widths. Gameplay and result screens expand within screen-specific maximum widths so controls and cards remain readable. This covers desktop browser windows through Flutter web; native Windows, macOS, and Linux runners are not included in this repo.

`assets/decks/` is generated and git-ignored: `content/*/cards.jsonl` stays the single source of truth.

## Native builds

```sh
flutter run -d <android-device>
flutter build apk --release
flutter build appbundle --release
flutter build web --release --no-web-resources-cdn
```

Android and web builds regenerate and validate `assets/decks/` before compilation.
The Android application ID is `com.gamenight.app`; the iOS bundle identifier is
`com.gamenight.app`. No signing keys or passwords are committed.

- Debug APK: `build/app/outputs/flutter-apk/app-debug.apk`
- Release APK: `build/app/outputs/flutter-apk/app-release.apk`
- App Bundle: `build/app/outputs/bundle/release/app-release.aab`
- Web: `build/web`

For Android distribution, configure a production keystore in `android/key.properties`
and Gradle. iOS builds require macOS and Xcode with Apple signing configured.

Google Cast for the TV quest map works out of the box through the free
DashCast receiver, with no registration. To use your own registered receiver
instead, add `--dart-define=CAST_APP_ID=<id>` to any native `flutter run`/`build`
command. `--dart-define=CAST_DASHCAST=false` turns Google Cast off. See
[Cast to TV](../docs/cast-to-tv.md#setup-for-google-cast).

## Tests

```sh
flutter test                         # unit + widget tests (fake clock, no real waiting)

dart run tool/build_web.dart         # browser tests run against the release build
cd e2e && npm ci && npx playwright install chromium
npx playwright test tests/gameplay.spec.ts      # journeys, refresh, resume, offline
npx playwright test tests/screenshots.spec.ts   # writes e2e/shots/<viewport>/*.png
npx playwright test tests/quest_display.spec.ts # TV display engine, both transports (no web build needed)
```

| Suite | What it covers |
|---|---|
| `test/session_controller_test.dart` | Session creation, team config, rotation, rounds, every game's scoring, timer expiry at the exact deadline, no scoring after expiry, no duplicate scoring, pause/resume, referee Sprint decisions and Tabuu review, Trivia answer randomisation, correct/wrong/timeout, equal difficulty per round, repetition prevention, exhaustion + explicit reshuffle, cross-session freshness, persistence and restore, winners and ties, early end |
| `test/local_referee_test.dart` | The referee host over real loopback sockets: serving the page, hello/ready gating, hidden card before the turn, duplicate and stale BUZZ, Sprint marks and deadline races, held review score and corrections, page close/hide/heartbeat pausing, reconnect, takeover by a newer page, Classic fallback, game over and port reuse |
| `test/host_referee_screen_test.dart` | Setup's Host Referee option, the QR/address screen, connected state and hosting failures |
| `test/app_flow_test.dart` | Home → setup defaults → handover hides the card → play; Time! splash, late-tap guard, wake lock; double-tap can't skip results or start the next clock; Resume/Discard; refresh mid-turn; Trivia reveal; paused overlay |
| `test/content_test.dart` | The 2,500 manifest cards and the Head Rush set match their sources, IDs preserved, no editorial keys in runtime decks |
| `e2e/tests/gameplay.spec.ts` | Real Chromium, release build, Pixel-class viewport: full journeys for all four games, concealment during handover, refresh mid-turn (no time gained), refresh between turns + Resume, discard confirmation, **offline play after first load**, 360×640 layout |
| `test/cast_test.dart` | Google Cast against a fake Cast device on real sockets: protocol framing, launch and join, state mirroring, connection loss, heartbeat timeout, reconnection and catch-up, address changes, takeover by another phone, recovery after an app restart, launch errors; no card content reaches the TV |
| `test/cast_sheet_test.dart`, `test/quest_display_test.dart` | The Cast to TV sheet and status pill; the browser display server and long-poll |
| `e2e/tests/quest_display.spec.ts` | The TV display engine in Chromium over HTTP long-poll and as the Cast receiver: live updates, the scoreboard view (ranking, rounds, live re-ranking, champions, view switching and pinning), reconnect overlay and catch-up, ended screen, malformed messages, receiver self-close |
| `test/headrush_test.dart` | Head Rush: tilt detection (dwell, re-arm, refractory, jolts, resting angle), scoring, categories, buzzer term, what the TV may see, big-term fitting, and a whole turn on the phone |
| `e2e/tests/headrush.spec.ts` | Head Rush in a browser with no motion sensor: tap controls at three screen sizes |
| `e2e/tests/headrush_display.spec.ts` | The Head Rush TV arena: every stage, long names, six teams, 720p to 4K and 4:3, dropped connection |

## Architecture

```
lib/
  model/        GameKind (per-game rules/meta), cards + ContentLibrary (runtime adapters)
  session/      Session state (JSON-serialisable), SessionController (all rules),
                DeckPlanner (draw order, difficulty balance), SessionStore (localStorage)
  services/     Fx plus conditional native local WebSocket server/client, protocol and pairing
  theme/        Design tokens transcribed from design/design-system/tokens.json
  ui/widgets/   GnButton, chips, score strip, ring/bar timers, FitText, glyphs/shapes
  ui/screens/   home, setup, handover(+countdown), play_* per game, rapid (shared
                Charades/Forbidden layout), turn_results, final_results, sheets
tool/           build_content.dart (adapter + validator), build_web.dart (release + SW),
                icons/ (renders PWA icons from the in-app logo painter)
web_sw/         service-worker template
e2e/            Playwright tests + tiny static server
```

**One controller, plain Dart.** `SessionController` (a `ChangeNotifier`) owns every rule. Each method checks the current phase first, so invalid transitions and double scoring are impossible by construction; the UI only calls methods and renders state. No state-management framework.

**Lifecycle.** Classic: `ready → playing → turnResults → ready … → gameResults`. Referee mode adds `turnReview` before the host confirms and posts a score. A round ends when every team has played once; the game ends after `rounds × teams` turns, so every team gets the same number of turns.

**Timer.** The turn stores an absolute `deadlineMs`, never a counter. `remainingMs()` is computed from the clock; `tick()` settles expiry exactly once (it changes the phase). Every scoring action calls `tick()` first, so a tap that lands after the deadline is ignored even if no frame has run. Refresh and backgrounding can't add time; pause stores the remaining time explicitly. The clock is injectable, so tests advance a fake clock instead of waiting.

**Persistence.** The whole session (teams, scores, round, active team, current turn and its deadline, used IDs, history) is saved after every change. Each game's full ordered card deck is independently stored as a FIFO circular queue: reveal moves the front card to the bottom immediately. It survives sessions, rematches and restarts. Session-local used IDs prevent repeats during a game, while legacy seen-card history seeds the first queue with unseen cards first. Content reconciliation keeps unchanged ordering, removes deleted IDs and puts new cards first.

**Head Rush.** The phone goes on the guesser's forehead, screen to the team. `lib/services/motion.dart` streams the accelerometer into `TiltDetector` (`lib/session/tilt_detector.dart`), which has no Flutter code and is tuned by the constants at its top. Tilt down is got it, tilt up is skip, and the phone must come back upright before it can answer again. Without a sensor, a teammate taps on-screen pads. "Phone up" and the 3-2-1 are `PrepStage` in the controller, so the TV shows them too.

**Content.** `tool/build_content.dart` reads the canonical JSONL, checks it against `manifest.json` (counts, schema versions, gameType, unique IDs, Sprint 2/2/1 pattern, four distinct Trivia options, five Forbidden clues…) and emits slim decks with only playable fields. Editorial notes, mime hints, sample clues, source hints, verification and quality data never reach the browser.

**Card selection.**
- Sprint: the pre-balanced v2 cards are used as authored (2 easy, 2 medium, 1 hard term).
- Charades / Tabuu: a mixed deck interleaves difficulty buckets by weight (Charades 50/38/12 % easy/medium/hard, Tabuu 40/45/15 %), so hard cards are spread out, not clustered.
- Trivia: every team receives the same difficulty pattern within a round. A mixed five-question turn has 2 easy, 2 medium and 1 hard question, with categories varied within a turn. The explicit difficulty filter also supports expert questions.
- A displayed card always cycles to the bottom, including passed, wrong and unanswered cards. A card cannot repeat within a session even if the persistent queue wraps; starting another session continues at the queue's current front.
- A manual Shuffle Deck action is available in the in-game menu and asks for confirmation.

**Offline.** Flutter no longer generates a caching service worker (its `flutter_service_worker.js` now unregisters itself), so `tool/build_web.dart` writes `sw.js`: cache-first precache of the shell, code, fonts, icons and the four decks (4.3 MB), versioned by content hash. The engine is built with `--no-web-resources-cdn` (no CDN at runtime); the page tells the worker which CanvasKit variant it loaded so only that one is cached, instead of precaching every variant (20 MB). Fonts are bundled TTFs, so Flutter never fetches fallback fonts.

## Host Referee (browser referee)

On native Android and iOS, Sprint and Tabuu setup offer **Classic** (default) or **Host Referee**. Host Referee starts a small web server on the host phone's Wi-Fi or hotspot address and shows a QR code plus the address (for example `192.168.1.20:8095`). The referee scans it with their normal camera and the referee screen opens in their browser: **the referee's phone does not need the app.** Both phones must be on the same Wi-Fi or hotspot; internet is not used. Web builds can't host (browsers can't run a server) and keep Classic play.

The page is plain HTML/JS in `assets/referee/web/`, served by `lib/services/local_referee_io.dart` with a WebSocket at `/ws`. The host `SessionController` stays authoritative for card queues, turn/card-instance IDs, scoring, deadlines and persistence. The page receives only the current card while it is in play, and sends actions that are checked against the turn, card instance, phase and host deadline; message IDs are idempotent. Tabuu buzzes cannot carry over to another card. Sprint terms support Correct, Disqualify and reversal. Referee-mode scores are held through a review screen until the host confirms, and the referee can request a correction there.

If the referee page closes, is hidden (screen off, another app) or goes silent for 4.5 s, the host pauses the turn and can't start the next one; the page reconnects by itself and resynchronises. A newer page (a reload, or another phone) replaces the previous one. The server prefers ports 8095–8098 and keeps its port across restarts, so an open referee page also picks up the host's next referee game and a game restored after the app restarts.

**No login.** There is no pairing secret: anyone on the same private network who opens the address can referee, and the connection is unencrypted. Requests from outside private (RFC 1918) addresses are refused. Use a trusted in-person network. Browsers don't allow keeping the screen awake on a plain-HTTP local page, so the referee phone follows its own screen-timeout setting.

## Cast to TV (live quest map)

On native Android and iOS, **Cast to TV** (on the setup screen's quest map card and in the in-game menu) shows the live quest map on a TV: team pins moving along the route, scores, whose turn it is, round progress and the finish. The host can switch the TV to a **scoreboard** instead: a ranked table of every team's points round by round, with live totals and animated rank changes ([details](docs/quest-display.md#map-or-scoreboard)). Play continues on the phone, and no card content, answer or control reaches the TV.

Two ways to connect share one display engine (`assets/quest/web/`) and one state feed (`lib/quest/quest_feed.dart`):

- **Google Cast:** pick a Chromecast or Google TV from the sheet. A small Cast v2 sender in Dart, with native DNS-SD discovery, opens the map on the TV. By default it launches the free, already-registered DashCast receiver and points it at the phone's browser display, so no registration or payment is needed. With a `CAST_APP_ID` build define it uses your own HTTPS-hosted receiver instead, which gets state over a Cast message channel.
- **TV web browser:** turn on the browser display and open the QR code or address on any smart TV, laptop or tablet on the same Wi-Fi or hotspot. It works fully offline.

Both transports recover on their own from dropped connections, address changes and the phone locking, and a Cast session is rejoined after an app restart. Setup, registration, hosting, behaviour and test coverage are in [docs/cast-to-tv.md](../docs/cast-to-tv.md).

## Single-device decisions

| Topic | Decision |
|---|---|
| Hidden cards | Handover never builds the card. The clock starts only on the clue-giver's tap, after a 3-2-1 countdown. Pause covers the card with an opaque overlay. |
| Tabuu referee | The design's single-phone "over the shoulder" layout (FW10): an opposing player reaches the BUZZ strip at the top; the clue-giver's thumb has Pass / Got it at the bottom, far from it. |
| Mis-taps | Sprint terms toggle while the clock runs. Charades/Forbidden show a 4-second banner with Undo for the last action. After time runs out nothing can be scored; the Time! screen locks input for 0.9 s against late taps. |
| Trivia | Two-step select → Lock in (from the design) to prevent accidental answers by a crowd around one phone. Only a locked answer counts; at timeout the question is unanswered. No timer on the explanation; the next question's clock starts when it appears. |
| Players | No names or registration: "Pass the phone to your clue-giver". Team names are optional. |
| End game | Available from the menu with confirmation; standings are flagged "ended early" if teams had unequal turns. |
| Sprint skip | One "Skip this card" per turn, only before any term is ticked (so easy terms can't be banked across cards); clock keeps running; the skipped card is used up. Change `sprintSkipsPerTurn` for house rules. |
| Full screen | Toggle on Home and in the game menu (Fullscreen API; hidden where unsupported, e.g. iPhone Safari, where Add to Home Screen gives the same effect). The choice is remembered and re-applied on the next Start/Resume tap, since browsers drop full screen on reload. |

## Removed or deferred

Internet multiplayer, cloud rooms, accounts, profiles, leaderboards, tournaments, cross-game scoring, share cards, speed bonuses, handicap dice, audience displays, Charades/Trivia refereeing, and AI/voice refereeing remain deferred. The v1 local referee feature is limited to Sprint and Tabuu.

## Visual comparison with the design

Reference boards: `design/screens/*`, `design/design-system/DS-Gameplay.png`, `DS-Components.png`, `design/brand/*`. Screenshots: `docs/screenshots/`.

| Screen | Preserved | Changed, and why |
|---|---|---|
| Home (S03/S04) | Four tilted game cards with lip shadows, glyph tiles, game colours; wordmark with the spark over the i; Resume card with yellow border | Host/Join removed (single device); tagline added on each card (brief asked for a short description) |
| Setup (prototype Quick play, S06) | Game-colour hero with the game's motif, team rows with shape + colour, primary button in game colour with deep lip | Rounds stepper and collapsed "More options" (timer, difficulty, questions per turn) replace room/host settings |
| Handover (L01) + countdown (L03) | Tilted cream team card with the team's shape, "TEAM A'S TURN" eyebrow, score strip, game-colour CTA; cream 3-2-1 cards on the game's soft colour | Hold-to-reveal gate (L02) dropped: one "Start the clock" tap reveals; "Card stays hidden until you start" chip added |
| Sprint (SP2, L04, SP6) | 76 px cream term rows as the controls, ink checkbox, yellow fill + strike-through when guessed, ring timer, progress dots + n/5, amber warm-up in the last 5 s, "All five!" full-bleed | Dataset context labels shown under the term instead of a right-aligned chip (long terms like "Federation of Rhodesia and Nyasaland" need the width) |
| Charades (CH5–CH10) | Prompt card fills the screen with category · difficulty line, bar timer, got/skipped chips, oversized pads, card fly-out right on correct and deal-in | "Skip" labelled "Pass" (brief's terminology); "Need an idea?" mime hint omitted (brief: no editorial hints) |
| Trivia (TR3–TR8) | Shape + letter + text answer tiles (A▲ B◆ C● D■), cream "Selected", "Lock in ◆ Zambezi", green "✓ Answer", struck-through "✕ Your pick", "You got it!/So close!" titles, explanation card | Multi-team "waiting for teams", team pick summaries and speed bonus removed; "Time's up!" state added; difficulty pill shown in place of the per-question intro card |
| Forbidden (FW5, FW8, FW10) | Orange header "Get them to say" + target, cream "DON'T SAY" list with ✕ rows, red BUZZ strip at the top, Pass/Got it pads | Buzz feedback is a banner with Undo rather than a separate referee confirmation screen (FW9) |
| Time! / results / final (L05, L07, L10, L11) | Full-bleed red "Time!" with ink summary, "+4" with spark, standings with the leader in cream, "Up next", champions card with confetti in the four game colours | Review/approval step (L06) folded into results (cards list collapsed under "This turn's cards"); share card omitted |

Newly proposed (not in the boards): the paused overlay, the "deck empty" states, the 360 px adaptations, and the PWA splash (built from S01).

## Known limitations

- Content is candidate data: Trivia is recorded as `plausible-unverified`; nothing is editorially approved. Use for private playtests only.
- Answers live in the browser (localStorage and the cached decks). Concealment is visual only; a determined player can read them.
- iOS Safari has no vibration API, and wake lock needs iOS 16.4+. Sounds need a first tap (handled by Start).
- The browser Back button on Android leaves the app (the session is saved and offered for Resume). Flutter's default single-page navigation doesn't map browser history.
- First load downloads the rendering engine (CanvasKit: 5.7 MB on Chromium browsers, 7.2 MB elsewhere, before compression) on top of the 4.3 MB precache. On slow connections, open the app once on Wi-Fi before the party.
- Offline was verified in Chromium; Safari/Firefox installation and offline behaviour have not been tested on devices.
- The browser referee has automated loopback coverage of the host and was driven in headless Chrome at 390×844 (Tabuu BUZZ, Sprint marks, review correction). Two physical phones on Wi-Fi/hotspot, iOS Safari and Android Chrome as the referee, screen locking and Wi-Fi changes still need manual verification.
- An iOS build cannot be produced on Windows; it requires macOS and Xcode.
- Cast to TV is covered by automated tests against a fake Cast device and a stand-in receiver SDK. Real Chromecast/Google TV play, and compiling the iOS Bonjour discovery code, still need manual verification ([checklist](../docs/cast-to-tv.md#still-needs-a-real-device)). Google Cast needs the TV online once to load the receiver; offline parties use the browser display.
- The UI is English only (Shona/Ndebele strings were an open item in the design review).
- No real-world playtest has been run; difficulty mixes and timer lengths are editorial defaults.

## Review and verification log

- **Local Referee implementation:** the [implementation and validation report](../docs/local-referee-mode-report.md) describes the earlier app-to-app referee, since replaced by the browser referee (see Host Referee above).

- **Automated:** 52 Flutter unit/widget tests; 9 Playwright journeys plus a 24-screen capture at 390×844 and 360×740, run in headless Chromium against the release build.
- **Independent review:** one adversarial reviewer agent read the code, design boards and screenshots without seeing my conclusions. It scored the build ~82.5/100 and found no score-corrupting bug. It raised two major flow issues (double-taps carrying over between screens; a late Lock in tap skipping the Trivia reveal) and four robustness issues (dead Pause button on the Trivia reveal, crash on saved sessions with removed card IDs, a race in engine caching for offline, Trivia explanation off-screen at 360 px). All six were fixed, with regression tests where testable. Minor fixes followed: strict lock-in, accurate "ended early" text, Undo moved away from the Got it pad, the wake-lock race, the ticker idling while paused, duplicate team names, validation before writing decks, and dead code.
- **Not re-scored** after the fixes. A second review cycle and real-device playtests (Android Chrome, iOS Safari, a group of players) are the recommended next steps.
- **Still open:** text scale is capped at 1.3× to protect card layouts (below WCAG 1.4.4's 200%); pausing during Trivia gives a team unlimited discussion time (honour system).
