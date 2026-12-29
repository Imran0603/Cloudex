import 'package:flutter_test/flutter_test.dart';
import 'package:cloudex/services/hf_service.dart';

void main() {
  group('HF 3-Dataset Recovery & Classification', () {
    test('recovers private non-vault phone dataset with real files over empty public dataset', () {
      final result = HfService.classifyThreeDatasetsFromMetadata(
        username: 'user1',
        candidates: const [
          (
            id: 'user1/de11111111111111',
            isPrivate: true,
            paths: ['.cloud_registry.json', '.vault_meta.json', 'vault/secret.enc'],
          ),
          (
            id: 'user1/de22222222222222',
            isPrivate: true,
            paths: ['Photos/img1.jpg', 'Videos/clip.mp4', 'custom_folder/doc.pdf'],
          ),
          (
            id: 'user1/de33333333333333',
            isPrivate: false,
            paths: ['.gitattributes', 'README.md'],
          ),
        ],
      );

      expect(result['vaultRepoId'], 'user1/de11111111111111');
      expect(result['phoneRepoId'], 'user1/de22222222222222');
      expect(result['pcRepoId'], 'user1/de33333333333333');
    });

    test('never assigns empty dataset as phoneRepoId when another dataset holds user files', () {
      final result = HfService.classifyThreeDatasetsFromMetadata(
        username: 'user1',
        candidates: const [
          (
            id: 'user1/deaaaaaaaaaaaaaa',
            isPrivate: true,
            paths: ['.vault_meta.json'],
          ),
          (
            id: 'user1/debbbbbbbbbbbbbb',
            isPrivate: false,
            paths: ['.gitattributes', '.pc_devices.json'],
          ),
          (
            id: 'user1/decccccccccccccc',
            isPrivate: false,
            paths: ['downloads/video.mp4', 'notes/chapter4.pdf', 'photo1.jpg'],
          ),
        ],
      );

      expect(result['vaultRepoId'], 'user1/deaaaaaaaaaaaaaa');
      expect(result['phoneRepoId'], 'user1/decccccccccccccc');
      expect(result['pcRepoId'], 'user1/debbbbbbbbbbbbbb');
    });
  });
}
