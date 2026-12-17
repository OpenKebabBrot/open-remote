# open-remote

Steuere deinen PC vom Handy aus: Touchpad, Tastatur und Medientasten. Läuft nur in deinem eigenen WLAN oder Tailscale-Netz, ohne Cloud und ohne Account.

> Status: **v0.1, Phase 1 (Kern)**. Funktioniert, ist aber noch jung. Bildschirm-Übertragung kommt in Phase 2.

## So funktioniert's

1. Auf dem **PC** läuft der *Receiver* und zeigt beim Start einen 6-stelligen **PIN**.
2. In der **Handy-App** gibst du die IP-Adresse des PCs und den PIN ein.
3. Fertig. Das Handy merkt sich die Kopplung, der PIN wird nur beim ersten Mal gebraucht.

## Download

Fertige Dateien gibt es unter **[Releases](https://github.com/OpenKebabBrot/open-remote/releases/latest)**:

| Gerät | Datei |
|---|---|
| Windows-PC | `open-remote-receiver-windows.exe` |
| Linux-PC (x86_64) | `open-remote-receiver-linux-x86_64` |
| Android-Handy | `open-remote-android.apk` |
| iPhone | `open-remote-ios-unsigned.ipa` (siehe Hinweise unten) |

## Installation

### PC: Windows
1. `open-remote-receiver-windows.exe` herunterladen und doppelklicken.
2. Bei „Der Computer wurde durch Windows geschützt“: **Weitere Informationen → Trotzdem ausführen** (die Datei ist nicht signiert).
3. Fragt die Windows-Firewall nach, **privaten Netzwerken** den Zugriff erlauben.
4. Das Konsolenfenster zeigt den **PIN**. Fenster offen lassen, solange du steuern willst.

### PC: Linux
```bash
chmod +x open-remote-receiver-linux-x86_64
./open-remote-receiver-linux-x86_64
```
- Braucht eine **X11-Sitzung** (oder XWayland). Unter reinem Wayland, z. B. bei GNOME, beim Anmelden **„GNOME on Xorg“** wählen.
- Firewall: Port **7878/TCP** freigeben, z. B. `sudo ufw allow 7878/tcp`.

### Handy: Android
1. `open-remote-android.apk` auf dem Handy herunterladen und öffnen.
2. Wenn gefragt: **Installation aus unbekannten Quellen** für den Browser/Dateimanager erlauben.

### Handy: iPhone
Apple erlaubt keine Installation von Apps außerhalb des App Stores ohne Signatur. Die `.ipa` ist deshalb **unsigniert**:
1. Auf dem PC/Mac [Sideloadly](https://sideloadly.io) oder [AltStore](https://altstore.io) installieren.
2. iPhone per Kabel verbinden, die `.ipa` reinziehen und mit deiner Apple-ID signieren.
3. Auf dem iPhone: **Einstellungen → Allgemein → VPN & Geräteverwaltung** → deiner Apple-ID vertrauen.
4. Beim ersten Start die Frage nach dem **lokalen Netzwerk** erlauben.

Mit einer kostenlosen Apple-ID läuft die App **7 Tage** und muss danach neu signiert werden.

## Verbinden

1. PC und Handy müssen im **selben WLAN** sein, oder beide im selben **Tailscale**-Netz.
2. IP-Adresse des PCs herausfinden:
   - Windows: `ipconfig` → „IPv4-Adresse“
   - Linux: `ip -4 addr` oder `hostname -I`
   - Tailscale: die `100.x.y.z`-Adresse aus der Tailscale-App
3. In der App IP und PIN eingeben und verbinden.

## Probleme?

| Problem | Lösung |
|---|---|
| App verbindet nicht | Gleiches Netz? Läuft der Receiver noch? Port 7878 in der Firewall frei? |
| PIN falsch | Der PIN ändert sich bei jedem Neustart des Receivers, neuen PIN vom PC ablesen. |
| Linux: „braucht eine X11-Sitzung“ | Mit Xorg statt Wayland anmelden (siehe oben). |
| iPhone: App startet nicht mehr | 7 Tage abgelaufen, mit Sideloadly/AltStore neu signieren. |

## Sicherheit

- Kein Server im Internet: Handy und PC sprechen direkt miteinander.
- Steuern darf nur, wer den PIN kennt bzw. danach einen gespeicherten Token hat.
- Die Verbindung ist in v0.1 **nicht verschlüsselt** (`ws://`). Nur in vertrauenswürdigen Netzen oder über Tailscale (dort ist die Verbindung verschlüsselt) nutzen.

## Selbst bauen

- PC-Receiver (Rust): siehe [`receiver/README.md`](receiver/README.md)
- Handy-App (Flutter): siehe [`app/README.md`](app/README.md)
- Protokoll: [`protocol.md`](protocol.md)

## Roadmap

- **Phase 1 (jetzt):** Pairing per PIN, Touchpad, Tastatur, Medientasten, Bildschirm sperren
- **Phase 2:** Live-Bildschirm mit Touch-Steuerung
- **Phase 3:** Dateiübertragung, Gamepad, Zwischenablage, automatische PC-Suche in der App

## Neue Version veröffentlichen (Maintainer)

```bash
git tag v0.1.0 && git push origin v0.1.0
```
GitHub Actions baut alle vier Plattformen und hängt die Dateien automatisch an ein neues Release.

## Lizenz

MIT, siehe [`LICENSE`](LICENSE).
