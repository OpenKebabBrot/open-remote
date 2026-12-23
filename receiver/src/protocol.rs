use serde::{Deserialize, Serialize};

pub const PROTOCOL_VERSION: u32 = 2;

#[derive(Debug, Deserialize)]
#[serde(tag = "type", rename_all = "snake_case")]
pub enum ClientMessage {
    Pair { pin: String, device_name: Option<String> },
    Auth { proof: String },
    MouseMove { dx: i32, dy: i32 },
    MouseClick { button: String },
    MouseScroll { dx: i32, dy: i32 },
    Text { value: String },
    Key { code: String },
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
