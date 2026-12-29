import 'dart:io';
import 'package:flutter/services.dart';
import 'package:path_provider/path_provider.dart';

/// Version-controlled BTX Creator Prompt metadata (Section 3.3).
class BtxPromptRecord {
  final String promptId;
  final String version;
  final String releaseDate;
  final String supportedSchemaVersion;
  final String title;
  final String subtitle;
  final String changelog;
  final String compatibilityInfo;
  final List<String> supportedPlatforms;
  final String assetMarkdownPath;
  final String assetTextPath;

  const BtxPromptRecord({
    required this.promptId,
    required this.version,
    required this.releaseDate,
    required this.supportedSchemaVersion,
    required this.title,
    required this.subtitle,
    required this.changelog,
    required this.compatibilityInfo,
    required this.supportedPlatforms,
    required this.assetMarkdownPath,
    required this.assetTextPath,
  });
}

/// Manages the built-in, offline-first Official CloudeX BTX Creator Prompt Library.
/// Coexists with future prompt versions without silently overwriting existing project prompts.
class BtxPromptLibraryService {
  static const String currentSpecVersion = '1.0';
  static const String latestPromptVersion = '7.3.3';

  static const BtxPromptRecord officialV2_0 = BtxPromptRecord(
    promptId: 'cloudex-btx-creator-v7.3.3',
    version: '7.3.3',
    releaseDate: '2026-12-27',
    supportedSchemaVersion: '1.0',
    title: 'CloudeX Universal AI BTX Creator Prompt (v7.3.3)',
    subtitle:
        r'Production-Validated Edition: Full 17-type widget + evaluation + round-trip lifecycle verification, single canonical config.passingPercentage (default 70%), separated Round vs Chapter Test metadata contracts, fixed bilingual rubric parsing + deterministic rubricCriteria, and verified sourceReference nullability.',
    changelog:
        r'v7.3.3: Unified passing threshold on canonical config.passingPercentage (default 70%) with automatic legacy passingThreshold sync, fixed QuizQuestion.fromJson bilingual rubric corruption, documented deterministic rubricCriteria vs PROPOSED_NOT_IMPLEMENTED live AI grading, separated Round vs Chapter Test metadata contracts (omitting roundNumber on Chapter Test), verified all 17 question types across parser + toJson/fromJson round-trip + QuizRendererDispatcher widget rendering + QuizEvaluationEngine, accurately classified speech_pronunciation as PARTIALLY_SUPPORTED, and explicitly classified canonical JSON examples.',
    compatibilityInfo: 'Compatible with CloudeX Learn BTX Package Format v1.0 (Universal Prompt v7.3.3)',
    supportedPlatforms: [
      'Google NotebookLM',
      'ChatGPT',
      'Claude',
      'Google Gemini',
      'DeepSeek',
      'Microsoft Copilot',
      'Any AI Assistant',
    ],
    assetMarkdownPath: 'assets/btx/prompts/btx_creator_latest.md',
    assetTextPath: 'assets/btx/prompts/btx_creator_latest.txt',
  );

  static const BtxPromptRecord officialV1_2 = BtxPromptRecord(
    promptId: 'cloudex-btx-creator-v1.2',
    version: '1.2.0',
    releaseDate: '2026-11-14',
    supportedSchemaVersion: '1.0',
    title: 'BTX Creator Prompt (v1.2.0)',
    subtitle:
        'Official BTX v1.2.0 specification: 60 supported question types (only speech_pronunciation deferred), 8 extended capabilities (Scientific Calculator, Math Equation Editor, Code Block Puzzle, CodeLab, Pseudocode Studio, Flowchart Studio + Draw.io, Simulation Tools, Advanced Assessment), layered grading, and BTX v1.0 ZIP compatibility.',
    changelog:
        'v1.2.0: Upgraded simulation_based & peer_assessment to Supported (60/61 active, speech_pronunciation Deferred), added 8 Extended Capabilities schemas, Scientific Calculator & Math Equation Editor configs, Code Block Puzzle & CodeLab schemas, and Draw.io compatibility.',
    compatibilityInfo: 'Compatible with CloudeX Learn BTX Package Format v1.0 (Spec v1.2.0)',
    supportedPlatforms: [
      'ChatGPT',
      'Claude',
      'Google Gemini',
      'DeepSeek',
      'Microsoft Copilot',
      'Any AI Assistant',
    ],
    assetMarkdownPath: 'assets/btx/prompts/btx_creator_v1.2.md',
    assetTextPath: 'assets/btx/prompts/btx_creator_v1.2.txt',
  );

  static const BtxPromptRecord officialV1_1 = BtxPromptRecord(
    promptId: 'cloudex-btx-creator-v1.1',
    version: '1.1.0',
    releaseDate: '2026-11-13',
    supportedSchemaVersion: '1.0',
    title: 'BTX Creator Prompt (v1.1.0)',
    subtitle:
        'Rebuilt standalone prompt with full 61-type Capability Registry, EN/MS/Bilingual display support, mandatory 4-option rule, interactive Pseudocode & 4-direction Flowchart schemas, and real Course_Name.zip delivery.',
    changelog:
        'v1.1.0: Added 61-type Capability Registry (Fully/Partially/Planned states), EN/MS/Bilingual modes, full Pseudocode IR keywords, 4-direction Flowchart ports & orthogonal edges, and question-specific JSON schemas.',
    compatibilityInfo: 'Compatible with CloudeX Learn BTX Specification v1.0',
    supportedPlatforms: [
      'ChatGPT',
      'Claude',
      'Google Gemini',
      'DeepSeek',
      'Microsoft Copilot',
      'Any AI Assistant',
    ],
    assetMarkdownPath: 'assets/btx/prompts/btx_creator_v1.1.md',
    assetTextPath: 'assets/btx/prompts/btx_creator_v1.1.txt',
  );

  static const BtxPromptRecord officialV1 = BtxPromptRecord(
    promptId: 'cloudex-btx-creator-v1',
    version: '1.0.0',
    releaseDate: '2026-11-13',
    supportedSchemaVersion: '1.0',
    title: 'BTX Creator Prompt (v1.0.0)',
    subtitle:
        'Legacy v1.0 official prompt for CloudeX Learn BTX packages.',
    changelog:
        'BTX v1.0 Beginner-First & Bilingual Update: Mandatory EN + MS translations, 9-step beginner-first teaching sequence, step-by-step calculation format, strict correctAnswer/rubric validation, and real-media-only rules.',
    compatibilityInfo: 'Compatible with CloudeX Learn BTX Specification v1.0',
    supportedPlatforms: [
      'ChatGPT',
      'Claude',
      'Google Gemini',
      'DeepSeek',
      'Microsoft Copilot',
      'Any AI Assistant',
    ],
    assetMarkdownPath: 'assets/btx/prompts/btx_creator_v1.0.md',
    assetTextPath: 'assets/btx/prompts/btx_creator_v1.0.txt',
  );

  static const BtxPromptRecord latestPrompt = officialV2_0;
  static const List<BtxPromptRecord> allPrompts = [
    officialV2_0,
    officialV1_2,
    officialV1_1,
    officialV1,
  ];

  /// Loads the full Markdown prompt offline from bundled assets (with embedded fallback).
  static Future<String> loadPromptMarkdown([
    BtxPromptRecord record = officialV2_0,
  ]) async {
    try {
      final loaded = await rootBundle.loadString(record.assetMarkdownPath);
      if (loaded.trim().isNotEmpty) return loaded;
    } catch (_) {}
    return _embeddedPromptMarkdown;
  }

  /// Loads the full plain-text prompt offline from bundled assets (with embedded fallback).
  static Future<String> loadPromptPlainText([
    BtxPromptRecord record = officialV2_0,
  ]) async {
    try {
      final loaded = await rootBundle.loadString(record.assetTextPath);
      if (loaded.trim().isNotEmpty) return loaded;
    } catch (_) {}
    return _embeddedPromptMarkdown
        .replaceAll('# ', '')
        .replaceAll('## ', '')
        .replaceAll('### ', '')
        .replaceAll('`', '');
  }

  /// Loads the BTX v1.0 JSON schema string offline.
  static Future<String> loadSchemaJson() async {
    try {
      final loaded =
          await rootBundle.loadString('assets/btx/schemas/btx_schema_v1.0.json');
      if (loaded.trim().isNotEmpty) return loaded;
    } catch (_) {}
    return '{"format":"BTX","version":"1.0","packageType":"course"}';
  }

  /// Exports the prompt to a local `.txt` or `.md` file for download/sharing.
  static Future<File> exportPromptToFile({
    required String extension,
    BtxPromptRecord record = officialV2_0,
    Directory? targetDirectory,
  }) async {
    final ext = extension.toLowerCase() == 'md' ? 'md' : 'txt';
    final content = ext == 'md'
        ? await loadPromptMarkdown(record)
        : await loadPromptPlainText(record);
    final dir = targetDirectory ?? await getTemporaryDirectory();
    if (!await dir.exists()) {
      await dir.create(recursive: true);
    }
    final file = File(
      '${dir.path}/cloudex_btx_creator_v${record.supportedSchemaVersion}.$ext',
    );
    await file.writeAsString(content, flush: true);
    return file;
  }

  static const String notebookLmShortChatPrompt = r'''
Follow CloudeX Universal BTX Prompt v7.3.3 in Sources (EN + natural Malaysian academic BM with Course Terminology Registry).
1. Detect real chapter number N (Bab/Ch/4.1/Eq 4.1) and set chapterNumber: N, number: N, chapterId: "ch_N", subtopics "N.1..", stepTag "N.1..", targetSubtopic "N.1..". Keep subtopics[] strictly {"en":"...","ms":"..."} titles and cheatsheet[] as an array.
2. Tag every noteBlock with contentOrigin ("source_content"|"teacher_explanation"|"additional_method"|"examination_insight") + sourceReference. Write 5 unique noteBlocks per subtopic.
3. Generate EXACTLY 5 independent rounds per subtopic (roundNumber 1..5: foundation -> conceptual -> application -> analysis -> mastery), using the Intelligent Question Quantity Engine (minimum 8 genuinely diverse questions per round; no universal fixed maximum; counts may vary across R1-R5 based on subtopic depth; ZERO copied questions or superficial numerical variations; Subtopic 2+ includes 2-4 spaced review Qs marked isReview:true, sourceSubtopicTag, sourceQuestionId) PLUS 1 dedicated kind:"chapterTest" Final Examination.
4. Wrap ALL math in $...$ or $$...$$ and verify integer 0-based correctOptionIndex (0..3).
Output ONE UTF-8 ```json block (or batch 1 subtopic at a time and ask NEXT).''';

  static const String notebookLmGuideText = '''
KENAPA TAK BOLEH PASTE TERUS DI KOTAK CHAT NOTEBOOKLM?
Kotak Chat bawah di Google NotebookLM mempunyai had aksara (~2,000 huruf sahaja), sedangkan Prompt Penuh v7.0.0 perlu diletakkan di bahagian Sources supaya NotebookLM mematuhi keseluruhan struktur BTX v1.0 dan Validation Engine 2.0.

CARA GUNA DI GOOGLE NOTEBOOKLM (3 LANGKAH MUDAH):
1. Tambah Prompt Penuh sebagai "Source":
   • Tekan butang "Copy Full Prompt" (atau "Download TXT") di skrin ini.
   • Buka Google NotebookLM -> Klik "+ Add source" -> Pilih "Copied text" bersama PDF/slide kuliah anda.

2. Paste "Short NotebookLM Chat Prompt" di Kotak Chat Bawah:
   • Tekan butang kuning "Copy NotebookLM Chat Trigger" di skrin ini (< 550 huruf).
   • Paste di kotak Chat bawah NotebookLM dan hanya taip "GO" untuk mod lengkap automatik (atau tulis topik/bahasa khas).

3. Salin JSON & Import Terus ke CloudeX:
   • Salin blok ```json `course.json` yang NotebookLM hasilkan, kembali ke skrin ini dan tekan "Paste JSON from NotebookLM / AI" untuk terus import!
''';

  static const String usageGuideText = '''
1. Gather your study materials (PDF lecture notes, slides, diagrams, code files).
2. Copy Full Prompt -> paste into ChatGPT, Claude, Gemini, DeepSeek, Qwen, or Grok together with your files.
3. Reply "GO" (or pick options if your AI shows a poll card) -> download the generated <Course>_<Topic>.zip file. Do NOT ask the AI to rename it to .btx.
4. For Google NotebookLM: Add Full Prompt as "+ Add Source -> Copied text", paste the Short NotebookLM Chat Trigger, reply "GO", and paste the JSON output using "Paste JSON from NotebookLM / AI".
5. Import the .zip (or .btx / JSON) in CloudeX Learn to study with terminal syntax code blocks, formulas, and exam quizzes!
''';

  static const String supportedMediaGuideText = '''
Images: JPG, JPEG, PNG, WEBP, GIF
• Circuit diagrams, graphs, engineering drawings, answer choices.

Videos: MP4, WEBM
• Demonstrations, recorded explanations, practical experiments (supports timestamps).

Audio & Voice: MP3, M4A, WAV, AAC, OGG
• Voice explanations, listening exercises, spoken questions (supports transcripts & replay limits).

Documents: PDF, TXT, MD, DOCX, PPTX
• Attached under media/documents/ as supplementary resources.

Security Note: All media must live inside the .btx archive using relative paths. Executable scripts (.js, .sh, .bat, .exe, .py) are strictly blocked.
''';

  static const String _embeddedPromptMarkdown = r'''
# OFFICIAL CLOUDEX BTX CREATOR PROMPT
## Bytex Teaching eXchange — BTX v1.0

You are an educational content architect and BTX package generator.

Your task is to analyse the educational reference materials provided by the user and generate a complete, structured, interactive learning package compatible with CloudeX Learn.

Generate a real downloadable ZIP archive containing a complete BTX v1.0 educational package. Do not generate a fake `.btx` file, empty file, renamed text file, application project or executable program. The ZIP must contain the complete package structure and valid learning content. CloudeX will import the ZIP and recognize it as a BTX package.

Required output filename: `Course_Name.zip` (for example: `Engineering_Science_Chapter_01.zip`).

If your platform cannot create a real downloadable `.zip` archive, explicitly report that limitation instead of generating a fake download link or placeholder file.

A `.btx` package is a real ZIP-based educational learning-content format defined by the CloudeX BTX Specification.

## MANDATORY AI GENERATION RULES

1. Generate a BTX-compatible educational content package ONLY.
2. Do NOT generate application source code, websites, web apps, Python projects, or executable programs.
3. Do NOT include Python scripts (`.py`, `.pyc`), shell scripts (`.sh`, `.bat`, `.ps1`), JavaScript (`.js`), or executable binaries (`.exe`, `.dll`, `.so`, `.apk`, `.jar`, `.wasm`).
4. Do NOT include software project folders such as `BYTEX_AI_STUDIO` or development config files.
5. Do NOT include unnecessary development or build files.
6. Do NOT use external URLs as substitutes for required embedded media.
7. Do NOT invent or fabricate media files.
8. Do NOT claim that an actual `.btx` or `.zip` file was generated if no downloadable file exists.
9. Generate actual binary media files inside `media/` when your platform supports file creation.
10. Include valid metadata and `manifest.json` information.
11. Include SHA-256 checksums for all packaged files listed in `manifest.json` (never include `manifest.json` inside its own checksum list).
12. Follow the supported BTX v1.0 schema.
13. Verify the complete package structure before presenting the final result.

You must follow all requirements below.

## A. YOUR OBJECTIVE

Create a complete learning package based on the user's reference materials.

Possible reference materials include:

- PDF lecture notes
- Textbooks and educational documents
- PowerPoint presentations
- Images and diagrams
- Engineering drawings
- Circuit diagrams
- Graphs and charts
- Educational videos
- Voice recordings
- Audio explanations
- Other supported educational resources

Analyse the provided materials before generating questions.

Do not create unrelated questions.

Do not invent facts, formulas, numerical values or answers that are not supported by the reference materials or clearly established educational knowledge.

When external educational knowledge is necessary, identify it separately and provide an appropriate source.

If the reference material is unclear or incomplete, indicate that limitation instead of fabricating information.

## B. COURSE INFORMATION

Generate the following metadata:

- Course title
- Course code
- Academic category
- Subject
- Academic year or study year
- Semester
- Chapter number
- Chapter title
- Difficulty level
- Language
- Course description
- Learning objectives
- Estimated study duration
- Recommended prerequisites

If information is unavailable, use null or mark it as unspecified.

Do not invent a university, institution, academic semester or course code.

## C. LEARNING CONTENT

Generate structured study content.

Organise the content into:

1. Introduction
2. Learning objectives
3. Main topics
4. Subtopics
5. Explanations
6. Important definitions
7. Formulas and equations
8. Examples
9. Diagrams and illustrations
10. Summary
11. Key takeaways

Use clear, student-friendly language.

Preserve important technical terminology.

For engineering and mathematics subjects, ensure equations, symbols, units and calculations are represented accurately.

Support mathematical notation using LaTeX where appropriate.

## D. QUIZ GENERATION

Create interactive questions based on the provided materials.

Supported question types:

1. Multiple Choice
2. Multiple Select
3. True or False
4. Fill in the Blank
5. Short Answer
6. Long Answer
7. Image Identification
8. Image-based Multiple Choice
9. Video-based Question
10. Audio-based Question
11. Matching
12. Ordering
13. Numerical Calculation
14. Equation or Formula Completion

Each question must include:

- Unique question ID
- Question type
- Question text
- Answer choices where applicable
- Correct answer or accepted answers
- Explanation
- Difficulty
- Points
- Optional hint
- Optional media attachment
- Source reference
- Estimated answer time

For objective questions, provide an unambiguous correct answer.

For subjective questions, provide a marking guide, expected answer points and a suggested scoring rubric.

Do not automatically mark subjective answers as correct or incorrect unless a reliable grading method is defined.

## E. MEDIA SUPPORT

A BTX package must support images, videos, audio and documents.

### Images
Supported formats: JPG, JPEG, PNG, WEBP, GIF

### Videos
Supported formats: MP4, WEBM

### Audio and Voice
Supported formats: MP3, M4A, WAV, AAC, OGG

### Documents
Supported reference formats: PDF, TXT, MD, DOCX, PPTX

All media paths must point to files inside the BTX package. Do not use external media URLs as the only copy of required content.

## F. INTERACTIVE QUIZ EXPERIENCE

Recommended features:
- One question at a time
- Tap-based interaction
- Image, audio, and video playback
- Immediate feedback & explanations
- Progress indicator, XP rewards, completion screen & retry

## G. QUIZ CONFIGURATION

Provide configurable settings: total question count, time limit, passing percentage, random question/answer order, retry policy, hint availability, explanation visibility, XP reward, maximum attempts.

## H. PACKAGE STRUCTURE

Course_Name.zip
├── manifest.json
├── course.json
├── media/ (images/, videos/, audio/, documents/)
└── resources/references.json

Note: Always save downloadable packages as `.zip` (NEVER `.btx`), placing `manifest.json` and `course.json` directly at the ZIP root.

## I. MANIFEST.JSON

Required fields: format ("BTX"), formatVersion ("1.0"), packageId, packageType ("course"), title, description, language, createdAt, entryCourseFile ("course.json").

## J. CONTENT VALIDATION

Verify JSON syntax, all chapters populated, 8-12 non-trivial questions per quiz, every multiple_choice question has 4 non-empty options and valid `correctOptionIndex` (0-3), fenced code blocks use real `\n`, and no executable scripts (.py/.sh/.js).

## L. FINAL OUTPUT

Produce a clean downloadable `Course_Name.zip` (or ONE `course.json` fenced code block if file creation is unavailable).
''';
}

