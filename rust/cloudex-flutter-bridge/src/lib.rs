//! CloudeX Rust <-> Flutter Native Bridge (C-ABI / flutter_rust_bridge compatible)
//! Exposes high-speed native Rust SHA-256 and BTX package validation to Flutter via dart:ffi.

use std::ffi::CString;
use std::os::raw::c_char;
use std::slice;

/// Computes SHA-256 hex string for `len` bytes at `ptr`.
/// Caller must free the returned string using `cloudex_free_string`.
#[no_mangle]
pub unsafe extern "C" fn cloudex_sha256_hex(ptr: *const u8, len: usize) -> *mut c_char {
    if ptr.is_null() {
        return std::ptr::null_mut();
    }
    let data = slice::from_raw_parts(ptr, len);
    let hex = cloudex_core::sha256_hex(data);
    CString::new(hex)
        .map(|s| s.into_raw())
        .unwrap_or(std::ptr::null_mut())
}

/// Validates a `.btx` or `.zip` archive in memory and returns a JSON report C string.
/// Caller must free the returned string using `cloudex_free_string`.
#[no_mangle]
pub unsafe extern "C" fn cloudex_validate_btx_json(ptr: *const u8, len: usize) -> *mut c_char {
    if ptr.is_null() {
        return std::ptr::null_mut();
    }
    let data = slice::from_raw_parts(ptr, len);
    let report = cloudex_core::validate_btx_package(data);
    let json = serde_json::to_string(&report).unwrap_or_else(|_| "{\"isValid\":false}".to_string());
    CString::new(json)
        .map(|s| s.into_raw())
        .unwrap_or(std::ptr::null_mut())
}

/// Frees a C string previously allocated by `cloudex_sha256_hex` or `cloudex_validate_btx_json`.
#[no_mangle]
pub unsafe extern "C" fn cloudex_free_string(ptr: *mut c_char) {
    if !ptr.is_null() {
        let _ = CString::from_raw(ptr);
    }
}
