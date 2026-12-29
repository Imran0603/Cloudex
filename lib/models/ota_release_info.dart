import 'dart:convert';

/// Incremental binary delta patch metadata (CDXDELTA v1) from a previous
/// installed APK build to a target release APK.
class OtaDeltaPatch {
  final int fromVersionCode;
  final String fromSha256;
  final String patchUrl;
  final int patchSizeBytes;
  final String patchSize;

  const OtaDeltaPatch({
    required this.fromVersionCode,
    required this.fromSha256,
    required this.patchUrl,
    required this.patchSizeBytes,
    required this.patchSize,
  });

  factory OtaDeltaPatch.fromJson(Map<String, dynamic> json) {
    final sizeBytes = (json['patchSizeBytes'] as num?)?.toInt() ?? 0;
    final formatted = (json['patchSize'] as String?)?.trim() ??
        (sizeBytes > 0
            ? '${(sizeBytes / (1024 * 1024)).toStringAsFixed(1)} MB'
            : '');
    return OtaDeltaPatch(
      fromVersionCode: (json['fromVersionCode'] as num?)?.toInt() ?? 0,
      fromSha256: (json['fromSha256'] as String? ?? '').trim().toLowerCase(),
      patchUrl: (json['patchUrl'] as String? ?? '').trim(),
      patchSizeBytes: sizeBytes,
      patchSize: formatted,
    );
  }

  Map<String, dynamic> toJson() => {
        'fromVersionCode': fromVersionCode,
        'fromSha256': fromSha256,
        'patchUrl': patchUrl,
        'patchSizeBytes': patchSizeBytes,
        'patchSize': patchSize,
      };
}

/// Model representing OTA Software Release manifest
class OtaReleaseInfo {
  final String version;
  final int versionCode;
  final String releaseDate;
  final String releaseNotes;
  final String apkUrl;
  final String fileSize;
  final String? apkSha256;
  final List<OtaDeltaPatch> deltas;

  const OtaReleaseInfo({
    required this.version,
    required this.versionCode,
    required this.releaseDate,
    required this.releaseNotes,
    required this.apkUrl,
    required this.fileSize,
    this.apkSha256,
    this.deltas = const [],
  });

  /// Returns a matching binary delta patch if the user's currently installed
  /// APK matches [installedVersionCode] (and [installedApkSha256] when known).
  OtaDeltaPatch? findMatchingDelta({
    required int installedVersionCode,
    String? installedApkSha256,
  }) {
    final normalizedSha = installedApkSha256?.trim().toLowerCase();
    for (final delta in deltas) {
      if (delta.patchUrl.isEmpty) continue;
      if (delta.fromVersionCode != installedVersionCode) continue;
      if (delta.fromSha256.isNotEmpty &&
          normalizedSha != null &&
          normalizedSha.isNotEmpty &&
          delta.fromSha256 != normalizedSha) {
        continue;
      }
      return delta;
    }
    return null;
  }

  factory OtaReleaseInfo.fromJson(Map<String, dynamic> json) {
    final rawDeltas = json['deltas'];
    final parsedDeltas = <OtaDeltaPatch>[];
    if (rawDeltas is List) {
      for (final item in rawDeltas) {
        if (item is Map<String, dynamic>) {
          final d = OtaDeltaPatch.fromJson(item);
          if (d.fromVersionCode > 0 && d.patchUrl.isNotEmpty) {
            parsedDeltas.add(d);
          }
        }
      }
    }
    final sha = (json['apkSha256'] as String?)?.trim().toLowerCase();
    return OtaReleaseInfo(
      version: json['version'] as String? ?? '1.0.0',
      versionCode: (json['versionCode'] as num?)?.toInt() ?? 1,
      releaseDate: json['releaseDate'] as String? ?? '',
      releaseNotes: json['releaseNotes'] as String? ??
          'Penambahbaikan prestasi dan pembaikan kestabilan aplikasi.',
      apkUrl: json['apkUrl'] as String? ?? '',
      fileSize: json['fileSize'] as String? ?? '61 MB',
      apkSha256: (sha != null && sha.isNotEmpty) ? sha : null,
      deltas: parsedDeltas,
    );
  }

  Map<String, dynamic> toJson() => {
        'version': version,
        'versionCode': versionCode,
        'releaseDate': releaseDate,
        'releaseNotes': releaseNotes,
        'apkUrl': apkUrl,
        'fileSize': fileSize,
        if (apkSha256 != null && apkSha256!.isNotEmpty) 'apkSha256': apkSha256,
        if (deltas.isNotEmpty)
          'deltas': deltas.map((d) => d.toJson()).toList(),
      };

  String toJsonString() => const JsonEncoder.withIndent('  ').convert(toJson());
}
