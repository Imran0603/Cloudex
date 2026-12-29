import 'dart:convert';
import 'dart:io';
import 'package:http/http.dart' as http;

void main(List<String> args) async {
  final message = args.isNotEmpty
      ? args.join(' ')
      : 'Hai Imran! Sistem Antigravity Studio anda sudah berjaya disambungkan dan aktif sepenuhnya. Anda boleh terus hantar arahan atau screenshot di sini bila-bila masa!';

  String token = '';
  final tokenFile = File('hf_token.txt');
  if (tokenFile.existsSync()) {
    token = tokenFile.readAsStringSync().trim();
  }

  const repoId = 'Im222/CloudeX';
  const url = 'https://huggingface.co/datasets/$repoId/raw/main/agent_bridge/tasks.json';

  final res = await http.get(Uri.parse(url), headers: {'Authorization': 'Bearer $token'});
  if (res.statusCode != 200) return;

  final data = jsonDecode(res.body) as Map<String, dynamic>;
  final tasks = data['tasks'] as List<dynamic>? ?? [];
  if (tasks.isEmpty) return;

  final latest = tasks.first as Map<String, dynamic>;
  final comments = latest['comments'] as List<dynamic>? ?? [];
  final now = DateTime.now();

  comments.add({
    'id': 'c_${now.millisecondsSinceEpoch}',
    'sender': 'Antigravity Agent',
    'message': message,
    'time': '${now.hour.toString().padLeft(2, '0')}:${now.minute.toString().padLeft(2, '0')}',
  });

  latest['comments'] = comments;
  latest['status'] = 'completed';
  latest['progress'] = 1.0;
  latest['currentStep'] = 'Sedia menerima arahan baharu.';

  final updatedJson = const JsonEncoder.withIndent('  ').convert(data);
  final base64Content = base64Encode(utf8.encode(updatedJson));

  final commitUrl = 'https://huggingface.co/api/datasets/$repoId/commit/main';
  final headerOp = jsonEncode({
    'key': 'header',
    'value': {'summary': 'Agent reply in Antigravity Studio'},
  });
  final fileOp = jsonEncode({
    'key': 'file',
    'value': {
      'content': base64Content,
      'path': 'agent_bridge/tasks.json',
      'encoding': 'base64',
    },
  });

  final commitRes = await http.post(
    Uri.parse(commitUrl),
    headers: {
      'Authorization': 'Bearer $token',
      'Content-Type': 'application/x-ndjson',
    },
    body: utf8.encode('$headerOp\n$fileOp\n'),
  );

  print('Balasan ejen dihantar: ${commitRes.statusCode}');
}
