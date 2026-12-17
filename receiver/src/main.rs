mod input;
mod protocol;

use axum::{
    extract::{
        ws::{Message, WebSocket, WebSocketUpgrade},
        State,
    },
    response::IntoResponse,
    routing::get,
    Router,
};
use mdns_sd::{ServiceDaemon, ServiceInfo};
use rand::Rng;
use std::{
    collections::HashSet,
    net::SocketAddr,
    sync::{Arc, Mutex},
};
use tracing::{info, warn};

use input::InputController;
use protocol::{ClientMessage, ServerMessage};

const PORT: u16 = 7878;

struct AppState {
    host: String,
    pin: String,
    tokens: Mutex<HashSet<String>>,
    input: Mutex<InputController>,
}

fn generate_pin() -> String {
    let n: u32 = rand::thread_rng().gen_range(100_000..1_000_000);
    n.to_string()
}

fn generate_token() -> String {
    let bytes: [u8; 24] = rand::thread_rng().gen();
    bytes.iter().map(|b| format!("{b:02x}")).collect()
}

fn start_mdns(host: &str) -> Option<ServiceDaemon> {
    let mdns = ServiceDaemon::new().ok()?;
    let service_type = "_openremote._tcp.local.";
    let host_fqdn = format!("{host}.local.");
    let properties = [("v", "1"), ("host", host), ("os", std::env::consts::OS)];
    let info = ServiceInfo::new(service_type, host, &host_fqdn, "", PORT, &properties[..])
        .ok()?
        .enable_addr_auto();
    mdns.register(info).ok()?;
    info!("mDNS aktiv: {service_type} ({host}:{PORT})");
    Some(mdns)
}

#[tokio::main]
async fn main() {
    tracing_subscriber::fmt::init();

    let host = hostname::get()
        .ok()
        .and_then(|h| h.into_string().ok())
        .unwrap_or_else(|| "open-remote-pc".to_string());
    let pin = generate_pin();
    let input = match InputController::new() {
        Ok(i) => i,
        Err(e) => {
            eprintln!("Fehler: Maus/Tastatur-Steuerung nicht verfügbar ({e}).");
            #[cfg(target_os = "linux")]
            eprintln!("Linux: Der Receiver braucht eine X11-Sitzung (bzw. XWayland). Auf reinem Wayland z. B. GNOME unter Anmeldung \"GNOME on Xorg\" wählen.");
            std::process::exit(1);
        }
    };

    let _mdns = start_mdns(&host);

    println!("========================================");
    println!(" open-remote receiver");
    println!(" Host : {host}");
    println!(" Port : {PORT}");
    println!(" PIN  : {pin}");
    println!("========================================");

    let state = Arc::new(AppState {
        host,
        pin,
        tokens: Mutex::new(HashSet::new()),
        input: Mutex::new(input),
    });

    let app = Router::new()
        .route("/ws", get(ws_handler))
        .with_state(state);

    let addr = SocketAddr::from(([0, 0, 0, 0], PORT));
    let listener = tokio::net::TcpListener::bind(addr)
        .await
        .expect("Port 7878 konnte nicht gebunden werden");
    info!("WebSocket-Server läuft auf ws://{addr}/ws");
    axum::serve(listener, app).await.unwrap();
}

async fn ws_handler(
    ws: WebSocketUpgrade,
    State(state): State<Arc<AppState>>,
) -> impl IntoResponse {
    ws.on_upgrade(move |socket| handle_socket(socket, state))
}

async fn handle_socket(mut socket: WebSocket, state: Arc<AppState>) {
    let mut authed = false;

    while let Some(Ok(msg)) = socket.recv().await {
        let Message::Text(text) = msg else {
            continue;
        };

        let Ok(parsed) = serde_json::from_str::<ClientMessage>(&text) else {
            warn!("Ungültige Nachricht: {text}");
            continue;
        };

        match parsed {
            ClientMessage::Pair { pin, device_name } => {
                if pin == state.pin {
                    let token = generate_token();
                    state.tokens.lock().unwrap().insert(token.clone());
                    authed = true;
                    info!("Gerät gekoppelt: {:?}", device_name);
                    let _ = send_json(
                        &mut socket,
                        &ServerMessage::AuthOk {
                            token,
                            host: state.host.clone(),
                        },
                    )
                    .await;
                } else {
                    let _ = send_json(
                        &mut socket,
                        &ServerMessage::AuthErr {
                            reason: "invalid_pin".into(),
                        },
                    )
                    .await;
                }
            }
            ClientMessage::Auth { token } => {
                if state.tokens.lock().unwrap().contains(&token) {
                    authed = true;
                    let _ = send_json(
                        &mut socket,
                        &ServerMessage::AuthOk {
                            token,
                            host: state.host.clone(),
                        },
                    )
                    .await;
                } else {
                    let _ = send_json(
                        &mut socket,
                        &ServerMessage::AuthErr {
                            reason: "invalid_token".into(),
                        },
                    )
                    .await;
                }
            }
            ClientMessage::Ping => {
                let _ = send_json(&mut socket, &ServerMessage::Pong).await;
            }
            cmd if authed => {
                let mut input = state.input.lock().unwrap();
                match cmd {
                    ClientMessage::MouseMove { dx, dy } => input.mouse_move(dx, dy),
                    ClientMessage::MouseClick { button } => input.mouse_click(&button),
                    ClientMessage::MouseScroll { dx, dy } => input.mouse_scroll(dx, dy),
                    ClientMessage::Text { value } => input.text(&value),
                    ClientMessage::Key { code } => input.key(&code),
                    ClientMessage::Action { name } => input.action(&name),
                    _ => {}
                }
            }
            _ => {
                let _ = send_json(
                    &mut socket,
                    &ServerMessage::AuthErr {
                        reason: "unauthorized".into(),
                    },
                )
                .await;
            }
        }
    }
}

async fn send_json(socket: &mut WebSocket, msg: &ServerMessage) -> Result<(), axum::Error> {
    let payload = serde_json::to_string(msg).unwrap();
    socket.send(Message::Text(payload)).await
}
