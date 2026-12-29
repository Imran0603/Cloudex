//! CloudeX Rust Backend Engine (Axum + Tokio)
//! - Ultra-low RAM concurrent HTTP API
//! - Fast in-memory BTX (.btx / .zip) security & SHA-256 validator
//! - Zero-copy HTTP 206 Partial Content Byte-Range Video Streamer for instant seeking

use axum::{
    body::Body,
    extract::Path,
    http::{header, HeaderMap, StatusCode},
    response::{IntoResponse, Response},
    routing::{get, post},
    Json, Router,
};
use bytes::Bytes;
use cloudex_core::{parse_byte_range, validate_btx_package};
use serde_json::json;
use std::{net::SocketAddr, path::PathBuf};
use tokio::{
    fs::File,
    io::{AsyncReadExt, AsyncSeekExt, SeekFrom},
};
use tokio_util::io::ReaderStream;
use tower_http::cors::{Any, CorsLayer};

/// Default chunk cap per Range response (2 MB) for fast time-to-first-frame & seeking.
const STREAM_CHUNK_BYTES: u64 = 2 * 1024 * 1024;

#[tokio::main]
async fn main() {
    let cors = CorsLayer::new()
        .allow_origin(Any)
        .allow_methods(Any)
        .allow_headers(Any);

    let app = Router::new()
        .route("/health", get(health))
        .route("/api/btx/validate", post(validate_btx_endpoint))
        .route("/api/stream/video/*file_path", get(stream_video_range))
        .layer(cors);

    let port: u16 = std::env::var("CLOUDEX_RUST_PORT")
        .ok()
        .and_then(|v| v.parse().ok())
        .unwrap_or(8787);
    let addr = SocketAddr::from(([0, 0, 0, 0], port));
    println!("CloudeX Rust Server (Axum) listening on http://{addr}");

    let listener = tokio::net::TcpListener::bind(addr)
        .await
        .expect("bind TCP listener");
    axum::serve(listener, app).await.expect("serve Axum");
}

async fn health() -> impl IntoResponse {
    Json(json!({
        "ok": true,
        "engine": "cloudex-server-rust-axum",
        "streaming": "http-206-byte-range"
    }))
}

async fn validate_btx_endpoint(body: Bytes) -> impl IntoResponse {
    if body.is_empty() {
        return (
            StatusCode::BAD_REQUEST,
            Json(json!({ "ok": false, "error": "Empty BTX payload" })),
        );
    }
    let report = validate_btx_package(&body);
    let status = if report.is_valid {
        StatusCode::OK
    } else {
        StatusCode::UNPROCESSABLE_ENTITY
    };
    (status, Json(json!({ "ok": report.is_valid, "report": report })))
}

/// Streams a local or mounted cloud video file using HTTP 206 Partial Content
/// so mobile/web video players can start playback immediately and seek smoothly
/// without buffering the entire file into RAM.
async fn stream_video_range(
    Path(file_path): Path<String>,
    headers: HeaderMap,
) -> Response {
    if file_path.contains("..") {
        return (StatusCode::BAD_REQUEST, "Invalid path").into_response();
    }

    let media_root = std::env::var("CLOUDEX_MEDIA_ROOT").unwrap_or_else(|_| "./media".to_string());
    let full_path = PathBuf::from(media_root).join(&file_path);

    let mut file = match File::open(&full_path).await {
        Ok(f) => f,
        Err(_) => return (StatusCode::NOT_FOUND, "Video not found").into_response(),
    };
    let meta = match file.metadata().await {
        Ok(m) if m.is_file() => m,
        _ => return (StatusCode::NOT_FOUND, "Not a regular file").into_response(),
    };

    let total_len = meta.len();
    let range_str = headers
        .get(header::RANGE)
        .and_then(|v| v.to_str().ok());

    let content_type = if file_path.ends_with(".webm") {
        "video/webm"
    } else if file_path.ends_with(".m3u8") {
        "application/vnd.apple.mpegurl"
    } else {
        "video/mp4"
    };

    if let Some((start, end)) = parse_byte_range(range_str, total_len, STREAM_CHUNK_BYTES) {
        let len = end - start + 1;
        if file.seek(SeekFrom::Start(start)).await.is_err() {
            return (StatusCode::INTERNAL_SERVER_ERROR, "Seek error").into_response();
        }
        let limited = file.take(len);
        let stream = ReaderStream::new(limited);
        return Response::builder()
            .status(StatusCode::PARTIAL_CONTENT)
            .header(header::CONTENT_TYPE, content_type)
            .header(header::ACCEPT_RANGES, "bytes")
            .header(header::CONTENT_LENGTH, len.to_string())
            .header(
                header::CONTENT_RANGE,
                format!("bytes {start}-{end}/{total_len}"),
            )
            .body(Body::from_stream(stream))
            .unwrap();
    }

    let stream = ReaderStream::new(file);
    Response::builder()
        .status(StatusCode::OK)
        .header(header::CONTENT_TYPE, content_type)
        .header(header::ACCEPT_RANGES, "bytes")
        .header(header::CONTENT_LENGTH, total_len.to_string())
        .body(Body::from_stream(stream))
        .unwrap()
}
