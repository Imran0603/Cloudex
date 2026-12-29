import 'dart:io';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:cloudex/screens/cloudex_office_screen.dart';
import 'package:cloudex/services/cloudex_office_engine.dart';

void main() {
  group('CloudeXOfficeEngine Offline Parser, Formula Evaluator & Writer Tests', () {
    late Directory tempDir;

    setUp(() async {
      tempDir = await Directory.systemTemp.createTemp('cloudex_office_test_');
    });

    tearDown(() async {
      try {
        if (await tempDir.exists()) {
          await tempDir.delete(recursive: true);
        }
      } catch (_) {}
    });

    test('classifies Office, LibreOffice, PDF, and text extensions accurately', () {
      expect(CloudeXOfficeEngine.classifyExtension('docx'), OfficeFileKind.word);
      expect(CloudeXOfficeEngine.classifyExtension('odt'), OfficeFileKind.word);
      expect(CloudeXOfficeEngine.classifyExtension('xlsx'), OfficeFileKind.spreadsheet);
      expect(CloudeXOfficeEngine.classifyExtension('ods'), OfficeFileKind.spreadsheet);
      expect(CloudeXOfficeEngine.classifyExtension('csv'), OfficeFileKind.spreadsheet);
      expect(CloudeXOfficeEngine.classifyExtension('pptx'), OfficeFileKind.presentation);
      expect(CloudeXOfficeEngine.classifyExtension('odp'), OfficeFileKind.presentation);
      expect(CloudeXOfficeEngine.classifyExtension('pdf'), OfficeFileKind.pdf);
      expect(CloudeXOfficeEngine.classifyExtension('md'), OfficeFileKind.text);
      expect(CloudeXOfficeEngine.classifyExtension('rtf'), OfficeFileKind.text);
      expect(CloudeXOfficeEngine.classifyExtension('apk'), OfficeFileKind.unsupported);
    });

    test('round-trips DOCX with headings, bold/italic runs, bullets, and tables', () async {
      final doc = OfficeDocument(
        title: 'report.docx',
        blocks: [
          OfficeParagraphBlock(
            headingLevel: 1,
            runs: [OfficeTextRun(text: 'Laporan Makmal', bold: true)],
          ),
          OfficeParagraphBlock(
            runs: [
              OfficeTextRun(text: 'Ujian '),
              OfficeTextRun(text: 'penting', bold: true, italic: true),
            ],
          ),
          OfficeParagraphBlock(
            isListItem: true,
            runs: [OfficeTextRun(text: 'Langkah pertama')],
          ),
          OfficeTableBlock(rows: [
            ['Komponen', 'Nilai'],
            ['Resistor', '10k'],
          ]),
        ],
      );

      final file = File('${tempDir.path}/report.docx');
      await CloudeXOfficeEngine.writeDocx(doc, file);
      expect(await file.exists(), isTrue);

      final parsed = await CloudeXOfficeEngine.parseWordFile(file);
      expect(parsed.blocks.length, equals(4));
      final h1 = parsed.blocks[0] as OfficeParagraphBlock;
      expect(h1.headingLevel, equals(1));
      expect(h1.plainText, equals('Laporan Makmal'));

      final p2 = parsed.blocks[1] as OfficeParagraphBlock;
      expect(p2.runs[1].bold, isTrue);
      expect(p2.runs[1].italic, isTrue);

      final li = parsed.blocks[2] as OfficeParagraphBlock;
      expect(li.isListItem, isTrue);

      final tbl = parsed.blocks[3] as OfficeTableBlock;
      expect(tbl.rows[1][0], equals('Resistor'));
      expect(tbl.rows[1][1], equals('10k'));
    });

    test('round-trips XLSX multi-sheet workbook and evaluates live formulas', () async {
      final sheet = OfficeSheet(
        name: 'Bajet',
        rows: [
          ['Item', 'Harga'],
          ['Sensor', '48'],
          ['ESP32', '54'],
          ['Kabel', '18'],
          ['Jumlah', '=SUM(B2:B4)'],
          ['Purata', '=AVERAGE(B2:B4)'],
          ['Min', '=MIN(B2:B4)'],
          ['Max', '=MAX(B2:B4)'],
          ['Ganda', '=(B2+B3)*2'],
        ],
      );
      final wb = OfficeWorkbook(sheets: [
        sheet,
        OfficeSheet(name: 'Nota', rows: [['Status', 'Aktif']]),
      ]);

      final file = File('${tempDir.path}/bajet.xlsx');
      await CloudeXOfficeEngine.writeXlsx(wb, file);

      final parsed = await CloudeXOfficeEngine.parseSpreadsheetFile(file);
      expect(parsed.sheets.length, equals(2));
      expect(parsed.sheets[0].name, equals('Bajet'));
      expect(parsed.sheets[0].evaluateCell(4, 1), equals('120'));
      expect(parsed.sheets[0].evaluateCell(5, 1), equals('40'));
      expect(parsed.sheets[0].evaluateCell(6, 1), equals('18'));
      expect(parsed.sheets[0].evaluateCell(7, 1), equals('54'));
      expect(parsed.sheets[0].evaluateCell(8, 1), equals('204'));
      expect(parsed.sheets[1].cellAt(0, 1), equals('Aktif'));
    });

    test('round-trips CSV with quoted commas and PPTX presentations', () async {
      final csvFile = File('${tempDir.path}/data.csv');
      await CloudeXOfficeEngine.writeCsv(
        OfficeSheet(name: 'S', rows: [
          ['Nama', 'Catatan'],
          ['Imran', 'Lulus, cemerlang'],
        ]),
        csvFile,
      );
      final csvWb = await CloudeXOfficeEngine.parseSpreadsheetFile(csvFile);
      expect(csvWb.sheets.first.cellAt(1, 1), equals('Lulus, cemerlang'));

      final pptxFile = File('${tempDir.path}/deck.pptx');
      await CloudeXOfficeEngine.writePptx(
        OfficePresentation(slides: [
          OfficeSlide(title: 'Pengenalan', bodyLines: ['Poin 1', 'Poin 2']),
          OfficeSlide(title: 'Kesimpulan', bodyLines: ['Terima kasih']),
        ]),
        pptxFile,
      );
      final parsedDeck =
          await CloudeXOfficeEngine.parsePresentationFile(pptxFile);
      expect(parsedDeck.slides.length, equals(2));
      expect(parsedDeck.slides[0].title, equals('Pengenalan'));
      expect(parsedDeck.slides[0].bodyLines, equals(['Poin 1', 'Poin 2']));
      expect(parsedDeck.slides[1].title, equals('Kesimpulan'));
    });

    testWidgets(
      'CloudeXOfficeScreen renders DOCX & XLSX cleanly in Dark and Light modes',
      (tester) async {
        final docxFile = File('${tempDir.path}/sample.docx');
        await tester.runAsync(() async {
          await CloudeXOfficeEngine.writeDocx(
            OfficeDocument(
              title: 'sample.docx',
              blocks: [
                OfficeParagraphBlock(
                  headingLevel: 1,
                  runs: [OfficeTextRun(text: 'Tajuk Ujian', bold: true)],
                ),
                OfficeParagraphBlock(
                  runs: [OfficeTextRun(text: 'Kandungan dokumen offline.')],
                ),
              ],
            ),
            docxFile,
          );
        });

        tester.view.physicalSize = const Size(360, 780);
        tester.view.devicePixelRatio = 1.0;
        addTearDown(tester.view.resetPhysicalSize);

        await tester.runAsync(() async {
          await tester.pumpWidget(
            MaterialApp(
              theme: ThemeData.dark(),
              home: CloudeXOfficeScreen(
                key: const ValueKey('docx_view'),
                localFile: docxFile,
                displayName: 'sample.docx',
                extension: 'docx',
              ),
            ),
          );
          await Future<void>.delayed(const Duration(milliseconds: 100));
        });
        await tester.pump();

        expect(find.text('WORD'), findsOneWidget);
        expect(find.text('sample.docx'), findsOneWidget);
        expect(find.byTooltip('Sunting'), findsOneWidget);

        // Switch to Light Mode with XLSX
        final xlsxFile = File('${tempDir.path}/calc.xlsx');
        await tester.runAsync(() async {
          await CloudeXOfficeEngine.writeXlsx(
            OfficeWorkbook(sheets: [
              OfficeSheet(name: 'Utama', rows: [
                ['Item', 'Qty'],
                ['A', '10'],
                ['B', '25'],
                ['Total', '=SUM(B2:B3)'],
              ]),
            ]),
            xlsxFile,
          );
          await tester.pumpWidget(
            MaterialApp(
              theme: ThemeData.light(),
              home: CloudeXOfficeScreen(
                key: const ValueKey('xlsx_view'),
                localFile: xlsxFile,
                displayName: 'calc.xlsx',
                extension: 'xlsx',
              ),
            ),
          );
          await Future<void>.delayed(const Duration(milliseconds: 100));
        });
        await tester.pump();

        expect(find.text('SHEET'), findsOneWidget);
        expect(find.text('35'), findsOneWidget);
        expect(find.text('Utama'), findsOneWidget);
      },
    );
  });
}
