import 'package:cloudex/services/ai_context_compactor_service.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  test('compactOlderTurns preserves user goals, key facts, and file names', () {
    final older = <Map<String, String>>[
      {'role': 'user', 'text': 'Nama saya Imran. Saya nak bina projek Cloudex v2 dengan bajet RM500.'},
      {'role': 'assistant', 'text': 'Baik Imran! Kita boleh susun pelan projek Cloudex v2 dengan bajet RM500.'},
      {'role': 'user', 'text': 'Tolong semak laporan.pdf dan hasilkan fail ringkasan.docx'},
      {'role': 'assistant', 'text': 'Siap! Ini fail ringkasan anda.\n```file:ringkasan.docx\nIsi laporan\n```'},
    ];

    final localCompact = AiContextCompactorService.compactOlderTurns(
      olderTurns: older,
      compactForLocal: true,
    );
    expect(localCompact, contains('Imran'));
    expect(localCompact, contains('laporan.pdf'));
    expect(localCompact, contains('ringkasan.docx'));
    expect(localCompact.length, lessThanOrEqualTo(540));

    final cloudCompact = AiContextCompactorService.compactOlderTurns(
      olderTurns: older,
      compactForLocal: false,
    );
    expect(cloudCompact, contains('RM500'));
    expect(cloudCompact.length, lessThanOrEqualTo(1450));

    final promptBlock = AiContextCompactorService.buildPromptBlock(
      localCompact,
      isLocal: true,
    );
    expect(promptBlock, startsWith('[RINGKASAN PERBUALAN AWAL]'));
    expect(promptBlock, endsWith('[TAMAT RINGKASAN]'));
  });
}
