use std::{
    process::Command,
    sync::{Arc, Mutex},
    time::{Duration, Instant},
};
use tokio::{sync::broadcast, task::JoinHandle};
use tracing::{info, warn};

use crate::protocol::ServerMessage;

pub const MAX_TIMER_SECONDS: u64 = 24 * 60 * 60;

#[derive(Debug, Clone, Copy, PartialEq, Eq)]
pub enum PowerAction {
    Shutdown,
    Restart,
    Sleep,
    Hibernate,
    Logoff,
}

impl PowerAction {
    pub fn parse(name: &str) -> Option<Self> {
        match name {
            "shutdown" => Some(Self::Shutdown),
            "restart" => Some(Self::Restart),
            "sleep" => Some(Self::Sleep),
            "hibernate" => Some(Self::Hibernate),
            "logoff" => Some(Self::Logoff),
            _ => None,
        }
    }

    pub fn as_str(self) -> &'static str {
        match self {
            Self::Shutdown => "shutdown",
            Self::Restart => "restart",
            Self::Sleep => "sleep",
            Self::Hibernate => "hibernate",
            Self::Logoff => "logoff",
        }
    }

    /// Führt eine feste Power-Aktion aus. Nie freie Befehle annehmen.
    pub fn execute(self) -> Result<(), String> {
        info!("Power-Aktion wird ausgeführt: {}", self.as_str());
        #[cfg(target_os = "windows")]
        {
            match self {
                Self::Shutdown => run_cmd("shutdown", &["/s", "/t", "0"]),
                Self::Restart => run_cmd("shutdown", &["/r", "/t", "0"]),
                Self::Sleep => windows_sleep(),
                Self::Hibernate => run_cmd("shutdown", &["/h"]),
                Self::Logoff => run_cmd("shutdown", &["/l"]),
            }
        }

        #[cfg(target_os = "linux")]
        {
            match self {
                Self::Shutdown => run_cmd("systemctl", &["poweroff"]),
                Self::Restart => run_cmd("systemctl", &["reboot"]),
                Self::Sleep => run_cmd("systemctl", &["suspend"]),
                Self::Hibernate => run_cmd("systemctl", &["hibernate"]),
                Self::Logoff => {
                    let sid = std::env::var("XDG_SESSION_ID")
                        .ok()
                        .filter(|s| !s.trim().is_empty())
                        .unwrap_or_else(|| "self".into());
                    run_cmd("loginctl", &["terminate-session", &sid])
                }
            }
        }

        #[cfg(not(any(target_os = "windows", target_os = "linux")))]
        {
            Err("Power-Aktionen werden auf diesem Betriebssystem noch nicht unterstützt".into())
        }
    }
}

#[cfg(any(target_os = "windows", target_os = "linux"))]
fn run_cmd(program: &str, args: &[&str]) -> Result<(), String> {
    let mut cmd = Command::new(program);
    cmd.args(args);
    #[cfg(target_os = "windows")]
    {
        use std::os::windows::process::CommandExt;
        const CREATE_NO_WINDOW: u32 = 0x0800_0000;
        cmd.creation_flags(CREATE_NO_WINDOW);
    }
    let out = cmd
        .output()
        .map_err(|e| format!("{program} konnte nicht gestartet werden: {e}"))?;
    if out.status.success() {
        Ok(())
    } else {
        let stderr = String::from_utf8_lossy(&out.stderr).trim().to_string();
        let detail = if stderr.is_empty() {
            format!("Exit-Code {:?}", out.status.code())
        } else {
            stderr
        };
        Err(format!("{program} fehlgeschlagen ({detail})"))
    }
}

#[cfg(target_os = "windows")]
fn windows_sleep() -> Result<(), String> {
    // Direkter Win32-Aufruf statt rundll32 (rundll32 triggert sonst oft Ruhezustand).
    // shortcut: aktiviert SeShutdownPrivilege nicht explizit; auf Standard-Windows-Desktops erlaubt, bei restriktiven Richtlinien ggf. nachrüsten.
    #[link(name = "powrprof")]
    extern "system" {
        fn SetSuspendState(hibernate: u8, force: u8, disable_wake_events: u8) -> u8;
    }
    let ok = unsafe { SetSuspendState(0, 0, 0) };
    if ok != 0 {
        Ok(())
    } else {
        let err = std::io::Error::last_os_error();
        Err(format!("Windows-Standby (SetSuspendState) fehlgeschlagen: {err}"))
    }
}

struct ActiveTimer {
    id: u64,
    action: PowerAction,
    deadline: Instant,
    handle: JoinHandle<()>,
}

/// Receiver-seitiger Power-Timer: überlebt Verbindungsabbrüche und lässt sich abbrechen.
#[derive(Default)]
pub struct PowerTimer {
    next_id: u64,
    active: Option<ActiveTimer>,
}

impl PowerTimer {
    pub fn state(&self) -> ServerMessage {
        match &self.active {
            Some(t) => {
                let rem = t.deadline.saturating_duration_since(Instant::now());
                let remaining = rem.as_secs() + u64::from(rem.subsec_nanos() > 0);
                ServerMessage::PowerTimerState {
                    active: true,
                    action: Some(t.action.as_str().to_string()),
                    remaining_seconds: Some(remaining),
                }
            }
            None => ServerMessage::PowerTimerState {
                active: false,
                action: None,
                remaining_seconds: None,
            },
        }
    }

    /// Bricht einen laufenden Timer ab und sendet den neuen Zustand atomar unter dem Lock.
    pub fn cancel_and_broadcast(
        slot: &Arc<Mutex<Self>>,
        events: &broadcast::Sender<ServerMessage>,
        always_broadcast: bool,
    ) -> (bool, ServerMessage) {
        let mut guard = slot.lock().unwrap();
        let had_active = if let Some(prev) = guard.active.take() {
            prev.handle.abort();
            info!("Power-Timer abgebrochen ({})", prev.action.as_str());
            true
        } else {
            false
        };
        let state = guard.state();
        if had_active || always_broadcast {
            let _ = events.send(state.clone());
        }
        (had_active, state)
    }

    pub fn schedule<F>(
        slot: &Arc<Mutex<Self>>,
        action: PowerAction,
        seconds: u64,
        events: broadcast::Sender<ServerMessage>,
        executor: F,
    ) -> Result<ServerMessage, String>
    where
        F: FnOnce(PowerAction) -> Result<(), String> + Send + 'static,
    {
        if seconds == 0 || seconds > MAX_TIMER_SECONDS {
            return Err(format!(
                "Timer muss zwischen 1 und {MAX_TIMER_SECONDS} Sekunden liegen"
            ));
        }

        let mut guard = slot.lock().unwrap();
        if let Some(prev) = guard.active.take() {
            prev.handle.abort();
        }
        guard.next_id += 1;
        let id = guard.next_id;
        let deadline = Instant::now() + Duration::from_secs(seconds);

        let slot_bg = Arc::clone(slot);
        let events_bg = events.clone();
        let handle = tokio::spawn(async move {
            tokio::time::sleep(Duration::from_secs(seconds)).await;
            let should_run = {
                let mut g = slot_bg.lock().unwrap();
                if g.active.as_ref().is_some_and(|t| t.id == id) {
                    g.active = None;
                    // Broadcast innerhalb des Locks garantiert strikte Reihenfolge zu neuen Timern.
                    let _ = events_bg.send(g.state());
                    true
                } else {
                    false
                }
            };
            if !should_run {
                return;
            }
            let res = tokio::task::spawn_blocking(move || executor(action)).await;
            match res {
                Ok(Ok(())) => {}
                Ok(Err(reason)) => {
                    warn!("Power-Timer-Aktion fehlgeschlagen: {reason}");
                    let _ = events_bg.send(ServerMessage::ActionErr {
                        name: action.as_str().to_string(),
                        reason,
                    });
                }
                Err(e) => warn!("Power-Timer-Task abgebrochen: {e}"),
            }
        });

        guard.active = Some(ActiveTimer {
            id,
            action,
            deadline,
            handle,
        });
        let state = guard.state();
        let _ = events.send(state.clone());
        info!("Power-Timer gesetzt: {} in {seconds}s", action.as_str());
        Ok(state)
    }
}

/// Normalisiert und prüft eine Unicast-MAC-Adresse (AA:BB:CC:DD:EE:FF).
pub fn parse_mac(raw: &str) -> Option<String> {
    let trimmed = raw.trim();
    let sep = if trimmed.contains(':') {
        ':'
    } else if trimmed.contains('-') {
        '-'
    } else {
        return None;
    };
    let parts: Vec<&str> = trimmed.split(sep).collect();
    if parts.len() != 6 {
        return None;
    }
    let mut bytes = [0u8; 6];
    for (i, part) in parts.iter().enumerate() {
        if part.len() != 2 || !part.bytes().all(|b| b.is_ascii_hexdigit()) {
            return None;
        }
        bytes[i] = u8::from_str_radix(part, 16).ok()?;
    }
    if bytes == [0; 6] || bytes == [0xFF; 6] || (bytes[0] & 1) != 0 {
        return None;
    }
    Some(format!(
        "{:02X}:{:02X}:{:02X}:{:02X}:{:02X}:{:02X}",
        bytes[0], bytes[1], bytes[2], bytes[3], bytes[4], bytes[5]
    ))
}

#[cfg(any(target_os = "windows", test))]
fn parse_getmac_csv(csv: &str) -> Option<String> {
    for line in csv.lines() {
        let cols: Vec<&str> = line
            .split(',')
            .map(|c| c.trim().trim_matches('"'))
            .collect();
        if cols.len() >= 2 && cols[1].to_ascii_lowercase().starts_with("\\device\\tcpip_") {
            if let Some(mac) = parse_mac(cols[0]) {
                return Some(mac);
            }
        }
    }
    None
}

/// Ermittelt die MAC-Adresse des aktiven physischen Netzwerkadapters (bevorzugt LAN).
pub fn detect_mac() -> Option<String> {
    #[cfg(target_os = "windows")]
    {
        use std::os::windows::process::CommandExt;
        const CREATE_NO_WINDOW: u32 = 0x0800_0000;

        let ps = Command::new("powershell")
            .args([
                "-NoProfile",
                "-NonInteractive",
                "-Command",
                "Get-NetAdapter -Physical | Where-Object { $_.Status -eq 'Up' -and $_.MacAddress } | Sort-Object { $_.MediaType -ne '802.3' }, @{Expression='LinkSpeed';Descending=$true}, InterfaceIndex | Select-Object -First 1 -ExpandProperty MacAddress",
            ])
            .creation_flags(CREATE_NO_WINDOW)
            .output()
            .ok();
        if let Some(out) = ps {
            if out.status.success() {
                if let Some(mac) = parse_mac(&String::from_utf8_lossy(&out.stdout)) {
                    return Some(mac);
                }
            }
        }

        let gm = Command::new("getmac")
            .args(["/fo", "csv", "/nh"])
            .creation_flags(CREATE_NO_WINDOW)
            .output()
            .ok()?;
        if gm.status.success() {
            return parse_getmac_csv(&String::from_utf8_lossy(&gm.stdout));
        }
        None
    }

    #[cfg(target_os = "linux")]
    {
        let mut best: Option<(u8, String)> = None;
        let entries = std::fs::read_dir("/sys/class/net").ok()?;
        for entry in entries.flatten() {
            if entry.file_name() == "lo" {
                continue;
            }
            let path = entry.path();
            if !path.join("device").exists() {
                continue;
            }
            let Ok(addr) = std::fs::read_to_string(path.join("address")) else {
                continue;
            };
            let Some(mac) = parse_mac(&addr) else {
                continue;
            };
            let up = std::fs::read_to_string(path.join("operstate"))
                .map(|s| s.trim() == "up")
                .unwrap_or(false);
            let wireless = path.join("wireless").exists();
            // Priorität: 0 = LAN up, 1 = WLAN up, 2 = LAN down, 3 = WLAN down
            let rank = (u8::from(!up) << 1) | u8::from(wireless);
            if best.as_ref().is_none_or(|(r, _)| rank < *r) {
                best = Some((rank, mac));
            }
        }
        best.map(|(_, mac)| mac)
    }

    #[cfg(not(any(target_os = "windows", target_os = "linux")))]
    {
        None
    }
}

#[cfg(test)]
mod tests {
    use super::*;
    use std::sync::atomic::{AtomicUsize, Ordering};

    #[test]
    fn power_action_allowlist() {
        for name in ["shutdown", "restart", "sleep", "hibernate", "logoff"] {
            assert_eq!(PowerAction::parse(name).map(PowerAction::as_str), Some(name));
        }
        for bad in ["", "lock_screen", "shutdown /s", "rm -rf /", "REBOOT"] {
            assert_eq!(PowerAction::parse(bad), None);
        }
    }

    #[test]
    fn parse_mac_valid_and_invalid() {
        assert_eq!(parse_mac("aa-bb-cc-dd-ee-ff"), Some("AA:BB:CC:DD:EE:FF".into()));
        assert_eq!(parse_mac(" 00:11:22:33:44:55\r\n"), Some("00:11:22:33:44:55".into()));
        assert_eq!(parse_mac("00:00:00:00:00:00"), None);
        assert_eq!(parse_mac("FF:FF:FF:FF:FF:FF"), None);
        assert_eq!(parse_mac("01:00:5E:00:00:01"), None); // Multicast
        assert_eq!(parse_mac("+2:22:33:44:55:66"), None); // Vorzeichen ablehnen
        assert_eq!(parse_mac("aa:bb:cc:dd:ee"), None);
        assert_eq!(parse_mac("zz:bb:cc:dd:ee:ff"), None);
        assert_eq!(parse_mac("aa:bb-cc:dd:ee:ff"), None);
    }

    #[test]
    fn parse_getmac_csv_picks_connected_adapter() {
        let sample = "\
\"00-11-22-33-44-55\",\"Medium getrennt\"\r\n\
\"AA-BB-CC-DD-EE-FF\",\"\\Device\\Tcpip_{1234-5678}\"\r\n";
        assert_eq!(parse_getmac_csv(sample), Some("AA:BB:CC:DD:EE:FF".into()));

        let disconnected = "\"00-11-22-33-44-55\",\"Media disconnected\"\r\n";
        assert_eq!(parse_getmac_csv(disconnected), None);
    }

    #[tokio::test]
    async fn power_timer_schedule_replace_and_cancel() {
        let slot = Arc::new(Mutex::new(PowerTimer::default()));
        let (tx, mut rx) = broadcast::channel(8);
        let ran = Arc::new(AtomicUsize::new(0));

        // Ungültige Dauer ablehnen.
        let r0 = Arc::clone(&ran);
        assert!(PowerTimer::schedule(&slot, PowerAction::Shutdown, 0, tx.clone(), move |_| {
            r0.fetch_add(1, Ordering::SeqCst);
            Ok(())
        })
        .is_err());

        // Timer setzen und sofort durch neuen ersetzen.
        let r1 = Arc::clone(&ran);
        let st = PowerTimer::schedule(&slot, PowerAction::Shutdown, 60, tx.clone(), move |_| {
            r1.fetch_add(1, Ordering::SeqCst);
            Ok(())
        })
        .unwrap();
        match st {
            ServerMessage::PowerTimerState {
                active: true,
                action: Some(a),
                remaining_seconds: Some(rem),
            } => {
                assert_eq!(a, "shutdown");
                assert!(rem <= 60 && rem >= 59);
            }
            other => panic!("unerwarteter Timer-Status: {other:?}"),
        }

        let r2 = Arc::clone(&ran);
        let _ = PowerTimer::schedule(&slot, PowerAction::Restart, 1, tx.clone(), move |_| {
            r2.fetch_add(1, Ordering::SeqCst);
            Ok(())
        })
        .unwrap();

        // Abbrechen verhindert Ausführung und sendet Broadcast.
        let (had, cancelled) = PowerTimer::cancel_and_broadcast(&slot, &tx, true);
        assert!(had);
        assert!(matches!(
            cancelled,
            ServerMessage::PowerTimerState { active: false, action: None, remaining_seconds: None }
        ));
        // Drei Broadcasts in strikter Reihenfolge: shutdown -> restart -> inactive.
        assert!(matches!(rx.try_recv(), Ok(ServerMessage::PowerTimerState { active: true, .. })));
        assert!(matches!(rx.try_recv(), Ok(ServerMessage::PowerTimerState { active: true, .. })));
        assert!(matches!(rx.try_recv(), Ok(ServerMessage::PowerTimerState { active: false, .. })));

        tokio::time::sleep(Duration::from_millis(1200)).await;
        assert_eq!(ran.load(Ordering::SeqCst), 0);
    }
}
