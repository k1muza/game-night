# Game Night — Live Quest Maps

## 1. Overview

Game Night is a native Flutter multiplayer party-game application.

The application should provide a shared visual experience during gameplay by displaying team progress through illustrated quest maps on an external screen, such as a smart TV, laptop, tablet or projector.

Game Night should serve an HTML page that external devices can access through their web browsers over the local network, without requiring an additional application or internet connectivity.

## 2. Existing Maps

The completed illustrated maps are available at:

`C:\Users\Kelvin\Desktop\projects\quest-illustrated`

The implementation should leverage the existing maps, routes, visual assets and relevant functionality.

The objective is to integrate the completed maps into Game Night, not to redesign them.

## 3. Functional Requirements

### 3.1. Display Connectivity

- The host should be able to enable or disable the external quest display.
- Game Night should serve the HTML page directly from the host device.
- The application should provide a connection URL and QR code.
- External devices should be able to connect over a shared Wi-Fi network or mobile hotspot.
- Multiple external displays should be supported.
- External displays should be able to connect before or during gameplay.
- Gameplay should remain fully functional without an external display.
- Disconnection of an external display should not interrupt gameplay.

### 3.2. Map Selection

- The host should be able to select from the available quest maps during game setup.
- Map selection should include visual previews.
- The selected map should accommodate the configured number of movements required to complete the game.
- The system should accommodate additional maps in the future.

### 3.3. Player Progress

- Each participating team should be represented on the map by a distinctive marker.
- Team markers should move along the established map route based on gameplay outcomes.
- Movement should be animated and visually engaging.
- Multiple teams occupying the same position should remain distinguishable.
- The display should accommodate all team configurations supported by Game Night.
- Progress should remain consistent with the actual game state.
- Score corrections and backward movements should be reflected where applicable.

### 3.4. Live Game Information

The external display should communicate relevant gameplay information, including:

- Team names and colours.
- Current team positions.
- Scores and standings.
- Current active team.
- Game progress.
- Winner and game completion.

Information should update automatically as gameplay progresses.

The Flutter application should remain the authoritative source of game state.

### 3.5. Session Management

- External displays should receive the current game state immediately upon connecting.
- Temporary network interruptions should be handled gracefully.
- Reconnecting displays should resume from the current game state.
- Starting a new game should reset the display appropriately.
- The host should be able to terminate the display session.

## 4. Visual Experience

The quest display should feel like a premium digital board game rather than a conventional scoreboard.

The presentation should:

- Preserve the artistic quality of the existing illustrated maps.
- Prioritise the map as the main visual element.
- Be optimised for landscape television displays.
- Remain readable from typical television viewing distances.
- Use smooth, engaging animations.
- Avoid excessive interface elements and visual clutter.
- Adapt appropriately to different screen sizes and resolutions.
- Provide a satisfying visual experience when a team reaches the destination and wins.

## 5. Compatibility and Performance

- The feature should work with commonly available smart TV and desktop browsers.
- The system should function without internet connectivity.
- Serving the display should not significantly degrade mobile gameplay performance.
- The implementation should account for mobile device battery consumption, screen locking and application lifecycle behaviour.
- The display should remain responsive throughout a game session.
- External displays should have read-only access to gameplay information.

## 6. Scope

The quest display should be reusable across the existing Game Night games and accommodate future games where applicable.

The feature should integrate naturally into the existing game setup, gameplay and session management experience.

## 7. Implementation Guidance

Before implementation, review both the Game Night application and the completed Quest Illustrated project.

Identify opportunities to reuse existing functionality and assets.

The implementation approach, communication mechanism, asset packaging, rendering technology and architectural decisions are intentionally left open.

The chosen solution should prioritise simplicity, reliability, maintainability, browser compatibility and visual quality.

Avoid unnecessary architectural complexity or duplication of existing functionality.

## 8. Acceptance Criteria

The feature is considered complete when:

- A host can select a quest map and start a game.
- An external device can open the display using a browser.
- The selected illustrated map renders correctly.
- Team progress updates automatically during gameplay.
- Team movement is visually engaging and follows the established route.
- Multiple teams are represented clearly.
- The display handles disconnections and reconnections gracefully.
- Game completion and the winning team are clearly communicated.
- The system works without an internet connection.
- Normal mobile gameplay remains unaffected.
- The existing maps retain their visual quality.
