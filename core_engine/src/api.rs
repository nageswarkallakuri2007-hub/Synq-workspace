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

lazy_static! {
    pub static ref EVENT_QUEUE: Arc<Mutex<Vec<String>>> = Arc::new(Mutex::new(Vec::new()));
    pub static ref OTP_STORE: Arc<Mutex<HashMap<String, String>>> = Arc::new(Mutex::new(HashMap::new()));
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