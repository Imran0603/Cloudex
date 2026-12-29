// ignore_for_file: avoid_print
import 'dart:convert';
import 'dart:io';

import 'package:http/http.dart' as http;

void main(List<String> args) async {
  final repoId = args.isNotEmpty ? args.first : 'Im222/CloudeX';
  if (!RegExp(r'^[A-Za-z0-9_.-]+/[A-Za-z0-9_.-]+$').hasMatch(repoId)) {
    stderr.writeln('Repo ID tidak sah. Guna format owner/name.');
    exitCode = 2;
    return;
  }

  final configFile = File('ui_config.json');
  if (!configFile.existsSync()) {
    stderr.writeln('ui_config.json tidak ditemui.');
    exitCode = 2;
    return;
  }

  final Map<String, dynamic> config;
  try {
    final decoded = jsonDecode(configFile.readAsStringSync());
    if (decoded is! Map<String, dynamic>) throw const FormatException();
    config = decoded;
    _validateConfig(config);
  } on FormatException {
    stderr.writeln(
        'ui_config.json rosak atau tidak serasi dengan schemaVersion 1.');
    exitCode = 2;
    return;
  }

  var token = args.length > 1 ? args[1].trim() : '';
  if (token.isEmpty) {
    final tokenFile = File('hf_token.txt');
    if (tokenFile.existsSync()) token = tokenFile.readAsStringSync().trim();
  }
  if (token.isEmpty) token = Platform.environment['HF_TOKEN']?.trim() ?? '';
  if (token.isEmpty) {
    stderr.writeln(
        'Token Hugging Face tidak ditemui. Sediakan hf_token.txt atau env HF_TOKEN.');
    exitCode = 2;
    return;
  }

  final operations = [
    jsonEncode({
      'key': 'header',
      'value': {
        'summary':
            'Update CloudeX remote UI config revision ${config['revision']}'
      },
    }),
    jsonEncode({
      'key': 'file',
      'value': {
        'content': base64Encode(
            utf8.encode(const JsonEncoder.withIndent('  ').convert(config))),
        'path': 'app_updates/ui_config.json',
        'encoding': 'base64',
      },
    }),
  ].join('\n');

  try {
    final response = await http
        .post(
          Uri.parse('https://huggingface.co/api/datasets/$repoId/commit/main'),
          headers: {
            'Authorization': 'Bearer $token',
            'Content-Type': 'application/x-ndjson',
          },
          body: utf8.encode('$operations\n'),
        )
        .timeout(const Duration(seconds: 45));
    if (response.statusCode != 200 && response.statusCode != 201) {
      stderr.writeln(
          'Gagal menerbitkan UI config (HTTP ${response.statusCode}). Fail jauh tidak diubah.');
      exitCode = 1;
      return;
    }
    print(
        'Remote UI config revision ${config['revision']} berjaya diterbitkan.');
    print(
        'App akan mengambilnya ketika cold start atau kembali aktif selepas 5 minit.');
  } on Exception catch (error) {
    stderr.writeln('Penerbitan UI config gagal: $error');
    exitCode = 1;
  }
}

void _validateConfig(Map<String, dynamic> config) {
  if (config['schemaVersion'] != 1 ||
      config['revision'] is! int ||
      (config['revision'] as int) < 1) {
    throw const FormatException();
  }

  final minVersion = config['minAppVersionCode'] ?? 1;
  final maxVersion = config['maxAppVersionCode'] ?? 0x7fffffff;
  if (minVersion is! int ||
      maxVersion is! int ||
      minVersion < 1 ||
      maxVersion < minVersion) {
    throw const FormatException();
  }

  if (config['enabled'] != null && config['enabled'] is! bool) {
    throw const FormatException();
  }
  if (config['accent'] != null &&
      !const {'blue', 'violet', 'cyan', 'green', 'orange'}
          .contains(config['accent'])) {
    throw const FormatException();
  }
  if (config['cardStyle'] != null &&
      !const {'solid', 'glass'}.contains(config['cardStyle'])) {
    throw const FormatException();
  }
  if (config['motion'] != null &&
      !const {'ios', 'reduced'}.contains(config['motion'])) {
    throw const FormatException();
  }
  if (config['showStudioShortcut'] != null &&
      config['showStudioShortcut'] is! bool) {
    throw const FormatException();
  }
  if (config['showAlbums'] != null && config['showAlbums'] is! bool) {
    throw const FormatException();
  }
  final homeTitle = config['homeTitle'];
  if (homeTitle != null &&
      (homeTitle is! String ||
          homeTitle.trim().isEmpty ||
          homeTitle.length > 24 ||
          homeTitle.contains(RegExp(r'[\x00-\x1F]')))) {
    throw const FormatException();
  }
}
