//! CloudeX WebAssembly (.wasm) bindings for Cloudflare Workers & Browser Web Portal.

use wasm_bindgen::prelude::*;

/// Computes SHA-256 hex digest in WebAssembly without server round-trips.
#[wasm_bindgen]
pub fn sha256_hex(bytes: &[u8]) -> String {
    cloudex_core::sha256_hex(bytes)
}

/// Validates a `.btx` or `.zip` package in WebAssembly and returns JSON report string.
#[wasm_bindgen]
pub fn validate_btx_json(bytes: &[u8]) -> String {
    let report = cloudex_core::validate_btx_package(bytes);
    serde_json::to_string(&report).unwrap_or_else(|_| "{\"isValid\":false}".to_string())
}

/// Encrypts a byte chunk with AES-256-GCM (32-byte key, 12-byte nonce).
#[wasm_bindgen]
pub fn encrypt_chunk(key: &[u8], nonce: &[u8], plaintext: &[u8]) -> Result<Vec<u8>, JsValue> {
    cloudex_core::encrypt_aes256_gcm(key, nonce, plaintext)
        .map_err(|e| JsValue::from_str(&e.to_string()))
}

/// Decrypts a byte chunk with AES-256-GCM (32-byte key, 12-byte nonce).
#[wasm_bindgen]
pub fn decrypt_chunk(key: &[u8], nonce: &[u8], ciphertext: &[u8]) -> Result<Vec<u8>, JsValue> {
    cloudex_core::decrypt_aes256_gcm(key, nonce, ciphertext)
        .map_err(|e| JsValue::from_str(&e.to_string()))
}
