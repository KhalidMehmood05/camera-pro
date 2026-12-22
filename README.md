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

Open **Settings** and tap the **Camera Pro / Version 1.0.0** row
**seven times** (the same pattern Android uses for developer options).
This opens the hidden **Advanced** screen:

1. Enable **performance mode**.
2. Choose the **card shown on screen** from the full 52-card library.
   Optionally choose a different card to draw after the trigger instead
   of revealing the real card, or reveal as a red/blue card back.
3. Pick a trigger:
   - **Countdown** – the transformation fires automatically after the
     configured delay (1/2/3/5/10 s or custom) once the card is tracked
     steadily. Losing the card resets the clock.
   - **Movement** – move the card deliberately (direction, sensitivity and
     minimum distance are configurable). A second movement after the
     cooldown transforms it back, ready for the next performance.
4. Return to the camera. With no card in view it is a plain camera.
   Present a card (face against a darker background, or back against a
   lighter one): once tracked stably, the selected card is warped onto it
   with a perspective homography and follows it as it moves. When the
   trigger fires, the overlay disappears and the **real card** is what
   the camera shows (default), ready for you to turn it over. If tracking
   is lost, the overlay disappears rather than rendering in the wrong
   place, and after the lost-card timeout the effect resets.

Settings persist across restarts (SharedPreferences).

### Performance tips

- Present the card face to the **rear camera**, roughly upright, filling
  a good part of the frame, against a background darker than the white
  card face (a dark table, clothing, or a plain wall in shade all work).
- Even, bright light on the card improves detection confidence.
- If tracking feels loose, raise *processing rate* and lower *smoothing*;
  if it flickers, do the opposite. Raise *detection confidence* if the
  overlay ever appears on something that is not the card.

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
      tracking/               luminance card detector
      engine/                 homography, trigger state machine, controller
      rendering/              vector card faces + perspective overlay
      screens/, widgets/      concealed settings + card picker
```

- **Camera**: the `camera` plugin (CameraX on Android), portrait-locked,
  YUV420 image stream. The stream only runs while performance mode is on,
  so normal camera use costs no extra battery.
- **Detection**: a dependency-free detector on the luminance plane —
  downsample, adaptive threshold, largest bright connected component,
  convex hull simplified to a quadrilateral, then geometric validation
  (area, card aspect ratio ≈ 0.71, fill ratio). Frames are throttled
  (default 12 fps) and processed off the capture path.
- **Replacement**: the replacement face is drawn vectorially (all 52
  cards, no image assets) and mapped onto the detected corners with a
  solved homography, so it inherits the card's perspective and rotation.
  Corners are exponentially smoothed; a short crossfade covers the switch.
- **Triggers**: a pure, unit-tested state machine (countdown with
  lost-card reset; movement with baseline tracking, direction, sustained-
  frame confirmation and cooldown).

## Honest limitations

- The detector finds the card's **position and orientation**; it does not
  recognise rank/suit. The original card is the one you configure — which
  matches how the effect is performed (you know which card you present).
- Detection needs contrast: a white card face against a darker, fairly
  plain background. A white wall behind the card, heavy glare, or the card
  mostly covered by fingers will (safely) produce no overlay.
- Cards presented sideways can render the replacement rotated 180° in one
  direction (a rectangle alone cannot disambiguate its top edge); the
  *Rotate replacement 180°* setting covers upside-down presentation.
- Front-camera overlay registration depends on the device's sensor
  orientation reporting; the rear camera is the intended performance
  camera.
- This project was authored in an environment with no Android device
  attached, so camera behaviour, flash, zoom and on-device tracking are
  **not yet verified on physical hardware**. Run `flutter analyze` and
  `flutter test` on your laptop (see SETUP.md) and test on your phone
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
| Unit tests (deck, settings, homography, detector on synthetic frames, triggers) | `flutter test` |
| Debug + release APK build | build on your laptop (commands above) |
| Emulator camera | not verified (no emulator in build environment) |
| Physical device (camera, flash, zoom, gallery, live tracking) | **not yet verified — please test** |
