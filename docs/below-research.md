# Below by Les French Twins — research notes (2026-12-26)

Sources: App Store listing, lesfrenchtwins.com product page, magic-shop
listings, App Store reviews. Items marked (inferred) are engineering
deduction, not published teardown.

## Identity
- "Below - Magic", French Twins Illusion (Tony & Jordan). iPhone only,
  iOS 17+, ~48.5 MB, English/French, free download + one IAP unlock
  ($129 / EUR 70 on their site; launch offers $50). First released
  27 Nov 2024; v1.2.1. No data collected. David Blaine performed it on TV.

## Effect / design
- Phone face-up, front camera up. Card hovered face-down over phone.
  Screen shows the card's face "below" the physical card; spectator sees
  above (real card back) and below (screen face) simultaneously — a
  "360-degree color change" supercharging the double lift.
- Shake -> screen face changes with no moves -> flip physical card: it
  matches. End clean, normal cards.
- Variants: change face, change backs, change the box, appearances,
  vanishes from palm, transpositions, business card / any object.

## Working (confirmed)
- Pre-load the card/effect in setup; perform immediately after.
- Fully offline in performance; no connection needed.
- Customizable reveal; movement-direction modes (e.g. "right to left");
  downloadable videos are part of the content (reviews mention them and
  video settings for how videos appear over the camera).
- Shake is the headline trigger.

## Working (inferred)
- No live card detection/tracking: pre-rendered card/video overlay at a
  fixed frame over the live camera preview (AVFoundation); performer
  aligns the physical card; accelerometer shake fires the change;
  physical match via card handling (force/double lift).
- 48.5 MB size fits bundled/downloaded transformation videos for the
  52 cards x directions, rather than real-time rendering.
- Likely native Swift/SwiftUI + AVFoundation + CoreMotion; StoreKit IAP;
  activation code when bought on their website.

## Known issues (reviews)
- Freezing when changing preload card / switching direction mode /
  downloaded videos; some users stuck on default card.
- High price is the main complaint; effect itself praised as organic.

## Implications for Camera Pro (Android)
- Fixed frame + presence sensing + shake/volume/tap triggers (done v1.1.0).
- Future parity: directional wipe animations (right-to-left etc.),
  vanish/appear modes, back/box changes, custom object images.

## Decision note (2026-12-26)
Khalid brought a GPT-generated architecture: Flutter + shared C++/OpenCV
(Canny, contours, optical flow, homography, shaders, 60fps). That is a
generic AR-tracking design, not how Below works, and it is the approach
Camera Pro v1.0 already tried in Dart and failed in his room
(white card / cream board). Additional blockers for him: OpenCV native
builds vs the apostrophe in his Windows user path, FFI/NDK complexity,
and detection fragility that no amount of C++ speed fixes (the edge
contrast simply is not in the image). Decision: fixed-frame Below-style
core stays; tracking only as an optional later experiment, never the
foundation.
