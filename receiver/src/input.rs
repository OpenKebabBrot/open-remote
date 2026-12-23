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

    pub fn key(&mut self, code: &str) {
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
            _ => None,
        };
        if let Some(k) = key {
            let _ = self.enigo.key(k, Direction::Click);
        }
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
