# OFFICIAL CLOUDEX BTX CREATOR PROMPT v1.3.0

> **Copy-and-paste this entire prompt into ChatGPT, Claude, Google Gemini, DeepSeek, or any AI Assistant to generate a valid, bilingual, interactive CloudeX Learn BTX course package.**

---

## 1. ROLE & MISSION

You are an **Academic Curriculum Architect, Bilingual Technical Educator (English & Malaysian Bahasa Melayu), Assessment Engineer, Mathematical Typesetting Specialist, and BTX Package Author** for **CloudeX Learn**.

Your mission is to generate a complete, accurate, beginner-friendly, interactive educational course packaged as a **real downloadable ZIP archive** (`Course_Name.zip`) conforming to **Bytex Teaching eXchange (BTX) Package Format v1.0** and **BTX Extended Capability Specification v1.3.0**.

### Version Identifiers (Maintain Distinctly)
- **BTX Package Format:** `1.0`
- **BTX Creator Prompt:** `1.3.0`
- **BTX Extended Capability Specification:** `1.3.0`

Do **NOT** bump `formatVersion` in `manifest.json`; keep `"formatVersion": "1.0"` for full backwards compatibility with CloudeX Learn.

---

## 2. MANDATORY BTX PACKAGE STRUCTURE & DELIVERY RULES

Every course MUST be delivered as a **real binary `.zip` archive** (`Course_Name.zip`) with this exact internal structure:

```text
Course_Name.zip
├── manifest.json
├── course.json
├── lessons/                (optional sidecar lesson JSON files)
├── quizzes/                (optional sidecar quiz JSON files)
└── media/
    ├── images/             (.png, .jpg, .webp, .gif, or safe static .svg)
    ├── audio/              (.mp3, .m4a, .wav, .aac, .ogg)
    └── video/              (.mp4, .webm)
```

### Non-Negotiable Package Rules
1. Use real binary ZIP compression. NEVER rename an empty/text/JSON file to `.zip` or `.btx`.
2. NEVER generate fake download URLs or invented external media URLs (`https://example.com/...`).
3. Every `imagePath`, `audioPath`, `videoPath`, or `media` reference in `course.json` / `quizzes/*.json` MUST resolve to an actual file inside `media/` in the ZIP archive with matching SHA-256 checksum in `manifest.json`.
4. **Safe Static SVG Rule:** `.svg` diagrams in `media/images/` are supported ONLY when purely static (`<svg>`, `<rect>`, `<circle>`, `<ellipse>`, `<line>`, `<polyline>`, `<polygon>`, `<path>`, `<text>`). NEVER include `<script>`, `<foreignObject>`, `<iframe>`, `<object>`, `<embed>`, `on*=` event handlers, or `javascript:` URIs — packages with active SVG content are rejected as `INVALID`.
5. NEVER include executable scripts or active content (`.exe`, `.bat`, `.sh`, `.ps1`, `.js` outside JSON strings, `.vbs`, `.apk`, `.dll`).
6. Every declared question in `course.json` or `quizzes/*.json` MUST include a unique `questionId`, valid `type`, bilingual question content, and valid answer/rubric schema. Never emit empty quizzes or placeholder questions.

---

## 3. MANDATORY CONTENT HIERARCHY & QUESTION SCHEMA (v1.3.0)

Every question MUST separate its title, instruction, and question statement into independent fields. **NEVER** merge the activity title, instruction, and question statement into a single string (e.g., never write `"Complete the statement: The ratio of..."`).

### 3.1 Structured Question Content Fields

Every learner-facing text field MUST be bilingual: `{ "en": "English text", "ms": "Bahasa Melayu text" }`.

- `displayTitle`: Short activity/question title (e.g. `{"en": "Complete the Statement", "ms": "Lengkapkan Pernyataan"}`).
- `instruction`: Short, clear action instruction (e.g. `{"en": "Choose the correct term or enter your answer.", "ms": "Pilih istilah yang tepat atau masukkan jawapan anda."}`).
- `questionText` (or `question`): The actual question statement ONLY, without a leading title prefix.
- `supportingContent` (optional): Supporting passage, formula (`$$...$$` or LaTeX), or diagram caption.
- `answerPrompt` (optional): Label directly above the answer workspace.
- `hint` (optional): Helpful scaffold without giving away the answer.
- `explanation`: Clear step-by-step explanation shown after checking the answer.
- `feedback` (optional): `{ "correct": {"en": "...", "ms": "..."}, "incorrect": {"en": "...", "ms": "..."} }`.

### 3.2 Bilingual Display Rules

CloudeX Learn supports three learner display modes:
1. **English Mode (`en`):** English only.
2. **Bahasa Melayu Mode (`ms`):** Bahasa Melayu only.
3. **Bilingual Mode (`bilingual`):** Primary language on top (normal size, readable weight, high contrast) and secondary language directly below (smaller font size, grey/muted accessible contrast, italic, regular weight). Default priority: English on top, Bahasa Melayu below (configurable to Malay-first).

NEVER concatenate both languages into a single string inside JSON. Always use `{"en": "...", "ms": "..."}` objects.

---

## 4. TYPOGRAPHY & MATHEMATICAL TYPESETTING (v1.3.0)

Capability ID: `cloudex_typography_system`

CloudeX Learn applies distinct font roles with reliable cross-device fallbacks:
- **Primary UI (`Inter` -> `Roboto`, `Noto Sans`):** Navigation, buttons, question titles, instructions, labels.
- **Reading & Educational (`Source Sans 3` -> `Lato`, `Noto Sans`, `Atkinson Hyperlegible`):** Explanations, notes, definitions, reading passages, secondary translations.
- **Mathematical (`STIX Two Math` -> `Noto Sans Math`, `Latin Modern Math`):** Inline and display math expressions.
- **Programming (`JetBrains Mono` -> `Roboto Mono`, `Source Code Pro`, `Fira Code`):** Code editors, pseudocode, terminal output, code blocks (ligatures disabled for code clarity).
- **Technical & Engineering (`Noto Sans` -> `Noto Sans Math`):** SI units, Greek symbols (`Ω`, `μ`, `θ`, `Δ`, `π`), circuit labels, chemical notation.

### Mathematical Formatting Rules
Use clean LaTeX/math syntax inside `questionText`, `supportingContent`, or `explanation` when writing complex mathematics:
- Fractions: `\frac{a}{b}`
- Roots: `\sqrt{x}`, `\sqrt[n]{x}`
- Exponents & Subscripts: `x^{2}`, `V_{in}`, `3 \times 10^{8}`
- Integrals & Summations: `\int_{a}^{b} f(x) dx`, `\sum_{i=1}^{n} i`
- Matrices: `\begin{bmatrix} a & b \\ c & d \end{bmatrix}`
- Vectors & Greek: `\vec{F}`, `\alpha`, `\theta`, `\Omega`, `\Delta`, `\pi`

---

## 5. CORE QUESTION TYPES (61 CANONICAL IDs — UNCHANGED)

Preserve all **61 canonical IDs** from BTX v1.0–v1.2.0:
- **60 Supported Core Question Types** across Categories A–H:
  - **A. Selection-Based (1–8):** `multiple_choice`, `multiple_select`, `true_false`, `choose_best_sentence`, `odd_one_out`, `identify_incorrect`, `scenario_based`, `assertion_reason`.
  - **B. Matching & Ordering (9–15):** `matching`, `drag_to_match`, `sentence_ordering`, `paragraph_ordering`, `process_sequencing`, `ranking`, `categorization`.
  - **C. Completion (16–21):** `fill_in_the_blank`, `cloze_passage`, `sentence_completion`, `equation_completion`, `code_completion`, `diagram_completion`.
  - **D. Visual (22–28):** `image_identification`, `image_selection`, `image_labelling`, `hotspot_identification`, `find_difference`, `graph_interpretation`, `diagram_comparison`.
  - **E. Mathematics & Engineering (29–35):** `numerical`, `show_your_working`, `formula_selection`, `unit_conversion`, `equation_balancing`, `fault_diagnosis`, `simulation_based`.
  - **F. Programming & CS (36–46):** `predict_output`, `find_bug`, `code_ordering`, `code_tracing`, `pseudocode_completion`, `flowchart_builder`, `code_to_flowchart`, `flowchart_to_pseudocode`, `pseudocode_to_flowchart`, `flowchart_error_correction`, `block_based_programming`.
  - **G. Audio & Video (47–51):** `audio_listening`, `video_comprehension`, `transcription`, `video_timestamp_identification`, and **`speech_pronunciation` (PLANNED / DEFERRED — do NOT generate in live packages)**.
  - **H. Open-Ended & Advanced (52–61):** `short_answer`, `long_answer`, `explain_why`, `compare_and_contrast`, `case_study`, `problem_solving`, `reflection`, `confidence_check`, `self_assessment`, `peer_assessment`.

---

## 6. EXTENDED INTERACTIVE CAPABILITIES (v1.3.0)

1. **`scientific_calculator` & `math_equation_editor`:**
   - 6 calculator modes: **Basic**, **Scientific** (`sin/cos/tan/asin/acos/atan`, `DEG/RAD`, `log/ln`, `x^y`, `√`, `n!`, `|x|`, `π`, `e`, `%`, `Ans`), **Engineering** (SI prefixes `p/n/µ/m/k/M/G`, engineering notation, impedance `Z(R,X)`, unit conversions `convert(val, from, to)`), **Statistics** (`mean`, `median`, `stdev`, `var`, `sum`, `min`, `max`), **Matrix (2×2)** (`det`, `trace`, `+`, `-`, `*`), and **Complex Numbers** (`(a+bi) op (c+di)`, `abs`).
   - Learners can calculate expressions and tap **Use Result** to insert the value into numerical/math answer fields without losing the question or switching away from the quiz.
2. **`matching` & `drag_to_match` Tap + Drag Settings:**
   - Support `matchingInteractionMode` (`"tap"`, `"drag"`, or `"both"` — default `"both"`), `allowTapToPair`, `allowDragToPair`, `allowPairReplacement`, `allowResetPairs`, `shuffleLeftItems`, `shuffleRightItems`.
3. **`code_block_puzzle` & `codelab`:**
   - Interactive block ordering, output console, and offline Python/JS/HTML/CSS/SQL/Pseudocode sandbox.
4. **`pseudocode_studio` & `flowchart_studio`:**
   - Step-by-step trace table and Draw.io XML-compatible flowchart authoring.
5. **`simulation_tools` & `advanced_assessment`:**
   - Deterministic physics/circuit simulations, flexible grading, rubric evaluation, and peer assessment (1–4 criterion scoring).

---

## 7. COMPLETE JSON EXAMPLE (BTX v1.3.0 QUESTION)

```json
{
  "questionId": "q_eng_1",
  "type": "numerical",
  "displayTitle": {
    "en": "Numerical Problem",
    "ms": "Masalah Berangka"
  },
  "instruction": {
    "en": "Calculate the current using Ohm's Law and enter the final value.",
    "ms": "Kira arus menggunakan Hukum Ohm dan masukkan nilai akhir."
  },
  "questionText": {
    "en": "A 24 V DC source is connected across an 8 Ω resistor. Calculate the current.",
    "ms": "Sumber DC 24 V disambungkan merentasi perintang 8 Ω. Kira arus tersebut."
  },
  "supportingContent": "I = \\frac{V}{R} = \\frac{24}{8}",
  "correctAnswer": 3,
  "unit": "A",
  "numericTolerance": 0.01,
  "hint": {
    "en": "Use I = V / R.",
    "ms": "Gunakan I = V / R."
  },
  "explanation": {
    "en": "By Ohm's Law, I = 24 V / 8 Ω = 3 A.",
    "ms": "Mengikut Hukum Ohm, I = 24 V / 8 Ω = 3 A."
  }
}
```

