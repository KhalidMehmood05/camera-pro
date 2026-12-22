# Camera Pro — run it on your laptop

## Requirements

- Flutter 3.27 or newer (`flutter --version`), Dart 3.6+
- JDK 17 (the one bundled with Android Studio works)
- Android SDK with platform 35, accepted licenses
  (`flutter doctor` should show no Android toolchain errors)
- An Android phone (Android 8.0 / API 26 or newer) with USB debugging on,
  or an emulator. **A physical phone is strongly recommended** — emulator
  cameras cannot meaningfully test card tracking.

## Steps

```bash
# 1. Unzip, then enter the project
cd camera_pro

# 2. Fetch dependencies
flutter pub get

# 3. (Optional but recommended) verify
flutter analyze
flutter test

# 4. Run on your connected phone
flutter devices
flutter run

# 5. Or build installable APKs
flutter build apk --debug
flutter build apk --release
# APKs land in build/app/outputs/flutter-apk/
```

Open the `camera_pro` folder in VS Code (with the Flutter extension) if you
prefer an IDE; run/debug from there works the same.

## First run checklist

1. Allow the **camera permission** when prompted.
2. Confirm preview, front/rear switch, flash, zoom slider/pinch,
   tap-to-focus, and that a captured photo appears in the gallery
   ("Camera Pro" album).
3. Open **Settings** (gear icon) and tap the **Camera Pro / Version 1.0.0**
   row **seven times** to open the concealed Advanced screen.
4. Enable **performance mode**, pick original/replacement cards, choose
   Countdown (start with 3 s), go back to the camera, and present the
   original card face to the rear camera against a darker background,
   roughly upright and filling a good part of the frame.
5. Try Movement mode: move the card deliberately sideways to transform,
   move again after the cooldown to transform back.

## Troubleshooting

- **`flutter pub get` fails on SDK version** — your Flutter is older than
  3.27. Run `flutter upgrade`.
- **Gradle/JDK errors** — use JDK 17; check `flutter doctor -v` points at
  the right Java. Delete `android/.gradle` and `build/` and retry after
  changing JDKs.
- **Overlay never appears** — the card face must be brighter than the
  background. Dark table/clothing behind the card, even light on the card,
  card upright and large in frame. Lower *detection confidence* in the
  hidden settings if needed.
- **Overlay appears on the wrong thing** — raise *detection confidence*.
- **Tracking lags or flickers** — adjust *processing rate* and *smoothing*
  in the hidden settings (higher rate + lower smoothing = tighter;
  opposite = steadier).
- **Photo not in gallery** — check the "Save to gallery" setting and allow
  the media permission when asked.

## Release signing

The release APK signs with the debug key so it installs directly for
testing. Before publishing anywhere, create your own keystore and set
`signingConfigs.release` in `android/app/build.gradle.kts`.
