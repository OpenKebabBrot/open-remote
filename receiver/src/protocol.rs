use serde::{Deserialize, Serialize};

pub const PROTOCOL_VERSION: u32 = 3;

#[derive(Debug, Deserialize)]
#[serde(tag = "type", rename_all = "snake_case")]
pub enum ClientMessage {
    Pair { pin: String },
    Auth { proof: String },
    MouseDown,
    MouseUp,
    MouseMove { dx: i32, dy: i32 },
    MouseClick { button: String },
    MouseScroll { dx: i32, dy: i32 },
    Text { value: String },
    Key { code: String, #[serde(default)] modifiers: Vec<String> },
    Action { name: String },
    PowerTimer { action: String, seconds: u64 },
    PowerTimerCancel,
    Ping,
}

#[derive(Debug, Clone, Serialize)]
#[serde(tag = "type", rename_all = "snake_case")]
pub enum ServerMessage {
    Hello {
        version: u32,
        nonce: String,
    },
    AuthOk {
        #[serde(skip_serializing_if = "Option::is_none")]
        token: Option<String>,
        host: String,
        #[serde(skip_serializing_if = "Option::is_none")]
        mac: Option<String>,
    },
    AuthErr {
        reason: String,
    },
    ActionOk {
        name: String,
    },
    ActionErr {
        name: String,
        reason: String,
    },
    PowerTimerState {
        active: bool,
        #[serde(skip_serializing_if = "Option::is_none")]
        action: Option<String>,
        #[serde(skip_serializing_if = "Option::is_none")]
        remaining_seconds: Option<u64>,
    },
    Pong,
}

#[cfg(test)]
mod tests {
    use super::*;
    #[test]
    fn legacy_key_and_v3_drag() {
        let key = serde_json::from_str::<ClientMessage>(r#"{"type":"key","code":"enter"}"#).unwrap();
        assert!(matches!(key, ClientMessage::Key { modifiers, .. } if modifiers.is_empty()));
        assert!(matches!(serde_json::from_str(r#"{"type":"mouse_down"}"#), Ok(ClientMessage::MouseDown)));
        assert!(matches!(serde_json::from_str(r#"{"type":"mouse_up"}"#), Ok(ClientMessage::MouseUp)));
    }
}
