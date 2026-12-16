use serde::{Deserialize, Serialize};

#[derive(Debug, Deserialize)]
#[serde(tag = "type", rename_all = "snake_case")]
pub enum ClientMessage {
    Pair { pin: String, device_name: Option<String> },
    Auth { token: String },
    MouseMove { dx: i32, dy: i32 },
    MouseClick { button: String },
    MouseScroll { dx: i32, dy: i32 },
    Text { value: String },
    Key { code: String },
    Action { name: String },
    Ping,
}

#[derive(Debug, Serialize)]
#[serde(tag = "type", rename_all = "snake_case")]
pub enum ServerMessage {
    AuthOk { token: String, host: String },
    AuthErr { reason: String },
    Pong,
}
