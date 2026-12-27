# open-remote receiver (PC)

Rust-Programm, das auf dem PC läuft: WebSocket-Server auf Port `7878`, mDNS-Ankündigung (`_openremote._tcp.local.`) und Maus/Tastatur-Steuerung über [enigo](https://crates.io/crates/enigo).

## Bauen

Voraussetzung: [Rust](https://rustup.rs) (stable).

```bash
cd receiver
cargo build --release
# Ergebnis: target/release/open-remote-receiver(.exe)
```

| Plattform | Hinweise |
|---|---|
| Windows | Keine Zusatzpakete nötig. |
| Linux | Reines Rust-Backend (`x11rb`), keine System-Bibliotheken nötig. Zur Laufzeit X11 oder XWayland erforderlich. |
| macOS | Ungetestet. Braucht unter *Datenschutz → Bedienungshilfen* die Freigabe. |

## Starten

```bash
cargo run --release
```
Die Konsole zeigt Hostname, Port und den 6-stelligen PIN. Der PIN wird bei jedem Start und nach erfolgreicher Kopplung neu erzeugt; gekoppelte Geräte bleiben gespeichert (`open-remote/tokens-v4` unter `%LOCALAPPDATA%` bzw. `~/.config`, zum Entkoppeln aller Geräte den Receiver beenden, die Token-Datei entfernen und den Receiver neu starten).

Im selben Verzeichnis liegt `identity.json` mit privatem TLS-Schlüssel. Nicht teilen. Bei der ersten Kopplung SHA-256 auf beiden Geräten vollständig vergleichen. Alte Token-Dateien werden nicht importiert.
