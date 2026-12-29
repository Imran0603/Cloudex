import 'dart:convert';
import 'dart:typed_data';

import '../models/quiz_learning_model.dart';
import 'btx_package_service.dart';

/// Result of normalizing a raw BTX JSON document prior to model deserialization.
class BtxNormalizationResult {
  final Map<String, dynamic> normalized;
  final List<BtxValidationFinding> findings;

  const BtxNormalizationResult({
    required this.normalized,
    this.findings = const [],
  });

  bool get hasErrors => findings.any((f) => f.severity == 'error');
}

/// Dedicated Stage-2 JSON normalization and schema type-checking layer for BTX.
/// Prevents raw `List<dynamic>` vs `Map<String, dynamic>` type-cast crashes,
/// normalizes documented legacy/v1.x schema variations into one canonical form,
/// and reports exact JSON paths, actual types, and expected types on errors.
class BtxNormalizationLayer {
  static String _typeName(dynamic value) {
    if (value == null) return 'null';
    if (value is Map) return 'Map<String, dynamic>';
    if (value is List) return 'List<dynamic>';
    if (value is String) return 'String';
    if (value is num) return 'num';
    if (value is bool) return 'bool';
    return value.runtimeType.toString();
  }

  /// Strips UTF-8 BOM, markdown code fences, and trailing commas before `}` or `]`
  /// outside JSON string literals so AI-generated JSON decodes reliably.
  static String cleanRawJsonText(String raw) {
    var text = raw.trim();
    while (text.startsWith('\uFEFF')) {
      text = text.substring(1).trimLeft();
    }
    final fenceMatch =
        RegExp(r'^```(?:json|JSON)?\s*([\s\S]*?)```\s*$', multiLine: true)
            .firstMatch(text);
    if (fenceMatch != null) {
      text = fenceMatch.group(1)!.trim();
    } else if (text.contains('```')) {
      final anyFence =
          RegExp(r'```(?:json|JSON)?\s*([\s\S]*?)```', multiLine: true)
              .firstMatch(text);
      if (anyFence != null) {
        final inner = anyFence.group(1)!.trim();
        if (inner.startsWith('{') || inner.startsWith('[')) {
          text = inner;
        }
      }
    }

    final firstObj = text.indexOf('{');
    final lastObj = text.lastIndexOf('}');
    if (firstObj > 0 && lastObj > firstObj) {
      final prefix = text.substring(0, firstObj).trim();
      final suffix = text.substring(lastObj + 1).trim();
      if (!prefix.startsWith('[') && !suffix.startsWith(']')) {
        text = text.substring(firstObj, lastObj + 1);
      }
    }

    // Remove trailing commas before `}` or `]` outside string literals.
    final sb = StringBuffer();
    bool inString = false;
    bool escaped = false;
    for (int i = 0; i < text.length; i++) {
      final ch = text[i];
      if (inString) {
        sb.write(ch);
        if (escaped) {
          escaped = false;
        } else if (ch == r'\') {
          escaped = true;
        } else if (ch == '"') {
          inString = false;
        }
        continue;
      }
      if (ch == '"') {
        inString = true;
        sb.write(ch);
        continue;
      }
      if (ch == ',') {
        int j = i + 1;
        while (j < text.length &&
            (text[j] == ' ' ||
                text[j] == '\t' ||
                text[j] == '\n' ||
                text[j] == '\r')) {
          j++;
        }
        if (j < text.length && (text[j] == '}' || text[j] == ']')) {
          continue;
        }
      }
      sb.write(ch);
    }
    return sb.toString();
  }

  /// Decodes raw UTF-8 JSON bytes into a JSON object, repairing BOM/trailing commas.
  static Map<String, dynamic> decodeJsonMapBytes(Uint8List bytes) {
    String raw;
    try {
      raw = utf8.decode(bytes, allowMalformed: false);
    } on FormatException {
      raw = utf8.decode(bytes, allowMalformed: true);
    }
    return decodeJsonMapText(raw);
  }

  /// Decodes raw JSON text into a JSON object, repairing BOM/fences/trailing commas.
  static Map<String, dynamic> decodeJsonMapText(String raw) {
    final cleaned = cleanRawJsonText(raw);
    final decoded = jsonDecode(cleaned);
    if (decoded is Map<String, dynamic>) {
      return decoded;
    }
    if (decoded is Map) {
      return Map<String, dynamic>.from(decoded);
    }
    throw FormatException(
      'Expected a JSON object {...}, got ${decoded.runtimeType}.',
    );
  }

  static int? _extractChapterNumberFromClue(String text) {
    if (text.trim().isEmpty) return null;
    final patterns = <RegExp>[
      RegExp(
        r'\b(?:chapter|bab|unit|topic|topik|module|modul)\s*[_\-:\s]*0*(\d{1,2})\b',
        caseSensitive: false,
      ),
      RegExp(
        r'(?:^|[\s_\-/])ch[_\-]?0*(\d{1,2})(?:$|[\s_\-/.:])',
        caseSensitive: false,
      ),
    ];
    for (final p in patterns) {
      final m = p.firstMatch(text);
      if (m != null) {
        final v = int.tryParse(m.group(1)!);
        if (v != null && v > 0) return v;
      }
    }
    return null;
  }

  static Map<String, String> _deriveSubtopicTitleFromBlocks(
    List<dynamic> blocks,
    String subCode,
    int subIndex,
  ) {
    for (final b in blocks) {
      if (b is Map) {
        final titleLoc = BtxLocalization.parseLocalizedMap(
          b['titleLocalized'] ?? b['title'] ?? b['heading'],
        );
        if (titleLoc != null && titleLoc.isNotEmpty) {
          return {
            'en': (titleLoc['en'] ?? titleLoc['ms'] ?? '$subCode Subtopic ${subIndex + 1}').trim(),
            'ms': (titleLoc['ms'] ?? titleLoc['en'] ?? '$subCode Subtopik ${subIndex + 1}').trim(),
          };
        }
        final contentLoc = BtxLocalization.parseLocalizedMap(
          b['contentLocalized'] ?? b['content'] ?? b['body'] ?? b['text'],
        );
        if (contentLoc != null && contentLoc.isNotEmpty) {
          String shorten(String raw, String fallback) {
            var s = raw
                .replaceAll(RegExp(r'\$\$[\s\S]*?\$\$'), '')
                .replaceAll(RegExp(r'\$[^$\n]+\$'), '')
                .replaceAll('**', '')
                .replaceAll(RegExp(r'\s+'), ' ')
                .trim();
            final firstStop = s.indexOf(RegExp(r'[.:;\n]'));
            if (firstStop > 6) s = s.substring(0, firstStop).trim();
            if (s.length > 52) {
              s = '${s.substring(0, 50).trimRight()}...';
            }
            if (s.isEmpty) return fallback;
            return s.startsWith(subCode) ? s : '$subCode $s';
          }

          return {
            'en': shorten(
              contentLoc['en'] ?? contentLoc['ms'] ?? '',
              '$subCode Subtopic ${subIndex + 1}',
            ),
            'ms': shorten(
              contentLoc['ms'] ?? contentLoc['en'] ?? '',
              '$subCode Subtopik ${subIndex + 1}',
            ),
          };
        }
      }
    }
    return {
      'en': '$subCode Subtopic ${subIndex + 1}',
      'ms': '$subCode Subtopik ${subIndex + 1}',
    };
  }

  /// Normalizes `course.json` before `LearningTopic.fromJson` or sidecar parsing.
  static BtxNormalizationResult normalizeCourseJson(
    Map<String, dynamic> rawCourse, {
    String filePath = 'course.json',
    bool hasSidecarLessons = false,
    String? archiveFileName,
  }) {
    final findings = <BtxValidationFinding>[];
    var out = Map<String, dynamic>.from(rawCourse);

    // Unwrap accidental top-level { "course": { ... } } or { "data": { ... } } envelopes.
    for (final envelopeKey in const ['course', 'data']) {
      if (out[envelopeKey] is Map &&
          out['chapters'] == null &&
          out['questions'] == null &&
          out['quizzes'] == null &&
          out['lessons'] == null) {
        out = Map<String, dynamic>.from(out[envelopeKey] as Map);
        findings.add(BtxValidationFinding(
          stage: 7,
          stageName: 'Schema Normalization',
          severity: 'info',
          message:
              'Unwrapped nested "$envelopeKey" object in $filePath into canonical course root.',
          path: '$filePath -> $envelopeKey',
        ));
        break;
      }
    }

    void checkListField(String key) {
      final val = out[key];
      if (val != null && val is! List) {
        findings.add(BtxValidationFinding(
          stage: 7,
          stageName: 'Schema Normalization',
          severity: 'error',
          message:
              'Field "$key" in $filePath has type ${_typeName(val)}, expected List<dynamic>.',
          path: '$filePath -> $key',
        ));
        out.remove(key);
      }
    }

    void checkMapField(String key) {
      final val = out[key];
      if (val != null && val is! Map) {
        findings.add(BtxValidationFinding(
          stage: 7,
          stageName: 'Schema Normalization',
          severity: 'error',
          message:
              'Field "$key" in $filePath has type ${_typeName(val)}, expected Map<String, dynamic>.',
          path: '$filePath -> $key',
        ));
        out.remove(key);
      }
    }

    checkListField('chapters');
    checkListField('lessons');
    checkListField('quizzes');
    checkListField('questions');
    checkListField('keyNotes');
    checkListField('learningObjectives');
    checkMapField('finalAssessment');
    checkMapField('gamification');

    // Normalize inline root questions
    if (out['questions'] is List) {
      out['questions'] = _normalizeQuestionList(
        out['questions'] as List,
        jsonPathPrefix: '$filePath -> questions',
        findings: findings,
      );
    }

    // Normalize inline root quizzes
    if (out['quizzes'] is List) {
      final rawQuizzes = out['quizzes'] as List;
      final normQuizzes = <dynamic>[];
      for (int i = 0; i < rawQuizzes.length; i++) {
        final item = rawQuizzes[i];
        if (item is Map) {
          normQuizzes.add(normalizeQuizMap(
            Map<String, dynamic>.from(item),
            jsonPathPrefix: '$filePath -> quizzes[$i]',
            findings: findings,
          ));
        } else {
          normQuizzes.add(item);
        }
      }
      out['quizzes'] = normQuizzes;
    }

    // Normalize finalAssessment
    if (out['finalAssessment'] is Map) {
      out['finalAssessment'] = normalizeQuizMap(
        Map<String, dynamic>.from(out['finalAssessment'] as Map),
        jsonPathPrefix: '$filePath -> finalAssessment',
        findings: findings,
      );
    }

    // Infer courseCode if missing or generic BTX-101 when filename/title carries a real code
    final currentCode = (out['courseCode'] ?? '').toString().trim();
    if (currentCode.isEmpty || currentCode.toUpperCase() == 'BTX-101') {
      final codeSource =
          '${archiveFileName ?? ''} ${BtxLocalization.resolveDynamic(out['title'], 'en')} ${(out['id'] ?? out['courseId'] ?? '')}';
      final realCodeMatch = RegExp(
        r'\b([A-Z]{2,4}[-\s]?\d{3,5}[A-Z]?)\b',
        caseSensitive: false,
      ).firstMatch(codeSource);
      if (realCodeMatch != null) {
        final candidate =
            realCodeMatch.group(1)!.toUpperCase().replaceAll(' ', '');
        if (!candidate.startsWith('BTX') && !candidate.startsWith('CH0')) {
          out['courseCode'] = candidate;
        }
      }
    }

    final courseLevelChapterClue = _extractChapterNumberFromClue(
          archiveFileName ?? '',
        ) ??
        _extractChapterNumberFromClue(
          '${BtxLocalization.resolveDynamic(out['title'], 'en')} ${BtxLocalization.resolveDynamic(out['title'], 'ms')}',
        ) ??
        _extractChapterNumberFromClue(
          '${BtxLocalization.resolveDynamic(out['description'] ?? out['summary'], 'en')} ${BtxLocalization.resolveDynamic(out['description'] ?? out['summary'], 'ms')}',
        );

    // Auto-synthesize a default chapter ONLY if AI placed questions/notes at course root
    // without declaring chapters[], lessons[], lessonIds[], or sidecar lessons/*.json.
    final hasLessonRefs = hasSidecarLessons ||
        (out['lessons'] is List && (out['lessons'] as List).isNotEmpty) ||
        (out['lessonIds'] is List && (out['lessonIds'] as List).isNotEmpty);
    if (!hasLessonRefs &&
        (out['chapters'] == null ||
            (out['chapters'] is List && (out['chapters'] as List).isEmpty)) &&
        ((out['questions'] is List && (out['questions'] as List).isNotEmpty) ||
            (out['noteBlocks'] is List &&
                (out['noteBlocks'] as List).isNotEmpty))) {
      final synthNum = courseLevelChapterClue ?? 1;
      out['chapters'] = <Map<String, dynamic>>[
        <String, dynamic>{
          'chapterId': 'ch_$synthNum',
          'id': 'ch_$synthNum',
          'chapterNumber': synthNum,
          'number': synthNum,
          'title': out['title'] ??
              {'en': 'Chapter $synthNum', 'ms': 'Bab $synthNum'},
          if (out['noteBlocks'] is List) 'noteBlocks': out['noteBlocks'],
          if (out['cheatsheet'] != null) 'cheatsheet': out['cheatsheet'],
          if (out['questions'] is List)
            'quizzes': <Map<String, dynamic>>[
              <String, dynamic>{
                'quizId': 'ch_${synthNum}_quiz_1',
                'title': {
                  'en': 'Chapter $synthNum Quiz',
                  'ms': 'Kuiz Bab $synthNum',
                },
                'questions': out['questions'],
              },
            ],
        },
      ];
      findings.add(BtxValidationFinding(
        stage: 7,
        stageName: 'Schema Normalization',
        severity: 'info',
        message:
            'Synthesized chapters[0] from root-level notes/questions because chapters[] was omitted.',
        path: '$filePath -> chapters',
      ));
    }

    // Normalize chapters -> chapterNumber / subtopics / assessments / quizzes / noteBlocks
    if (out['chapters'] is List) {
      final rawChapters = out['chapters'] as List;
      final isSingleChapter = rawChapters.length == 1;
      final normChapters = <dynamic>[];
      for (int ci = 0; ci < rawChapters.length; ci++) {
        final ch = rawChapters[ci];
        if (ch is! Map) {
          findings.add(BtxValidationFinding(
            stage: 7,
            stageName: 'Schema Normalization',
            severity: 'error',
            message:
                'Chapter at chapters[$ci] in $filePath has type ${_typeName(ch)}, expected Map<String, dynamic>.',
            path: '$filePath -> chapters[$ci]',
          ));
          continue;
        }
        final chMap = Map<String, dynamic>.from(ch);
        var detectedChNum = LearnChapter.inferChapterNumber(
          chMap,
          fallback: (isSingleChapter && courseLevelChapterClue != null)
              ? courseLevelChapterClue
              : (ci + 1),
        );
        if (isSingleChapter &&
            detectedChNum == 1 &&
            courseLevelChapterClue != null &&
            courseLevelChapterClue > 1) {
          detectedChNum = courseLevelChapterClue;
        }
        chMap['chapterNumber'] = detectedChNum;
        chMap['number'] = detectedChNum;

        final chId = (chMap['chapterId'] ?? chMap['id'] ?? '').toString().trim();
        if (chId.isEmpty || (isSingleChapter && detectedChNum > 1 && (chId == 'ch_1' || chId == 'ch1'))) {
          chMap['chapterId'] = 'ch_$detectedChNum';
          chMap['id'] = 'ch_$detectedChNum';
        } else {
          chMap['id'] ??= chId;
          chMap['chapterId'] ??= chId;
        }
        final resolvedChId =
            (chMap['chapterId'] ?? chMap['id'] ?? 'ch_$detectedChNum').toString();

        String normalizeSubCode(String? rawTag, int subIndex) {
          final fallback = '$detectedChNum.${subIndex + 1}';
          if (rawTag == null || rawTag.trim().isEmpty) return fallback;
          final clean = rawTag.trim();
          final m = RegExp(r'^0*(\d{1,2})\.(\d+(?:\.\d+)*)$').firstMatch(clean);
          if (m != null) {
            final prefix = int.tryParse(m.group(1)!) ?? detectedChNum;
            final rest = m.group(2)!;
            if (isSingleChapter && detectedChNum > 1 && prefix == 1) {
              return '$detectedChNum.$rest';
            }
            return '$prefix.$rest';
          }
          return fallback;
        }

        if (chMap['noteBlocks'] == null &&
            chMap['sections'] == null &&
            chMap['notes'] != null) {
          if (chMap['notes'] is List) {
            chMap['noteBlocks'] = chMap['notes'];
          } else {
            chMap['noteBlocks'] = <Map<String, dynamic>>[
              <String, dynamic>{
                'id': '${resolvedChId}_nb_1',
                'type': 'paragraph',
                'title': chMap['title'] ??
                    {'en': 'Study Notes', 'ms': 'Nota Kajian'},
                'content': chMap['notes'],
              },
            ];
          }
        }
        if (chMap['subtopics'] is List) {
          final liftedQuizzes = <Map<String, dynamic>>[];
          final liftedNoteBlocks = <Map<String, dynamic>>[];
          final liftedCheatsheet = <Map<String, dynamic>>[];
          final cleanSubtopics = <dynamic>[];
          final subList = chMap['subtopics'] as List;

          for (int si = 0; si < subList.length; si++) {
            final st = subList[si];
            final defaultSubCode = '$detectedChNum.${si + 1}';

            if (st is List) {
              // AI placed a List of note blocks [{type: paragraph, content: {...}}, ...] directly inside subtopics[si]
              final blockMaps = st.whereType<Map>().toList();
              for (int bi = 0; bi < blockMaps.length; bi++) {
                final bm = Map<String, dynamic>.from(blockMaps[bi]);
                bm['id'] ??= '${resolvedChId}_sub${si + 1}_b${bi + 1}';
                bm['stepTag'] = normalizeSubCode(
                  (bm['stepTag'] ?? bm['step'])?.toString(),
                  si,
                );
                liftedNoteBlocks.add(bm);
              }
              cleanSubtopics.add(
                _deriveSubtopicTitleFromBlocks(st, defaultSubCode, si),
              );
              continue;
            }

            if (st is! Map) {
              var s = st?.toString().trim() ?? '';
              if (isSingleChapter && detectedChNum > 1) {
                s = s.replaceFirstMapped(
                  RegExp(r'^1\.(\d+\b)'),
                  (m) => '$detectedChNum.${m.group(1)}',
                );
              }
              if (s.isNotEmpty) cleanSubtopics.add(s);
              continue;
            }

            // Pure bilingual title map: {"en": "4.1 ...", "ms": "4.1 ..."}
            final hasNestedBlocks = st['noteBlocks'] is List ||
                st['blocks'] is List ||
                st['sections'] is List ||
                st['contentBlocks'] is List ||
                st['content'] is List ||
                st['notes'] != null ||
                st['cheatsheet'] is List ||
                st['quizzes'] is List ||
                st['questions'] is List;
            final directLoc =
                !hasNestedBlocks ? BtxLocalization.parseLocalizedMap(st) : null;
            if (directLoc != null &&
                directLoc.isNotEmpty &&
                st['title'] == null &&
                st['name'] == null) {
              final fixedLoc = <String, String>{};
              directLoc.forEach((k, v) {
                fixedLoc[k] = (isSingleChapter && detectedChNum > 1)
                    ? v.replaceFirstMapped(
                        RegExp(r'^1\.(\d+\b)'),
                        (m) => '$detectedChNum.${m.group(1)}',
                      )
                    : v;
              });
              cleanSubtopics.add(fixedLoc);
              continue;
            }

            final subCode = normalizeSubCode(
              (st['stepTag'] ??
                      st['code'] ??
                      st['number'] ??
                      st['subtopicNumber'] ??
                      st['subtopicId'] ??
                      st['id'])
                  ?.toString(),
              si,
            );

            // Lift nested noteBlocks / blocks / sections / content(List) / notes
            final rawNestedNotes = st['noteBlocks'] ??
                st['blocks'] ??
                st['sections'] ??
                st['contentBlocks'] ??
                (st['content'] is List ? st['content'] : null) ??
                (st['notes'] is List ? st['notes'] : null);
            if (rawNestedNotes is List) {
              for (int bi = 0; bi < rawNestedNotes.length; bi++) {
                final item = rawNestedNotes[bi];
                if (item is Map) {
                  final bm = Map<String, dynamic>.from(item);
                  bm['id'] ??= '${resolvedChId}_sub${si + 1}_b${bi + 1}';
                  bm['stepTag'] = normalizeSubCode(
                    (bm['stepTag'] ?? bm['step'])?.toString(),
                    si,
                  );
                  liftedNoteBlocks.add(bm);
                }
              }
            } else if (st['notes'] != null ||
                (st['content'] != null && st['title'] != null)) {
              final textPayload = st['notes'] ?? st['content'];
              liftedNoteBlocks.add(<String, dynamic>{
                'id': '${resolvedChId}_sub${si + 1}_b1',
                'type': 'paragraph',
                'stepTag': subCode,
                'title': st['title'] ?? st['name'] ?? subCode,
                'content': textPayload,
              });
            }

            if (st['cheatsheet'] is List) {
              for (int ci2 = 0;
                  ci2 < (st['cheatsheet'] as List).length;
                  ci2++) {
                final csItem = (st['cheatsheet'] as List)[ci2];
                if (csItem is Map) {
                  final cm = Map<String, dynamic>.from(csItem);
                  cm['id'] ??= '${resolvedChId}_sub${si + 1}_cs${ci2 + 1}';
                  cm['stepTag'] ??= subCode;
                  liftedCheatsheet.add(cm);
                }
              }
            }

            Map<String, String>? subTitleLoc = BtxLocalization.parseLocalizedMap(
              st['titleLocalized'] ??
                  st['title'] ??
                  st['name'] ??
                  st['label'] ??
                  st['heading'],
            );
            subTitleLoc ??= _deriveSubtopicTitleFromBlocks(
              rawNestedNotes is List ? rawNestedNotes : const [],
              subCode,
              si,
            );
            final normalizedTitleLoc = <String, String>{};
            subTitleLoc.forEach((k, v) {
              var cleaned = v.trim();
              if (isSingleChapter && detectedChNum > 1) {
                cleaned = cleaned.replaceFirstMapped(
                  RegExp(r'^1\.(\d+\b)'),
                  (m) => '$detectedChNum.${m.group(1)}',
                );
              }
              normalizedTitleLoc[k] = cleaned;
            });
            cleanSubtopics.add(normalizedTitleLoc);

            if (st['quizzes'] is List) {
              for (final sq in (st['quizzes'] as List).whereType<Map>()) {
                final qm = Map<String, dynamic>.from(sq);
                qm['targetSubtopic'] ??= subCode;
                if (qm['questions'] is List) {
                  qm['questions'] = (qm['questions'] as List).map((qItem) {
                    if (qItem is Map) {
                      final copy = Map<String, dynamic>.from(qItem);
                      copy['subtopicTag'] ??= subCode;
                      return copy;
                    }
                    return qItem;
                  }).toList();
                }
                liftedQuizzes.add(qm);
              }
            } else if (st['questions'] is List &&
                (st['questions'] as List).isNotEmpty) {
              final taggedQs = (st['questions'] as List).map((qItem) {
                if (qItem is Map) {
                  final copy = Map<String, dynamic>.from(qItem);
                  copy['subtopicTag'] ??= subCode;
                  return copy;
                }
                return qItem;
              }).toList();
              liftedQuizzes.add(<String, dynamic>{
                'quizId': '${resolvedChId}_sub_${si + 1}_quiz',
                'targetSubtopic': subCode,
                'title': normalizedTitleLoc,
                'questions': taggedQs,
              });
            }
          }

          chMap['subtopics'] = cleanSubtopics;
          if (liftedNoteBlocks.isNotEmpty) {
            final existingNb = (chMap['noteBlocks'] is List)
                ? List<dynamic>.from(chMap['noteBlocks'] as List)
                : <dynamic>[];
            existingNb.addAll(liftedNoteBlocks);
            chMap['noteBlocks'] = existingNb;
          }
          if (liftedCheatsheet.isNotEmpty) {
            final existingCs = (chMap['cheatsheet'] is List)
                ? List<dynamic>.from(chMap['cheatsheet'] as List)
                : <dynamic>[];
            existingCs.addAll(liftedCheatsheet);
            chMap['cheatsheet'] = existingCs;
          }
          if (liftedQuizzes.isNotEmpty) {
            final existingQ = (chMap['quizzes'] is List)
                ? List<dynamic>.from(chMap['quizzes'] as List)
                : <dynamic>[];
            existingQ.addAll(liftedQuizzes);
            chMap['quizzes'] = existingQ;
            findings.add(BtxValidationFinding(
              stage: 7,
              stageName: 'Schema Normalization',
              severity: 'info',
              message:
                  'Promoted ${liftedQuizzes.length} subtopic-level quiz(zes) in chapters[$ci] into chapters[$ci].quizzes.',
              path: '$filePath -> chapters[$ci].subtopics',
            ));
          }
        }
        if (chMap['questions'] is List &&
            (chMap['questions'] as List).isNotEmpty &&
            (chMap['quizzes'] == null ||
                (chMap['quizzes'] is List &&
                    (chMap['quizzes'] as List).isEmpty)) &&
            chMap['assessments'] == null) {
          final chId = (chMap['chapterId'] ?? chMap['id'] ?? 'ch_${ci + 1}')
              .toString();
          chMap['quizzes'] = <Map<String, dynamic>>[
            <String, dynamic>{
              'quizId': '${chId}_quiz_1',
              'title': chMap['title'] ??
                  {'en': 'Chapter ${ci + 1} Quiz', 'ms': 'Kuiz Bab ${ci + 1}'},
              'questions': chMap['questions'],
            },
          ];
          chMap.remove('questions');
          findings.add(BtxValidationFinding(
            stage: 7,
            stageName: 'Schema Normalization',
            severity: 'info',
            message:
                'Wrapped bare chapters[$ci].questions into chapters[$ci].quizzes[0].',
            path: '$filePath -> chapters[$ci].quizzes',
          ));
        }
        for (final qKey in const ['quizzes', 'assessments']) {
          final qList = chMap[qKey];
          if (qList is List) {
            final normQList = <dynamic>[];
            for (int qi = 0; qi < qList.length; qi++) {
              final qz = qList[qi];
              if (qz is Map) {
                normQList.add(normalizeQuizMap(
                  Map<String, dynamic>.from(qz),
                  jsonPathPrefix: '$filePath -> chapters[$ci].$qKey[$qi]',
                  findings: findings,
                ));
              } else {
                normQList.add(qz);
              }
            }
            chMap[qKey] = normQList;
          }
        }
        for (final nbKey in const ['noteBlocks', 'sections']) {
          if (chMap[nbKey] is List) {
            chMap[nbKey] = _normalizeNoteBlockList(
              chMap[nbKey] as List,
              rewriteChapterPrefixFromOneTo:
                  (isSingleChapter && detectedChNum > 1) ? detectedChNum : null,
            );
          }
        }
        if (chMap['cheatsheet'] is Map) {
          chMap['cheatsheet'] = _normalizeCheatsheetMapToList(
            Map<String, dynamic>.from(chMap['cheatsheet'] as Map),
            chapterId: (chMap['chapterId'] ?? chMap['id'] ?? 'ch_$detectedChNum').toString(),
          );
          findings.add(BtxValidationFinding(
            stage: 7,
            stageName: 'Schema Normalization',
            severity: 'info',
            message:
                'Normalized object cheatsheet at chapters[$ci].cheatsheet into List<StudyNoteBlock>.',
            path: '$filePath -> chapters[$ci].cheatsheet',
          ));
        } else if (chMap['cheatsheet'] is List) {
          chMap['cheatsheet'] = _normalizeNoteBlockList(
            chMap['cheatsheet'] as List,
            rewriteChapterPrefixFromOneTo:
                (isSingleChapter && detectedChNum > 1) ? detectedChNum : null,
          );
        }
        normChapters.add(chMap);
      }
      out['chapters'] = normChapters;
    }

    return BtxNormalizationResult(normalized: out, findings: findings);
  }

  static List<dynamic> _normalizeNoteBlockList(
    List<dynamic> rawBlocks, {
    int? rewriteChapterPrefixFromOneTo,
  }) {
    final norm = <dynamic>[];
    for (int i = 0; i < rawBlocks.length; i++) {
      final b = rawBlocks[i];
      if (b is List) {
        norm.addAll(
          _normalizeNoteBlockList(
            b,
            rewriteChapterPrefixFromOneTo: rewriteChapterPrefixFromOneTo,
          ),
        );
        continue;
      }
      if (b is! Map) {
        norm.add(b);
        continue;
      }
      final m = Map<String, dynamic>.from(b);
      final rawStep = (m['stepTag'] ?? m['step'] ?? m['subtopicTag'])?.toString().trim();
      if (rawStep != null && rawStep.isNotEmpty) {
        m['stepTag'] = rewriteChapterPrefixFromOneTo != null
            ? rawStep.replaceFirstMapped(
                RegExp(r'^1\.(\d+)'),
                (match) => '$rewriteChapterPrefixFromOneTo.${match.group(1)}',
              )
            : rawStep;
      }
      // Expand nested block lists accidentally placed inside content/blocks
      final nestedList = (m['content'] is List &&
              (m['content'] as List).isNotEmpty &&
              (m['content'] as List).first is Map &&
              ((m['content'] as List).first as Map).containsKey('type'))
          ? m['content'] as List
          : (m['blocks'] is List ? m['blocks'] as List : null);
      if (nestedList != null) {
        final parentStep = m['stepTag']?.toString();
        final parentTitle = m['title'];
        for (int ni = 0; ni < nestedList.length; ni++) {
          final child = nestedList[ni];
          if (child is Map) {
            final cm = Map<String, dynamic>.from(child);
            cm['id'] ??= '${m['id'] ?? 'nb_$i'}_sub_${ni + 1}';
            cm['stepTag'] ??= parentStep;
            if (ni == 0 && cm['title'] == null && parentTitle != null) {
              cm['title'] = parentTitle;
            }
            norm.addAll(
              _normalizeNoteBlockList(
                [cm],
                rewriteChapterPrefixFromOneTo: rewriteChapterPrefixFromOneTo,
              ),
            );
          }
        }
        continue;
      }
      if ((m['content'] == null || m['content'].toString().trim().isEmpty) &&
          (m['body'] != null || m['text'] != null || m['formula'] != null)) {
        m['content'] = m['body'] ?? m['text'] ?? m['formula'];
      }
      final rawType = (m['type']?.toString() ?? 'paragraph').trim();
      final lower = rawType.toLowerCase();
      if (lower == 'concept' || lower == 'intuition' || lower == 'analogy') {
        m['type'] = 'definition';
      } else if (lower == 'warning' ||
          lower == 'trap' ||
          lower == 'tip' ||
          lower == 'shortcut' ||
          lower == 'easier_method') {
        m['type'] = 'calloutHighlight';
      } else if (lower == 'formula') {
        m['type'] = 'equation';
      } else if (lower == 'example' || lower == 'worked_example' || lower == 'steps') {
        m['type'] = (m['items'] is List && (m['items'] as List).isNotEmpty)
            ? 'numberedList'
            : 'calloutHighlight';
      }
      // Normalize AI table schemas ({headers: [...], rows: [[...]]} -> tableRows)
      if (m['tableRows'] == null && m['rows'] is List) {
        final mergedRows = <dynamic>[
          if (m['headers'] is List && (m['headers'] as List).isNotEmpty)
            m['headers'],
          ...(m['rows'] as List),
        ];
        m['tableRows'] = mergedRows;
      }
      norm.add(m);
    }
    return norm;
  }

  static List<Map<String, dynamic>> _normalizeCheatsheetMapToList(
    Map<String, dynamic> csMap, {
    required String chapterId,
  }) {
    final blocks = <Map<String, dynamic>>[];
    final rawFormulas = csMap['keyFormulas'];
    if (rawFormulas is List) {
      for (int i = 0; i < rawFormulas.length; i++) {
        final item = rawFormulas[i];
        if (item is Map) {
          final name = item['name']?.toString() ?? 'Formula ${i + 1}';
          final formula = item['formula']?.toString() ?? '';
          final units = item['units']?.toString() ?? '';
          final whenToUse = item['whenToUse']?.toString() ?? '';
          final parts = <String>[
            if (formula.isNotEmpty) formula,
            if (units.isNotEmpty) 'Units: $units',
            if (whenToUse.isNotEmpty) 'When to use: $whenToUse',
          ];
          if (parts.isNotEmpty) {
            blocks.add({
              'id': '${chapterId}_cs_eq_${i + 1}',
              'type': 'equation',
              'title': name,
              'content': parts.join('\n'),
            });
          }
        }
      }
    }
    final rawRules = csMap['quickRules'];
    if (rawRules is List && rawRules.isNotEmpty) {
      blocks.add({
        'id': '${chapterId}_cs_rules',
        'type': 'keyTakeaways',
        'title': csMap['title']?.toString() ?? 'Quick Reference & Traps',
        'items': rawRules.map((e) => e.toString()).toList(),
      });
    }
    return blocks;
  }

  /// Normalizes a quiz/assessment map and its `questions` array.
  static Map<String, dynamic> normalizeQuizMap(
    Map<String, dynamic> rawQuiz, {
    required String jsonPathPrefix,
    List<BtxValidationFinding>? findings,
  }) {
    final out = Map<String, dynamic>.from(rawQuiz);
    if (out['config'] != null && out['config'] is! Map) {
      findings?.add(BtxValidationFinding(
        stage: 7,
        stageName: 'Schema Normalization',
        severity: 'error',
        message:
            'Field "config" at $jsonPathPrefix has type ${_typeName(out['config'])}, expected Map<String, dynamic>.',
        path: '$jsonPathPrefix.config',
      ));
      out.remove('config');
    }
    final targetSub = (out['targetSubtopic'] ??
            out['subtopicTag'] ??
            out['stepTag'] ??
            out['subtopic'])
        ?.toString()
        .trim();
    if (targetSub != null && targetSub.isNotEmpty) {
      out['targetSubtopic'] = targetSub;
    }
    final rawQs = out['questions'];
    if (rawQs is List) {
      final taggedRaw = (targetSub != null && targetSub.isNotEmpty)
          ? rawQs.map((q) {
              if (q is Map && q['subtopicTag'] == null && q['stepTag'] == null) {
                final copy = Map<String, dynamic>.from(q);
                copy['subtopicTag'] = targetSub;
                return copy;
              }
              return q;
            }).toList()
          : rawQs;
      out['questions'] = _normalizeQuestionList(
        taggedRaw,
        jsonPathPrefix: '$jsonPathPrefix.questions',
        findings: findings,
      );
    } else if (rawQs != null) {
      findings?.add(BtxValidationFinding(
        stage: 7,
        stageName: 'Schema Normalization',
        severity: 'error',
        message:
            'Field "questions" at $jsonPathPrefix has type ${_typeName(rawQs)}, expected List<dynamic>.',
        path: '$jsonPathPrefix.questions',
      ));
      out['questions'] = const [];
    }
    return out;
  }

  static List<dynamic> _normalizeQuestionList(
    List<dynamic> rawList, {
    required String jsonPathPrefix,
    List<BtxValidationFinding>? findings,
  }) {
    final out = <dynamic>[];
    for (int i = 0; i < rawList.length; i++) {
      final item = rawList[i];
      if (item is Map) {
        out.add(normalizeQuestionMap(
          Map<String, dynamic>.from(item),
          jsonPath: '$jsonPathPrefix[$i]',
          findings: findings,
        ));
      } else {
        findings?.add(BtxValidationFinding(
          stage: 7,
          stageName: 'Schema Normalization',
          severity: 'error',
          message:
              'Question at $jsonPathPrefix[$i] has type ${_typeName(item)}, expected Map<String, dynamic>.',
          path: '$jsonPathPrefix[$i]',
        ));
      }
    }
    return out;
  }

  /// Normalizes a single question JSON map into canonical internal keys/types.
  static Map<String, dynamic> normalizeQuestionMap(
    Map<String, dynamic> rawQ, {
    required String jsonPath,
    List<BtxValidationFinding>? findings,
  }) {
    final out = Map<String, dynamic>.from(rawQ);

    // 0. Normalize common AI question aliases before detailed field handling
    if (out['question'] == null) {
      if (out['questionText'] != null) {
        out['question'] = out['questionText'];
      } else if (out['prompt'] != null) {
        out['question'] = out['prompt'];
      } else if (out['stem'] != null) {
        out['question'] = out['stem'];
      } else if (out['title'] != null) {
        out['question'] = out['title'];
      }
    }
    if (out['codeSnippet'] == null &&
        (out['code'] is String || out['sourceCode'] is String)) {
      out['codeSnippet'] = out['code'] ?? out['sourceCode'];
    }
    if (out['options'] == null) {
      if (out['choices'] != null) {
        out['options'] = out['choices'];
      } else if (out['items'] is List || out['steps'] is List) {
        final rawType =
            (out['type'] ?? out['questionType'] ?? '').toString().toLowerCase();
        if (rawType.contains('order') ||
            rawType.contains('sequenc') ||
            rawType.contains('rank')) {
          out['options'] = out['items'] ?? out['steps'];
        }
      }
    }
    final normTypeEarly = (out['type'] ?? out['questionType'] ?? '')
        .toString()
        .trim()
        .toLowerCase()
        .replaceAll('-', '_');
    if ((normTypeEarly == 'true_false' || normTypeEarly == 'truefalse') &&
        (out['options'] == null ||
            (out['options'] is List && (out['options'] as List).isEmpty))) {
      out['options'] = const [
        {'en': 'True', 'ms': 'Benar'},
        {'en': 'False', 'ms': 'Salah'},
      ];
    }
    if (out['explanation'] == null && out['rationale'] != null) {
      out['explanation'] = out['rationale'];
    }
    if (out['codeSnippet'] is String) {
      var cs = (out['codeSnippet'] as String)
          .replaceAll('\r\n', '\n')
          .replaceAll('\r', '\n');
      if (!cs.contains('\n') && cs.contains(r'\n')) {
        cs = cs
            .replaceAll(r'\r\n', '\n')
            .replaceAll(r'\n', '\n')
            .replaceAll(r'\t', '  ');
      }
      out['codeSnippet'] = cs;
    }

    // 1. Normalize interactionData / payload into Map<String, dynamic>
    Map<String, dynamic> interactionData = <String, dynamic>{};
    if (out['interactionData'] is Map) {
      interactionData =
          Map<String, dynamic>.from(out['interactionData'] as Map);
    } else if (out['payload'] is Map) {
      interactionData = Map<String, dynamic>.from(out['payload'] as Map);
    }
    final rawSubTag = (out['subtopicTag'] ??
            out['stepTag'] ??
            out['subtopic'] ??
            out['subtopicId'])
        ?.toString()
        .trim();
    if (rawSubTag != null && rawSubTag.isNotEmpty) {
      interactionData['subtopicTag'] ??= rawSubTag;
    }
    if (out['isReview'] == true || out['reviewPreviousSubtopic'] == true) {
      interactionData['isReview'] = true;
    }

    // 2. Normalize matchingPairs / pairs: accepts Map OR List<Map> OR List<List>
    final rawMatching = out['matchingPairs'] ??
        out['pairs'] ??
        interactionData['matchingPairs'] ??
        interactionData['pairs'];
    if (rawMatching is List) {
      final normalizedPairs = <String, String>{};
      final richPairs = <Map<String, dynamic>>[];
      for (final entry in rawMatching) {
        if (entry is Map) {
          final eMap = Map<String, dynamic>.from(entry);
          final leftRaw = eMap['left'] ??
              eMap['prompt'] ??
              eMap['term'] ??
              eMap['source'] ??
              eMap['a'] ??
              eMap['key'];
          final rightRaw = eMap['right'] ??
              eMap['match'] ??
              eMap['definition'] ??
              eMap['target'] ??
              eMap['b'] ??
              eMap['value'];
          final leftStr = BtxLocalization.resolveDynamic(leftRaw).trim();
          final rightStr = BtxLocalization.resolveDynamic(rightRaw).trim();
          if (leftStr.isNotEmpty) {
            normalizedPairs[leftStr] = rightStr;
          }
          richPairs.add(eMap);
        } else if (entry is List && entry.length >= 2) {
          final leftStr = BtxLocalization.resolveDynamic(entry[0]).trim();
          final rightStr = BtxLocalization.resolveDynamic(entry[1]).trim();
          if (leftStr.isNotEmpty) {
            normalizedPairs[leftStr] = rightStr;
          }
        }
      }
      out['matchingPairs'] = normalizedPairs;
      if (richPairs.isNotEmpty) {
        interactionData['matchingPairsList'] = richPairs;
      }
    } else if (rawMatching is Map) {
      final normalizedPairs = <String, String>{};
      rawMatching.forEach((k, v) {
        normalizedPairs[BtxLocalization.resolveDynamic(k)] =
            BtxLocalization.resolveDynamic(v);
      });
      out['matchingPairs'] = normalizedPairs;
    } else if (rawMatching != null) {
      findings?.add(BtxValidationFinding(
        stage: 7,
        stageName: 'Schema Normalization',
        severity: 'warning',
        message:
            'Field "matchingPairs" at $jsonPath has type ${_typeName(rawMatching)}, expected Map or List.',
        path: '$jsonPath.matchingPairs',
      ));
      out['matchingPairs'] = <String, String>{};
    }

    // 3. Normalize options: accepts List OR Map (e.g. {"A": "...", "B": "..."})
    final rawOptions = out['options'];
    if (rawOptions is Map) {
      final list = <Map<String, dynamic>>[];
      rawOptions.forEach((k, v) {
        list.add({'id': k.toString(), 'text': v});
      });
      out['options'] = list;
    } else if (rawOptions != null && rawOptions is! List) {
      findings?.add(BtxValidationFinding(
        stage: 7,
        stageName: 'Schema Normalization',
        severity: 'warning',
        message:
            'Field "options" at $jsonPath has type ${_typeName(rawOptions)}, expected List or Map.',
        path: '$jsonPath.options',
      ));
      out['options'] = const [];
    }

    // 3b. Align correctIndex / correctIndices / correctOrder / letter answer with options
    final optList = out['options'] is List ? out['options'] as List : const [];
    String cleanCompare(String v) => v
        .trim()
        .toLowerCase()
        .replaceAll(RegExp(r'^\$+|\$+$'), '')
        .replaceAll('**', '')
        .replaceAll(RegExp(r'^(?:option|choice|pilihan)?\s*[a-dA-D][).:\]\s]+'), '')
        .replaceAllMapped(RegExp(r'\^\{([A-Za-z0-9])\}'), (m) => '^${m.group(1)}')
        .replaceAllMapped(RegExp(r'_\{([A-Za-z0-9])\}'), (m) => '_${m.group(1)}')
        .replaceAll(RegExp(r'\s+'), '')
        .trim();

    int resolveOptionCandidate(dynamic ref) {
      if (ref == null || optList.isEmpty) return -1;
      if (ref is num) {
        final i = ref.toInt();
        if (i >= 0 && i < optList.length) return i;
        // Tolerate 1-based AI index when it equals option count (e.g. 4 on 4 options)
        if (i == optList.length && i > 0) return i - 1;
        return -1;
      }
      if (ref is bool && optList.length >= 2) {
        return ref ? 0 : 1;
      }
      if (ref is Map) {
        final directId = ref['id'] ?? ref['optionId'] ?? ref['index'];
        if (directId != null) {
          final byId = resolveOptionCandidate(directId);
          if (byId >= 0) return byId;
        }
        final loc = BtxLocalization.parseLocalizedMap(ref);
        if (loc != null && loc.isNotEmpty) {
          for (final val in loc.values) {
            final idx = resolveOptionCandidate(val);
            if (idx >= 0) return idx;
          }
        }
        final resolvedText = BtxLocalization.resolveDynamic(ref).trim();
        if (resolvedText.isNotEmpty) {
          return resolveOptionCandidate(resolvedText);
        }
        return -1;
      }
      final s = ref.toString().trim();
      if (s.isEmpty) return -1;
      final parsedInt = int.tryParse(s);
      if (parsedInt != null) {
        if (parsedInt >= 0 && parsedInt < optList.length) return parsedInt;
        if (parsedInt == optList.length && parsedInt > 0) return parsedInt - 1;
      }
      final optPrefixMatch = RegExp(
        r'^(?:option|opt|choice|pilihan)?[_\s-]*([a-zA-Z])(?:[).:\]]|$)',
        caseSensitive: false,
      ).firstMatch(s);
      if (optPrefixMatch != null &&
          (s.length <= 12 || RegExp(r'^[a-dA-D][).:\]]\s').hasMatch(s))) {
        final letter = optPrefixMatch.group(1)!.toUpperCase();
        for (int i = 0; i < optList.length; i++) {
          final item = optList[i];
          if (item is Map &&
              (item['id'] ?? '').toString().trim().toUpperCase() == letter) {
            return i;
          }
        }
        final codeIdx = letter.codeUnitAt(0) - 65;
        if (codeIdx >= 0 && codeIdx < optList.length) return codeIdx;
      }
      final optNumMatch = RegExp(
        r'^(?:option|opt|choice|pilihan)[_\s-]*(\d+)$',
        caseSensitive: false,
      ).firstMatch(s);
      if (optNumMatch != null) {
        final n = int.tryParse(optNumMatch.group(1)!) ?? -1;
        if (n >= 1 && n <= optList.length) return n - 1;
        if (n == 0 && optList.isNotEmpty) return 0;
      }
      final low = s.toLowerCase();
      final lowClean = cleanCompare(s);
      for (int i = 0; i < optList.length; i++) {
        final item = optList[i];
        if (item is Map) {
          final rawId = (item['id'] ?? '').toString().trim().toLowerCase();
          if (rawId.isNotEmpty && rawId == low) return i;
          final rawTxt = item['text'] ??
              item['label'] ??
              item['value'] ??
              item['option'] ??
              item['content'] ??
              item['name'] ??
              item;
          final txt = BtxLocalization.resolveDynamic(rawTxt).trim().toLowerCase();
          if (txt == low || (lowClean.isNotEmpty && cleanCompare(txt) == lowClean)) {
            return i;
          }
          final loc = BtxLocalization.parseLocalizedMap(rawTxt);
          if (loc != null &&
              loc.values.any((v) =>
                  v.trim().toLowerCase() == low ||
                  (lowClean.isNotEmpty && cleanCompare(v) == lowClean))) {
            return i;
          }
        } else {
          final txt = BtxLocalization.resolveDynamic(item).trim().toLowerCase();
          if (txt == low || (lowClean.isNotEmpty && cleanCompare(txt) == lowClean)) {
            return i;
          }
        }
      }
      if (normTypeEarly == 'true_false' || normTypeEarly == 'truefalse') {
        if (low == 'true' || low == 'benar' || low == 'betul' || low == 'yes') {
          return 0;
        }
        if (low == 'false' || low == 'salah' || low == 'palsu' || low == 'no') {
          return 1;
        }
      }
      return -1;
    }

    final existingIdx = out['correctOptionIndex'];
    final needsIdxRepair = existingIdx == null ||
        existingIdx is! num ||
        existingIdx.toInt() < 0 ||
        (optList.isNotEmpty && existingIdx.toInt() >= optList.length);
    if (needsIdxRepair && optList.isNotEmpty) {
      int resolved = -1;
      for (final candidate in [
        if (existingIdx is! num || existingIdx.toInt() >= 0) existingIdx,
        out['correctIndex'],
        out['answerIndex'],
        out['correctOptionId'],
        out['correctAnswer'],
        out['answer'],
        out['correct'],
        out['sampleAnswer'],
      ]) {
        if (candidate == null) continue;
        if (candidate is List && candidate.isNotEmpty) {
          resolved = resolveOptionCandidate(candidate.first);
        } else {
          resolved = resolveOptionCandidate(candidate);
        }
        if (resolved >= 0) break;
      }
      if (resolved < 0) {
        for (int i = 0; i < optList.length; i++) {
          final item = optList[i];
          if (item is Map &&
              (item['isCorrect'] == true || item['correct'] == true)) {
            resolved = i;
            break;
          }
        }
      }
      if (resolved >= 0) {
        out['correctOptionIndex'] = resolved;
      }
    }

    if (out['correctOptionIndices'] == null) {
      final rawMulti = out['correctIndices'] ??
          out['correctOrder'] ??
          out['answerIndices'] ??
          (out['correctAnswer'] is List ? out['correctAnswer'] : null);
      if (rawMulti is List && rawMulti.isNotEmpty) {
        final mapped = <int>[];
        for (final entry in rawMulti) {
          final r = resolveOptionCandidate(entry);
          if (r >= 0 && !mapped.contains(r)) mapped.add(r);
        }
        if (mapped.isNotEmpty) {
          out['correctOptionIndices'] = mapped;
          if (out['correctOptionIndex'] == null ||
              (out['correctOptionIndex'] is num &&
                  (out['correctOptionIndex'] as num).toInt() < 0)) {
            out['correctOptionIndex'] = mapped.first;
          }
        }
      }
    }

    // 4. Normalize acceptedAnswers / correctAnswer / answer -> acceptableAnswers & sampleAnswer
    if (out['acceptableAnswers'] == null && out['acceptedAnswers'] is List) {
      out['acceptableAnswers'] = out['acceptedAnswers'];
    }
    if ((out['acceptableAnswers'] == null ||
            (out['acceptableAnswers'] is List &&
                (out['acceptableAnswers'] as List).isEmpty)) &&
        optList.isEmpty) {
      final fallbackAns =
          out['correctAnswer'] ?? out['answer'] ?? out['expectedAnswer'];
      if (fallbackAns is List && fallbackAns.isNotEmpty) {
        out['acceptableAnswers'] =
            fallbackAns.map((e) => BtxLocalization.resolveDynamic(e)).toList();
      } else if (fallbackAns != null) {
        final resolvedStr = BtxLocalization.resolveDynamic(fallbackAns).trim();
        if (resolvedStr.isNotEmpty) {
          out['acceptableAnswers'] = [resolvedStr];
          out['sampleAnswer'] ??= resolvedStr;
        }
      }
    }
    if (out['correctOptionIndices'] == null &&
        optList.length >= 2 &&
        (normTypeEarly.contains('order') ||
            normTypeEarly.contains('sequenc') ||
            normTypeEarly == 'ranking')) {
      out['correctOptionIndices'] =
          List<int>.generate(optList.length, (idx) => idx);
    }

    // 5. Normalize hints (array) -> hint (single) while preserving full list
    if (out['hint'] == null && out['hints'] is List) {
      final hints = out['hints'] as List;
      if (hints.isNotEmpty) {
        out['hint'] = hints.first;
        interactionData['hints'] = hints;
      }
    }

    // 6. Normalize feedback: String -> {'en': String}
    if (out['feedback'] is String) {
      out['feedback'] = {'en': out['feedback']};
    } else if (out['feedback'] != null && out['feedback'] is! Map) {
      out.remove('feedback');
    }

    // 7. Normalize flowchart fields safely (List -> {'nodes': List})
    for (final fcKey in const ['expectedFlowchart', 'starterFlowchart']) {
      final fcVal = out[fcKey];
      if (fcVal is List) {
        out[fcKey] = {'nodes': fcVal};
      } else if (fcVal != null && fcVal is! Map) {
        out.remove(fcKey);
      }
    }

    if (interactionData.isNotEmpty) {
      out['interactionData'] = interactionData;
    }

    return out;
  }
}
