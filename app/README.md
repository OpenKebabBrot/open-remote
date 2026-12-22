# open-remote app (Handy)

Flutter-App für Android und iOS: PC im WLAN finden und verbinden (PIN beim ersten Mal), Touchpad, Tastatur, Medientasten.

## Bauen

Voraussetzung: [Flutter](https://docs.flutter.dev/get-started/install) (stable).

```bash
cd app
flutter pub get
flutter run                     # auf angeschlossenem Gerät/Emulator
flutter build apk --release     # Android → build/app/outputs/flutter-apk/app-release.apk
flutter build ios --release --no-codesign   # iOS, nur auf macOS mit Xcode
```

## Plattform-Einstellungen

- **Android:** `INTERNET`-Berechtigung und `usesCleartextTraffic` (für `ws://` im LAN) sind in `android/app/src/main/AndroidManifest.xml` gesetzt.
- **iOS:** `NSLocalNetworkUsageDescription`, `NSBonjourServices` (`_openremote._tcp`) und `NSAllowsLocalNetworking` in `ios/Runner/Info.plist`.
