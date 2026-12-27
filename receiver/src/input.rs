use enigo::{Axis, Button, Coordinate, Direction, Enigo, Key, Keyboard, Mouse, Settings};
use std::process::Command;

pub struct InputController {
    enigo: Enigo,
}

impl InputController {
    pub fn new() -> Result<Self, String> {
        let enigo = Enigo::new(&Settings::default()).map_err(|e| format!("enigo init: {e}"))?;
        Ok(Self { enigo })
    }

    pub fn mouse_move(&mut self, dx: i32, dy: i32) {
        let _ = self.enigo.move_mouse(dx, dy, Coordinate::Rel);
    }

    pub fn mouse_click(&mut self, button: &str) {
        match button {
            "left" => {
                let _ = self.enigo.button(Button::Left, Direction::Click);
            }
            "right" => {
                let _ = self.enigo.button(Button::Right, Direction::Click);
            }
            "middle" => {
                let _ = self.enigo.button(Button::Middle, Direction::Click);
            }
            "double_left" => {
                let _ = self.enigo.button(Button::Left, Direction::Click);
                let _ = self.enigo.button(Button::Left, Direction::Click);
            }
            _ => {}
        }
    }

    pub fn mouse_scroll(&mut self, dx: i32, dy: i32) {
        if dy != 0 {
            let _ = self.enigo.scroll(dy, Axis::Vertical);
        }
        if dx != 0 {
            let _ = self.enigo.scroll(dx, Axis::Horizontal);
        }
    }

    pub fn text(&mut self, value: &str) {
        let _ = self.enigo.text(value);
    }

    pub fn drag(&mut self, down: bool) -> bool {
        self.enigo
            .button(
                Button::Left,
                if down {
                    Direction::Press
                } else {
                    Direction::Release
                },
            )
            .is_ok()
    }

    pub fn key(&mut self, code: &str, modifiers: &[String]) {
        let Some((key, mods)) = Self::chord(code, modifiers) else {
            return;
        };
        let mut pressed = Vec::new();
        for m in &mods {
            if self.enigo.key(*m, Direction::Press).is_err() {
                break;
            }
            pressed.push(*m);
        }
        if pressed.len() == mods.len() {
            let _ = self.enigo.key(key, Direction::Click);
        }
        for m in pressed.into_iter().rev() {
            let _ = self.enigo.key(m, Direction::Release);
        }
    }

    fn chord(code: &str, modifiers: &[String]) -> Option<(Key, Vec<Key>)> {
        if modifiers.len() > 4 {
            return None;
        }
        let mut mods = Vec::new();
        for name in modifiers {
            let m = match name.as_str() {
                "ctrl" => Key::Control,
                "alt" => Key::Alt,
                "shift" => Key::Shift,
                "win" => Key::Meta,
                _ => return None,
            };
            if mods.contains(&m) {
                return None;
            }
            mods.push(m);
        }
        let key = match code {
            "enter" => Some(Key::Return),
            "backspace" => Some(Key::Backspace),
            "tab" => Some(Key::Tab),
            "escape" => Some(Key::Escape),
            "space" => Some(Key::Space),
            "up" => Some(Key::UpArrow),
            "down" => Some(Key::DownArrow),
            "left" => Some(Key::LeftArrow),
            "right" => Some(Key::RightArrow),
            "volume_up" => Some(Key::VolumeUp),
            "volume_down" => Some(Key::VolumeDown),
            "volume_mute" => Some(Key::VolumeMute),
            "media_play_pause" => Some(Key::MediaPlayPause),
            "media_next" => Some(Key::MediaNextTrack),
            "media_prev" => Some(Key::MediaPrevTrack),
            "delete" => Some(Key::Delete),
            "home" => Some(Key::Home),
            "end" => Some(Key::End),
            "page_up" => Some(Key::PageUp),
            "page_down" => Some(Key::PageDown),
            "f1" => Some(Key::F1),
            "f2" => Some(Key::F2),
            "f3" => Some(Key::F3),
            "f4" => Some(Key::F4),
            "f5" => Some(Key::F5),
            "f6" => Some(Key::F6),
            "f7" => Some(Key::F7),
            "f8" => Some(Key::F8),
            "f9" => Some(Key::F9),
            "f10" => Some(Key::F10),
            "f11" => Some(Key::F11),
            "f12" => Some(Key::F12),
            _ => match code.as_bytes() {
                [c @ (b'a'..=b'z' | b'0'..=b'9')] => Some(Key::Unicode(*c as char)),
                _ => None,
            },
        };
        Some((key?, mods))
    }

    pub fn action(&mut self, name: &str) -> Result<(), String> {
        if name == "lock_screen" {
            #[cfg(target_os = "windows")]
            return Command::new("rundll32.exe")
                .args(["user32.dll,LockWorkStation"])
                .spawn()
                .map(|_| ())
                .map_err(|e| format!("Sperren fehlgeschlagen: {e}"));

            #[cfg(target_os = "linux")]
            return Command::new("loginctl")
                .arg("lock-session")
                .spawn()
                .map(|_| ())
                .map_err(|e| format!("Sperren fehlgeschlagen: {e}"));

            #[cfg(target_os = "macos")]
            return Command::new("pmset")
                .args(["displaysleepnow"])
                .spawn()
                .map(|_| ())
                .map_err(|e| format!("Sperren fehlgeschlagen: {e}"));
        }
        Err("Unbekannte Aktion".into())
    }
}

#[cfg(test)]
mod tests {
    use super::*;
    #[test]
    fn presentation_and_shortcuts() {
        assert_eq!(
            InputController::chord("f5", &["shift".into()]),
            Some((Key::F5, vec![Key::Shift]))
        );
        assert_eq!(
            InputController::chord("c", &["ctrl".into()]),
            Some((Key::Unicode('c'), vec![Key::Control]))
        );
        for code in ["page_up", "page_down", "b", "w", "f12", "escape"] {
            assert!(InputController::chord(code, &[]).is_some());
        }
    }
    #[test]
    fn reject_invalid_chords() {
        for code in ["", "f13", "ab"] {
            assert!(InputController::chord(code, &[]).is_none());
        }
        for mods in [vec!["other".into()], vec!["ctrl".into(), "ctrl".into()]] {
            assert!(InputController::chord("c", &mods).is_none());
        }
    }
}
