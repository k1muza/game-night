# Cast to TV: live quest map

The native Android and iOS apps can show the live quest map on a TV: the illustrated map, team pins that hop along the route as teams score, the scoreboard, whose turn it is, round progress, the live Trivia question beside the map, and the victory celebration. Play continues on the phone; the TV is a read-only display.

Markers move live, during the turn. A ticked Sprint term, a correct Charades guess or Trivia answer moves the team forward at once. Unticking a term, undoing a guess or a Tabuu violation moves it back. In Referee Mode the result awaiting the host's review is shown, corrections included.

There are two ways to connect. Both use the same display engine and the same state feed.

| | Google Cast | TV web browser |
|---|---|---|
| Works with | Chromecast, Google TV, Android TVs and other Cast-enabled TVs | Any smart TV, laptop or tablet with a modern browser |
| How players connect | Pick the TV in **Cast to TV** | Turn on **Browser display**, then scan the QR code or type the address into the TV's browser |
| Network | Phone and TV on the same Wi-Fi | Same Wi-Fi, or the TV joins the phone's hotspot |
| Internet | The TV needs internet once, to load the receiver page | Not needed at all |
| Setup before release | None with DashCast (the default). Optional: your own registered receiver (below) | None |

## Privacy: what the TV gets

Every display gets only `questSnapshot()` from [`lib/quest/quest.dart`](../app/lib/quest/quest.dart): the game title and map, whether to show the map or the scoreboard, team names, colours, shapes, scores and points per round, the round, the active team, the last turn's points, and the winners. Sprint terms, Charades prompts, and Tabuu targets and forbidden words never leave the phone.

Trivia is the one exception, because the whole room plays along. While a question is live, the TV shows a quiz panel beside the map: the question, its category and difficulty, the four options (lettered A–D in the phone's order), the team's current selection and the countdown. Which option is correct, what the team locked in and the explanation are sent only after the phone reveals the answer. When the turn ends, the question leaves the TV.

Gameplay controls never leave the phone. `test/cast_test.dart` ("privacy") plays a turn of every game and checks two things: no card text appears in the TV state (for Trivia, nothing but the live question and options), and the state uses only the allowed keys. The Cast receiver drops any message that isn't `state` or `ended`.

## Architecture

```
SessionController ──► QuestFeed (public snapshot JSON + revision, coalesced)
                         │
         ┌───────────────┴────────────────┐
         ▼                                ▼
IoQuestDisplayService            IoCastController
 local HTTP server :8090          Cast v2 over TLS :8009 (Dart)
 GET /api/state?rev=N (long-poll)  urn:x-cast:com.gamenight.quest
         │                                │
         ▼                                ▼
 TV browser: index.html           Cast device: Custom Web Receiver
   board.js + scoreboard.js         same index.html and scripts
   + display.js
   (HTTP transport)                 + receiver.js (Cast transport)
```

- **One display engine.** [`assets/quest/web/display.js`](../app/assets/quest/web/display.js) renders from whatever transport starts it: `state(s)`, `ended(text)` and `connection(ok)`. By default it long-polls the phone. On a Cast device, [`cast_receiver/receiver.js`](../app/cast_receiver/receiver.js) sets `window.questTransport` first, and the same state arrives as Cast messages. [`tool/build_cast_receiver.dart`](../app/tool/build_cast_receiver.dart) builds the receiver page from `assets/quest/web/index.html`, so there is one copy of the markup, styles, board, scoreboard and renderer. The host's choice of map or scoreboard travels in the state, so both transports switch together.
- **One state feed.** [`QuestFeed`](../app/lib/quest/quest_feed.dart) turns controller changes into a JSON snapshot with a revision number. It coalesces bursts (60 ms) and follows the game only while a display holds it. The HTTP server and Cast both subscribe to it.
- **Google Cast without the Cast SDK.** [`lib/services/cast/`](../app/lib/services/cast/) implements the small part of the Cast v2 protocol a sender needs, in Dart. That part is length-prefixed protobuf `CastMessage` frames over TLS, plus the connection, heartbeat, receiver-control and one custom namespace. Device discovery uses the platforms' own DNS-SD browsers through one method channel (`game_night/cast_discovery`): `NsdManager` in [`CastDiscovery.kt`](../app/android/app/src/main/kotlin/com/gamenight/app/CastDiscovery.kt), and `NetServiceBrowser` in [`AppDelegate.swift`](../app/ios/Runner/AppDelegate.swift). No new Dart or native dependency is added.

  Why not a Cast plugin? The available Flutter Cast plugins wrap the Google Cast SDKs. That adds several megabytes of native SDK per platform, Activity/AppDelegate constraints and version coupling. It also puts the connection logic out of reach of Dart tests. The custom approach lets every reconnection path run against a fake Cast device in `flutter test`.

### Messages on `urn:x-cast:com.gamenight.quest`

| Direction | Message | Meaning |
|---|---|---|
| phone → TV | `{"type":"state","rev":N,"state":{…}}` | Current public state. Sent on connect, on every change, and on request |
| phone → TV | `{"type":"ended"}` | The host pressed Stop. The receiver shows "stopped casting" just before the phone stops the app |
| TV → phone | `{"type":"sync"}` | Sent when a phone joins. Asks for the state again |

## Connection, reconnection and recovery

| Situation | Phone | TV |
|---|---|---|
| Pick a TV | Launches the receiver and sends the state. If this phone's own receiver is still running there, it rejoins that instead | Shows the map |
| Pick a TV that shows another phone's map | Restarts the receiver, so only one phone drives the TV | The other phone ends: "Another phone started casting to this TV" |
| Short blip (Wi-Fi roam, phone locked briefly) | Heartbeat every 5 s. The link counts as dead after 16 s of silence or a socket error. Status becomes **Reconnecting…**, then it retries at 1, 2, 4, 8, then every 15 s | Hides blips under 4 s. After that it keeps the map visible with "Reconnecting to Game Night…" |
| Reconnects | Rejoins the same receiver session and sends the current state, so anything missed is caught up | Clears the overlay and animates to the new positions |
| The TV's address changed | Discovery runs while reconnecting, and the device is matched by its stable Cast ID | — |
| The receiver closed and the TV went back to idle | Relaunches the receiver | — |
| Someone opened another app or pressed stop on the TV | Ends casting: "The TV switched to another app" or "Casting stopped on the TV". It never takes the TV back, and never adopts another phone's receiver session when reconnecting | — |
| Unreachable for 3 minutes | Gives up: "Lost the connection to …" | Closes itself after 10 minutes with no phone connected |
| App killed or restarted (within 2 h) | On start, rejoins the TV if this phone's map is still open there, looking up a new address if needed. It never launches anything on its own | Map continues |
| App suspended (iOS) | On resume, sends `GET_STATUS` with a 3 s timeout and reconnects at once if there's no answer | — |
| **Stop** in the app | Sends `ended`, stops the receiver app, forgets the session | Returns to the TV's idle screen |

The browser display already behaved this way: long-poll with backoff, a reconnect overlay, and catching up on the next poll. It is unchanged apart from moving onto `QuestFeed`.

## Setup for Google Cast

There are two receivers to choose from. Builds use DashCast unless a `CAST_APP_ID` is given.

### Default: DashCast (no registration, no payment)

[DashCast](https://github.com/stestagg/dashcast) is a free Cast receiver that someone else has already registered with Google. Its only job is to open a web page on the TV. Game Night launches it and points it at the phone's own **browser display**, which the app starts automatically.

Nothing is installed on the TV. Like any Cast receiver, the Chromecast downloads DashCast from the internet when it's launched.

How it works:

1. The phone starts the browser display server (`http://<phone>:8090/`), as if **Browser display** had been switched on.
2. It launches DashCast (app ID `84912283`) and sends one message on `urn:x-cast:com.madmod.dashcast`: `{"url": "http://<phone>:8090/", "force": true, "reload": false, "reload_time": 0}`.
3. `force: true` makes DashCast navigate the whole TV page to that address instead of loading it in an iframe. An HTTPS receiver can't show a plain-HTTP page inside an iframe, but a full navigation works.
4. From then on the TV is an ordinary browser display. It long-polls the phone, gets live updates, shows the reconnect overlay and catches up. All of this is the HTTP transport already covered by tests. DashCast itself is gone from the page, so the phone only watches the Cast session (to notice someone stopping it or opening another app) and stops it when you press **Stop**.
5. If the phone's address changes (a new Wi-Fi network or hotspot), the phone relaunches DashCast on the new address. Turning the browser display off ends the cast. **Stop** also turns the browser display off again if casting had turned it on.

Trade-offs:

- **Someone else maintains DashCast.** If its owner removes or moves it, launching fails with an error, and the browser display still works. Either switch to another DashCast registration with `--dart-define=CAST_DASHCAST_APP_ID=5C3F0A3C --dart-define=CAST_DASHCAST_NAMESPACE=urn:x-cast:es.offd.dashcast` (the original stestagg version), or use your own receiver.
- **Unverified on hardware.** Whether a Chromecast keeps a forced-navigation page running for a whole game hasn't been tested. DashCast's issue tracker reports Nest Hub displays dropping such pages after a while (issues #14, #24). See the checklist below.
- The TV needs internet to launch DashCast, just as with your own receiver.
- **Screensaver / sleep.** Users reported the TV going to sleep a short while into a DashCast session. The cause is not yet confirmed: it could be the TV's screensaver, the Chromecast closing DashCast, or the TV's own power saving. The display page takes a Screen Wake Lock where the browser allows one. That is on HTTPS pages only, so the own receiver gets it but the phone's plain-HTTP page doesn't. A hidden looping video was tried as a fallback for the HTTP page and removed, because on a real TV it made the screen flicker. `e2e/tests/quest_display.spec.ts` guards that no video is added again.
- To turn DashCast off and offer only the browser display, build with `--dart-define=CAST_DASHCAST=false`.

### Optional: your own receiver

Your own receiver is independent of a third party and pushes state over Cast messages instead of HTTP. It needs the one-time US$5 Cast developer registration.

### 1. Build the receiver

```sh
cd app
dart run tool/build_cast_receiver.dart            # → build/cast_receiver/ (≈ 4.7 MB)
```

Rebuild and redeploy whenever `assets/quest/web/`, `assets/quest/maps/` or `cast_receiver/receiver.js` changes. The receiver hosts its own copy of the map art, because a Cast device can't load files from the phone. The phone's server is plain HTTP on the LAN, and the receiver page is HTTPS.

### 2. Host it over HTTPS

Any static HTTPS host works: GitHub Pages, Firebase Hosting, Netlify, Cloudflare Pages or an S3 bucket behind a CDN. Requirements:

- HTTPS with a valid certificate. Cast devices refuse plain HTTP receivers.
- Correct content types, especially `image/webp` for the maps. All of the hosts above set them.
- A stable URL. The Cast console stores it, and changing it means editing the registration.

Example with GitHub Pages from a separate branch:

```sh
git worktree add ../cast-pages --orphan cast-receiver-pages
cp -r build/cast_receiver/* ../cast-pages/
cd ../cast-pages && git add -A && git commit -m "Cast receiver" && git push -u origin cast-receiver-pages
# Settings → Pages → Deploy from branch: cast-receiver-pages / (root)
```

### 3. Register it in the Cast SDK Developer Console

1. Sign in at <https://cast.google.com/publish> with the account that will own the app. Google charges a one-time US$5 developer registration fee.
2. **Add new application → Custom Receiver.** Name it "Game Night" and enter the HTTPS URL of `index.html`.
3. Note the **Application ID**: 8 characters, for example `A1B2C3D4`.
4. **Add Cast receiver device.** Enter the serial number of each Chromecast or Google TV used for testing. While the app is unpublished, only registered devices can launch it. Others answer `LAUNCH_ERROR`, and the app says to register the TV as a test device. A newly registered device can take about 15 minutes to pick this up, and needs a reboot.
5. When ready for everyone, **Publish** the application. Publishing doesn't change the URL or the ID.

### 4. Build the app with the ID

```sh
flutter run --dart-define=CAST_APP_ID=A1B2C3D4
flutter build apk --release --dart-define=CAST_APP_ID=A1B2C3D4
flutter build appbundle --release --dart-define=CAST_APP_ID=A1B2C3D4
flutter build ipa --release --dart-define=CAST_APP_ID=A1B2C3D4
```

Builds without `CAST_APP_ID` use DashCast.

### Platform configuration (already in the repo)

- **Android:** none beyond the existing `INTERNET` permission. `NsdManager` needs no multicast lock or extra permission.
- **iOS:** `Info.plist` lists `_googlecast._tcp` under `NSBonjourServices`, and `NSLocalNetworkUsageDescription` mentions Chromecast. The first scan shows iOS's local network prompt. If it's denied, no devices appear, and the browser display can't be reached either. The fix is in **Settings → Game Night → Local Network**.

## Security notes

- Cast devices present self-signed TLS certificates, so the sender accepts any certificate on port 8009. It doesn't perform Cast device authentication. A device on the same network could pretend to be a TV, but it would only receive the public scoreboard.
- The receiver accepts state from any sender connected to it, as every Cast app does. Only phones on the same network that know the app ID can connect.
- The browser display server is unchanged: it answers only private-network clients and only `GET`/`HEAD`, and it serves only the display files and the public state.

## Tests

```sh
cd app
flutter test test/cast_test.dart test/cast_sheet_test.dart test/quest_display_test.dart
cd e2e && npx playwright test tests/quest_display.spec.ts
```

| Suite | Covers |
|---|---|
| `test/cast_test.dart` | Cast v2 framing: round trip, any chunking, unknown fields, truncated and oversized frames. Discovery parsing: audio-only devices flagged, malformed entries dropped. `QuestFeed` coalescing and retain/release. Against a fake Cast device on real sockets: launch, rejoining its own receiver, taking over another phone's (and that phone being told), waiting for the receiver page, state mirroring through lobby, play and turn results, `sync`, dropped connection → rejoin and catch-up, silent link found by heartbeat, relaunch after idle, no takeover from another app, stop from the TV, give-up, new address from discovery, Stop, switching TVs, recovery after a restart (including a new address), no recovery when the map was closed, stale or corrupt saved sessions, launch errors, unreachable TVs, resume after suspension, scanning. Privacy: no card content and only allowed keys, for all four games. The receiver build output |
| `test/cast_test.dart` ("DashCast") | Launching DashCast with a forced load of the phone's page, which is started on demand. No state messages are sent. Casting survives DashCast navigating away (namespace gone, transport closed). A dropped link rejoins without reloading. A new phone address relaunches on that address. Turning off the browser display ends the cast. Stop releases the page. Recovery after a restart, with and without an address change. A page that can't be served |
| `test/cast_sheet_test.dart` | The **Cast to TV** sheet: scanning only while open, the device list, casting, reconnecting and error states, Stop, the "no devices" hint, the browser display with and without Cast, and the status pill for every state |
| `test/quest_display_test.dart` | Browser display server (unchanged behaviour on top of `QuestFeed`) |
| `e2e/tests/quest_display.spec.ts` | The real display engine in Chromium at 1280×720. HTTP transport: live setup and play updates, outage overlay then catch-up, ended and restarted. Cast receiver (built page with a stand-in Cast receiver SDK): receiver options, `sync` on join, rendering pushed state without polling, malformed messages ignored, blips under 4 s hidden, reconnect overlay and recovery, self-close after 10 minutes, ended screen |

### Still needs a real device

The automated tests use a protocol-accurate fake device and a stand-in Cast receiver SDK. Before release, check on hardware:

- [ ] Discovery on Android and on iOS (accept the local network prompt), with a Chromecast and a Google TV.
- [ ] DashCast (default build): the map opens on a Chromecast and a Google TV and stays up for a whole game (30+ minutes); markers move live; **Stop** returns the TV to its idle screen.
- [ ] DashCast: switch the phone between Wi-Fi and hotspot mid-game (the TV should reopen on the new address).
- [ ] Own receiver: launch on a registered test device, then play a full game and watch the pins move.
- [ ] Turn the phone's Wi-Fi off and on mid-game; lock the phone for a minute; kill and reopen the app.
- [ ] Press the TV remote's Home button mid-cast (casting should end with "The TV switched to another app").
- [ ] Unregistered TV before publishing (expect the test-device message).
- [ ] 4K Google TV: the `@2x` map art loads.
- [ ] iOS build on macOS. The Swift discovery code was written for iOS 13+, but it could not be compiled from the Windows development machine.

## Limitations

- DashCast is a third-party receiver that can disappear or change; see the trade-offs above.
- Google Cast needs the TV to reach the internet once, to load the receiver from its HTTPS host. Offline parties should use the browser display; the phone's hotspot works.
- One phone drives a TV at a time. If a second phone casts to the same TV, the first phone's cast ends with "Another phone started casting to this TV".
- AirPlay, Miracast and Android's Presentation API (wired or second-screen mirroring) aren't used. Phone screen mirroring would show private cards, so it is deliberately not offered.
