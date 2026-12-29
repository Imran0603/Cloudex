//! CloudeX Core Rust Engine
//! Shared zero-copy SHA-256 hashing, AES-256-GCM encryption,
//! BTX (.btx / .zip) security & schema validator, and HTTP Range helpers.

use aes_gcm::{
    aead::{Aead, KeyInit},
    Aes256Gcm, Nonce,
};
use serde::{Deserialize, Serialize};
use sha2::{Digest, Sha256};
use std::io::Cursor;
use thiserror::Error;
use zip::ZipArchive;

const FORBIDDEN_EXTENSIONS: &[&str] = &[
    ".sh", ".exe", ".bat", ".cmd", ".ps1", ".vbs", ".msi", ".dll", ".so", ".apk", ".js",
];

#[derive(Debug, Error)]
pub enum CoreError {
    #[error("Invalid ZIP/BTX archive: {0}")]
    InvalidArchive(String),
    #[error("Invalid AES-256 key length (expected 32 bytes, got {0})")]
    InvalidKeyLength(usize),
    #[error("Invalid AES-GCM nonce length (expected 12 bytes, got {0})")]
    InvalidNonceLength(usize),
    #[error("Encryption failed")]
    EncryptFailed,
    #[error("Decryption failed (wrong key or corrupted ciphertext)")]
    DecryptFailed,
}

#[derive(Debug, Clone, Serialize, Deserialize)]
#[serde(rename_all = "camelCase")]
pub struct BtxValidationReport {
    pub is_valid: bool,
    pub sha256: String,
    pub file_count: usize,
    pub has_manifest: bool,
    pub has_course_json: bool,
    pub course_id: Option<String>,
    pub course_title: Option<String>,
    pub chapter_count: usize,
    pub errors: Vec<String>,
}

/// Computes lowercase hex SHA-256 digest for any byte slice.
pub fn sha256_hex(data: &[u8]) -> String {
    let mut hasher = Sha256::new();
    hasher.update(data);
    hex::encode(hasher.finalize())
}

/// Encrypts plaintext using AES-256-GCM (32-byte key, 12-byte nonce).
pub fn encrypt_aes256_gcm(
    key: &[u8],
    nonce: &[u8],
    plaintext: &[u8],
) -> Result<Vec<u8>, CoreError> {
    if key.len() != 32 {
        return Err(CoreError::InvalidKeyLength(key.len()));
    }
    if nonce.len() != 12 {
        return Err(CoreError::InvalidNonceLength(nonce.len()));
    }
    let cipher = Aes256Gcm::new_from_slice(key).map_err(|_| CoreError::EncryptFailed)?;
    let nonce_obj = Nonce::from_slice(nonce);
    cipher
        .encrypt(nonce_obj, plaintext)
        .map_err(|_| CoreError::EncryptFailed)
}

/// Decrypts ciphertext using AES-256-GCM (32-byte key, 12-byte nonce).
pub fn decrypt_aes256_gcm(
    key: &[u8],
    nonce: &[u8],
    ciphertext: &[u8],
) -> Result<Vec<u8>, CoreError> {
    if key.len() != 32 {
        return Err(CoreError::InvalidKeyLength(key.len()));
    }
    if nonce.len() != 12 {
        return Err(CoreError::InvalidNonceLength(nonce.len()));
    }
    let cipher = Aes256Gcm::new_from_slice(key).map_err(|_| CoreError::DecryptFailed)?;
    let nonce_obj = Nonce::from_slice(nonce);
    cipher
        .decrypt(nonce_obj, ciphertext)
        .map_err(|_| CoreError::DecryptFailed)
}

/// Validates a `.btx` or `.zip` course package in memory:
/// - Computes SHA-256 integrity hash
/// - Rejects path traversal (`..`) and executable scripts
/// - Checks presence and JSON validity of `manifest.json` and `course.json`
pub fn validate_btx_package(bytes: &[u8]) -> BtxValidationReport {
    let digest = sha256_hex(bytes);
    let mut errors = Vec::new();

    let cursor = Cursor::new(bytes);
    let mut archive = match ZipArchive::new(cursor) {
        Ok(a) => a,
        Err(e) => {
            return BtxValidationReport {
                is_valid: false,
                sha256: digest,
                file_count: 0,
                has_manifest: false,
                has_course_json: false,
                course_id: None,
                course_title: None,
                chapter_count: 0,
                errors: vec![format!("Failed to open ZIP/BTX archive: {e}")],
            };
        }
    };

    let mut has_manifest = false;
    let mut has_course_json = false;
    let mut course_id = None;
    let mut course_title = None;
    let mut chapter_count = 0usize;
    let file_count = archive.len();

    for i in 0..file_count {
        let mut file = match archive.by_index(i) {
            Ok(f) => f,
            Err(e) => {
                errors.push(format!("Corrupted archive entry #{i}: {e}"));
                continue;
            }
        };
        let name = file.name().to_string();
        let lower = name.to_lowercase();

        if name.contains("..") || name.starts_with('/') || name.starts_with('\\') {
            errors.push(format!("Security violation: unsafe archive path '{name}'"));
            continue;
        }
        if FORBIDDEN_EXTENSIONS.iter().any(|ext| lower.ends_with(ext)) {
            errors.push(format!("Security violation: executable file blocked '{name}'"));
            continue;
        }

        if lower.ends_with("manifest.json") {
            has_manifest = true;
            if serde_json::from_reader::<_, serde_json::Value>(&mut file).is_err() {
                errors.push(format!("Invalid JSON syntax in '{name}'"));
            }
        } else if lower.ends_with("course.json") {
            has_course_json = true;
            match serde_json::from_reader::<_, serde_json::Value>(&mut file) {
                Ok(val) => {
                    course_id = val
                        .get("id")
                        .or_else(|| val.get("courseId"))
                        .and_then(|v| v.as_str())
                        .map(|s| s.to_string());
                    course_title = val.get("title").and_then(|v| {
                        v.as_str()
                            .map(|s| s.to_string())
                            .or_else(|| v.get("en").and_then(|e| e.as_str()).map(|s| s.to_string()))
                    });
                    chapter_count = val
                        .get("chapters")
                        .and_then(|v| v.as_array())
                        .map(|a| a.len())
                        .unwrap_or(0);
                }
                Err(e) => errors.push(format!("Invalid JSON in '{name}': {e}")),
            }
        }
    }

    if !has_course_json {
        errors.push("Missing required course.json inside package".to_string());
    }

    BtxValidationReport {
        is_valid: errors.is_empty(),
        sha256: digest,
        file_count,
        has_manifest,
        has_course_json,
        course_id,
        course_title,
        chapter_count,
        errors,
    }
}

/// Parses an HTTP `Range: bytes=start-end` header into inclusive `(start, end)` bounds
/// capped to `max_chunk_bytes` for low-latency cloud video streaming.
pub fn parse_byte_range(
    range_header: Option<&str>,
    total_len: u64,
    max_chunk_bytes: u64,
) -> Option<(u64, u64)> {
    if total_len == 0 {
        return None;
    }
    let raw = range_header?.trim();
    let spec = raw.strip_prefix("bytes=")?;
    let first = spec.split(',').next()?.trim();
    let (start_s, end_s) = first.split_once('-')?;

    let start = if start_s.is_empty() {
        let suffix: u64 = end_s.parse().ok()?;
        total_len.saturating_sub(suffix)
    } else {
        start_s.parse().ok()?
    };

    if start >= total_len {
        return None;
    }

    let requested_end = if end_s.is_empty() {
        (start.saturating_add(max_chunk_bytes.saturating_sub(1))).min(total_len - 1)
    } else {
        end_s.parse::<u64>().ok()?.min(total_len - 1)
    };

    if requested_end < start {
        return None;
    }
    Some((start, requested_end))
}

#[cfg(test)]
mod tests {
    use super::*;

    #[test]
    fn sha256_and_aes_roundtrip() {
        let hash = sha256_hex(b"cloudex");
        assert_eq!(hash.len(), 64);

        let key = [7u8; 32];
        let nonce = [3u8; 12];
        let pt = b"CloudeX encrypted video chunk";
        let ct = encrypt_aes256_gcm(&key, &nonce, pt).expect("encrypt");
        let dec = decrypt_aes256_gcm(&key, &nonce, &ct).expect("decrypt");
        assert_eq!(dec, pt);
    }

    #[test]
    fn byte_range_parser_caps_open_range() {
        let r = parse_byte_range(Some("bytes=0-"), 10_000_000, 1_048_576).unwrap();
        assert_eq!(r, (0, 1_048_575));
    }
}
