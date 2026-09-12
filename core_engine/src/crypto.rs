use aes_gcm::{
    aead::{Aead, KeyInit},
    Aes256Gcm, Key, Nonce,
};
use rand::RngCore;

// --- Helper functions to generate random keys and nonces ---
fn generate_key() -> [u8; 32] {
    let mut key = [0u8; 32];
    rand::thread_rng().fill_bytes(&mut key);
    key
}

fn generate_nonce() -> [u8; 12] {
    let mut nonce = [0u8; 12];
    rand::thread_rng().fill_bytes(&mut nonce);
    nonce
}

// --- Text Encryption ---
pub fn encrypt_message(plaintext: &str) -> Result<(Vec<u8>, Vec<u8>, Vec<u8>), String> {
    let key = generate_key();
    let nonce = generate_nonce();
    
    let cipher = Aes256Gcm::new(Key::<Aes256Gcm>::from_slice(&key));
    let ciphertext = cipher.encrypt(Nonce::from_slice(&nonce), plaintext.as_bytes())
        .map_err(|e| format!("Encryption failure: {}", e))?;
        
    Ok((ciphertext, nonce.to_vec(), key.to_vec()))
}

pub fn decrypt_message(ciphertext: &[u8], nonce: &[u8], key: &[u8]) -> Result<String, String> {
    let cipher = Aes256Gcm::new(Key::<Aes256Gcm>::from_slice(key));
    let nonce_slice = Nonce::from_slice(nonce);
    
    let decrypted_bytes = cipher.decrypt(nonce_slice, ciphertext)
        .map_err(|e| format!("Decryption failure: {}", e))?;
        
    String::from_utf8(decrypted_bytes).map_err(|e| format!("UTF-8 error: {}", e))
}

// --- NEW: Binary data handlers for File Sync ---
pub fn encrypt_bytes(data: &[u8]) -> Result<(Vec<u8>, Vec<u8>, Vec<u8>), String> {
    let key = generate_key();
    let nonce = generate_nonce();
    
    let cipher = Aes256Gcm::new(Key::<Aes256Gcm>::from_slice(&key));
    let ciphertext = cipher.encrypt(Nonce::from_slice(&nonce), data)
        .map_err(|e| format!("Encryption failure: {}", e))?;
        
    Ok((ciphertext, nonce.to_vec(), key.to_vec()))
}

pub fn decrypt_bytes(ciphertext: &[u8], nonce: &[u8], key: &[u8]) -> Result<Vec<u8>, String> {
    let cipher = Aes256Gcm::new(Key::<Aes256Gcm>::from_slice(key));
    let nonce_slice = Nonce::from_slice(nonce);
    
    cipher.decrypt(nonce_slice, ciphertext)
        .map_err(|e| format!("Decryption failure: {}", e))
}