use hmac::{Hmac, Mac};
use rand::Rng;
use sha2::Sha256;
use std::{
    collections::HashSet,
    fs,
    io::Write,
    path::PathBuf,
    time::{Duration, Instant},
};

const MAX_FAILS: u32 = 5;
const LOCKOUT: Duration = Duration::from_secs(60);

/// PIN-Pairing und dauerhaft gespeicherte Geräte-Tokens.
pub struct Auth {
    pub pin: String,
    file: PathBuf,
    tokens: HashSet<String>,
    fails: u32,
    locked_until: Option<Instant>,
}

pub fn random_hex() -> String {
    let bytes: [u8; 24] = rand::thread_rng().gen();
    hex(&bytes)
}

fn hex(bytes: &[u8]) -> String {
    bytes.iter().map(|b| format!("{b:02x}")).collect()
}

/// HMAC-SHA256(Token, Nonce): beweist die Kopplung, ohne das Token zu senden.
fn proof(token: &str, nonce: &str) -> String {
    let mut mac = Hmac::<Sha256>::new_from_slice(token.as_bytes()).expect("HMAC nimmt jede Länge");
    mac.update(nonce.as_bytes());
    hex(&mac.finalize().into_bytes())
}

pub fn token_file() -> PathBuf {
    let var = |k| std::env::var_os(k).map(PathBuf::from);
    var("LOCALAPPDATA")
        .or_else(|| var("APPDATA"))
        .or_else(|| var("XDG_CONFIG_HOME"))
        .or_else(|| var("HOME").map(|h| h.join(".config")))
        .unwrap_or_default()
        .join("open-remote")
        .join("tokens-v4")
}

impl Auth {
    pub fn load(file: PathBuf) -> Self {
        let tokens = fs::read_to_string(&file)
            .unwrap_or_default()
            .lines()
            .filter(|l| !l.is_empty())
            .map(String::from)
            .collect();
        let pin = rand::thread_rng().gen_range(100_000..1_000_000).to_string();
        Self { pin, file, tokens, fails: 0, locked_until: None }
    }

    pub fn check_proof(&self, nonce: &str, given: &str) -> bool {
        self.tokens.iter().any(|t| proof(t, nonce) == given)
    }

    /// Liefert bei richtiger PIN ein neues Token, sonst den Fehlergrund.
    pub fn pair(&mut self, pin: &str) -> Result<String, &'static str> {
        if self.locked_until.is_some_and(|t| Instant::now() < t) {
            return Err("locked");
        }
        if pin != self.pin {
            self.fails += 1;
            if self.fails >= MAX_FAILS {
                self.fails = 0;
                self.locked_until = Some(Instant::now() + LOCKOUT);
            }
            return Err("invalid_pin");
        }
        self.fails = 0;
        let token = random_hex();
        if let Err(e) = self.save(&token) {
            tracing::warn!("Kopplung nicht speicherbar ({e}), gilt nur bis zum Neustart");
        }
        self.tokens.insert(token.clone());
        while self.pin == pin {
            self.pin = rand::thread_rng().gen_range(100_000..1_000_000).to_string();
        }
        Ok(token)
    }

    fn save(&self, token: &str) -> std::io::Result<()> {
        if let Some(dir) = self.file.parent() {
            fs::create_dir_all(dir)?;
        }
        let mut opts = fs::OpenOptions::new();
        opts.create(true).append(true);
        #[cfg(unix)]
        std::os::unix::fs::OpenOptionsExt::mode(&mut opts, 0o600);
        writeln!(opts.open(&self.file)?, "{token}")
    }
}

#[cfg(test)]
mod tests {
    use super::*;

    #[test]
    fn pairing_survives_restart_and_locks_after_failures() {
        let file = std::env::temp_dir().join(format!("or-auth-{}", std::process::id()));
        let _ = fs::remove_file(&file);

        let mut a = Auth::load(file.clone());
        let pin = a.pin.clone();
        let token = a.pair(&pin).unwrap();
        let restarted = Auth::load(file.clone());
        assert!(restarted.check_proof("n1", &proof(&token, "n1")));
        assert!(!restarted.check_proof("n2", &proof(&token, "n1")));
        assert!(!restarted.check_proof("n1", &token));
        // Referenzwert, damit App (Dart) und Receiver gleich rechnen.
        assert_eq!(proof("key", "The quick brown fox jumps over the lazy dog"),
            "f7bc83f430538424b13298e6aa6fb143ef4d59a14946175997479dbc2d1a3cd8");

        for _ in 0..MAX_FAILS {
            assert_eq!(a.pair("000000"), Err("invalid_pin"));
        }
        assert_eq!(a.pair(&pin), Err("locked"));
        let _ = fs::remove_file(&file);
    }

    #[test]
    fn pin_rotates_without_revoking_existing_devices() {
        let path = std::env::temp_dir().join(format!("remote-test-{}", random_hex()));
        let mut auth = Auth::load(path.clone());
        let first = auth.pin.clone();
        let token = auth.pair(&first).unwrap();
        assert_ne!(auth.pin, first);
        assert_eq!(auth.pair(&first), Err("invalid_pin"));
        let next = auth.pin.clone();
        assert!(auth.pair(&next).is_ok());
        assert!(auth.check_proof("test", &proof(&token, "test")));
        fs::remove_file(path).unwrap();
    }
}
