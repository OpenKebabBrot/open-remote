mod identity;
mod auth;
mod input;
mod power;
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
use std::{
    net::SocketAddr,
    sync::{Arc, Mutex},
    time::Duration,
};
use tokio::sync::broadcast;
use tracing::{info, warn};

use auth::Auth;
use input::InputController;
use power::{PowerAction, PowerTimer};
use protocol::{ClientMessage, ServerMessage, PROTOCOL_VERSION};

const PORT: u16 = 7878;

struct AppState {
    host: String,
    mac: Option<String>,
    auth: Mutex<Auth>,
    input: Mutex<InputController>,
    drag: std::sync::atomic::AtomicBool,
    timer: Arc<Mutex<PowerTimer>>,
    events: broadcast::Sender<ServerMessage>,
}

fn start_mdns(host: &str) -> Option<ServiceDaemon> {
    let mdns = ServiceDaemon::new().ok()?;
    let service_type = "_openremote._tcp.local.";
    let host_fqdn = format!("{host}.local.");
    let version = PROTOCOL_VERSION.to_string();
    let properties = [
        ("v", version.as_str()),
        ("host", host),
        ("os", std::env::consts::OS),
    ];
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
    let mac = power::detect_mac();
    rustls::crypto::ring::default_provider().install_default().expect("TLS-Provider");
    let file = auth::token_file();
    let (tls, fingerprint) = identity::load(file.parent().unwrap()).await.expect("TLS-Identität");
    let auth = Auth::load(file);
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
    println!(" open-remote receiver (Protokoll v{PROTOCOL_VERSION})");
    println!(" Host : {host}");
    println!(" Port : {PORT}");
    println!(" MAC  : {}", mac.as_deref().unwrap_or("nicht erkannt"));
    println!(" SHA-256: {fingerprint}");
    println!(" PIN  : {}", auth.pin);
    println!("========================================");

    let (events, _) = broadcast::channel(16);
    let state = Arc::new(AppState {
        host,
        mac,
        auth: Mutex::new(auth),
        input: Mutex::new(input),
        drag: false.into(),
        timer: Arc::new(Mutex::new(PowerTimer::default())),
        events,
    });

    let app = Router::new()
        .route("/ws", get(ws_handler))
        .with_state(state);

    let addr = SocketAddr::from(([0, 0, 0, 0], PORT));
    info!("WebSocket-Server auf wss://{addr}/ws");
    axum_server::bind_rustls(addr, tls).serve(app.into_make_service()).await.unwrap();
}

async fn ws_handler(
    ws: WebSocketUpgrade,
    State(state): State<Arc<AppState>>,
) -> impl IntoResponse {
    ws.max_message_size(65536).max_frame_size(65536).on_upgrade(move |socket| handle_socket(socket, state))
}

async fn recv_event(
    events: &mut Option<broadcast::Receiver<ServerMessage>>,
) -> Result<ServerMessage, broadcast::error::RecvError> {
    match events {
        Some(rx) => rx.recv().await,
        None => std::future::pending().await,
    }
}

// A drag belongs to one socket. Release on close, cancellation or inactivity.
struct Drag<'a>(&'a AppState);

impl Drop for Drag<'_> {
    fn drop(&mut self) {
        self.0.input.lock().unwrap().drag(false);
        self.0.drag.store(false, std::sync::atomic::Ordering::Release);
    }
}

async fn handle_socket(mut socket: WebSocket, state: Arc<AppState>) {
    let mut drag = None;
    let mut deadline = tokio::time::Instant::now();
    let mut authed = false;
    let mut events: Option<broadcast::Receiver<ServerMessage>> = None;
    let nonce = auth::random_hex();
    if send_json(
        &mut socket,
        &ServerMessage::Hello {
            version: PROTOCOL_VERSION,
            nonce: nonce.clone(),
        },
    )
    .await
    .is_err()
    {
        return;
    }

    loop {
        tokio::select! {
            _ = tokio::time::sleep_until(deadline), if drag.is_some() => drag = None,
            ev = recv_event(&mut events) => {
                match ev {
                    Ok(msg) => {
                        if send_json(&mut socket, &msg).await.is_err() {
                            break;
                        }
                    }
                    Err(broadcast::error::RecvError::Lagged(_)) => {
                        let snapshot = state.timer.lock().unwrap().state();
                        if send_json(&mut socket, &snapshot).await.is_err() {
                            break;
                        }
                    }
                    Err(broadcast::error::RecvError::Closed) => break,
                }
            }
            incoming = socket.recv() => {
                let Some(Ok(msg)) = incoming else {
                    break;
                };
                let Message::Text(text) = msg else {
                    continue;
                };

                let Ok(parsed) = serde_json::from_str::<ClientMessage>(&text) else {
                    warn!("Ungültige Nachricht");
                    continue;
                };

                match parsed {
                    ClientMessage::Pair { pin } => {
                        let result = {
                            let mut auth = state.auth.lock().unwrap();
                            let result = auth.pair(&pin);
                            if result.is_ok() {
                                println!(" Neue PIN für weitere Geräte: {}", auth.pin);
                            }
                            result
                        };
                        match result {
                            Ok(token) => {
                                authed = true;
                                info!("Gerät gekoppelt");
                                // Erst nach Auth abonnieren und Snapshot unter demselben Lock lesen.
                                let timer_state = {
                                    let guard = state.timer.lock().unwrap();
                                    events = Some(state.events.subscribe());
                                    guard.state()
                                };
                                let reply = ServerMessage::AuthOk {
                                    token: Some(token),
                                    host: state.host.clone(),
                                    mac: state.mac.clone(),
                                };
                                let _ = send_json(&mut socket, &reply).await;
                                let _ = send_json(&mut socket, &timer_state).await;
                            }
                            Err(reason) => {
                                let _ = send_json(
                                    &mut socket,
                                    &ServerMessage::AuthErr { reason: reason.into() },
                                )
                                .await;
                            }
                        }
                    }
                    ClientMessage::Auth { proof } => {
                        let known = state.auth.lock().unwrap().check_proof(&nonce, &proof);
                        if known {
                            authed = true;
                            let timer_state = {
                                let guard = state.timer.lock().unwrap();
                                events = Some(state.events.subscribe());
                                guard.state()
                            };
                            let reply = ServerMessage::AuthOk {
                                token: None,
                                host: state.host.clone(),
                                mac: state.mac.clone(),
                            };
                            let _ = send_json(&mut socket, &reply).await;
                            let _ = send_json(&mut socket, &timer_state).await;
                        } else {
                            let _ = send_json(
                                &mut socket,
                                &ServerMessage::AuthErr { reason: "invalid_token".into() },
                            )
                            .await;
                        }
                    }
                    ClientMessage::Ping => {
                        let _ = send_json(&mut socket, &ServerMessage::Pong).await;
                    }
                    ClientMessage::MouseDown if authed => {
                        if !state.drag.swap(true, std::sync::atomic::Ordering::AcqRel) {
                            if state.input.lock().unwrap().drag(true) {
                                drag = Some(Drag(&state));
                                deadline = tokio::time::Instant::now() + Duration::from_secs(10);
                            } else {
                                state.drag.store(false, std::sync::atomic::Ordering::Release);
                            }
                        }
                    }
                    ClientMessage::MouseUp if authed => drag = None,
                    ClientMessage::MouseClick { .. } if state.drag.load(std::sync::atomic::Ordering::Acquire) => {}
                    cmd if authed => {
                        if drag.is_some() && matches!(cmd, ClientMessage::MouseMove { .. }) {
                            deadline = tokio::time::Instant::now() + Duration::from_secs(10);
                        }
                        handle_authed(&mut socket, &state, cmd).await;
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
    }
}

async fn handle_authed(socket: &mut WebSocket, state: &Arc<AppState>, cmd: ClientMessage) {
    match cmd {
        ClientMessage::MouseMove { dx, dy } => state.input.lock().unwrap().mouse_move(dx, dy),
        ClientMessage::MouseClick { button } => state.input.lock().unwrap().mouse_click(&button),
        ClientMessage::MouseScroll { dx, dy } => state.input.lock().unwrap().mouse_scroll(dx, dy),
        ClientMessage::Text { value } => state.input.lock().unwrap().text(&value),
        ClientMessage::Key { code, modifiers } => state.input.lock().unwrap().key(&code, &modifiers),
        ClientMessage::Action { name } => handle_action(socket, state, &name).await,
        ClientMessage::PowerTimer { action, seconds } => {
            let Some(parsed) = PowerAction::parse(&action) else {
                let _ = send_json(
                    socket,
                    &ServerMessage::ActionErr {
                        name: action,
                        reason: "Unbekannte Power-Aktion".into(),
                    },
                )
                .await;
                return;
            };
            if let Err(reason) = PowerTimer::schedule(
                &state.timer,
                parsed,
                seconds,
                state.events.clone(),
                PowerAction::execute,
            ) {
                let _ = send_json(
                    socket,
                    &ServerMessage::ActionErr {
                        name: action,
                        reason,
                    },
                )
                .await;
            }
        }
        ClientMessage::PowerTimerCancel => {
            PowerTimer::cancel_and_broadcast(&state.timer, &state.events, true);
        }
        _ => {}
    }
}

async fn handle_action(socket: &mut WebSocket, state: &Arc<AppState>, name: &str) {
    if name == "lock_screen" {
        let reply = match state.input.lock().unwrap().action("lock_screen") {
            Ok(()) => ServerMessage::ActionOk {
                name: name.to_string(),
            },
            Err(reason) => ServerMessage::ActionErr {
                name: name.to_string(),
                reason,
            },
        };
        let _ = send_json(socket, &reply).await;
        return;
    }

    let Some(action) = PowerAction::parse(name) else {
        let _ = send_json(
            socket,
            &ServerMessage::ActionErr {
                name: name.to_string(),
                reason: "Unbekannte Aktion".into(),
            },
        )
        .await;
        return;
    };

    // Sofortige Power-Aktion hebt laufenden Timer atomar auf, damit er nach dem Aufwachen nicht feuert.
    PowerTimer::cancel_and_broadcast(&state.timer, &state.events, false);

    if action == PowerAction::Sleep {
        // Antwort senden, bevor SetSuspendState den Thread bis zum Aufwachen blockiert.
        let _ = send_json(
            socket,
            &ServerMessage::ActionOk {
                name: name.to_string(),
            },
        )
        .await;
        let events = state.events.clone();
        std::thread::spawn(move || {
            std::thread::sleep(Duration::from_millis(150));
            if let Err(reason) = action.execute() {
                warn!("Sleep fehlgeschlagen: {reason}");
                let _ = events.send(ServerMessage::ActionErr {
                    name: action.as_str().to_string(),
                    reason,
                });
            }
        });
        return;
    }

    let res = tokio::task::spawn_blocking(move || action.execute()).await;
    match res {
        Ok(Ok(())) => {
            let _ = send_json(
                socket,
                &ServerMessage::ActionOk {
                    name: name.to_string(),
                },
            )
            .await;
        }
        Ok(Err(reason)) => {
            warn!("Aktion {name} fehlgeschlagen: {reason}");
            let _ = send_json(
                socket,
                &ServerMessage::ActionErr {
                    name: name.to_string(),
                    reason,
                },
            )
            .await;
        }
        Err(e) => {
            warn!("Aktion {name} abgebrochen: {e}");
        }
    }
}

async fn send_json(socket: &mut WebSocket, msg: &ServerMessage) -> Result<(), axum::Error> {
    let payload = serde_json::to_string(msg).unwrap();
    socket.send(Message::Text(payload)).await
}
