import 'dart:convert';
import 'dart:ffi' as ffi;
import 'dart:io';
import 'dart:typed_data';
import 'package:crypto/crypto.dart' as dart_crypto;
import 'btx_package_service.dart';

typedef _Sha256Native = ffi.Pointer<ffi.Char> Function(
    ffi.Pointer<ffi.Uint8>, ffi.IntPtr);
typedef _Sha256Dart = ffi.Pointer<ffi.Char> Function(
    ffi.Pointer<ffi.Uint8>, int);

typedef _ValidateBtxNative = ffi.Pointer<ffi.Char> Function(
    ffi.Pointer<ffi.Uint8>, ffi.IntPtr);
typedef _ValidateBtxDart = ffi.Pointer<ffi.Char> Function(
    ffi.Pointer<ffi.Uint8>, int);

typedef _FreeStringNative = ffi.Void Function(ffi.Pointer<ffi.Char>);
typedef _FreeStringDart = void Function(ffi.Pointer<ffi.Char>);

/// Native Rust FFI bridge for CloudeX Flutter.
/// Loads `libcloudex_rust_bridge.so` (Android/Linux) or `cloudex_rust_bridge.dll` (Windows)
/// when compiled, and falls back transparently to pure Dart when running without the native binary.
class RustEngineService {
  static final RustEngineService instance = RustEngineService._internal();
  RustEngineService._internal() {
    _tryLoadNativeLibrary();
  }

  ffi.DynamicLibrary? _lib;
  _Sha256Dart? _sha256Fn;
  _ValidateBtxDart? _validateBtxFn;
  _FreeStringDart? _freeStrFn;

  bool get isNativeRustActive =>
      _lib != null && _sha256Fn != null && _validateBtxFn != null;

  void _tryLoadNativeLibrary() {
    try {
      if (Platform.isAndroid || Platform.isLinux) {
        _lib = ffi.DynamicLibrary.open('libcloudex_rust_bridge.so');
      } else if (Platform.isWindows) {
        _lib = ffi.DynamicLibrary.open('cloudex_rust_bridge.dll');
      } else if (Platform.isIOS || Platform.isMacOS) {
        _lib = ffi.DynamicLibrary.process();
      }
      if (_lib != null) {
        _sha256Fn = _lib!.lookupFunction<_Sha256Native, _Sha256Dart>(
            'cloudex_sha256_hex');
        _validateBtxFn =
            _lib!.lookupFunction<_ValidateBtxNative, _ValidateBtxDart>(
                'cloudex_validate_btx_json');
        _freeStrFn = _lib!.lookupFunction<_FreeStringNative, _FreeStringDart>(
            'cloudex_free_string');
      }
    } catch (_) {
      _lib = null;
      _sha256Fn = null;
      _validateBtxFn = null;
      _freeStrFn = null;
    }
  }

  /// Fast SHA-256 hex digest using Rust native library when available, else pure Dart.
  String sha256Hex(Uint8List bytes) {
    if (isNativeRustActive) {
      final result = _callRustBytesToString(bytes, _sha256Fn!);
      if (result != null) return result;
    }
    return dart_crypto.sha256.convert(bytes).toString();
  }

  /// Validates a `.btx` or `.zip` package using Rust native engine when available,
  /// returning a normalized JSON map.
  Map<String, dynamic> validateBtxPackage(Uint8List bytes) {
    if (isNativeRustActive) {
      final raw = _callRustBytesToString(bytes, _validateBtxFn!);
      if (raw != null) {
        try {
          return jsonDecode(raw) as Map<String, dynamic>;
        } catch (_) {}
      }
    }
    final fallback = BtxPackageService.inspectBtxBytes(bytes);
    return {
      'isValid': fallback.isValid,
      'sha256': fallback.packageSha256,
      'engine': 'dart-fallback',
      'errorMessage': fallback.errorMessage,
    };
  }

  String? _callRustBytesToString(
    Uint8List bytes,
    ffi.Pointer<ffi.Char> Function(ffi.Pointer<ffi.Uint8>, int) fn,
  ) {
    // Pure dart:ffi allocation without requiring extra package:ffi dependency
    final count = bytes.length;
    if (count == 0) return null;
    try {
      // Use standard C calloc/free via process lookup when available
      final libc = Platform.isWindows
          ? ffi.DynamicLibrary.open('msvcrt.dll')
          : ffi.DynamicLibrary.process();
      final calloc = libc.lookupFunction<
          ffi.Pointer<ffi.Uint8> Function(ffi.IntPtr, ffi.IntPtr),
          ffi.Pointer<ffi.Uint8> Function(int, int)>('calloc');
      final free = libc.lookupFunction<
          ffi.Void Function(ffi.Pointer<ffi.Void>),
          void Function(ffi.Pointer<ffi.Void>)>('free');

      final ptr = calloc(count, 1);
      if (ptr == ffi.nullptr) return null;
      try {
        ptr.asTypedList(count).setAll(0, bytes);
        final outPtr = fn(ptr, count);
        if (outPtr == ffi.nullptr) return null;
        try {
          return _readUtf8CString(outPtr);
        } finally {
          _freeStrFn?.call(outPtr);
        }
      } finally {
        free(ptr.cast());
      }
    } catch (_) {
      return null;
    }
  }

  String _readUtf8CString(ffi.Pointer<ffi.Char> ptr) {
    final u8 = ptr.cast<ffi.Uint8>();
    final codeUnits = <int>[];
    int offset = 0;
    while (true) {
      final byte = (u8 + offset).value;
      if (byte == 0) break;
      codeUnits.add(byte);
      offset++;
    }
    return utf8.decode(codeUnits);
  }
}
