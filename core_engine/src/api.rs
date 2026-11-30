use std::env;
use std::fs::{File, OpenOptions};
use std::io::{Read, Write};
use std::net::{TcpListener, TcpStream, SocketAddr};
use std::sync::{Arc, Mutex};
use std::sync::atomic::{AtomicBool, Ordering};
use std::thread;
use std::time::Duration;
use std::collections::HashMap;
use std::path::{Path, Component};
use lazy_static::lazy_static;
use serde::{Deserialize, Serialize};
use aes_gcm::{Aes256Gcm, Key, Nonce};
use aes_gcm::aead::{Aead, AeadCore, KeyInit, OsRng};
use rand::Rng;
#[cfg(not(target_os = "android"))]
use rdev::{listen, Event, EventType, Button};
#[cfg(all(not(target_os = "android"), not(target_os = "windows")))]
use rdev::simulate;

lazy_static! {
    pub static ref EVENT_QUEUE: Arc<Mutex<Vec<String>>> = Arc::new(Mutex::new(Vec::new()));
    pub static ref OTP_STORE: Arc<Mutex<HashMap<String, String>>> = Arc::new(Mutex::new(HashMap::new()));
    pub static ref TRACKPAD_STREAM: Arc<Mutex<Option<(String, TcpStream)>>> = Arc::new(Mutex::new(None));
}

pub static CANCEL_TRANSFER: AtomicBool = AtomicBool::new(false);

#[derive(Serialize, Deserialize, Debug, Clone)]
pub struct EncryptedPayload {
    pub payload_type: String,
    pub ciphertext: Vec<u8>,
    pub nonce: Vec<u8>,
    pub key: Vec<u8>,
    pub file_name: String,
    pub chunk_index: usize,
    pub total_chunks: usize,
}

pub fn get_engine_status() -> String { "Engine Online".to_string() }
pub fn cancel_transfer() { CANCEL_TRANSFER.store(true, Ordering::SeqCst); }
pub fn reset_cancel() { CANCEL_TRANSFER.store(false, Ordering::SeqCst); }

pub fn check_network_events() -> Vec<String> {
    if let Ok(mut queue) = EVENT_QUEUE.lock() {
        let events = queue.clone();
        queue.clear();
        return events;
    }
    Vec::new()
}

fn push_event(event: String) {
    if let Ok(mut q) = EVENT_QUEUE.lock() {
        q.push(event);
    }
}

pub fn encrypt_text(plaintext: String) -> String { plaintext }

lazy_static! {
    pub static ref TRACKPAD_ACTIVE: Arc<Mutex<bool>> = Arc::new(Mutex::new(false));
}

#[cfg(not(target_os = "android"))]
pub fn start_trackpad_listener() -> String {
    let mut active = TRACKPAD_ACTIVE.lock().unwrap();
    if *active {
        return "Already running".to_string();
    }
    *active = true;
    drop(active);

    thread::spawn(move || {
        let callback = |event: Event| {
            if !TRACKPAD_ACTIVE.lock().unwrap().clone() {
                return;
            }

            match event.event_type {
                EventType::ButtonPress(button) => {
                    let btn = match button {
                        Button::Left => 1,
                        Button::Right => 2,
                        Button::Middle => 3,
                        _ => 4,
                    };
                    push_event(format!("LOCAL_TRACKPAD_CLICK|{}|{}", 0, btn));
                }
                EventType::Wheel { delta_x, delta_y } => {
                    push_event(format!("LOCAL_TRACKPAD_SCROLL|{}|{}", delta_x, delta_y));
                }
                _ => {}
            }
        };

        if let Err(e) = listen(callback) {
            push_event(format!("Trackpad listener error: {:?}", e));
        }
    });

    "Trackpad listener started".to_string()
}

#[cfg(target_os = "android")]
pub fn start_trackpad_listener() -> String {
    "Local trackpad listener is unavailable on Android".to_string()
}

pub fn stop_trackpad_listener() -> String {
    let mut active = TRACKPAD_ACTIVE.lock().unwrap();
    *active = false;
    "Trackpad listener stopped".to_string()
}

#[cfg(target_os = "windows")]
pub fn simulate_trackpad_move(dx: i16, dy: i16) {
    use winapi::um::winuser::{SendInput, INPUT, INPUT_MOUSE, MOUSEEVENTF_MOVE, MOUSEINPUT};
    if dx == 0 && dy == 0 {
        return;
    }
    let mut input = INPUT {
        type_: INPUT_MOUSE,
        u: unsafe { std::mem::zeroed() },
    };
    unsafe {
        *input.u.mi_mut() = MOUSEINPUT {
            dx: dx as i32,
            dy: dy as i32,
            mouseData: 0,
            dwFlags: MOUSEEVENTF_MOVE,
            time: 0,
            dwExtraInfo: 0,
        };
        SendInput(1, &mut input, std::mem::size_of::<INPUT>() as i32);
    }
}

#[cfg(all(not(target_os = "android"), not(target_os = "windows")))]
pub fn simulate_trackpad_move(dx: i16, dy: i16) {
    let _ = simulate(&EventType::MouseMove {
        x: dx as f64,
        y: dy as f64,
    });
}

#[cfg(target_os = "android")]
pub fn simulate_trackpad_move(_dx: i16, _dy: i16) {}

#[cfg(target_os = "windows")]
pub fn simulate_trackpad_click(x: i16, y: i16, button: i16) {
    use winapi::um::winuser::{
        SendInput, INPUT, INPUT_MOUSE, MOUSEEVENTF_HWHEEL, MOUSEEVENTF_LEFTDOWN,
        MOUSEEVENTF_LEFTUP, MOUSEEVENTF_MIDDLEDOWN, MOUSEEVENTF_MIDDLEUP,
        MOUSEEVENTF_RIGHTDOWN, MOUSEEVENTF_RIGHTUP, MOUSEEVENTF_WHEEL, MOUSEINPUT,
    };

    let send_flags = |flags: u32, data: u32| {
        let mut input = INPUT {
            type_: INPUT_MOUSE,
            u: unsafe { std::mem::zeroed() },
        };
        unsafe {
            *input.u.mi_mut() = MOUSEINPUT {
                dx: 0,
                dy: 0,
                mouseData: data,
                dwFlags: flags,
                time: 0,
                dwExtraInfo: 0,
            };
            SendInput(1, &mut input, std::mem::size_of::<INPUT>() as i32);
        }
    };

    match button {
        1 => {
            send_flags(MOUSEEVENTF_LEFTDOWN, 0);
            send_flags(MOUSEEVENTF_LEFTUP, 0);
        }
        2 => {
            send_flags(MOUSEEVENTF_RIGHTDOWN, 0);
            send_flags(MOUSEEVENTF_RIGHTUP, 0);
        }
        3 => {
            send_flags(MOUSEEVENTF_MIDDLEDOWN, 0);
            send_flags(MOUSEEVENTF_MIDDLEUP, 0);
        }
        10 => {
            if y != 0 {
                send_flags(MOUSEEVENTF_WHEEL, (y as i32 * 6) as u32);
            }
            if x != 0 {
                send_flags(MOUSEEVENTF_HWHEEL, (x as i32 * 6) as u32);
            }
        }
        11 => send_flags(MOUSEEVENTF_LEFTDOWN, 0),
        12 => send_flags(MOUSEEVENTF_LEFTUP, 0),
        _ => {
            send_flags(MOUSEEVENTF_LEFTDOWN, 0);
            send_flags(MOUSEEVENTF_LEFTUP, 0);
        }
    }
}

#[cfg(all(not(target_os = "android"), not(target_os = "windows")))]
pub fn simulate_trackpad_click(x: i16, y: i16, button: i16) {
    match button {
        10 => {
            let _ = simulate(&EventType::Wheel {
                delta_x: x as i64,
                delta_y: y as i64,
            });
        }
        11 => {
            let _ = simulate(&EventType::ButtonPress(Button::Left));
        }
        12 => {
            let _ = simulate(&EventType::ButtonRelease(Button::Left));
        }
        _ => {
            let btn = match button {
                1 => Button::Left,
                2 => Button::Right,
                3 => Button::Middle,
                _ => Button::Left,
            };
            let _ = simulate(&EventType::ButtonPress(btn));
            let _ = simulate(&EventType::ButtonRelease(btn));
        }
    }
}

#[cfg(target_os = "android")]
pub fn simulate_trackpad_click(_x: i16, _y: i16, _button: i16) {}

pub fn generate_otp(ip: String) -> String {
    let mut rng = rand::thread_rng();
    let otp = format!("{:06}", rng.gen_range(100000..999999));
    if let Ok(mut store) = OTP_STORE.lock() { store.insert(ip, otp.clone()); }
    otp
}

pub fn verify_otp(ip: String, submitted_otp: String) -> bool {
    if let Ok(mut store) = OTP_STORE.lock() {
        if let Some(stored) = store.get(&ip) {
            if stored == &submitted_otp { store.remove(&ip); return true; }
        }
    }
    false
}

fn send_trackpad_packet(ip: &str, port: u16, payload_str: &str) -> String {
    let key = Aes256Gcm::generate_key(OsRng);
    let cipher = Aes256Gcm::new(&key);
    let nonce = Aes256Gcm::generate_nonce(&mut OsRng);

    let ciphertext = match cipher.encrypt(&nonce, payload_str.as_bytes()) {
        Ok(ct) => ct,
        Err(_) => return "Encryption failed".to_string(),
    };

    let enc_payload = EncryptedPayload {
        payload_type: "text".to_string(),
        ciphertext,
        nonce: nonce.to_vec(),
        key: key.to_vec(),
        file_name: "".to_string(),
        chunk_index: 0,
        total_chunks: 1,
    };

    let data = match bincode::serialize(&enc_payload) {
        Ok(d) => d,
        Err(_) => return "Serialization failed".to_string(),
    };
    let len = (data.len() as u64).to_be_bytes();

    let addr_str = format!("{}:{}", ip, port);
    let addr: SocketAddr = match addr_str.parse() {
        Ok(a) => a,
        Err(_) => return "Invalid IP".to_string(),
    };

    let mut guard = match TRACKPAD_STREAM.lock() {
        Ok(g) => g,
        Err(_) => return "Lock error".to_string(),
    };

    if let Some((ref cached_addr, ref mut stream)) = *guard {
        if cached_addr == &addr_str {
            if stream.write_all(&len).is_ok() && stream.write_all(&data).is_ok() {
                return "Success".to_string();
            }
        }
    }
    *guard = None;

    match TcpStream::connect_timeout(&addr, Duration::from_millis(500)) {
        Ok(mut stream) => {
            let _ = stream.set_nodelay(true);
            let _ = stream.set_write_timeout(Some(Duration::from_millis(500)));
            if stream.write_all(&len).is_ok() && stream.write_all(&data).is_ok() {
                *guard = Some((addr_str, stream));
                return "Success".to_string();
            }
            "Failed to send data".to_string()
        }
        Err(e) => format!("Connection failed: {}", e),
    }
}

pub fn trackpad_motion(ip: String, port: u16, dx: i16, dy: i16) -> String {
    let payload_str = format!("CMD|TRACKPAD|{}|{}|", dx, dy);
    send_trackpad_packet(&ip, port, &payload_str)
}

pub fn trackpad_click(ip: String, port: u16, x: i16, y: i16, button: i16) -> String {
    let payload_str = format!("CMD|TRACKPAD_CLICK|{}|{}|{}|", x, y, button);
    send_trackpad_packet(&ip, port, &payload_str)
}

pub fn send_ping(ip: String, port: u16, payload: String) -> String {
    let key = Aes256Gcm::generate_key(OsRng);
    let cipher = Aes256Gcm::new(&key);
    let nonce = Aes256Gcm::generate_nonce(&mut OsRng);

    let ciphertext = match cipher.encrypt(&nonce, payload.as_bytes()) { Ok(ct) => ct, Err(_) => return "Encryption failed".to_string(), };

    let enc_payload = EncryptedPayload {
        payload_type: "text".to_string(), ciphertext, nonce: nonce.to_vec(), key: key.to_vec(),
        file_name: "".to_string(), chunk_index: 0, total_chunks: 1,
    };

    let addr_str = format!("{}:{}", ip, port);
    let addr: SocketAddr = match addr_str.parse() { Ok(a) => a, Err(_) => return "Invalid IP".to_string(), };

    match TcpStream::connect_timeout(&addr, Duration::from_millis(800)) {
        Ok(mut stream) => {
            let _ = stream.set_write_timeout(Some(Duration::from_millis(800)));
            if let Ok(data) = bincode::serialize(&enc_payload) {
                let len = (data.len() as u64).to_be_bytes();
                if stream.write_all(&len).is_ok() && stream.write_all(&data).is_ok() { return "Success".to_string(); }
            }
            "Failed to send data".to_string()
        }
        Err(e) => format!("Connection failed: {}", e),
    }
}

pub fn send_file(ip: String, port: u16, file_path: String, file_name: String) -> String {
    let mut file = match File::open(&file_path) { Ok(f) => f, Err(_) => return "Failed to open file".to_string(), };
    let metadata = match file.metadata() { Ok(m) => m, Err(_) => return "Failed to read metadata".to_string(), };

    let chunk_size = 1048576; 
    let total_chunks = std::cmp::max(1, ((metadata.len() as f64) / (chunk_size as f64)).ceil() as usize);

    let key = Aes256Gcm::generate_key(OsRng);
    let cipher = Aes256Gcm::new(&key);
    let addr_str = format!("{}:{}", ip, port);
    let addr: SocketAddr = match addr_str.parse() { Ok(a) => a, Err(_) => return "Invalid IP".to_string(), };

    match TcpStream::connect_timeout(&addr, Duration::from_secs(5)) {
        Ok(mut stream) => {
            let mut buffer = vec![0u8; chunk_size];
            let mut chunk_index = 0;

            loop {
                if CANCEL_TRANSFER.load(Ordering::Relaxed) {
                    push_event("🚫 Transfer Cancelled".to_string());
                    return "Cancelled".to_string();
                }

                let bytes_read = match file.read(&mut buffer) { Ok(0) => break, Ok(n) => n, Err(_) => return "Error reading file".to_string(), };
                let nonce = Aes256Gcm::generate_nonce(&mut OsRng);
                let ciphertext = match cipher.encrypt(&nonce, &buffer[..bytes_read]) { Ok(ct) => ct, Err(_) => return "Encryption failed".to_string(), };

                let enc_payload = EncryptedPayload {
                    payload_type: "file".to_string(), ciphertext, nonce: nonce.to_vec(), key: key.to_vec(),
                    file_name: file_name.clone(), chunk_index, total_chunks,
                };

                if let Ok(data) = bincode::serialize(&enc_payload) {
                    let len = (data.len() as u64).to_be_bytes();
                    if stream.write_all(&len).is_err() || stream.write_all(&data).is_err() { return "Transfer interrupted".to_string(); }
                }
                
                push_event(format!("PROGRESS|SEND|{}|{}|{}", file_name, chunk_index + 1, total_chunks));
                chunk_index += 1;
            }
            "Success".to_string()
        }
        Err(e) => format!("Connection failed: {}", e),
    }
}

pub fn send_folder(ip: String, port: u16, folder_path: String) -> String {
    let root_path = Path::new(&folder_path);
    let folder_name = root_path.file_name().unwrap_or_default().to_string_lossy().into_owned();

    let mut paths_to_send = Vec::new();
    let mut dirs_to_visit = vec![root_path.to_path_buf()];

    while let Some(dir) = dirs_to_visit.pop() {
        if let Ok(entries) = std::fs::read_dir(&dir) {
            for entry in entries.flatten() {
                let path = entry.path();
                if path.is_dir() { 
                    dirs_to_visit.push(path); 
                } else if path.is_file() { 
                    paths_to_send.push(path); 
                }
            }
        }
    }

    if paths_to_send.is_empty() { return "Folder empty or unreadable".to_string(); }

    for file_path in paths_to_send {
        if CANCEL_TRANSFER.load(Ordering::Relaxed) { return "Cancelled".to_string(); }
        
        let relative = file_path.strip_prefix(root_path).unwrap_or(&file_path);
        let relative_str = relative.to_string_lossy().replace("\\", "/");
        let sent_name = format!("{}/{}", folder_name, relative_str);

        let res = send_file(ip.clone(), port, file_path.to_string_lossy().into_owned(), sent_name);
        if res == "Cancelled" { return "Cancelled".to_string(); }
    }
    "Success".to_string()
}

pub fn start_server(port: u16) -> String {
    let listener = match TcpListener::bind(format!("0.0.0.0:{}", port)) { Ok(l) => l, Err(e) => return format!("Failed to bind port: {}", e), };
    thread::spawn(move || {
        for stream in listener.incoming() {
            if let Ok(stream) = stream { thread::spawn(move || { handle_client(stream); }); }
        }
    });
    "Server running".to_string()
}

fn handle_client(mut stream: TcpStream) {
    let raw_peer_ip = stream
        .peer_addr()
        .ok()
        .map(|a| a.ip().to_string())
        .unwrap_or_default();
    let peer_ip = raw_peer_ip
        .strip_prefix("::ffff:")
        .unwrap_or(&raw_peer_ip)
        .to_string();

    loop {
        let mut len_buf = [0u8; 8];
        if stream.read_exact(&mut len_buf).is_err() { break; }
        
        let length = u64::from_be_bytes(len_buf) as usize;
        if length == 0 || length > 10_000_000 { break; }

        let mut data_buf = vec![0u8; length];
        if stream.read_exact(&mut data_buf).is_err() { break; }

        if let Ok(payload) = bincode::deserialize::<EncryptedPayload>(&data_buf) {
            if payload.key.len() != 32 || payload.nonce.len() != 12 { break; }

            let key = Key::<Aes256Gcm>::from_slice(&payload.key);
            let cipher = Aes256Gcm::new(key);
            let nonce = Nonce::from_slice(&payload.nonce);

            if let Ok(decrypted) = cipher.decrypt(nonce, payload.ciphertext.as_ref()) {
                if payload.payload_type == "text" {
                    let msg = String::from_utf8_lossy(&decrypted).into_owned();

                    // Handle trackpad commands directly on the server thread for low latency
                    let parts: Vec<&str> = msg.split('|').collect();
                    if parts.len() >= 3 && parts[0] == "CMD" {
                        match parts[1] {
                            "TRACKPAD" => {
                                if parts.len() >= 4 {
                                    let dx: i16 = parts[2].parse().unwrap_or(0);
                                    let dy: i16 = parts[3].parse().unwrap_or(0);
                                    if dx != 0 || dy != 0 {
                                        simulate_trackpad_move(dx, dy);
                                    }
                                }
                                continue;
                            }
                            "TRACKPAD_CLICK" => {
                                if parts.len() >= 5 {
                                    let x: i16 = parts[2].parse().unwrap_or(0);
                                    let y: i16 = parts[3].parse().unwrap_or(0);
                                    let button: i16 = parts[4].parse().unwrap_or(1);
                                    simulate_trackpad_click(x, y, button);
                                }
                                continue;
                            }
                            _ => {}
                        }
                    }

                    if parts.first() == Some(&"SYNQ_OTP") && parts.len() >= 4 && !peer_ip.is_empty() && peer_ip != "127.0.0.1" {
                        let mut owned: Vec<String> = parts.iter().map(|s| s.to_string()).collect();
                        owned[1] = peer_ip.clone();
                        push_event(format!("💬 Text received: {}", owned.join("|")));
                        continue;
                    }

                    push_event(format!("💬 Text received: {}", msg));
                } else if payload.payload_type == "file" {
                    
                    let mut temp_path = env::temp_dir();
                    
                    // SECURITY FIX: Strip malicious traversal sequences (e.g., ../ or C:\)
                    for component in Path::new(&payload.file_name).components() {
                        if let Component::Normal(c) = component {
                            temp_path.push(c);
                        }
                    }

                    if payload.chunk_index == 0 {
                        if let Some(parent) = temp_path.parent() {
                            let _ = std::fs::create_dir_all(parent);
                        }
                    }

                    let mut options = OpenOptions::new();
                    if payload.chunk_index == 0 { options.write(true).create(true).truncate(true); } 
                    else { options.write(true).create(true).append(true); }

                    if let Ok(mut file) = options.open(&temp_path) {
                        let _ = file.write_all(&decrypted);
                        let _ = file.sync_all(); 

                        if payload.chunk_index + 1 >= payload.total_chunks {
                            let absolute_path = temp_path.to_string_lossy().into_owned();
                            push_event(format!("✅ FILE_COMPLETE|{}|{}", payload.file_name, absolute_path));
                        } else {
                            push_event(format!("PROGRESS|RECV|{}|{}|{}", payload.file_name, payload.chunk_index + 1, payload.total_chunks));
                        }
                    }
                }
            }
        }
    }
}