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

**Empfohlen, mit automatischen Updates: [Obtainium](https://github.com/ImranR98/Obtainium)**
1. Obtainium installieren und öffnen → **Add App**.
2. Als URL `https://github.com/OpenKebabBrot/open-remote` eintragen → **Add**.
3. **Install** antippen. Obtainium meldet sich ab jetzt bei jeder neuen Version, ein Tipp genügt zum Aktualisieren.

**Ohne Obtainium:** `open-remote-android.apk` aus dem neuesten Release herunterladen und öffnen. Wenn gefragt, **Installation aus unbekannten Quellen** erlauben. Neue Versionen lassen sich einfach darüber installieren.

> Wer v0.1.0 installiert hat: einmal deinstallieren. v0.1.0 war noch mit einem wechselnden Schlüssel signiert; ab v0.1.1 sind alle Versionen normale Updates.

Signatur-Fingerabdruck (SHA-256) der offiziellen APKs:
`6B:5D:5C:2E:56:C8:70:E9:18:E9:0A:4A:65:EF:0A:62:DC:23:7A:1A:9B:39:63:24:D4:F9:86:DE:82:32:44:1B`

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
GitHub Actions baut alle vier Plattformen und hängt die Dateien automatisch an ein neues Release. Die Versionsnummer der Apps kommt aus dem Tag (`v0.1.1` → `0.1.1`), die Build-Nummer steigt automatisch. Android-Releases brauchen die Repo-Secrets `ANDROID_KEYSTORE_BASE64` und `ANDROID_KEYSTORE_PASSWORD`, sonst bricht der Build ab.

## Lizenz

MIT, siehe [`LICENSE`](LICENSE).
