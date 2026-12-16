# open-remote Protokoll (v1)

## 1. Discovery
- **LAN (mDNS):** Service-Typ `_openremote._tcp.local.`, Port `7878` (Standard).
  - TXT-Records: `v=1`, `host=<hostname>`, `os=<windows|linux|macos>`.
- **Tailscale / Manuell:** Direkte Eingabe von `<ip>:7878` (z. B. `100.100.215.20:7878`).

## 2. Transport & Pairing
- **Endpunkt:** `ws://<host>:7878/ws`
- **Format:** JSON-Nachrichten (UTF-8 Text-Frames).
- **Authentifizierung:**
  1. Client sendet als erste Nachricht `pair` (mit dem 6-stelligen PIN vom PC) oder `auth` (mit gespeichertem Token).
  2. Server antwortet mit `auth_ok` (inkl. `token` zum Speichern am Handy) oder `auth_err`.
  3. Alle weiteren Kommandos werden erst nach erfolgreichem `auth_ok` ausgeführt.

## 3. Nachrichten (Client → Server)

### Pairing / Auth
```json
{ "type": "pair", "pin": "123456", "device_name": "Pixel 9 Pro" }
{ "type": "auth", "token": "<hex-token>" }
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
{ "type": "auth_ok", "token": "<hex-token>", "host": "cedrikpc" }
{ "type": "auth_err", "reason": "invalid_pin" }
{ "type": "pong" }
```
