# open-remote

Steuere deinen PC vom Handy aus: Touchpad, Tastatur und Medientasten. Läuft nur in deinem eigenen WLAN oder Tailscale-Netz, ohne Cloud und ohne Account.

> **v0.3.0 · Protokoll v2** – Power, Timer und Wake-on-LAN sind implementiert. Der Praxistest mit Windows und Android steht noch aus.

> **Lokale Vorschau · Protokoll v3** – App und Receiver gemeinsam aktualisieren. Die Downloads von v0.3.0 enthalten diese Änderungen noch nicht. Nach erfolgreicher Kopplung zeigt der Receiver eine neue PIN für das nächste Gerät.

## So funktioniert's

1. Auf dem **PC** läuft der *Receiver* und zeigt beim Start einen 6-stelligen **PIN**.
2. In der **Handy-App** wählst du den gefundenen PC aus und gibst den PIN ein.
3. Fertig. Das Handy merkt sich die Kopplung, der PIN wird nur beim ersten Mal gebraucht.

## Download

Fertige Dateien gibt es unter **[Releases](https://github.com/OpenKebabBrot/open-remote/releases/latest)**:

| Gerät | Datei |
|---|---|
| Windows-PC | `open-remote-receiver-windows.exe` |
| Linux-PC (x86_64) | `open-remote-receiver-linux-x86_64` |
| Android-Handy | `open-remote-android.apk` |
| iPhone | vorerst keine Datei, folgt später |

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
iOS ist vorerst ausgesetzt und folgt später.

## Verbinden

1. Receiver am PC starten, PC und Handy ins **selbe WLAN** bringen.
2. In der App den PC in der Liste antippen und beim ersten Mal den **PIN** eingeben. Danach verbindet sich die App von selbst.
3. Wird der PC nicht gefunden (z. B. über **Tailscale** oder bei aktivem VPN): **IP-Adresse manuell eingeben**.

Die Verbindung ist unverschlüsselt: nur in vertrauenswürdigen Netzen nutzen. Für Power und Timer beide Geräte auf v0.3.0 aktualisieren, ältere Versionen passen nicht dazu.

## Probleme?

| Problem | Lösung |
|---|---|
| App verbindet nicht | Gleiches Netz? Läuft der Receiver noch? Port 7878 in der Firewall frei? |
| PIN falsch | Der PIN ändert sich bei jedem Neustart und ab Protokoll v3 auch nach jeder erfolgreichen Kopplung, neuen PIN vom PC ablesen. |
| Linux: „braucht eine X11-Sitzung“ | Mit Xorg statt Wayland anmelden (siehe oben). |
| iPhone: App startet nicht mehr | 7 Tage abgelaufen, mit Sideloadly/AltStore neu signieren. |

## Sicherheit

- Kein Server im Internet: Handy und PC sprechen direkt miteinander.
- Die App prüft die Identität des PCs nicht kryptografisch. Beim Koppeln gehen PIN und Token im Klartext über das Netz. Keine Passwörter über die Fernsteuerung eingeben.
- Die Verbindung ist **nicht verschlüsselt** (`ws://`). Nur in vertrauenswürdigen Netzen oder über Tailscale (dort ist die Verbindung verschlüsselt) nutzen.

## Selbst bauen

- PC-Receiver (Rust): siehe [`receiver/README.md`](receiver/README.md)
- Handy-App (Flutter): siehe [`app/README.md`](app/README.md)
- Protokoll: [`protocol.md`](protocol.md)

## Power und Timer

Unter **Power & Timer** eine Aktion auswählen und bestätigen. Der PC verwaltet genau einen Timer (1–1440 Minuten). Ein neuer ersetzt den bisherigen. Auch wenn das Handy die Verbindung verliert, läuft der Timer weiter. Zum Abbrechen erneut verbinden und **Abbrechen** wählen.

Für Wake-on-LAN übernimmt die App die vom PC gemeldete MAC-Adresse. Nur fehlende oder falsche Adressen manuell ergänzen. Die Funktion in BIOS und Netzwerkadapter aktivieren. Am zuverlässigsten funktioniert das mit einem per LAN-Kabel angeschlossenen PC im selben Netz.

## Roadmap

Die v3-Vorschau enthält Zwei-Finger-Scrollen, Drag-and-drop, Live-Tastatur mit Kürzeln sowie eine Präsentationsansicht mit Folientasten, Zeiger und Timer. Die Hardwareabnahme steht aus. Siehe [Roadmap](ROADMAP.md).

## Neue Version veröffentlichen (Maintainer)

Ein neuer Versions-Tag startet den Release-Workflow für Android, Windows und Linux. Die Versionsnummer der Apps kommt aus dem Tag (`v0.1.1` → `0.1.1`), die Build-Nummer steigt automatisch. Android-Releases brauchen die Repo-Secrets `ANDROID_KEYSTORE_BASE64` und `ANDROID_KEYSTORE_PASSWORD`, sonst bricht der Build ab.

## Lizenz

MIT, siehe [`LICENSE`](LICENSE).
