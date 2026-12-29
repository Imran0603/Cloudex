import 'dart:convert';
import 'package:cloudex/services/hf_service.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';

void main() {
  test('HfService deleteFilesBatch & deleteFile squash HF Git history', () async {
    final calls = <Uri>[];
    final client = MockClient((req) async {
      calls.add(req.url);
      if (req.url.path.endsWith('/commit/main')) {
        expect(req.headers['Content-Type'], 'application/x-ndjson');
        expect(req.body, contains('deletedFile'));
        return http.Response(jsonEncode({'commitOid': 'abc123'}), 200);
      }
      if (req.url.path.endsWith('/super-squash/main')) {
        expect(req.headers['Content-Type'], 'application/json');
        return http.Response(jsonEncode({'commitId': 'squashed1'}), 200);
      }
      return http.Response('unexpected', 404);
    });

    final okBatch = await HfService.deleteFilesBatch(
      repoId: 'owner/demo-repo',
      token: 'hf_test_token',
      targetPaths: const ['photos/a.jpg', 'thumbnails/a.png'],
      client: client,
    );
    expect(okBatch, true);
    expect(calls.length, 2);
    expect(calls[0].path, '/api/datasets/owner/demo-repo/commit/main');
    expect(calls[1].path, '/api/datasets/owner/demo-repo/super-squash/main');

    calls.clear();
    final okSingle = await HfService.deleteFile(
      repoId: 'owner/demo-repo',
      token: 'hf_test_token',
      targetPath: 'videos/v.mp4',
      client: client,
    );
    expect(okSingle, true);
    expect(calls.length, 2);
    expect(calls[0].path, '/api/datasets/owner/demo-repo/commit/main');
    expect(calls[1].path, '/api/datasets/owner/demo-repo/super-squash/main');
  });
}
