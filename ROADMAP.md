# open-remote – Roadmap

Stand: 2026-12-27, nach v0.3.0. Vorlage: Monect PC Remote. Ziel: die nützlichen Funktionen übernehmen – **lokal, ohne Konto, ohne Cloud, ohne Werbung, ohne Abo**.

Aufwand: **S** = kleine Änderung, **M** = mehrere Dateien in App und Receiver, **L** = eigenes Teilprojekt. Die Reihenfolge ist ein Vorschlag.

## Lokale Vorschau (Protokoll v3, nicht veröffentlicht)

Phase 2 und 3.1–3.6 sind implementiert. App und Receiver gemeinsam testen. Offen: Android-/Windows-Praxistest inklusive Power, Gesten, Lautstärketasten und PowerPoint. Foliennummer und Notizen (3.7) später. Die PIN wechselt nach erfolgreicher Kopplung; TLS und kryptografische PC-Identität fehlen weiterhin.

## Letztes Release (v0.3.0)

| Bereich | Vorhanden |
|---|---|
| Verbindung | mDNS-Suche im WLAN, PIN-Kopplung (dauerhaft, HMAC), Auto-Connect, manuelle IP (auch Tailscale) |
| Maus | Bewegen, Tippen = links, Doppeltipp, Halten = rechts, Tasten Links/Rechts |
| Tastatur | Text senden, Enter, Backspace |
| Power | Herunterfahren, Neustart, Standby, Ruhezustand, Abmelden, PC-Timer und Wake-on-LAN |
| Sonstiges | Lautstärke, Stumm, Play/Pause, PC sperren |
| Im Protokoll, aber ohne Knopf in der App | Scrollen, Mittelklick, Pfeiltasten, Esc, Tab, Titel vor/zurück |
| Plattformen | Android; Receiver für Windows und Linux (X11/XWayland). iOS ausgesetzt |

Nur v0.2.0 von Cedrik auf echten Geräten ausprobiert (2026-12-22): „funktioniert alles soweit“, Maus bestätigt.

## Prioritäten von Cedrik
1. Windows + Android prüfen: Timer starten, neu verbinden, ersetzen und abbrechen. Nach dem Speichern offener Arbeit Power-Aktionen und Wake-on-LAN testen. Erst danach die Vorschau zur Veröffentlichung freigeben.
2. Maus, Maustasten, Tastatur richtig gut (die Basis läuft bereits).
3. Eigener Punkt für **PowerPoint**.
4. Weitere sinnvolle Funktionen aus der anderen App.

---

## Phase 1 – Power, zuerst PC ausschalten (v0.3)

| # | Funktion | Windows | Linux | Aufwand |
|---|---|---|---|---|
| 1.1 | Herunterfahren | `shutdown /s /t 0` | `systemctl poweroff` | S |
| 1.2 | Neustart | `shutdown /r /t 0` | `systemctl reboot` | S |
| 1.3 | Energie sparen / Ruhezustand | System-API bzw. `shutdown /h` | `systemctl suspend` / `hibernate` | S–M |
| 1.4 | Abmelden | `shutdown /l` | je nach Desktop (`loginctl`) | S–M |
| 1.5 | Timer („in 30 Minuten aus“) mit Abbrechen | Receiver-seitig | Receiver-seitig | M |
| 1.6 | **Einschalten per Wake-on-LAN** | App übernimmt die MAC-Adresse beim Verbinden, sofern gemeldet (manuell änderbar) und sendet ein Magic Packet | gleich | M |

Regeln: Jede Aktion braucht eine **Rückfrage in der App**. Der Receiver nimmt nur feste Aktionsnamen an, niemals freie Befehle. Zu 1.6: Muss im BIOS und am Netzwerkadapter aktiviert sein, funktioniert zuverlässig meist nur per LAN-Kabel und nicht aus jedem Ruhe-/Aus-Zustand.

**Fertig, wenn:** Ausschalten, Neustart und Standby auf Windows und Linux getestet sind und Wake-on-LAN an Cedriks PC geprüft ist.
*(Stand 2026-12-23: 1.1–1.6 + Protokollversion v2 im Code umgesetzt; Fokus laut Cedrik vorerst auf Windows + Android, andere OS später. Hardwaretest am Windows-PC + Android steht noch aus.)*

## Phase 2 – Maus und Tastatur vollständig (v0.4)

| # | Funktion | Details | Aufwand |
|---|---|---|---|
| 2.1 | Scrollen | Zwei-Finger-Wischen und/oder Scrollleiste am Rand; vertikal und horizontal. Protokoll `mouse_scroll` existiert. | S |
| 2.2 | Gesten | Zwei-Finger-Tipp = Rechtsklick, Tippen-und-Ziehen für Drag & Drop (neu: `mouse_down`/`mouse_up`), Mittelklick | M |
| 2.3 | Zeigergefühl | Einstellbare Geschwindigkeit, Beschleunigung, Nachkommareste sammeln statt runden (kleine Bewegungen gehen sonst verloren), Scrollrichtung | S |
| 2.4 | Live-Tastatur | Jeder Tastendruck geht sofort an den PC, statt Text erst abzuschicken; Umlaute und Emoji testen | M |
| 2.5 | Sondertasten | Esc, Tab, Pfeile, Entf, Pos1/Ende, Bild auf/ab, F1–F12 | S |
| 2.6 | Kombinationen | Strg, Alt, Shift, Win als Haltetasten; Schnellknöpfe Kopieren, Einfügen, Rückgängig, Alt+Tab, Win+D | M |
| 2.7 | Komfort | Bildschirm bleibt an, Vibration beim Klick, Querformat, Lautstärketasten des Handys steuern den PC | S |

**Fertig, wenn:** Man einen Ordner öffnen, eine Datei ziehen, durch eine Webseite scrollen und einen Text mit Umlauten und Strg+C/V schreiben kann – ohne die PC-Tastatur anzufassen.

## Phase 3 – PowerPoint / Präsentation (v0.5)

| # | Funktion | Details | Aufwand |
|---|---|---|---|
| 3.1 | Eigener Reiter mit großen Knöpfen | Weiter / Zurück | S |
| 3.2 | Start und Ende | F5, Shift+F5, Esc | S |
| 3.3 | Schwarzer / weißer Bildschirm | B / W | S |
| 3.4 | Lautstärketasten = Weiter/Zurück | Blind bedienbar | S |
| 3.5 | Vortragstimer | Laufzeit, Vibration bei Zielzeit | S |
| 3.6 | Zeiger | Touchpad-Fläche; Laserpointer (Strg+L) und Stift (Strg+P) | S–M |
| 3.7 | Später: Foliennummer und Notizen aufs Handy | Braucht Zugriff auf PowerPoint selbst (nur Windows) | L |

Tastenkürzel gelten für PowerPoint; bei LibreOffice Impress und Google Slides einzeln prüfen.

## Phase 4 – Media, Browser und Bedienung (v0.6)
- Media-Reiter: Play/Pause, vor/zurück, Spulen, Vollbild, Lautstärke (S)
- Browser-Reiter: Zurück/Vor, Neuer Tab, Tab schließen, Tabs wechseln, Adresszeile, Zoom (S)
- **Oberfläche durch den Agenten `designer`**: Reiter Maus / Tastatur / Power / Präsentation / Media (M). Von Cedrik auf später gelegt; spätestens hier sinnvoll, weil die Reiter dazukommen.
- Mehrere gespeicherte PCs verwalten, umbenennen, entkoppeln (S)

## Phase 5 – Receiver alltagstauglich (v0.7)
- Autostart mit dem PC (M)
- Tray-Symbol mit kleinem Fenster statt Konsole, PIN anzeigen, Geräte entkoppeln (M)
- QR-Code zum Koppeln (M)
- Installer für Windows; Paket/AppImage für Linux (M)
- **Wayland** (KDE Plasma) ohne X11: Eingaben über Desktop-Portal (L)
- Hinweis „Update verfügbar“ (S)

## Phase 6 – Sicherheit (vor Zwischenablage, Dateien und Bild)
- Verschlüsselte Verbindung (TLS mit beim Koppeln gemerktem Zertifikat) (M–L). Heute ist `ws` Klartext: Getippter Text, auch Passwörter, ist im Netz mitlesbar.
- PIN-Sperre pro Gerät statt global (heute kann ein fremdes Gerät die Kopplung für alle blockieren) (S)
- Geräteliste mit Namen und Widerruf (S)
- Rechte pro Gerät (z. B. Power oder Dateien abschalten) (M)

## Phase 7 – Größere Funktionen
| Funktion | Details | Aufwand |
|---|---|---|
| Zwischenablage | Handy ↔ PC, bewusst per Knopf | M |
| Dateien | Senden und Empfangen, ohne Größenlimit (Monect frei: 10 MB) | M–L |
| Task-Manager | CPU/RAM/Laufwerke anzeigen, Programme beenden | M |
| App-Starter | Fest am PC eingerichtete Programme/Befehle starten | M |
| Gyro-Maus | Zeiger durch Neigen (auch als Laserpointer) | M |
| Eigene Layouts und Makros | Eigene Knöpfe mit Tastenfolgen | L |
| **Handy als Webcam** (von Cedrik gewünscht) | Kamerabild des Handys erscheint am PC als Kamera für Calls/Streaming; Front-/Rückkamera wählbar. Linux: `v4l2loopback` (Kernelmodul); Windows: virtuelle Kamera (Windows 11 bringt eine API mit, Windows 10 braucht einen Treiber). Erst nach Phase 6, damit das Bild verschlüsselt übertragen wird. Mikrofon ist nicht enthalten | L |
| Gamepad | Virtueller Xbox-Controller; Windows braucht einen Treiber, Linux `uinput` | L |
| Bildschirm aufs Handy | Live-Bild mit Touch-Steuerung (ursprünglich „Phase 2“ des Konzepts) | L |

## Querschnitt (bei jedem Release)
- App und Receiver können auseinanderlaufen (v0.2.0 passt nicht zu älteren): Protokollversion im `hello` mitschicken und in der App „Bitte Receiver aktualisieren“ anzeigen (S, am besten mit Phase 1)
- Testen: Auto-Connect nach Receiver-Neustart und nach IP-Wechsel
- Grenzen der PC-Suche: nur im selben WLAN (Tailscale: manuelle IP); VPN am Handy kann stören; Windows-Firewall für private Netze erlauben
- Per IP gekoppelten PC mit dem später gefundenen Namen zusammenführen (S)

## Später / offen
- **iOS** wieder aktivieren (`if: false` in `.github/workflows/build.yml` entfernen, Job in `release` eintragen; unsignierte IPA, kein freier Mac-Runner am 2026-12-22)

## Nicht geplant (Vorschlag, Cedrik kann ändern)
Monect-Konto und Internet-Relay (Tailscale reicht), Werbung/Abo, Layout-Store, KI-Assistent, Handy als Mikrofon, Projektor Handy→PC, virtuelle Monitore, Bluetooth/USB-Verbindung.

## Was wir besser machen wollen
Nutzer bemängeln bei Monect vor allem Verbindungsabbrüche, Werbung und das Abo, außerdem eine schwächere iOS-Version. Für uns heißt das: **Verbindungsstabilität geht vor neuen Funktionen.**

Quellen zum Vergleich: [monect.com/pc-remote](https://www.monect.com/pc-remote/) · [Free/Premium](https://www.monect.com/subscription/) · [Google Play](https://play.google.com/store/apps/details?id=com.monect.portable) · [App Store](https://apps.apple.com/us/app/pc-remote/id919061355) · [Unified Remote](https://www.unifiedremote.com/features) · [KDE Connect](https://github.com/KDE/kdeconnect-kde)
