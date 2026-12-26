# Camera Pro

A clean, professional Android camera app (Flutter) with a concealed
playing-card transformation utility for magicians. The main screen is an
ordinary camera: full-screen preview, flash, zoom, tap-to-focus, exposure,
front/rear switching, capture and gallery saving. Nothing on the camera
screen hints at the second purpose.

Works fully offline. No accounts, no backend, no analytics.

## Using the camera

- **Shutter** (bottom centre) takes a photo; it is saved to the
  `Camera Pro` album in the device gallery.
- **Flash** (top left) cycles Auto → On → Off.
- **Pinch or the slider** zooms; **tap** sets focus/exposure, then drag the
  small slider beside the focus ring to adjust exposure.
- **Gallery thumbnail** (bottom left) previews the last shot; long-press
  opens the system gallery.
- **Gear** opens ordinary camera settings (resolution, grid, gallery
  saving, front-camera mirroring).

## The concealed system (performer only)

Open **Settings** and tap the **Camera Pro / Version 1.1.0** row
**seven times** (the same pattern Android uses for developer options).
This opens the hidden **Advanced** screen:

1. Enable **performance mode**.
2. Choose the **card shown on screen** from the full 52-card library.
   Optionally choose a different card to draw after the trigger instead
   of revealing the real card, or reveal as a red/blue card back.
3. Return to the camera. It is a plain camera; subtle corner marks show
   the fixed frame. Align the physical card over the frame — the
   selected card appears in its place instantly.
4. Fire the trigger: **shake**, **volume up**, or **double-tap** the
   screen (or enable the automatic countdown). The overlay vanishes and
   the real card shows. Volume down hides/resets at any time.
5. Take the card away and the effect resets for the next performance.

Frame size/position, presentation sensitivity, guide corners and a
diagnostics view are adjustable in Advanced. There is no card detection
or tracking: the overlay sits at a fixed frame and your hand aligns the
card, so it works in any room and lighting. Works fully offline.

## How it works

```
lib/
  main.dart, app.dart
  core/theme/                 dark camera theme
  features/
    camera/screens/           preview, controls, capture, lifecycle
    gallery/                  MediaStore saving + system gallery intent
    settings/                 ordinary settings + persisted AppSettings
    magic/
      models/                 52-card model
      engine/                 fixed-frame presence + performance state machine
      rendering/              vector card faces + fixed-frame overlay
      screens/, widgets/      concealed settings + card picker
```

- **Camera**: the `camera` plugin (CameraX on Android), portrait-locked,
  YUV420 image stream. The stream only runs while performance mode is on.
- **No detection/tracking** (v1.1.0): earlier versions tried live card
  detection and failed in low-contrast rooms (white card, cream board).
  Like the reference app, the overlay now sits at a fixed frame and the
  performer aligns the physical card over it. The only sensing is
  *presence*: the frame region's brightness versus an empty-scene
  baseline, so the selected card appears the moment the frame is covered
  and nothing is ever painted over an empty scene.
- **Triggers**: shake (accelerometer), volume keys (consumed, no volume
  UI), double-tap, or an optional automatic countdown — handled in
  MainActivity + a unit-tested state machine.

## Honest limitations

- Alignment is the performer's job: hold the card over the frame corners.
  Frame size/position are adjustable to match your handling distance.
- Presence sensing needs the frame region to change brightness when
  covered; sensitivity is adjustable, volume-up shows the card manually,
  and diagnostics show the live values.
- Not yet verified on physical hardware for v1.1.0 — test on your phone
  before performing.

## Build

Requirements: Flutter 3.47.8, JDK 21, Android SDK platform 36.
Android build tools are pinned to Gradle 8.14.3 / AGP 8.13.2 /
Kotlin 2.3.20 (stable AGP 8.x; Flutter 3.47 minimums are Gradle 8.14,
AGP 8.11.1, Kotlin 2.2.20). Minimum Android version: 8.0 (API 26).
CI (`.github/workflows/android-build.yml`) runs clean, pub get,
analyze, test and a debug APK build on every push to main.

```bash
flutter pub get
flutter analyze
flutter test
flutter build apk --debug     # build/app/outputs/flutter-apk/app-debug.apk
flutter build apk --release   # build/app/outputs/flutter-apk/app-release.apk
flutter install               # install on a connected phone
```

The release build currently signs with the debug key (Flutter default) so
it installs directly for testing. Before publishing, create a keystore and
configure `signingConfigs.release` in `android/app/build.gradle.kts`.

## Test status

| Area | Status |
| --- | --- |
| `flutter analyze` | run on your laptop (see SETUP.md) |
| Unit tests (deck, settings, mapping, performance flow incl. white-on-cream) | `flutter test` |
| Debug + release APK build | build on your laptop (commands above) |
| Emulator camera | not verified (no emulator in build environment) |
| Physical device (camera, flash, zoom, gallery, performance flow) | **not yet verified — please test** |
