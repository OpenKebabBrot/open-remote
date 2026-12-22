# open-remote Protokoll (v1)

## 1. Discovery
- **LAN (mDNS):** Service-Typ `_openremote._tcp.local.`, Port `7878` (Standard).
  - TXT-Records: `v=1`, `host=<hostname>`, `os=<windows|linux|macos>`.
- **Tailscale / Manuell:** Direkte Eingabe von `<ip>:7878` (z. B. `100.100.215.20:7878`).

## 2. Transport & Pairing
- **Endpunkt:** `ws://<host>:7878/ws`
- **Format:** JSON-Nachrichten (UTF-8 Text-Frames).
- **Authentifizierung:**
  1. Server sendet nach dem Verbinden `hello` mit einer zufälligen `nonce`.
  2. Client antwortet mit `pair` (6-stellige PIN vom PC) oder `auth` mit `proof` = hex(HMAC-SHA256(Token, nonce)).
  3. Server antwortet mit `auth_ok` (nur beim Pairing mit `token` zum Speichern) oder `auth_err`.
  4. Alle weiteren Kommandos werden erst nach `auth_ok` ausgeführt.

Die Verbindung ist unverschlüsselt (ws): nur in vertrauenswürdigen Netzen nutzen.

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
Unterstützte `code`-Werte (v1): `"enter"`, `"backspace"`, `"tab"`, `"escape"`, `"space"`, `"up"`, `"down"`, `"left"`, `"right"`, `"volume_up"`, `"volume_down"`, `"volume_mute"`, `"media_play_pause"`, `"media_next"`, `"media_prev"`.

### Quick-Actions
```json
{ "type": "action", "name": "lock_screen" }
```
Unterstützte `name`-Werte (v1): `"lock_screen"`.

## 4. Nachrichten (Server → Client)
```json
{ "type": "hello", "nonce": "<hex>" }
{ "type": "auth_ok", "token": "<hex-token>", "host": "cedrikpc" }
{ "type": "auth_err", "reason": "invalid_pin" }  // auch: invalid_token, locked (5 falsche PINs = 60 s Sperre)
{ "type": "pong" }
```
