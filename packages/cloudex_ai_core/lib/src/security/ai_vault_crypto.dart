import 'dart:convert';
import 'dart:math';
import 'dart:typed_data';
import 'package:crypto/crypto.dart';

/// Zero-knowledge authenticated encryption for AI Vault synchronization.
///
/// Format: JSON envelope `{v: "CLDXAIV1", salt, nonce, ct, mac}`
/// - Key derivation: PBKDF2-HMAC-SHA256 (12,000 iterations) -> 64 bytes
///   split into 32-byte encryption key + 32-byte MAC key.
/// - Stream cipher: HMAC-SHA256-CTR with random 16-byte nonce.
/// - Integrity: Encrypt-then-MAC (HMAC-SHA256 over header + salt + nonce + ct).
class AiVaultCrypto {
  static const String envelopeVersion = 'CLDXAIV1';
  static const int pbkdf2Iterations = 12000;

  static Uint8List randomBytes(int length) {
    final rng = Random.secure();
    final out = Uint8List(length);
    for (int i = 0; i < length; i++) {
      out[i] = rng.nextInt(256);
    }
    return out;
  }

  static Uint8List _pbkdf2Sha256({
    required String passphrase,
    required Uint8List salt,
    int iterations = pbkdf2Iterations,
    int keyLength = 64,
  }) {
    final hmac = Hmac(sha256, utf8.encode(passphrase));
    final blocks = (keyLength + 31) ~/ 32;
    final builder = BytesBuilder(copy: false);
    for (int block = 1; block <= blocks; block++) {
      final input = Uint8List(salt.length + 4);
      input.setRange(0, salt.length, salt);
      input[salt.length] = (block >> 24) & 0xff;
      input[salt.length + 1] = (block >> 16) & 0xff;
      input[salt.length + 2] = (block >> 8) & 0xff;
      input[salt.length + 3] = block & 0xff;

      var u = Uint8List.fromList(hmac.convert(input).bytes);
      final t = Uint8List.fromList(u);
      for (int i = 1; i < iterations; i++) {
        u = Uint8List.fromList(hmac.convert(u).bytes);
        for (int j = 0; j < t.length; j++) {
          t[j] ^= u[j];
        }
      }
      builder.add(t);
    }
    return Uint8List.fromList(builder.toBytes().sublist(0, keyLength));
  }

  static Uint8List _keystreamXor({
    required Uint8List encKey,
    required Uint8List nonce,
    required Uint8List data,
  }) {
    final out = Uint8List(data.length);
    final hmac = Hmac(sha256, encKey);
    int offset = 0;
    int counter = 0;
    while (offset < data.length) {
      final blockIn = Uint8List(nonce.length + 4);
      blockIn.setRange(0, nonce.length, nonce);
      blockIn[nonce.length] = (counter >> 24) & 0xff;
      blockIn[nonce.length + 1] = (counter >> 16) & 0xff;
      blockIn[nonce.length + 2] = (counter >> 8) & 0xff;
      blockIn[nonce.length + 3] = counter & 0xff;
      final ks = hmac.convert(blockIn).bytes;
      final n = min(ks.length, data.length - offset);
      for (int i = 0; i < n; i++) {
        out[offset + i] = data[offset + i] ^ ks[i];
      }
      offset += n;
      counter++;
    }
    return out;
  }

  static bool _constantTimeEquals(List<int> a, List<int> b) {
    if (a.length != b.length) return false;
    int diff = 0;
    for (int i = 0; i < a.length; i++) {
      diff |= a[i] ^ b[i];
    }
    return diff == 0;
  }

  static String encryptJson({
    required Map<String, dynamic> payload,
    required String passphrase,
  }) {
    if (passphrase.trim().length < 4) {
      throw ArgumentError('Vault passphrase must be at least 4 characters.');
    }
    final salt = randomBytes(16);
    final nonce = randomBytes(16);
    final derived = _pbkdf2Sha256(passphrase: passphrase, salt: salt);
    final encKey = derived.sublist(0, 32);
    final macKey = derived.sublist(32, 64);

    final plainBytes = Uint8List.fromList(utf8.encode(jsonEncode(payload)));
    final ct = _keystreamXor(encKey: encKey, nonce: nonce, data: plainBytes);

    final macInput = BytesBuilder(copy: false)
      ..add(utf8.encode(envelopeVersion))
      ..add(salt)
      ..add(nonce)
      ..add(ct);
    final mac = Hmac(sha256, macKey).convert(macInput.toBytes()).bytes;

    return jsonEncode({
      'v': envelopeVersion,
      'salt': base64Encode(salt),
      'nonce': base64Encode(nonce),
      'ct': base64Encode(ct),
      'mac': base64Encode(mac),
    });
  }

  static Map<String, dynamic> decryptJson({
    required String envelopeJson,
    required String passphrase,
  }) {
    final decoded = jsonDecode(envelopeJson);
    if (decoded is! Map<String, dynamic> || decoded['v'] != envelopeVersion) {
      throw const FormatException('Invalid AI Vault envelope format.');
    }
    final salt = base64Decode((decoded['salt'] ?? '').toString());
    final nonce = base64Decode((decoded['nonce'] ?? '').toString());
    final ct = base64Decode((decoded['ct'] ?? '').toString());
    final expectedMac = base64Decode((decoded['mac'] ?? '').toString());

    final derived = _pbkdf2Sha256(passphrase: passphrase, salt: salt);
    final encKey = derived.sublist(0, 32);
    final macKey = derived.sublist(32, 64);

    final macInput = BytesBuilder(copy: false)
      ..add(utf8.encode(envelopeVersion))
      ..add(salt)
      ..add(nonce)
      ..add(ct);
    final actualMac = Hmac(sha256, macKey).convert(macInput.toBytes()).bytes;
    if (!_constantTimeEquals(actualMac, expectedMac)) {
      throw StateError('Vault decryption failed: wrong passphrase or tampered data.');
    }

    final plain = _keystreamXor(encKey: encKey, nonce: nonce, data: ct);
    final result = jsonDecode(utf8.decode(plain));
    if (result is! Map<String, dynamic>) {
      throw const FormatException('Decrypted AI Vault payload is corrupted.');
    }
    return result;
  }
}

/// SSRF & credential-leak protection for custom AI provider endpoints.
class AiEndpointSecurity {
  static String? validateEndpointUrl(
    String rawUrl, {
    bool allowLocalhost = false,
  }) {
    final uri = Uri.tryParse(rawUrl.trim());
    if (uri == null || !uri.hasScheme || uri.host.isEmpty) {
      return 'Endpoint URL is malformed.';
    }
    final scheme = uri.scheme.toLowerCase();
    if (scheme != 'https' && !(allowLocalhost && scheme == 'http')) {
      return 'Only HTTPS endpoints are permitted for remote AI providers.';
    }

    final host = uri.host.toLowerCase();
    final isLoopback = host == 'localhost' ||
        host == '127.0.0.1' ||
        host == '::1' ||
        host == '0.0.0.0';
    if (isLoopback) {
      return allowLocalhost
          ? null
          : 'Loopback endpoints are blocked to prevent SSRF.';
    }

    // Block cloud metadata endpoints and private RFC1918/link-local ranges
    if (host == '169.254.169.254' ||
        host == 'metadata.google.internal' ||
        host.endsWith('.internal')) {
      return 'Cloud metadata and internal hosts are blocked (SSRF protection).';
    }
    final ipv4 = RegExp(r'^(\d{1,3})\.(\d{1,3})\.(\d{1,3})\.(\d{1,3})$')
        .firstMatch(host);
    if (ipv4 != null) {
      final a = int.parse(ipv4.group(1)!);
      final b = int.parse(ipv4.group(2)!);
      final isPrivate = a == 10 ||
          (a == 172 && b >= 16 && b <= 31) ||
          (a == 192 && b == 168) ||
          (a == 169 && b == 254) ||
          a == 127 ||
          a == 0;
      if (isPrivate && !allowLocalhost) {
        return 'Private IP ranges are blocked for remote custom endpoints (SSRF protection).';
      }
    }
    return null;
  }

  /// Redacts any secret-like tokens before writing diagnostics or error strings.
  static String redactSecrets(String raw) {
    return raw
        .replaceAll(RegExp(r'(sk-[a-zA-Z0-9_\-]{12,})'), 'sk-***REDACTED***')
        .replaceAll(RegExp(r'(AIza[0-9A-Za-z\-_]{20,})'), 'AIza***REDACTED***')
        .replaceAll(RegExp(r'(gsk_[a-zA-Z0-9]{16,})'), 'gsk_***REDACTED***')
        .replaceAll(RegExp(r'(Bearer\s+)[A-Za-z0-9._\-]{16,}'),
            r'$1***REDACTED***');
  }
}
