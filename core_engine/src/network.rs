use std::net::{TcpListener, TcpStream};
use std::thread;
use std::sync::Mutex;
use std::io::Write; // FIXED: Removed unused Read
use std::fs::OpenOptions;
use crate::api::EncryptedPayload;

pub static EVENT_QUEUE: Mutex<Vec<String>> = Mutex::new(Vec::new());
pub static CONNECTED_PEERS: Mutex<Vec<String>> = Mutex::new(Vec::new());

pub fn start_p2p_server(port: u16) -> Result<String, String> {
    let bind_addr = format!("0.0.0.0:{}", port);
    let listener = TcpListener::bind(&bind_addr).map_err(|e| e.to_string())?;
    
    thread::spawn(move || {
        for stream in listener.incoming() {
            match stream {
                Ok(stream) => {
                    if let Ok(peer_addr) = stream.peer_addr() {
                        let peer_ip = peer_addr.ip().to_string();
                        
                        if let Ok(mut peers) = CONNECTED_PEERS.lock() {
                            if !peers.contains(&peer_ip) {
                                peers.push(peer_ip.clone());
                            }
                        }
                        
                        if let Ok(mut queue) = EVENT_QUEUE.lock() {
                            queue.push(format!("🟢 DEVICE CONNECTED: {}", peer_ip));
                        }

                        thread::spawn(move || {
                            handle_client(stream);
                        });
                    }
                }
                Err(e) => {
                    if let Ok(mut queue) = EVENT_QUEUE.lock() {
                        queue.push(format!("⚠️ Connection failed: {}", e));
                    }
                }
            }
        }
    });

    Ok(format!("Mesh Hub Online. Listening for multiple devices on port {}", port))
}

fn handle_client(mut stream: TcpStream) {
    while let Ok(payload) = bincode::deserialize_from::<_, EncryptedPayload>(&mut stream) {
        if payload.payload_type == "text" {
            if let Ok(text) = crate::api::decrypt_text(payload) {
                if let Ok(mut queue) = EVENT_QUEUE.lock() {
                    queue.push(format!("💬 Text received: {}", text));
                }
            }
        } else if payload.payload_type == "file" {
            if let Ok(file_string) = crate::crypto::decrypt_message(&payload.ciphertext, &payload.nonce, &payload.key) {
                
                // THE FIX: Universal Temp Directory. Guaranteed to exist on Android and Windows!
                let mut path = std::env::temp_dir();
                path.push(&payload.file_name);
                let save_path = path.to_string_lossy().to_string();
                
                let file_opt = std::fs::OpenOptions::new()
                    .create(true)
                    .append(true)
                    .open(&save_path);

                if let Ok(mut f) = file_opt {
                    if let Ok(_) = std::io::Write::write_all(&mut f, file_string.as_bytes()) {
                        if payload.chunk_index == payload.total_chunks - 1 {
                            if let Ok(mut queue) = EVENT_QUEUE.lock() {
                                queue.push(format!("✅ FILE_COMPLETE|{}|{}", payload.file_name, save_path));
                            }
                        } else if payload.chunk_index % 10 == 0 || payload.chunk_index == 0 {
                            if let Ok(mut queue) = EVENT_QUEUE.lock() {
                                queue.push(format!("⏳ Receiving File: {} (Chunk {}/{})", payload.file_name, payload.chunk_index + 1, payload.total_chunks));
                            }
                        }
                    }
                } else {
                    if let Ok(mut queue) = EVENT_QUEUE.lock() {
                        queue.push(format!("❌ Disk write error chunk {}/{}", payload.chunk_index, payload.total_chunks));
                    }
                }
            }
        }
    }
}

pub fn send_p2p_message(ip: &str, port: u16, payload: EncryptedPayload) -> Result<String, String> {
    let target = format!("{}:{}", ip, port);
    let mut stream = TcpStream::connect(&target).map_err(|e| e.to_string())?;
    
    let serialized = bincode::serialize(&payload).map_err(|e| e.to_string())?;
    stream.write_all(&serialized).map_err(|e| e.to_string())?;
    
    Ok(format!("Successfully sent {} bytes to {}", serialized.len(), target))
}