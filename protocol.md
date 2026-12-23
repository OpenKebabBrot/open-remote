# open-remote Protokoll (v2)

## 1. Discovery
- **LAN (mDNS):** Service-Typ `_openremote._tcp.local.`, Port `7878` (Standard).
  - TXT-Records: `v=2`, `host=<hostname>`, `os=<windows|linux|macos>`.
- **Tailscale / Manuell:** Direkte Eingabe von `<ip>:7878` (z. B. `100.100.215.20:7878`).

## 2. Transport & Pairing
- **Endpunkt:** `ws://<host>:7878/ws`
- **Format:** JSON-Nachrichten (UTF-8 Text-Frames).
- **Authentifizierung:**
  1. Server sendet nach dem Verbinden `hello` mit Protokollversion `version` (`2`) und einer zufälligen `nonce`.
     - Fehlt `version` oder ist sie kleiner als erwartet, warnt die App („Bitte Receiver aktualisieren“); ist sie größer, warnt die App („Bitte App aktualisieren“).
  2. Client antwortet mit `pair` (6-stellige PIN vom PC) oder `auth` mit `proof` = hex(HMAC-SHA256(Token, nonce)).
  3. Server antwortet mit `auth_ok` (bei Pairing inkl. `token`; optional `mac` für Wake-on-LAN) oder `auth_err`.
  4. Direkt nach `auth_ok` sendet der Server den aktuellen `power_timer_state`.
  5. Alle weiteren Kommandos werden erst nach `auth_ok` ausgeführt.

Die Verbindung ist unverschlüsselt (`ws`): nur in vertrauenswürdigen Netzen nutzen.

## 3. Nachrichten (Client → Server)

### Pairing / Auth
```json
{ "type": "pair", "pin": "123456", "device_name": "Pixel 9 Pro" }
{ "type": "auth", "proof": "<hex-hmac>" }
```

### Maus / Touchpad
```json
{ "type": "mouse_move", "dx": 12, "dy": -4 }
{ "type": "mouse_click", "button": "left" }
{ "type": "mouse_scroll", "dx": 0, "dy": -3 }
```
`button`: `"left"` | `"right"` | `"middle"` | `"double_left"`

### Tastatur
```json
{ "type": "text", "value": "Hallo Welt" }
{ "type": "key", "code": "enter" }
```
Unterstützte `code`-Werte: `"enter"`, `"backspace"`, `"tab"`, `"escape"`, `"space"`, `"up"`, `"down"`, `"left"`, `"right"`, `"volume_up"`, `"volume_down"`, `"volume_mute"`, `"media_play_pause"`, `"media_next"`, `"media_prev"`.

### Quick- & Power-Actions (feste Allowlist, nie freie Befehle)
```json
{ "type": "action", "name": "shutdown" }
```
Unterstützte `name`-Werte:
- `"lock_screen"` – Bildschirm sperren
- `"shutdown"` – Herunterfahren
- `"restart"` – Neustart
- `"sleep"` – Energie sparen / Standby
- `"hibernate"` – Ruhezustand
- `"logoff"` – Abmelden

### Power-Timer (Receiver-seitig)
```json
{ "type": "power_timer", "action": "shutdown", "seconds": 1800 }
{ "type": "power_timer_cancel" }
```
- `action`: `"shutdown"` | `"restart"` | `"sleep"` | `"hibernate"` | `"logoff"`
- `seconds`: `1..=86400` (max. 24 Stunden). Ein neuer Timer ersetzt den laufenden. Eine sofortige Power-Aktion hebt einen laufenden Timer auf.

## 4. Nachrichten (Server → Client)
```json
{ "type": "hello", "version": 2, "nonce": "<hex>" }
{ "type": "auth_ok", "token": "<hex-token>", "host": "cedrikpc", "mac": "AA:BB:CC:DD:EE:FF" }
{ "type": "auth_err", "reason": "invalid_pin" }  // auch: invalid_token, locked (5 falsche PINs = 60 s Sperre), unauthorized
{ "type": "action_ok", "name": "shutdown" }
{ "type": "action_err", "name": "hibernate", "reason": "..." }
{ "type": "power_timer_state", "active": true, "action": "shutdown", "remaining_seconds": 1795 }
{ "type": "power_timer_state", "active": false }
{ "type": "pong" }
```

## 5. Wake-on-LAN (App → LAN)
- Die App speichert die in `auth_ok` gemeldete `mac` pro PC (auch manuell pflegbar).
- Zum Einschalten sendet die App ein Standard-Magic-Packet (102 Bytes: `6 × 0xFF` + `16 × MAC`) per UDP an Port `9` an `255.255.255.255` (und bei bekannter privater LAN-IPv4 zusätzlich an `<a.b.c>.255`).
