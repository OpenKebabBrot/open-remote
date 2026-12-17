# open-remote

Open-Source PC Remote Receiver & Mobile Controller — lokal im eigenen WLAN oder Tailscale-Netz, ohne Cloud und ohne Account.

## Architektur

```text
open-remote/
├── protocol.md          # Gemeinsames WebSocket- & Discovery-Protokoll (v1)
├── receiver/            # Rust: PC-Receiver (WebSocket-Server, mDNS, Input-Steuerung)
├── app/                 # Flutter: Handy-App (Discovery, Pairing, Touchpad, Tastatur, Quick-Actions)
└── .github/workflows/   # CI-Builds für Windows (.exe) und Android (.apk)
```

## Phasen

- **Phase 1 (Kern — aktuell):**
  - Auto-Discovery im LAN (mDNS `_openremote._tcp.local.`) + manuelle IP (für Tailscale)
  - Einmaliges Pairing per 6-stelligem PIN → Session-Token
  - Touchpad (Maus bewegen, Links-/Rechtsklick, Doppelklick, Scrollen)
  - Tastatur (Text tippen, Sondertasten wie Enter, Backspace, Escape, Shortcuts)
  - Quick-Actions (Lautstärke, Play/Pause, Nächster/Vorheriger Track, Bildschirm sperren)
- **Phase 2:** Live-Bildschirm (WebRTC / H.264-Stream + Touch-Steuerung)
- **Phase 3:** Extras nach Bedarf (Dateiübertragung, Gamepad-Layouts, Clipboard-Sync)

## Schnellstart (lokal)

### PC-Receiver (Rust)
```bash
cd receiver
cargo run --release
```
Der Receiver startet auf Port `7878`, kündigt sich per mDNS im lokalen Netz an und zeigt beim Start den 6-stelligen Pairing-PIN sowie die lokale/Tailscale-Adresse an.

### Handy-App (Flutter)
```bash
cd app
flutter pub get
flutter run
```
Alternativ erzeugt der GitHub-Actions-Workflow automatisch Windows- und Android-Builds.

## Plattformen

| Teil | Plattform | Build-Artefakt (GitHub Actions) |
|---|---|---|
| Receiver (PC) | Windows | `open-remote-receiver-windows` (.exe) |
| Receiver (PC) | Linux x86_64 | `open-remote-receiver-linux-x86_64` (X11/XWayland-Sitzung nötig) |
| App (Handy) | Android | `open-remote-app-android` (.apk) |
| App (Handy) | iOS | `open-remote-app-ios-unsigned` (.ipa, unsigniert – Installation per Sideloadly/AltStore mit eigener Apple-ID) |

Linux: Binary ausführbar machen (`chmod +x open-remote-receiver`) und starten; Port 7878/TCP in der Firewall freigeben.
