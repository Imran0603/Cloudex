/**
 * CloudeX WebAssembly (Rust -> .wasm) Bridge for Cloudflare Workers / Web Portal.
 * Loads compiled `cloudex-wasm` module when present, with automatic Web Crypto fallback.
 */

let wasmModule = null;

export async function initCloudexWasm(wasmInitFn) {
  if (wasmModule) return wasmModule;
  if (typeof wasmInitFn === 'function') {
    wasmModule = await wasmInitFn();
    return wasmModule;
  }
  return null;
}

export async function computeSha256Hex(uint8Array) {
  if (wasmModule && typeof wasmModule.sha256_hex === 'function') {
    return wasmModule.sha256_hex(uint8Array);
  }
  const digest = await crypto.subtle.digest('SHA-256', uint8Array);
  return Array.from(new Uint8Array(digest))
    .map((b) => b.toString(16).padStart(2, '0'))
    .join('');
}

export function validateBtxWithWasm(uint8Array) {
  if (wasmModule && typeof wasmModule.validate_btx_json === 'function') {
    return JSON.parse(wasmModule.validate_btx_json(uint8Array));
  }
  return null;
}
