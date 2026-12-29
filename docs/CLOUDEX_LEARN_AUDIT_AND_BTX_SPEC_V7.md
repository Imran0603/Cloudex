# CloudeX Learn: Ecosystem Audit Report, BTX v1.0/v7.0.0 Schema Specification & Upgrade Log

Date: 2026-12-27  
BTX Package Format Version: `1.0` (`"format": "BTX"`, `"formatVersion": "1.0"`)  
BTX Creator Prompt Version: `7.0.0` (upgraded from `6.1.0`)

---

## A. Architecture & Feature Audit Summary

### 1. Verified Technology Stack
- **Client Runtime:** Flutter / Dart (`lib/screens/learn_*.dart`, `lib/models/quiz_learning_model.dart`, `lib/services/learn_service.dart`, `lib/services/btx_package_service.dart`)
- **Shared AI Infrastructure:** Standalone `packages/cloudex_ai_core` hosted via `CloudexAiHub` (`lib/services/cloudex_ai_hub.dart`)
- **Math & Interactive Renderers:** Custom KaTeX/math expression renderer (`lib/widgets/math_expression_renderer.dart`, `lib/models/math_expression_engine.dart`), Flowchart/Pseudocode/CodeLab engines (`lib/models/flowchart_model.dart`, `lib/models/pseudocode_engine.dart`, `lib/models/codelab_engine.dart`), and 10 modular renderer groups in `lib/widgets/quiz_renderers/`
- **Storage & Sync:** Local `SharedPreferences` + `FlutterSecureStorage` + Hugging Face dataset cloud sync

### 2. Feature Inventory & Status
| Feature | Source Files | Status | Notes |
| :--- | :--- | :--- | :--- |
| Snake Road Chapter Path | `learn_chapter_screen.dart`, `studio_subject_path_draft.dart` | Fully implemented | Subtopic nodes (`N.1..N.k`) + Chapter Test node |
| Study Notes Reader & KaTeX | `learn_study_notes_screen.dart`, `formatted_study_text.dart` | Upgraded (v7.0.0) | Now displays `contentOrigin` & `sourceReference` badges + AI Teacher FAB |
| BTX ZIP Import / Export & 16-Stage Validator | `btx_package_service.dart`, `btx_normalization_layer.dart` | Fully implemented | Validates ZIP, manifest, media slots, forbidden scripts, SHA-256 |
| BTX Validation Engine 2.0 (Pedagogical Audit) | `learn_intelligence_engine.dart` (`BtxQualityAuditor`) | Implemented (New) | Audits duplicate stems, invalid `correctOptionIndex`, missing `chapterTest`, `contentOrigin` coverage, `needs_review` flags |
| Answer Evaluation Engine | `quiz_evaluation_engine.dart` | Fully implemented | 16 dedicated evaluation strategies (numeric tolerance, unit-aware, matching, ordering, flowchart, pseudocode, code tracing, rubric) |
| Mistake Notebook & Spaced Review | `learn_intelligence_engine.dart` (`LearnIntelligenceEngine`) | Implemented (New) | Rich `MistakeNotebookEntry`, configurable spaced intervals, transparent 5-stage mastery (`unseen -> viewed -> attempted -> practiced -> mastered`) |
| AI Teacher Assistant | `learn_ai_teacher_sheet.dart`, `LearnAiTeacherService` | Implemented (New) | Consumes shared `CloudexAiHub.instance.core` (zero duplicate provider code) |
| Dedicated Chapter Final Examination | `learn_chapter_screen.dart`, `btx_creator_latest.md` | Upgraded (v7.0.0) | Prompt v7.0.0 now mandates explicit `kind: "chapterTest"` assessment in every chapter |
| Role-Based Access Control (Backend Enforcement) | `learn_service.dart` | Partially implemented | Client defaults to `admin` for local studio authoring; multi-user server RBAC remains a backend roadmap item |
| Speech Pronunciation Grading | `btx_capability_registry.dart` | Deferred / Planned | Explicitly marked deferred; not faked |

### 3. Contradictions Resolved in BTX Creator Prompt (`v6.1.0 -> v7.0.0`)
1. **Compact Example Override:** v6.1.0 mandated 2 `preQuizCards`, Exam Trap block, and `Chapter N Test`, but its template only showed 1 `preQuizCard`, 0 Exam Traps, and 0 `chapterTest`. Resolved in v7.0.0.
2. **Missing Source Fidelity:** Added `contentOrigin` (`source_content` | `teacher_explanation` | `additional_method` | `examination_insight`) + `sourceReference`.
3. **Missing Visual Anti-Hallucination & Math Verification Protocols:** Added dedicated Visual Understanding Engine (`needs_review` flagging) and 5-Step Independent Mathematical Verification Engine.
4. **Prompt Version Drift:** Synced `btx_creator_latest.md`, `btx_creator_latest.txt`, `BtxPromptLibraryService.latestPromptVersion`, and `notebookLmShortChatPrompt` to `7.0.0`.

---

## B. BTX v1.0 Extended Schema Specification (100% Backward Compatible)

All new fields are optional so existing BTX v1.0 packages import with zero breaking changes.

### `StudyNoteBlock` Additions (`lib/models/quiz_learning_model.dart`)
| Field | Type | Required | Allowed Values | Runtime Usage |
| :--- | :--- | :--- | :--- | :--- |
| `contentOrigin` | `String?` | Optional | `source_content`, `teacher_explanation`, `additional_method`, `examination_insight` | Rendered as colored Source Fidelity badge in `LearnStudyNotesScreen` |
| `sourceReference` | `String?` | Optional | Free-text citation (e.g. `Slide 14, Eq (4.1)`) | Rendered as citation pill in `LearnStudyNotesScreen` |

### `QuizQuestion` Additions (`lib/models/quiz_learning_model.dart`)
| Field | Type | Required | Allowed Values | Runtime Usage |
| :--- | :--- | :--- | :--- | :--- |
| `learningObjective` | `String?` | Optional | Free-text objective | Pedagogical traceability & analytics |
| `conceptTested` | `String?` | Optional | Concept label | Weak-concept grouping in `LearnIntelligenceEngine` |
| `skillTested` | `String?` | Optional | Skill label | Assessment coverage audit |
| `questionPattern` | `String?` | Optional | Pattern identifier | Anti-duplicate auditing |
| `cognitiveLevel` | `String?` | Optional | `recall`, `understanding`, `application`, `analysis`, `evaluation`, `problem_solving` | Bloom/cognitive balance audit |
| `verificationStatus` | `String?` | Optional | `verified`, `needs_review`, `unverified` | Flagged by `BtxQualityAuditor` for human review |
| `subtopicTag` | `String?` | Optional | e.g. `"4.1"` | Maps question outcomes to subtopic mastery |
| `isReview` | `bool` | Optional (default `false`) | `true` / `false` | Spaced review gate ordering |
| `estimatedTimeSeconds` | `int?` | Optional | Positive integer | Aliased with `timeLimitSeconds` |
| `marks` | `int?` | Optional | Positive integer | Aliased with `points` for exam scoring |

---

## C. Question Type Compatibility Matrix (Summary of 61+ Canonical Types)
Source of truth: `lib/models/btx_capability_registry.dart` and `lib/models/quiz_evaluation_engine.dart`.
- **Supported (60 types):** Selection (`multiple_choice`, `multiple_select`, `true_false`, `choose_best_sentence`, `odd_one_out`, `identify_incorrect_statement`, `scenario_based`, `assertion_reason`, `assertion_reason_mcq`), Matching & Ordering (`matching`, `drag_to_match`, `sentence_ordering`, `paragraph_ordering`, `process_sequencing`, `ranking`, `categorization`), Completion (`fill_in_blank`, `cloze_passage`, `sentence_completion`, `equation_completion`, `code_completion`, `diagram_completion`), Visual (`image_identification`, `image_selection`, `image_labelling`, `image_labelling_type`, `hotspot_identification`, `find_difference`, `graph_interpretation`, `diagram_comparison`), Math & Engineering (`numerical`, `show_your_working`, `info_formula_calculate`, `formula_selection`, `unit_conversion`, `equation_balancing`, `fault_diagnosis`, `simulation_based`, `calculator_active_solve`), Programming & CS (`predict_output`, `find_bug`, `code_ordering`, `code_tracing`, `pseudocode_completion`, `flowchart_builder`, `code_to_flowchart`, `flowchart_to_pseudocode`, `pseudocode_to_flowchart`, `flowchart_error_correction`, `block_based_programming`, `code_write_run`), Audio/Video (`audio_listening`, `video_comprehension`, `transcription`), Open-Ended (`short_answer`, `long_answer`, `explain_why`, `compare_contrast`, `case_study`, `problem_solving`, `reflection`, `confidence_check`, `subtopic_confidence`, `weak_topic_check`, `self_assessment`, `peer_assessment`).
- **Deferred / Planned (1 type):** `speech_pronunciation` (requires dedicated speech-phoneme scoring backend).

---

## D. Remaining Work (Honest Roadmap)
1. **Server-Enforced Multi-Tenant RBAC:** Enforcing student vs lecturer permissions on Cloudflare Worker / Firestore backend rather than client role toggle.
2. **External CAS / Symbolic Math Verification Service:** Optional sandboxed SymPy/CAS verification microservice for automated symbolic algebra/calculus checking during lecturer BTX import.
3. **Interactive Mistake Notebook Dedicated Screen:** Surfacing `LearnIntelligenceEngine.unresolvedMistakes` and `dueForReview()` directly inside a dedicated Mistake Clinic tab with one-tap "Explain Mistake with AI Teacher".
