# CloudeX BTX 61 Official Question Type Registry

| No. | Official ID | Display Name | Input Structure | Answer Structure | Renderer | Grading Method |
|---|---|---|---|---|---|---|
| 1 | `multiple_choice` | Multiple Choice | Tap one option from >=4 choices and submit. | Single option ID (e.g. "A") matching options[].id | `SelectionQuestionRenderer` | `exactMatch` |
| 2 | `multiple_select` | Multiple Select | Toggle >=2 correct options from >=4 choices. | Array of option IDs (e.g. ["A", "C"]) | `SelectionQuestionRenderer` | `multipleSelection` |
| 3 | `true_false` | True / False | Select True or False. | "true" or "false" (or option ID "A"/"B") | `SelectionQuestionRenderer` | `exactMatch` |
| 4 | `choose_best_sentence` | Choose Best Sentence | Select the grammatically or technically best sentence. | Single option ID (e.g. "B") from >=4 sentences | `SelectionQuestionRenderer` | `exactMatch` |
| 5 | `odd_one_out` | Odd One Out | Identify the single item that does not belong. | Single option ID from >=4 items | `SelectionQuestionRenderer` | `exactMatch` |
| 6 | `identify_incorrect_statement` | Identify Incorrect Statement | Select the false or flawed statement among 4. | Single option ID from >=4 statements | `SelectionQuestionRenderer` | `exactMatch` |
| 7 | `scenario_based` | Scenario Based | Read real-world scenario and choose best action. | Single option ID from >=4 scenario actions | `SelectionQuestionRenderer` | `exactMatch` |
| 8 | `assertion_reason` | Assertion & Reason | Judge Assertion and Reason with interactive True/False toggles. | Single option ID ("A"–"D") evaluating Assertion + Reason | `SelectionQuestionRenderer` | `exactMatch` |
| 63 | `assertion_reason_mcq` | Assertion & Reason (4 Choices) | Read Assertion & Reason cards and pick from 4 conclusion choices. | Single option ID ("A"–"D") evaluating Assertion + Reason cards | `OpenEndedQuestionRenderer` | `exactMatch` |
| 9 | `matching` | Matching Pairs | Pair each left item with its matching right item. | Map<String, String> of left item -> right item | `MatchingOrderingRenderer` | `matchingPairs` |
| 10 | `drag_to_match` | Drag to Match | Drag/assign items into their matching target slots. | Map<String, String> or ordered slot mapping | `MatchingOrderingRenderer` | `matchingPairs` |
| 11 | `sentence_ordering` | Sentence Ordering | Reorder scrambled words/clauses into a valid sentence. | Ordered List<String> of sentence segments | `MatchingOrderingRenderer` | `sequenceOrder` |
| 12 | `paragraph_ordering` | Paragraph Ordering | Arrange scrambled paragraphs in logical sequence. | Ordered List<String> of paragraphs | `MatchingOrderingRenderer` | `sequenceOrder` |
| 13 | `process_sequencing` | Process Sequencing | Order step-by-step workflow or engineering stages. | Ordered List<String> of process steps | `MatchingOrderingRenderer` | `sequenceOrder` |
| 14 | `ranking` | Ranking | Rank items by magnitude, priority, or chronology. | Ordered List<String> from highest to lowest | `MatchingOrderingRenderer` | `sequenceOrder` |
| 15 | `categorization` | Categorization | Assign each item into the correct category bucket. | Map<String, String> item -> category bucket | `MatchingOrderingRenderer` | `matchingPairs` |
| 16 | `fill_in_blank` | Fill in the Blank | Type the missing term or value. | String or List<String> accepted text answers | `CompletionQuestionRenderer` | `fillBlanks` |
| 17 | `cloze_passage` | Cloze Passage | Complete missing words inside a contextual passage using a word bank. | Comma-separated or ordered blank answer string | `CompletionQuestionRenderer` | `fillBlanks` |
| 64 | `cloze_type` | Cloze Passage (Type-In) | Type missing words directly into inline blanks inside a passage. | Ordered free-typed blank answer strings | `OpenEndedQuestionRenderer` | `fillBlanks` |
| 18 | `sentence_completion` | Sentence Completion | Type the missing phrase to complete the sentence. | Accepted phrase string(s) | `CompletionQuestionRenderer` | `fillBlanks` |
| 19 | `equation_completion` | Equation Completion | Complete the missing part of a mathematical equation. | Missing formula/variable expression string | `CompletionQuestionRenderer` | `fillBlanks` |
| 20 | `code_completion` | Code Completion | Fill in the missing code statement. | Missing code token/expression string | `CompletionQuestionRenderer` | `fillBlanks` |
| 21 | `diagram_completion` | Diagram Completion | Assign labels to missing diagram slots. | Map<String, String> of diagram slot -> label | `CompletionQuestionRenderer` | `matchingPairs` |
| 22 | `image_identification` | Image Identification | Inspect image/diagram and pick matching answer. | Option ID matching options[].id with valid mediaUrl | `VisualQuestionRenderer` | `exactMatch` |
| 23 | `image_selection` | Image Selection | Select the correct image card from visual grid. | Option ID referencing >=4 image options | `VisualQuestionRenderer` | `exactMatch` |
| 24 | `image_labelling` | Image Labelling | Match labels to parts of a visual diagram. | Map<String, String> of diagram part -> label | `VisualQuestionRenderer` | `matchingPairs` |
| 65 | `image_labelling_type` | Image Labelling (Type-In) | Type the correct label directly for each numbered pin on a diagram. | Map<String, String> of diagram part -> typed label | `OpenEndedQuestionRenderer` | `matchingPairs` |
| 25 | `hotspot_identification` | Hotspot Identification | Identify the target region on a diagram. | Target label/region ID in diagram | `VisualQuestionRenderer` | `imageCoordinate` |
| 26 | `find_difference` | Find the Difference | Compare visuals and identify the key difference. | Option ID describing the difference | `VisualQuestionRenderer` | `multipleSelection` |
| 27 | `graph_interpretation` | Graph Interpretation | Read values/trends from chart or waveform. | Option ID or numeric reading from graph | `VisualQuestionRenderer` | `simulationResult` |
| 28 | `diagram_comparison` | Diagram Comparison | Compare two engineering or CS diagrams. | Option ID comparing two diagrams | `VisualQuestionRenderer` | `exactMatch` |
| 29 | `numerical` | Numerical Answer | Enter calculated number graded within tolerance. | Numeric value + optional numericTolerance & unit | `MathEngineeringRenderer` | `numericTolerance` |
| 30 | `show_your_working` | Show Your Working | Enter steps; evaluated by key milestones & model steps. | Step-by-step calculation text + rubric keywords | `MathEngineeringRenderer` | `keywordRubric` |
| 62 | `structured_problem_solving` | Info, Formula & Calculate | Extract given info from the question, write the formula, and calculate the final answer. | Extracted given variables + formula + calculated numeric answer & unit | `OpenEndedQuestionRenderer` | `unitAwareNumeric` |
| 31 | `formula_selection` | Formula Selection | Choose the right formula for the physical scenario. | Option ID from >=4 candidate formulas | `MathEngineeringRenderer` | `exactMatch` |
| 32 | `unit_conversion` | Unit Conversion | Convert measurement to target unit accurately. | Converted numeric value + unit + tolerance | `MathEngineeringRenderer` | `unitAwareNumeric` |
| 33 | `equation_balancing` | Equation Balancing | Complete coefficients to balance an equation. | Balanced coefficient/expression string | `MathEngineeringRenderer` | `numericTolerance` |
| 34 | `fault_diagnosis` | Fault Diagnosis | Diagnose circuit/system fault from symptoms. | Option ID identifying the root fault | `MathEngineeringRenderer` | `exactMatch` |
| 35 | `simulation_based` | Simulation Based | Adjust circuit sliders to compute live I = V/R and P = V*I outputs. | Interactive parameter simulation state | `MathEngineeringRenderer` | `simulationResult` |
| 36 | `predict_output` | Predict Output | Read code/pseudocode and type the exact output. | Exact or normalized expected output string | `ProgrammingQuestionRenderer` | `exactMatch` |
| 37 | `find_bug` | Find the Bug | Inspect snippet and pick the bug from >=4 options. | Option ID identifying the buggy line/cause | `ProgrammingQuestionRenderer` | `exactMatch` |
| 38 | `code_ordering` | Code Ordering | Reorder scrambled code lines into working logic. | Ordered List<String> of code lines | `ProgrammingQuestionRenderer` | `sequenceOrder` |
| 39 | `code_tracing` | Code Tracing | Track variable values step-by-step. | Trace variable values per step (Map<String, String>) | `ProgrammingQuestionRenderer` | `codeTracing` |
| 40 | `pseudocode_completion` | Pseudocode Completion | Complete missing pseudocode statements and validate. | List<String> of expected pseudocode statements | `ProgrammingQuestionRenderer` | `pseudocodeEval` |
| 41 | `flowchart_builder` | Flowchart Builder | Build & connect symbols with 4-direction orthogonal arrows. | FlowchartGraph JSON (nodes, edges, ports, labels) | `ProgrammingQuestionRenderer` | `flowchartEval` |
| 42 | `code_to_flowchart` | Code to Flowchart | Convert given code into a valid interactive flowchart. | FlowchartGraph JSON matching source code logic | `ProgrammingQuestionRenderer` | `flowchartEval` |
| 43 | `flowchart_to_pseudocode` | Flowchart to Pseudocode | Read flowchart graph and write structured pseudocode. | Structured pseudocode matching starterFlowchart | `ProgrammingQuestionRenderer` | `pseudocodeEval` |
| 44 | `pseudocode_to_flowchart` | Pseudocode to Flowchart | Convert pseudocode into a connected flowchart. | FlowchartGraph JSON matching given pseudocode | `ProgrammingQuestionRenderer` | `flowchartEval` |
| 45 | `flowchart_error_correction` | Flowchart Error Correction | Fix wrong arrows, labels, or symbol order on canvas. | Corrected FlowchartGraph JSON | `ProgrammingQuestionRenderer` | `flowchartEval` |
| 46 | `block_based_programming` | Block-Based Programming | Arrange logic blocks into an executable sequence. | Ordered List<String> of logic blocks | `ProgrammingQuestionRenderer` | `sequenceOrder` |
| 66 | `code_write_run` | Write & Run Code | Write or fix C/Arduino/Python code, run it live, inspect red error lines, and verify console output. | Source code whose executed stdout matches expected output | `OpenEndedQuestionRenderer` | `codeTracing` |
| 47 | `audio_listening` | Audio Listening | Play audio clip and answer comprehension question. | Option ID with valid local/remote audioUrl | `AudioVideoQuestionRenderer` | `exactMatch` |
| 48 | `video_comprehension` | Video Comprehension | Watch video clip and answer comprehension question. | Option ID with valid local/remote videoUrl | `AudioVideoQuestionRenderer` | `exactMatch` |
| 49 | `speech_pronunciation` | Speech Pronunciation | PLANNED / DEFERRED: Practice speaking aloud; automatic speech scoring is deferred. | Deferred — self-practice only (no ASR scoring) | `AudioVideoQuestionRenderer` | `confidenceAssessment` |
| 50 | `transcription` | Audio Transcription | Listen to audio and transcribe spoken text. | Expected transcript string with audioUrl | `AudioVideoQuestionRenderer` | `keywordRubric` |
| 52 | `short_answer` | Short Answer | Type concise answer checked against key concepts. | Accepted keywords + model answer string | `OpenEndedQuestionRenderer` | `keywordRubric` |
| 53 | `long_answer` | Long Answer / Essay | Write structured paragraph graded by rubric + review. | Rubric keywords + model answer (reviewable) | `OpenEndedQuestionRenderer` | `semanticRubric` |
| 54 | `explain_why` | Explain Why | Provide reasoning; checked against causal keywords. | Key causal keywords + explanation rubric | `OpenEndedQuestionRenderer` | `keywordRubric` |
| 55 | `compare_contrast` | Compare & Contrast | Compare similarities and differences between concepts. | Comparison criteria keywords + model answer | `OpenEndedQuestionRenderer` | `keywordRubric` |
| 56 | `case_study` | Case Study | Analyze detailed case and submit written solution. | Rubric criteria + model solution | `OpenEndedQuestionRenderer` | `keywordRubric` |
| 57 | `problem_solving` | Problem Solving | Draft structured problem-solving response. | Working steps + key solution criteria | `OpenEndedQuestionRenderer` | `keywordRubric` |
| 58 | `reflection` | Learning Reflection | Reflect on understanding and key takeaways. | Self-reflection prompt (marked complete on submit) | `OpenEndedQuestionRenderer` | `confidenceAssessment` |
| 59 | `confidence_check` | Confidence Check | Rate confidence level across 4 clear tiers. | Self-rated confidence option ID ("A"–"D") | `OpenEndedQuestionRenderer` | `confidenceAssessment` |
| 60 | `self_assessment` | Self Assessment | Evaluate own mastery against learning objectives. | Self-check response + checklist reflection | `OpenEndedQuestionRenderer` | `confidenceAssessment` |
| 61 | `peer_assessment` | Peer Assessment | Review peer submission using rubric & sync feedback to lecturer. | Peer review rubric scores & comments | `OpenEndedQuestionRenderer` | `peerRubric` |
| 67 | `weak_topic_check` | Weak Topic / Subtopic Check | Student selects unclear chapters/subtopics to drive adaptive practice & alert lecturer. | Selected weak subtopics list + optional confusion note | `OpenEndedQuestionRenderer` | `confidenceAssessment` |
| 68 | `subtopic_confidence` | Confidence per Subtopic | Rate confidence (1-5) for each subtopic to personalize future quizzes and sync to lecturer. | Map of subtopic -> confidence rating (1..5) | `OpenEndedQuestionRenderer` | `confidenceAssessment` |
