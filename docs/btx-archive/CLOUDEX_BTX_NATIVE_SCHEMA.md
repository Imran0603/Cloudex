# CloudeX Native BTX Package Specification

Derived directly from `lib/services/btx_package_service.dart`, `lib/services/btx_normalization_layer.dart`, `lib/models/quiz_learning_model.dart`, and `lib/models/btx_capability_registry.dart`.

## 1. Archive Format & Structure
- **Container**: Standard PKZIP (`.btx` or `.zip`), Store or Deflate compression, CRC32 verified, max uncompressed size guard enforced.
- **Required Root Files**:
  - `manifest.json`
  - `course.json` (or custom path specified by `manifest.entryCourseFile`)
- **Optional Directories**:
  - `lessons/*.json` — Sidecar lesson files
  - `quizzes/*.json` — Sidecar quiz files
  - `media/images/`, `media/diagrams/`, `media/audio/`, `media/video/` — Referenced media assets (including static `.svg` rendered by `SafeSvgRenderer` with active-content rejection)

## 2. `manifest.json` Schema
| Field | JSON Type | Required | Notes / Default |
|---|---|---|---|
| `format` | String | Yes | `"BTX"` |
| `formatVersion` | String | Yes | `"1.0"` (versions `> 1.x` rejected) |
| `packageId` | String | Yes | Unique package ID |
| `packageType` | String | Yes | `"course"` |
| `title` | String \| Object | Yes | String or `{"en": "...", "ms": "..."}` |
| `description` | String \| Object | No | Summary text |
| `language` | String | No | `"en"`, `"ms"`, or `"bilingual"` |
| `subject` | String | No | Maps to course `category` if omitted |
| `author` | String | No | Course author |
| `contentVersion` | String | No | e.g. `"1.0.0"` |
| `createdAt` | String | No | ISO-8601 timestamp |
| `entryCourseFile` | String | No | Defaults to `"course.json"` |
| `files` | Array\<Object\> | Yes | Each entry: `{"path": String, "size": int, "sha256": String}` |

## 3. `course.json` Schema
| Field | JSON Type | Required | Notes / Default |
|---|---|---|---|
| `id` / `courseId` | String | Yes | Course identifier |
| `title` | String \| Object | Yes | Non-empty title |
| `description` / `summary` | String \| Object | No | Course summary |
| `category` | String | No | Falls back to `manifest.subject` |
| `chapters` | Array\<Object\> | No | Chapter objects (`id`, `number`, `title`, `description`, `noteBlocks`/`sections`, `videoLessons`/`videos`, `assessments`/`quizzes`) |
| `lessons` | Array\<Object\|String\> | No | Inline lesson objects or `"lessons/*.json"` paths |
| `quizzes` | Array\<Object\|String\> | No | Inline quiz objects or `"quizzes/*.json"` paths |
| `questions` | Array\<Object\> | No | Root-level questions |
| `finalAssessment` | Object | No | Final exam quiz object |
| `gamification` | Object | No | `xpPerCorrectAnswer`, `completionBonusXp`, `maxHearts`, `timeLimitSeconds`, `passingPercentage` |

## 4. Canonical Question Schema (`_parseSpecQuestion` + `BtxNormalizationLayer`)
| Field | JSON Type | Required | Notes |
|---|---|---|---|
| `id` / `questionId` | String | Yes | Non-empty unique ID |
| `type` / `questionType` | String | Yes | One of the 61 canonical IDs |
| `displayTitle` | String \| Object | No | Independent card/activity title (never merged into `questionText`) |
| `instruction` / `instructions` | String \| Object | No | Short learner instruction |
| `questionText` / `question` / `prompt` | String \| Object | Yes | Primary question statement |
| `supportingContent` | String \| Object | No | Passage, formula, or supporting context |
| `answerPrompt` | String \| Object | No | Prompt label above answer workspace |
| `options` | Array\<String\|Object\> \| Object | Type-dependent | Normalized to `options` + `optionsLocalized`; objects support `{id, text, label, value}` |
| `correctAnswer` / `correctIndex` | String \| int \| Array | Type-dependent | Option ID, option text, 0-based index, or array of indices/IDs |
| `acceptableAnswers` / `acceptedAnswers` | Array\<String\> | Type-dependent | Accepted text/numerical equivalents |
| `matchingPairs` / `pairs` | Object \| Array | Matching | Object `{"Left": "Right"}` or Array `[{"left": "...", "right": "..."}]` / `[{"prompt": "...", "match": "..."}]` |
| `diagramHotspots` | Array\<Object\> | Hotspot | `{id, label, normalizedX, normalizedY, radius}` |
| `expectedFlowchart` / `starterFlowchart` | Object | Flowchart | `{nodes: [...], edges: [...]}` |
| `expectedPseudocode` / `starterPseudocode` | Array\<String\> \| String | Pseudocode | Lines of pseudocode |
| `tolerance` / `numericTolerance` | Number | Numerical | Default `0.01` |
| `unit` | String | Unit Conversion | Expected SI unit |
| `hint` / `hints` | String \| Object \| Array | No | Hint text or array |
| `explanation` | String \| Object | No | Post-submission explanation |
| `feedback` | Object \| String | No | `{"correct": ..., "incorrect": ...}` |
| `media` | Object \| Array \| String | No | `{mediaType, filePath}` or path string |
| `points` | Integer | No | Default `10` |
| `difficulty` | String | No | Default `"medium"` |
| `interactionData` / `payload` | Object | No | Type-specific metadata (`blanks`, `simulationParams`, `expectedTrace`, `rubricCriteria`, `categories`, etc.) |

