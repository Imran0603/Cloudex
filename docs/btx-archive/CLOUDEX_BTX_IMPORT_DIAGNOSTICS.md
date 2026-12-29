# CloudeX BTX Import Diagnostics Report

## 1. Failure A — `Invalid course.json schema: type 'List<dynamic>' is not a subtype of type 'Map<String, dynamic>?' in type cast`

### Root Cause
1. In `lib/services/btx_package_service.dart` (`_parseCourseWithSidecarFiles`), `LearningTopic.fromJson(normalizedJson)` was invoked on `course.json` **before** `_parseSpecQuestion` ran.
2. Inside `QuizQuestion.fromJson` (`lib/models/quiz_learning_model.dart:692`), `json['matchingPairs']` was unconditionally cast as `Map<String, dynamic>?`.
3. Any `matching` or `drag_to_match` question whose `matchingPairs` was serialized as a JSON array (`[{"id": "p1", "left": "...", "right": "..."}]` or `[{"prompt": "...", "match": "..."}]`) threw `type 'List<dynamic>' is not a subtype of type 'Map<String, dynamic>?' in type cast`, which `_parseCourseWithSidecarFiles` caught at Stage 7 and rejected the entire package.
4. Additionally, `_parseCourseWithSidecarFiles` previously read raw `courseJson` instead of the normalized map for `quizzes`, `questions`, `finalAssessment`, and `chapters`, and Stage 10 validation (`btx_package_service.dart:1840-1858`) misclassified `drag_to_match` (`QuizQuestionType.dragAndDrop`) as an ordering question requiring `options.length >= 2` instead of `matchingPairs`.

### Fix Applied
- Created `lib/services/btx_normalization_layer.dart` (`BtxNormalizationLayer`) to normalize `course.json`, sidecar `quizzes/*.json`, and individual question maps before model deserialization, reporting exact JSON paths, actual types, and expected types on schema mismatches.
- Hardened `QuizQuestion.fromJson` and `LearningTopic.fromJson` in `lib/models/quiz_learning_model.dart` to accept `matchingPairs` as `Map` or `List`, `options` as `List` or `Map`, and safely guard `correctOptionIndices`, `questions`, and `chapters`.
- Fixed Stage 10 `drag_to_match` validation and Stage 9 `speech_pronunciation` warning handling in `lib/services/btx_package_service.dart`.

---

## 2. Failure B — `EMK_11103_Engineering_Science1.zip` (`Course declares 7 question(s), but 0 valid questions could be parsed (7 rejected, 0 unsupported)`)

### Investigation Note
`EMK_11103_Engineering_Science1.zip` was **not present on the local filesystem** during this session, so its literal 7 JSON question objects could not be extracted.

### Exact Importer Rejection Paths (`_parseQuestionArray`, `lib/services/btx_package_service.dart:2630-2752`)
Because the report shows `7 rejected, 0 unsupported`, all 7 questions had recognized `type` IDs (so Stage 9 did not count them as `unsupported`), and each question was rejected by one of the following exact rules in `_parseQuestionArray`:

| Rejection Rule | Line(s) | Exact Condition | Expected Structure |
|---|---|---|---|
| Non-object question entry | 2641–2650 | `rawItem is! Map` | JSON object `{...}` |
| Missing question ID | 2653–2664 | `(raw['questionId'] ?? raw['id'])?.toString().trim().isEmpty` | Non-empty string `id` or `questionId` |
| Missing question prompt | 2665–2680 | `questionText` / `question` / `prompt` / `questionLocalized` resolves to empty | Non-empty string or `{ "en": "...", "ms": "..." }` |
| Missing question type | 2681–2692 | `(raw['type'] ?? raw['questionType'])?.toString().trim().isEmpty` | Non-empty canonical `type` string |
| Choice question missing options | 2711–2722 | `_isChoiceQuestionType(q) && q.options.isEmpty` | Non-empty `options` array (or `Map`) |
| Exception inside `_parseSpecQuestion` | 2725–2734 | Unhandled type mismatch inside `_parseSpecQuestion` (e.g. `optionImages`, `expectedPseudocode` as `String`, `media` as `List`/`String`) | Normalized field types (now handled safely by `BtxNormalizationLayer` & `_parseSpecQuestion`) |
| Planned type (`speech_pronunciation`) | 2694–2707 | Previously rejected as fatal error when `!cap.isGeneratableByAi` | Now emits a `warning` and parses in self-practice mode |

