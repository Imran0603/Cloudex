import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:provider/provider.dart';
import '../services/cloud_state.dart';
import 'studio_web_bridge_stub.dart'
    if (dart.library.js_interop) 'studio_web_bridge_web.dart';
import '../models/btx_demo_catalog.dart';
import '../models/ota_release_info.dart';
import '../models/quiz_learning_model.dart';
import '../screens/ai_vision_admin_screen.dart';
import '../screens/btx_creator_prompt_screen.dart';
import '../screens/btx_quiz_demo_lab_screen.dart';
import '../screens/btx_studio_screen.dart';
import '../screens/cloudex_auth_screen.dart';
import '../screens/crp_dashboard_screen.dart';
import '../screens/docs_space_screen.dart';
import '../screens/friends_sharing_screen.dart';
import '../screens/gallery_screen.dart';
import '../screens/global_search_screen.dart';
import '../screens/home_screen.dart';
import '../screens/learn_analytics_screen.dart';
import '../screens/learn_arcade_modes_screen.dart';
import '../screens/learn_chapter_screen.dart';
import '../screens/learn_cheatsheet_screen.dart';
import '../screens/learn_codelab_studio_screen.dart';
import '../screens/learn_math_labs_screen.dart';
import '../screens/learn_play_screen.dart';
import '../screens/learn_profile_screen.dart';
import '../screens/learn_quiz_engine_screen.dart';
import '../screens/learn_simulators_screen.dart';
import '../screens/learn_social_screens.dart';
import '../screens/learn_study_notes_screen.dart';
import '../screens/learn_subject_screen.dart';
import '../screens/learning_hub_screen.dart';
import '../screens/library_screen.dart';
import '../screens/linked_devices_screen.dart';
import '../screens/media_space_screen.dart';
import '../screens/music_studio_screen.dart';
import '../screens/private_vault_screen.dart';
import '../screens/profile_screen.dart';
import '../screens/storage_manager_screen.dart';
import '../screens/trash_screen.dart';
import '../screens/version_history_screen.dart';
import 'studio_draft_screens.dart';
import 'studio_media_draft_screens.dart';

class _StudioItem {
  final String id;
  final String title;
  final String file;
  final Widget Function() builder;
  const _StudioItem(this.id, this.title, this.file, this.builder);
}

/// Single-engine 4-column Stitch Multi-Board for ALL real CloudeX Flutter screens:
/// - Cloud Storage (13 screens)
/// - Learn Hub & All Lab Sub-Screens (20 screens)
/// - All 61 Quiz Types rendered one-by-one in the real LearnQuizEngineScreen
class StudioMultiBoard extends StatefulWidget {
  final String initialBoard;
  const StudioMultiBoard({super.key, required this.initialBoard});

  @override
  State<StudioMultiBoard> createState() => _StudioMultiBoardState();
}

class _StudioMultiBoardState extends State<StudioMultiBoard> {
  late String _board;
  bool _studioDark = true;
  String _studioAccent = 'petrol';
  late final List<_StudioItem> _cloudItems;
  late final List<_StudioItem> _homeItems;
  late final List<_StudioItem> _subjectItems;
  late final List<_StudioItem> _playItems;
  late final List<_StudioItem> _saveItems;
  late final List<_StudioItem> _profileItems;
  late final List<_StudioItem> _quizItems;
  void Function()? _unsubBoard;

  @override
  void initState() {
    super.initState();
    _board = widget.initialBoard;
    _cloudItems = _buildCloudItems();
    _homeItems = _buildHomeItems();
    _subjectItems = _buildSubjectItems();
    _playItems = _buildPlayItems();
    _saveItems = _buildSaveItems();
    _profileItems = _buildProfileItems();
    _quizItems = _buildAll61QuizItems();

    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted) return;
      try {
        Provider.of<CloudState>(context, listen: false)
            .seedStudioDemoMediaIfEmpty();
      } catch (_) {}
    });

    _unsubBoard = listenStudioBoardSwitch(
      (next) {
        if (next != _board && mounted) {
          setState(() => _board = next);
        }
      },
      onTheme: (isDark) {
        if (isDark != _studioDark && mounted) {
          setState(() => _studioDark = isDark);
        }
      },
      onAccent: (accent) {
        if (accent != _studioAccent && mounted) {
          setState(() => _studioAccent = accent);
        }
      },
    );
  }

  @override
  void dispose() {
    _unsubBoard?.call();
    super.dispose();
  }

  void _mention(_StudioItem item) {
    Clipboard.setData(ClipboardData(text: '@${item.id} '));
    postStudioMention(item.id, item.title, item.file);
    ScaffoldMessenger.of(context).clearSnackBars();
    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(
        content: Text('Mentioned @${item.id} (copied & added to chat)'),
        duration: const Duration(milliseconds: 1400),
        behavior: SnackBarBehavior.floating,
      ),
    );
  }

  List<_StudioItem> _buildCloudItems() => [
        _StudioItem('App_Home', 'Cloud Home', 'home_screen.dart', () => const HomeScreen()),
        _StudioItem('App_Gallery', 'Photos & Gallery', 'gallery_screen.dart', () => const GalleryScreen()),
        _StudioItem('App_Library', 'Files Library', 'library_screen.dart', () => const LibraryScreen()),
        _StudioItem('App_PC_Link', 'PC Cloud Disk', 'media_space_screen.dart', () => const PcCloudLinkScreen()),
        _StudioItem('App_Docs_Space', 'Documents Space', 'docs_space_screen.dart', () => const DocsSpaceScreen()),
        _StudioItem('App_Music_Studio', 'Music Studio', 'music_studio_screen.dart', () => const MusicStudioScreen()),
        _StudioItem('App_Storage_Manager', 'Storage Manager', 'storage_manager_screen.dart', () => const StorageManagerScreen()),
        _StudioItem('App_Trash', 'Trash / Bin', 'trash_screen.dart', () => const TrashScreen()),
        _StudioItem('App_Private_Vault', 'Private Vault', 'private_vault_screen.dart', () => const PrivateVaultScreen()),
        _StudioItem('App_Friends_Sharing', 'Friends & Sharing', 'friends_sharing_screen.dart', () => const FriendsSharingScreen()),
        _StudioItem('App_Linked_Devices', 'Linked Devices & Virtual Number', 'linked_devices_screen.dart', () => const LinkedDevicesScreen()),
        _StudioItem('App_Profile', 'Profile & Settings', 'profile_screen.dart', () => const ProfileScreen()),
        _StudioItem('App_AI_Vision_Admin', 'AI Vision Admin', 'ai_vision_admin_screen.dart', () => const AiVisionAdminScreen()),
        _StudioItem('App_CRP_Dashboard', 'CRP Cluster & 10 Accounts', 'crp_dashboard_screen.dart', () => const CrpDashboardScreen()),
        _StudioItem('App_Auth_Startup', 'Startup Auth', 'cloudex_auth_screen.dart', () => const CloudeXAuthScreen(isFirstTimeSetup: true)),
        _StudioItem('App_Global_Search', 'Global Search', 'global_search_screen.dart', () => const GlobalSearchScreen()),
        _StudioItem(
          'App_Version_Latest',
          'App Version (Latest)',
          'version_history_screen.dart',
          () => const VersionHistoryScreen(
            autoLoadOnInit: false,
            previewCurrentName: '1.0.15',
            previewCurrentCode: 81,
            previewVersionsOverride: [
              OtaReleaseInfo(
                version: '1.0.15',
                versionCode: 81,
                releaseDate: '2026-12-08',
                releaseNotes:
                    '• Pembaikan muat turun pautan web\n• Reka bentuk Messages padat\n• CloudeX Learn 4 tab dengan penapis Saved',
                apkUrl: 'https://cloudex.bytex.work/api/ota/download',
                fileSize: '128.3 MB',
              ),
              OtaReleaseInfo(
                version: '1.0.15',
                versionCode: 80,
                releaseDate: '2026-12-08',
                releaseNotes: '• Real Liquid Glass & FCM Push < 1 saat',
                apkUrl: 'https://cloudex.bytex.work/api/ota/download',
                fileSize: '128.3 MB',
              ),
            ],
          ),
        ),
        _StudioItem(
          'App_Version_Update',
          'App Version (Update Ready)',
          'version_history_screen.dart',
          () => const VersionHistoryScreen(
            autoLoadOnInit: false,
            previewCurrentName: '1.0.15',
            previewCurrentCode: 81,
            highlightedRelease: OtaReleaseInfo(
              version: '1.0.16',
              versionCode: 82,
              releaseDate: '2026-12-09',
              releaseNotes:
                  '• Skrin kemas kini CloudeX baharu dengan Downgrade Version\n• Reka bentuk Messages padat & penambahbaikan kelajuan',
              apkUrl: 'https://cloudex.bytex.work/api/ota/download',
              fileSize: 'Smart Delta 23.7 MB',
            ),
            previewVersionsOverride: [
              OtaReleaseInfo(
                version: '1.0.16',
                versionCode: 82,
                releaseDate: '2026-12-09',
                releaseNotes:
                    '• Skrin kemas kini CloudeX baharu dengan Downgrade Version\n• Reka bentuk Messages padat',
                apkUrl: 'https://cloudex.bytex.work/api/ota/download',
                fileSize: '23.7 MB',
              ),
              OtaReleaseInfo(
                version: '1.0.15',
                versionCode: 81,
                releaseDate: '2026-12-08',
                releaseNotes: '• Binaan stabil terdahulu',
                apkUrl: 'https://cloudex.bytex.work/api/ota/download',
                fileSize: '128.3 MB',
              ),
            ],
          ),
        ),
      ];

  LearningTopic _sampleCourse() => const LearningTopic(
        id: 'emk11003_preview',
        title: 'EMK11003 Computer Programming (C)',
        courseCode: 'EMK11003',
        category: 'Computer Science & Engineering',
        semester: 'Sem 1',
        academicYear: '2026',
        estimatedDuration: '6 Hours',
        author: 'CloudeX Web Admin',
        summary: 'Complete C Programming exam prep: 4 chapters, 14 micro-topics, 60 questions with Teach-First cards and 3D C memory/CPU models.',
        videoUrl: '',
        videoDuration: '12:00',
        learningObjectives: [
          'Explain CPU machine cycle, memory hierarchy, and C compilation stages.',
          'Build structured programs with selection, loops, functions, and pointers.',
        ],
        keyNotes: ['CPU = CU + ALU + Registers', 'int *p = &a; *p accesses value of a'],
        questions: [
          QuizQuestion(
            id: 'emk_prev_q1',
            question: 'What is the correct sequence of the CPU machine cycle?',
            options: [
              'Fetch, Decode, Execute, Store',
              'Decode, Fetch, Store, Execute',
              'Execute, Fetch, Decode, Store',
              'Store, Decode, Fetch, Execute',
            ],
            correctOptionIndex: 0,
            explanation: 'The CPU always fetches an instruction from RAM, decodes it in the CU, executes it in the ALU, and stores the result.',
          ),
          QuizQuestion(
            id: 'emk_prev_q2',
            question: 'Which loop in C guarantees that its body executes at least once?',
            options: ['for loop', 'while loop', 'do-while loop', 'nested if'],
            correctOptionIndex: 2,
            explanation: 'A do-while loop checks its condition after executing the loop body, so it runs at least once.',
          ),
          QuizQuestion(
            id: 'emk_prev_q3',
            question: 'Which operator returns the memory address of a variable x in C?',
            options: ['*x', '&x', '%x', '#x'],
            correctOptionIndex: 1,
            explanation: 'The address-of operator (&) returns the memory address of a variable, e.g. int *p = &x;.',
          ),
          QuizQuestion(
            id: 'emk_prev_q4',
            question: 'Which format specifier is used with scanf() to read a double value in C?',
            options: ['%d', '%f', '%lf', '%c'],
            correctOptionIndex: 2,
            explanation: 'scanf() requires %lf for double variables and %f for float variables.',
          ),
        ],
        chapters: [
          LearnChapter(
            id: 'emk_ch1',
            number: 1,
            title: 'Ch 1: Introduction to Computer Programming',
            description: 'Hardware, CPU Machine Cycle, Flowcharts, Identifiers & Operators',
            estimatedDuration: '45 min',
            subtopics: [
              'Computer Organization & CPU Cycle',
              'Algorithm, Pseudocode & Flowchart',
              'C Data Types, Variables & Constants',
              'Operators, Precedence & Type Casting',
            ],
            noteBlocks: [
              // ── 1.1 Computer Organization, Standard Libraries & C Program Anatomy ──
              StudyNoteBlock(
                id: 'n11_1',
                stepTag: '1.1.1',
                type: StudyNoteBlockType.paragraph,
                title: '1.1.1 Von Neumann Computer Architecture',
                content:
                    'A modern computer follows the Von Neumann architecture, where both program instructions and data share the same main memory (RAM). Every C program you write is translated into binary machine instructions, loaded into RAM, and executed step-by-step by the Central Processing Unit (CPU).',
                extraDetail:
                    'The stored-program concept allows the same hardware to run any software simply by loading different instructions into RAM.',
              ),
              StudyNoteBlock(
                id: 'n11_bus',
                stepTag: '1.1.1.1',
                type: StudyNoteBlockType.definition,
                title: '1.1.1.1 System Buses (Address, Data & Control)',
                content:
                    'Three parallel pathways link the CPU to RAM and I/O devices: the Address Bus carries memory locations (unidirectional), the Data Bus transfers actual instructions/values (bidirectional), and the Control Bus coordinates Read/Write and clock timing signals.',
              ),
              StudyNoteBlock(
                id: 'n11_diag',
                stepTag: '1.1.1.1',
                type: StudyNoteBlockType.diagram,
                diagramType: 'cpu_architecture',
                title: 'Figure 1.1: CPU, Memory & System Bus Block Diagram',
                caption:
                    'Data enters through Input, is fetched from RAM over the System Bus into CPU Registers, decoded by the Control Unit (CU), computed in the ALU, and sent to Output.',
              ),
              StudyNoteBlock(
                id: 'n11_2',
                stepTag: '1.1.1',
                type: StudyNoteBlockType.table,
                title: 'Core Hardware Components & Roles',
                tableRows: [
                  ['Component', 'Primary Role', 'Example'],
                  ['Control Unit (CU)', 'Fetches & decodes instructions; directs data flow', 'Instruction decoder'],
                  ['ALU', 'Performs arithmetic (+, -, *, /) and logic (<, ==)', 'Integer / FP units'],
                  ['Registers', 'Ultra-fast storage inside CPU for active values', 'PC, IR, Accumulator'],
                  ['Main Memory (RAM)', 'Volatile workspace holding running programs & data', '16 GB DDR5'],
                  ['Secondary Storage', 'Permanent non-volatile storage for files & binaries', 'NVMe SSD'],
                ],
              ),
              StudyNoteBlock(
                id: 'n11_3',
                stepTag: '1.1.1.2',
                type: StudyNoteBlockType.equation,
                title: '1.1.1.2 CPU Machine Cycle & Clock Period Calculation',
                content: 'T = 1 / f   (Cycle: Fetch → Decode → Execute → Store)',
                extraDetail:
                    'Worked Calculation: If a CPU runs at frequency f = 2.5 GHz (2.5 × 10⁹ Hz), then one clock cycle takes T = 1 / (2.5 × 10⁹) = 0.4 nanoseconds (0.4 ns).',
              ),
              StudyNoteBlock(
                id: 'n11_lib',
                stepTag: '1.1.2',
                type: StudyNoteBlockType.table,
                title: '1.1.2 Essential C Standard Libraries (#include)',
                tableRows: [
                  ['Library Header', 'When You Need It', 'Common Functions'],
                  ['<stdio.h>', 'All keyboard input & screen/file output', 'printf(), scanf(), fopen()'],
                  ['<math.h>', 'Scientific & algebraic calculations', 'sqrt(), pow(), fabs(), sin()'],
                  ['<stdlib.h>', 'Memory allocation, conversions, random', 'malloc(), free(), rand(), abs()'],
                  ['<string.h>', 'Working with text strings', 'strlen(), strcpy(), strcmp()'],
                  ['<stdbool.h>', 'Using clean true / false boolean type', 'bool, true, false'],
                ],
              ),
              StudyNoteBlock(
                id: 'n11_4',
                stepTag: '1.1.3',
                type: StudyNoteBlockType.numberedList,
                title: '1.1.3 Mandatory Parts of Every C Program & Compilation Stages',
                items: [
                  'Preprocessor Directive (#include <stdio.h>): Tells the compiler which library function declarations to load before compiling.',
                  'Entry Point Function (int main(void)): Every C program MUST have exactly one main() function; execution always starts at its opening brace {.',
                  'Statements & Semicolons (;): Every executable C instruction must end with a semicolon (;).',
                  'Return Statement (return 0;): Sends exit status 0 back to the Operating System to confirm the program finished without errors.',
                  '4-Stage Build Pipeline: Preprocessor (.i) → Compiler (.s assembly) → Assembler (.o machine code) → Linker (final executable).',
                ],
              ),
              StudyNoteBlock(
                id: 'n11_5',
                stepTag: '1.1',
                type: StudyNoteBlockType.codeSnippet,
                codeLanguage: 'c',
                title: 'Worked Example: Complete C Program Using <stdio.h> & <math.h>',
                content:
                    '#include <stdio.h>   // Required for printf() & scanf()\n#include <math.h>    // Required for sqrt() & pow()\n\nint main(void) {\n    double sideA = 3.0, sideB = 4.0;\n    double hyp = sqrt(pow(sideA, 2) + pow(sideB, 2));\n\n    printf("Hypotenuse = %.2f cm\\n", hyp);\n    return 0;\n}\n// Expected Terminal Output:\n// Hypotenuse = 5.00 cm',
              ),
              StudyNoteBlock(
                id: 'n11_err',
                stepTag: '1.1',
                type: StudyNoteBlockType.codeSnippet,
                codeLanguage: 'c',
                title: 'Real Compiler Errors & How to Fix Them',
                content:
                    '// ERROR 1: Missing semicolon\n// Compiler: error: expected \';\' before \'return\'\nprintf("Hello")   // WRONG: no ;\nprintf("Hello");  // FIXED\n\n// ERROR 2: Missing #include <stdio.h>\n// Compiler: warning: implicit declaration of function \'printf\'\n// FIX: Add #include <stdio.h> at line 1\n\n// ERROR 3: Wrong capitalization (Main instead of main)\n// Linker: undefined reference to \'main\'\nint Main(void) {} // WRONG (C is case-sensitive)\nint main(void) {} // FIXED',
              ),
              StudyNoteBlock(
                id: 'n11_6',
                stepTag: '1.1',
                type: StudyNoteBlockType.keyTakeaways,
                title: 'Subtopic 1.1 Summary',
                items: [
                  'RAM is volatile (loses data on power off); SSD/HDD is non-volatile.',
                  'Always include <stdio.h> for printf/scanf and <math.h> for sqrt/pow.',
                  'Syntax errors stop compilation; logic errors compile cleanly but give wrong answers at runtime.',
                ],
              ),

              // ── 1.2 Algorithm, Pseudocode & Flowchart ──
              StudyNoteBlock(
                id: 'n12_1',
                stepTag: '1.2.1',
                type: StudyNoteBlockType.paragraph,
                title: '1.2.1 Software Problem-Solving Methodology (IPO)',
                content:
                    'Before writing a single line of C code, programmers design a clear step-by-step solution. Jumping straight into coding causes logical bugs and wasted debugging time. Structured problem solving breaks every task into Input (what data enters), Process (calculations/decisions), and Output (what results are shown).',
                extraDetail:
                    'The 5 standard phases are: (1) Problem Analysis (IPO), (2) Algorithm Design (Pseudocode / Flowchart), (3) Implementation (Coding in C), (4) Testing & Debugging, and (5) Documentation & Maintenance.',
              ),
              StudyNoteBlock(
                id: 'n12_2',
                stepTag: '1.2',
                type: StudyNoteBlockType.definition,
                title: 'Algorithm vs Pseudocode vs Flowchart',
                content:
                    'An Algorithm is a finite, unambiguous sequence of steps to solve a problem. Pseudocode writes that algorithm in structured English-like statements, while a Flowchart represents the exact same logic visually using standardized geometric symbols.',
              ),
              StudyNoteBlock(
                id: 'n12_diag',
                stepTag: '1.2',
                type: StudyNoteBlockType.diagram,
                diagramType: 'flowchart_selection',
                title: 'Figure 1.2: Selection Flowchart Diagram (Rectangle Area Check)',
                caption:
                    'Follow the arrows top-to-bottom: START → READ L, W → Compute area → Diamond decision splits into YES ("Big") or NO ("Std") → both paths merge cleanly into END.',
              ),
              StudyNoteBlock(
                id: 'n12_trace',
                stepTag: '1.2.2',
                type: StudyNoteBlockType.numberedList,
                title: '1.2.2 How to Read & Trace the Flowchart Above',
                items: [
                  'Step 1 (START Oval): Program begins execution.',
                  'Step 2 (Parallelogram): Reads user inputs L = 12 and W = 10 from keyboard.',
                  'Step 3 (Rectangle Process): Evaluates area = 12 * 10 = 120.',
                  'Step 4 (Diamond Decision): Tests condition area ≥ 100. Since 120 ≥ 100 is TRUE, control follows the YES arrow to the left.',
                  'Step 5 (Output & END): Prints "Big", bypasses the NO branch completely, and terminates at END.',
                ],
              ),
              StudyNoteBlock(
                id: 'n12_3',
                stepTag: '1.2',
                type: StudyNoteBlockType.table,
                title: 'Standard Flowchart Symbols & Usage Rules',
                tableRows: [
                  ['Symbol', 'Name', 'Purpose & Rule'],
                  ['Oval', 'Terminator', 'Marks START (1 exit) and END (1+ entries)'],
                  ['Parallelogram', 'Input / Output', 'Reading data (READ) or displaying output (PRINT)'],
                  ['Rectangle', 'Process', 'Calculations & assignments (sum = a + b)'],
                  ['Diamond', 'Decision', 'Boolean test; MUST have labeled YES/NO branches'],
                  ['Arrow', 'Flowline', 'Direction of execution; avoid crossing lines'],
                ],
              ),
              StudyNoteBlock(
                id: 'n12_4',
                stepTag: '1.2',
                type: StudyNoteBlockType.codeSnippet,
                codeLanguage: 'text',
                title: 'Worked Example: Matching Pseudocode',
                content:
                    'START\n  READ length, width\n  area = length * width\n  IF area >= 100 THEN\n      PRINT "Big"\n  ELSE\n      PRINT "Std"\n  ENDIF\nEND',
              ),
              StudyNoteBlock(
                id: 'n12_c',
                stepTag: '1.2',
                type: StudyNoteBlockType.codeSnippet,
                codeLanguage: 'c',
                title: 'Translating That Exact Flowchart into Working C Code',
                content:
                    '#include <stdio.h>\n\nint main(void) {\n    double length, width, area;\n    scanf("%lf %lf", &length, &width);\n    area = length * width;\n\n    if (area >= 100.0) {\n        printf("Big\\n");\n    } else {\n        printf("Std\\n");\n    }\n    return 0;\n}',
              ),
              StudyNoteBlock(
                id: 'n12_err',
                stepTag: '1.2',
                type: StudyNoteBlockType.calloutHighlight,
                title: 'Common Flowchart Errors That Lose Exam Marks',
                content:
                    '1) Drawing a Diamond with only ONE arrow coming out or forgetting YES/NO labels. 2) Using a Rectangle instead of a Parallelogram for READ/PRINT. 3) Leaving a branch hanging without connecting it back to END.',
              ),
              StudyNoteBlock(
                id: 'n12_5',
                stepTag: '1.2',
                type: StudyNoteBlockType.keyTakeaways,
                title: 'Subtopic 1.2 Summary',
                items: [
                  'Every flowchart starts with one START oval and ends at END.',
                  'Always translate IPO first: Input → Process → Output.',
                  'Pseudocode focuses on logic (no semicolons), then maps 1-to-1 into C syntax.',
                ],
              ),

              // ── 1.3 C Data Types, Variables, Constants & I/O Functions ──
              StudyNoteBlock(
                id: 'n13_1',
                stepTag: '1.3.1',
                type: StudyNoteBlockType.paragraph,
                title: '1.3.1 Variables, Memory Allocation & Constants',
                content:
                    'A variable is a named location in RAM whose value can change while the program runs. Because C is statically typed, you must declare the data type of every variable before using it so the compiler reserves the exact number of bytes in memory.',
                extraDetail:
                    'Constants store fixed values that cannot be changed after initialization: use #define PI 3.14159 (preprocessor macro, no semicolon) or const double PI = 3.14159; (type-safe read-only variable).',
              ),
              StudyNoteBlock(
                id: 'n13_2',
                stepTag: '1.3',
                type: StudyNoteBlockType.table,
                title: 'Identifier Naming Rules: Valid vs Invalid Examples',
                tableRows: [
                  ['Identifier', 'Status', 'Reason'],
                  ['student_age', 'Valid', 'Starts with letter; underscore allowed'],
                  ['_counter2', 'Valid', 'Starts with underscore; digits allowed after'],
                  ['2ndScore', 'Invalid', 'Cannot start with a digit (0-9)'],
                  ['total mark', 'Invalid', 'Spaces are not allowed'],
                  ['return', 'Invalid', 'Reserved C keyword'],
                ],
              ),
              StudyNoteBlock(
                id: 'n13_3',
                stepTag: '1.3',
                type: StudyNoteBlockType.table,
                title: 'Core C Data Types, Memory Size & Format Specifiers',
                tableRows: [
                  ['Type', 'Size', 'printf', 'scanf', 'Typical Use'],
                  ['char', '1 byte', '%c', ' %c', 'Single ASCII character (\'A\')'],
                  ['int', '4 bytes', '%d', '%d', 'Whole numbers (-2B to +2B)'],
                  ['float', '4 bytes', '%f', '%f', 'Single-precision decimal (~6 digits)'],
                  ['double', '8 bytes', '%lf / %f', '%lf', 'High-precision decimal (~15 digits)'],
                ],
              ),
              StudyNoteBlock(
                id: 'n13_calc',
                stepTag: '1.3.2',
                type: StudyNoteBlockType.numberedList,
                title: '1.3.2 Worked Calculation: Total RAM Usage of Variables',
                items: [
                  'Suppose a function declares: int marks[10]; double avg, total; char grade;',
                  'int marks[10] = 10 × 4 bytes = 40 bytes.',
                  'double avg, total = 2 × 8 bytes = 16 bytes.',
                  'char grade = 1 × 1 byte = 1 byte.',
                  'Total Memory Reserved = 40 + 16 + 1 = 57 bytes (verify in C using sizeof(double)).',
                ],
              ),
              StudyNoteBlock(
                id: 'n13_4',
                stepTag: '1.3',
                type: StudyNoteBlockType.codeSnippet,
                codeLanguage: 'c',
                title: 'Function Usage: printf() & scanf() Complete Example',
                content:
                    '#include <stdio.h>\n#define TAX_RATE 0.06\n\nint main(void) {\n    const int MAX_ITEMS = 50;\n    int qty;\n    double price, total;\n    char grade;\n\n    printf("Enter qty, unit price & grade: ");\n    scanf("%d %lf %c", &qty, &price, &grade); // Leading space before %c skips newline!\n\n    total = qty * price * (1.0 + TAX_RATE);\n    printf("Grade %c | Total (max %d): RM %.2f\\n", grade, MAX_ITEMS, total);\n    return 0;\n}',
              ),
              StudyNoteBlock(
                id: 'n13_5',
                stepTag: '1.3',
                type: StudyNoteBlockType.codeSnippet,
                codeLanguage: 'c',
                title: 'Real Runtime & Format Errors in scanf/printf (Broken vs Fixed)',
                content:
                    '// BUG 1: Missing & in scanf -> Segmentation Fault (Crash!)\nscanf("%d", qty);          // WRONG\nscanf("%d", &qty);         // FIXED: & passes RAM address\n\n// BUG 2: Using %f instead of %lf for double in scanf\ndouble cgpa;\nscanf("%f", &cgpa);        // WRONG: corrupts double value\nscanf("%lf", &cgpa);       // FIXED\n\n// BUG 3: Reading uninitialized variable -> Garbage output\nint sum;                   // Contains random RAM bits!\nint sum = 0;               // FIXED: always initialize',
              ),
              StudyNoteBlock(
                id: 'n13_6',
                stepTag: '1.3',
                type: StudyNoteBlockType.keyTakeaways,
                title: 'Subtopic 1.3 Summary',
                items: [
                  'total, Total, and TOTAL are three completely distinct variables in C.',
                  'Use %.2f in printf to format currency/decimals to 2 decimal places.',
                  'Always put & before scalar variables in scanf, and use %lf for double.',
                ],
              ),

              // ── 1.4 Operators, Precedence, Type Casting & Step-by-Step Calculation ──
              StudyNoteBlock(
                id: 'n14_1',
                stepTag: '1.4.1',
                type: StudyNoteBlockType.paragraph,
                title: '1.4.1 Arithmetic, Relational, Logical Operators & Integer Division',
                content:
                    'Operators let C manipulate values and test conditions. A critical rule in C is integer division: when BOTH operands of / are integers, C drops the fractional part completely (7 / 2 = 3, NOT 3.5). To get a decimal answer, cast at least one operand to double: (double)7 / 2 = 3.5.',
                extraDetail:
                    'Compound assignment operators like total += price (same as total = total + price) and count++ make code concise and always evaluate the entire right-hand expression before assigning.',
              ),
              StudyNoteBlock(
                id: 'n14_2',
                stepTag: '1.4',
                type: StudyNoteBlockType.equation,
                title: 'Integer Division & Modulo Remainder Formula',
                content: 'a = (a / b) × b + (a % b)',
                extraDetail:
                    'Example: 17 / 5 = 3 and 17 % 5 = 2. Check: (3 × 5) + 2 = 17. Note: Modulo (%) ONLY works on integers; 10.5 % 2 is a compile error.',
              ),
              StudyNoteBlock(
                id: 'n14_3',
                stepTag: '1.4',
                type: StudyNoteBlockType.table,
                title: 'Operator Precedence & Associativity (Highest to Lowest)',
                tableRows: [
                  ['Priority', 'Operators', 'Associativity'],
                  ['1 (Highest)', '( )  Parentheses', 'Left → Right'],
                  ['2', '++  --  !  (type)  Unary', 'Right → Left'],
                  ['3', '*   /   %', 'Left → Right'],
                  ['4', '+   -', 'Left → Right'],
                  ['5', '<   <=   >   >=', 'Left → Right'],
                  ['6', '==   !=', 'Left → Right'],
                  ['7', '&&  (Logical AND)', 'Left → Right'],
                  ['8', '||  (Logical OR)', 'Left → Right'],
                  ['9 (Lowest)', '=   +=   -=   *=   /=', 'Right → Left'],
                ],
              ),
              StudyNoteBlock(
                id: 'n14_4',
                stepTag: '1.4.2',
                type: StudyNoteBlockType.numberedList,
                title: '1.4.2 Worked Step-by-Step Calculation: 5 + 12 / 4 * 2 - 1',
                items: [
                  'Step 1: / and * share priority 3, evaluated Left → Right: 12 / 4 = 3.',
                  'Step 2: Multiply next: 3 * 2 = 6. Expression becomes 5 + 6 - 1.',
                  'Step 3: + and - share priority 4, evaluated Left → Right: 5 + 6 = 11.',
                  'Step 4: Final subtraction: 11 - 1 = 10.',
                ],
              ),
              StudyNoteBlock(
                id: 'n14_5',
                stepTag: '1.4',
                type: StudyNoteBlockType.codeSnippet,
                codeLanguage: 'c',
                title: 'Worked Example: Explicit Type Casting & Pre/Post Increment',
                content:
                    '#include <stdio.h>\n\nint main(void) {\n    int sum = 7, count = 2;\n    double wrongAvg = sum / count;          // 3.00 (int division first!)\n    double rightAvg = (double)sum / count;  // 3.50 (explicit cast)\n\n    int a = 5;\n    int b = a++;  // b = 5, then a becomes 6 (post-increment)\n    int c = ++a;  // a becomes 7, then c = 7 (pre-increment)\n\n    printf("wrong=%.2f right=%.2f b=%d c=%d\\n", wrongAvg, rightAvg, b, c);\n    return 0;\n}\n// Output: wrong=3.00 right=3.50 b=5 c=7',
              ),
              StudyNoteBlock(
                id: 'n14_trace',
                stepTag: '1.4',
                type: StudyNoteBlockType.table,
                title: 'Variable Trace Table (Tracking RAM Values Line-by-Line)',
                tableRows: [
                  ['Statement', 'a', 'b', 'c', 'Note'],
                  ['int a = 5;', '5', '-', '-', 'Initial value'],
                  ['int b = a++;', '6', '5', '-', 'Assigns old a (5), then increments a'],
                  ['int c = ++a;', '7', '5', '7', 'Increments a to 7 first, then assigns'],
                ],
              ),
              StudyNoteBlock(
                id: 'n14_err',
                stepTag: '1.4',
                type: StudyNoteBlockType.calloutHighlight,
                title: 'Top 3 Operator Bugs in C Exams',
                content:
                    '1) Writing if (x = 5) instead of if (x == 5): single = assigns 5 (always true!). 2) Writing double avg = (a + b) / 2; instead of / 2.0 (loses .5!). 3) Using % on double values (compiler error: invalid operands to binary %).',
              ),
              StudyNoteBlock(
                id: 'n14_6',
                stepTag: '1.4',
                type: StudyNoteBlockType.keyTakeaways,
                title: 'Subtopic 1.4 Summary',
                items: [
                  'Use (double)sum / count or / 2.0 to prevent integer truncation.',
                  '= is assignment; == is equality check.',
                  'Trace tables help verify ++x vs x++ and loop counters without guessing.',
                ],
              ),
            ],
            videoLessons: [
              LearnVideoLesson(
                id: 'vid_ch1_1',
                title: 'CPU Machine Cycle & C Program Flow',
                description: 'Visual walkthrough of Fetch, Decode, Execute & Store.',
                videoUrl: 'preview://emk_ch1',
                durationLabel: '12:00',
              ),
            ],
            audioLessons: [
              LearnAudioLesson(
                id: 'aud_ch1_1',
                title: 'Ep 1: Fahami Kitaran CPU & Aliran C',
                description: 'Ringkasan audio 6 minit untuk topik 1.1 hingga 1.4',
                audioUrl: '',
                durationLabel: '06:15',
              ),
            ],
            assessments: [],
          ),
          LearnChapter(
            id: 'emk_ch2',
            number: 2,
            title: 'Ch 2: Control Structures & Loops',
            description: 'if-else, switch-case, for, while, do-while, break & continue',
            estimatedDuration: '50 min',
            subtopics: [
              'Selection: if, else-if & Nested if',
              'Multi-way Branching with switch-case',
              'Counter Loops (for) vs Sentinel Loops (while)',
              'Loop Control: break & continue',
            ],
            noteBlocks: [
              StudyNoteBlock(
                id: 'ch2_eq1',
                type: StudyNoteBlockType.equation,
                title: 'For Loop Execution Order',
                content: 'Init → Condition → Body → Update',
              ),
              StudyNoteBlock(
                id: 'ch2_def1',
                type: StudyNoteBlockType.definition,
                title: 'while vs do-while',
                content: 'while checks condition before body (0+ runs); do-while checks after body (always ≥ 1 run).',
              ),
            ],
            videoLessons: [
              LearnVideoLesson(
                id: 'vid_ch2_1',
                title: 'Mastering Loops & Switch-Case in C',
                description: 'Tracing for, while, and do-while loops.',
                videoUrl: 'preview://emk_ch2',
                durationLabel: '14:20',
              ),
            ],
            audioLessons: [
              LearnAudioLesson(
                id: 'aud_ch2_1',
                title: 'Ep 2: Bila Guna for vs while vs do-while',
                description: 'Tip cepat elak infinite loop dalam peperiksaan',
                audioUrl: '',
                durationLabel: '07:40',
              ),
            ],
            assessments: [],
          ),
          LearnChapter(
            id: 'emk_ch3',
            number: 3,
            title: 'Ch 3: Functions & Scope',
            description: 'Function Prototypes, Pass by Value vs Reference, Recursion',
            estimatedDuration: '45 min',
            subtopics: [
              'Function Declaration, Definition & Call',
              'Pass by Value vs Pass by Reference',
              'Local, Global & Static Storage Scope',
            ],
            noteBlocks: [
              StudyNoteBlock(
                id: 'ch3_eq1',
                type: StudyNoteBlockType.equation,
                title: 'Function Call Stack Flow',
                content: 'Caller → Push Frame → Execute → Return Value',
              ),
              StudyNoteBlock(
                id: 'ch3_def1',
                type: StudyNoteBlockType.definition,
                title: 'Pass by Value vs Pass by Reference',
                content: 'Pass by value copies the argument; pass by reference passes the memory address (&x) so changes persist.',
              ),
            ],
            audioLessons: [
              LearnAudioLesson(
                id: 'aud_ch3_1',
                title: 'Ep 3: Pass by Value vs Reference',
                description: 'Kenapa nilai berubah bila guna pointer parameter',
                audioUrl: '',
                durationLabel: '05:50',
              ),
            ],
            assessments: [],
          ),
          LearnChapter(
            id: 'emk_ch4',
            number: 4,
            title: 'Ch 4: Arrays, Strings & Pointers',
            description: '1D/2D Arrays, Pointer Arithmetic, Memory Addresses & Strings',
            estimatedDuration: '60 min',
            subtopics: [
              '1D & 2D Array Memory Layout',
              'Pointer Declaration (*p) & Address-of (&x)',
              'String Handling (<string.h>)',
            ],
            noteBlocks: [
              StudyNoteBlock(
                id: 'ch4_eq1',
                type: StudyNoteBlockType.equation,
                title: 'Pointer Dereference Identity',
                content: 'p = &x  ⇒  *p = x',
              ),
              StudyNoteBlock(
                id: 'ch4_def1',
                type: StudyNoteBlockType.definition,
                title: 'Null-Terminated C Strings',
                content: 'Every C string ends with the null character (\\0), so char s[6] holds at most 5 visible characters.',
              ),
            ],
            audioLessons: [
              LearnAudioLesson(
                id: 'aud_ch4_1',
                title: 'Ep 4: Pointer & Alamat Memori Tanpa Pening',
                description: 'Analogi kotak memori untuk *p dan &x',
                audioUrl: '',
                durationLabel: '08:10',
              ),
            ],
            assessments: [],
          ),
        ],
      );

  List<_StudioItem> _buildHomeItems() => [
        _StudioItem('Learn_Home_Main', 'Home: Learn Hub', 'learning_hub_screen.dart (tab 0)', () => const LearningHubScreen(initialTab: 0)),
        _StudioItem('Learn_Home_Search', 'Home: Global Search', 'learn_social_screens.dart', () => const LearnGlobalSearchScreen()),
        _StudioItem('Learn_Home_JoinCode', 'Home: Join Class Code', 'learn_social_screens.dart', () => const LearnJoinCodeSheet()),
        _StudioItem('Learn_Home_Groups', 'Home: Study Groups', 'learn_social_screens.dart', () => const LearnStudyGroupsScreen()),
        _StudioItem('Learn_Home_Leaderboard', 'Home: Leaderboard', 'learn_social_screens.dart', () => const LearnLeaderboardScreen()),
      ];

  List<_StudioItem> _buildSubjectItems() {
    final sc = _sampleCourse();
    return [
      _StudioItem('Learn_Subject_Dir', 'Subject: Course Directory', 'learning_hub_screen.dart (tab 1)', () => const LearningHubScreen(initialTab: 1)),
      _StudioItem('Learn_Subject_Saved', 'Subject: Saved Bookmarks Filter', 'learning_hub_screen.dart (tab 1, Saved)', () => const LearningHubScreen(initialTab: 1, initialSavedOnly: true)),
      _StudioItem('Learn_Subject_Chapter', 'Subject: Chapter Workspace', 'learn_chapter_screen.dart', () => LearnChapterScreen(course: sc, initialChapterIndex: 0)),
      _StudioItem('Learn_Subject_Notes', 'Subject: Study Notes', 'learn_study_notes_screen.dart', () => LearnStudyNotesScreen(course: sc, initialChapterIndex: 0)),
      _StudioItem('Learn_Subject_Cheatsheet', 'Subject: Cheatsheet & Formulas', 'learn_cheatsheet_screen.dart', () => LearnCheatsheetScreen(course: sc)),
      _StudioItem('Learn_Subject_BTX', 'Subject: BTX Studio', 'btx_studio_screen.dart', () => const BtxStudioScreen()),
      _StudioItem('Learn_Subject_BTXCreator', 'Subject: BTX AI Creator', 'btx_creator_prompt_screen.dart', () => const BtxCreatorPromptScreen()),
      _StudioItem('Learn_Subject_BTXDemo', 'Subject: BTX Demo Lab', 'btx_quiz_demo_lab_screen.dart', () => const BtxQuizDemoLabScreen()),
    ];
  }

  List<_StudioItem> _buildPlayItems() => [
        _StudioItem('Learn_Play_Hub', 'Play: Main Tab', 'learning_hub_screen.dart (tab 2)', () => const LearningHubScreen(initialTab: 2)),
        _StudioItem('Learn_Play_Arena', 'Play: Practice Arena', 'learn_play_screen.dart', () => const LearnPlayScreen()),
        _StudioItem('Learn_Math_Complex', 'Play: Math Nombor Kompleks', 'learn_math_labs_screen.dart', () => const LearnMathLabsScreen(initialTab: 0)),
        _StudioItem('Learn_Math_Matrix', 'Play: Math Matriks 2x2', 'learn_math_labs_screen.dart', () => const LearnMathLabsScreen(initialTab: 1)),
        _StudioItem('Learn_Math_Graph', 'Play: Math Plot Graf', 'learn_math_labs_screen.dart', () => const LearnMathLabsScreen(initialTab: 2)),
        _StudioItem('Learn_Sim_Circuit', 'Play: Simulator Litar', 'learn_simulators_screen.dart', () => const LearnSimulatorsScreen(initialTab: 0)),
        _StudioItem('Learn_Sim_Logic', 'Play: Simulator Gerbang Logik', 'learn_simulators_screen.dart', () => const LearnSimulatorsScreen(initialTab: 1)),
        _StudioItem('Learn_Sim_Wave', 'Play: Simulator Gelombang', 'learn_simulators_screen.dart', () => const LearnSimulatorsScreen(initialTab: 2)),
        _StudioItem('Learn_CodeLab_1', 'Play: CodeLab Tab 1', 'learn_codelab_studio_screen.dart', () => const LearnCodeLabStudioScreen(initialTab: 0)),
        _StudioItem('Learn_CodeLab_2', 'Play: CodeLab Tab 2', 'learn_codelab_studio_screen.dart', () => const LearnCodeLabStudioScreen(initialTab: 1)),
        _StudioItem('Learn_CodeLab_3', 'Play: CodeLab Tab 3', 'learn_codelab_studio_screen.dart', () => const LearnCodeLabStudioScreen(initialTab: 2)),
        _StudioItem('Learn_Arcade_1', 'Play: Arcade Mode 1', 'learn_arcade_modes_screen.dart', () => const LearnArcadeModesScreen(initialTab: 0)),
        _StudioItem('Learn_Arcade_2', 'Play: Arcade Mode 2', 'learn_arcade_modes_screen.dart', () => const LearnArcadeModesScreen(initialTab: 1)),
        _StudioItem('Learn_Arcade_3', 'Play: Arcade Mode 3', 'learn_arcade_modes_screen.dart', () => const LearnArcadeModesScreen(initialTab: 2)),
      ];

  List<_StudioItem> _buildSaveItems() => [
        _StudioItem('Learn_Subject_Saved', 'Subject: Saved Bookmarks Filter', 'learning_hub_screen.dart (tab 1, Saved)', () => const LearningHubScreen(initialTab: 1, initialSavedOnly: true)),
      ];

  List<_StudioItem> _buildProfileItems() => [
        _StudioItem('Learn_Profile_Main', 'Profile: Learn Hub Tab', 'learning_hub_screen.dart (tab 3)', () => const LearningHubScreen(initialTab: 3)),
        _StudioItem('Learn_Profile_Settings', 'Profile: Learn Settings', 'learn_profile_screen.dart', () => const LearnProfileScreen()),
        _StudioItem('Learn_Profile_Analytics', 'Profile: Learn Analytics', 'learn_analytics_screen.dart', () => const LearnAnalyticsScreen()),
        _StudioItem('App_Profile_Account', 'Profile: CloudeX Account', 'profile_screen.dart', () => const ProfileScreen()),
        _StudioItem('App_Profile_Auth', 'Profile: Sign In / Auth', 'cloudex_auth_screen.dart', () => const CloudeXAuthScreen(isFirstTimeSetup: true)),
      ];

  List<_StudioItem> _buildDraftItems() {
    final sc = _sampleCourse();
    final k = '${_studioDark}_$_studioAccent';
    return [
      _StudioItem('Draft_Home', 'Draft: Home (Full Real Features)', 'studio_draft_screens.dart', () => GlassSkeuoDraftScreen(key: ValueKey('dh_$k'), initialTab: 0, isDark: _studioDark, accentKey: _studioAccent)),
      _StudioItem('Draft_Subject', 'Draft: Subject (Full Real Features)', 'studio_draft_screens.dart', () => GlassSkeuoDraftScreen(key: ValueKey('ds_$k'), initialTab: 1, isDark: _studioDark, accentKey: _studioAccent)),
      _StudioItem('Draft_Subject_Detail', 'Draft: Subject Detail (Classified)', 'learn_subject_screen.dart', () => GlassSkeuoDraftFrame(key: ValueKey('dsd_$k'), isDark: _studioDark, accentKey: _studioAccent, child: LearnSubjectScreen(courseId: sc.id, previewCourse: sc))),
      _StudioItem('Draft_Chapter_Detail', 'Draft: Chapter Hub (6 Formats)', 'learn_chapter_screen.dart', () => GlassSkeuoDraftFrame(key: ValueKey('dcd_$k'), isDark: _studioDark, accentKey: _studioAccent, child: LearnChapterScreen(course: sc, initialChapterIndex: 0))),
      _StudioItem('Draft_Video_Study', 'Draft: Video Study Player', 'studio_media_draft_screens.dart', () => GlassSkeuoDraftFrame(key: ValueKey('dvs_$k'), isDark: _studioDark, accentKey: _studioAccent, child: DraftVideoStudyScreen(course: sc, chapter: sc.chapters.first))),
      _StudioItem('Draft_Podcast_Study', 'Draft: Podcast Audio Study', 'studio_media_draft_screens.dart', () => GlassSkeuoDraftFrame(key: ValueKey('dps_$k'), isDark: _studioDark, accentKey: _studioAccent, child: DraftPodcastStudyScreen(course: sc, chapter: sc.chapters.first))),
      _StudioItem('Draft_Play', 'Draft: Play (Full Real Features)', 'studio_draft_screens.dart', () => GlassSkeuoDraftScreen(key: ValueKey('dp_$k'), initialTab: 2, isDark: _studioDark, accentKey: _studioAccent)),
      _StudioItem('Draft_Profile', 'Draft: Profile (Full Real Features)', 'studio_draft_screens.dart', () => GlassSkeuoDraftScreen(key: ValueKey('df_$k'), initialTab: 3, isDark: _studioDark, accentKey: _studioAccent)),
    ];
  }

  /// All 31 genuinely distinct visual UI layouts out of the 61 quiz types
  /// (the remaining 30 share the exact same layout pattern as one of these 31).
  static const List<String> _uniqueQuizPatternIds = [
    // Selection (5)
    'multiple_choice',
    'multiple_select',
    'true_false',
    'assertion_reason',
    'assertion_reason_mcq',
    // Matching & Ordering (3)
    'matching',
    'sentence_ordering',
    'categorization',
    // Completion (4)
    'fill_in_blank',
    'cloze_passage',
    'cloze_type',
    'equation_completion',
    // Visual (5)
    'image_selection',
    'hotspot_identification',
    'image_labelling',
    'image_labelling_type',
    'diagram_comparison',
    // Math & Engineering (5)
    'structured_problem_solving',
    'numerical',
    'show_your_working',
    'equation_balancing',
    'simulation_based',
    // Programming (5)
    'find_bug',
    'code_tracing',
    'pseudocode_completion',
    'flowchart_builder',
    'block_based_programming',
    'code_write_run',
    // Audio & Video (3)
    'audio_listening',
    'video_comprehension',
    'speech_pronunciation',
    // Open-Ended & Assessment (6)
    'short_answer',
    'compare_contrast',
    'confidence_check',
    'subtopic_confidence',
    'weak_topic_check',
    'self_assessment',
  ];

  List<_StudioItem> _buildAll61QuizItems({bool uniquePatternsOnly = false}) {
    final demos = BtxDemoCatalog.buildAllDemos();
    final k = '${_studioDark}_$_studioAccent';
    final allowed = uniquePatternsOnly ? _uniqueQuizPatternIds.toSet() : null;
    final list = <_StudioItem>[];
    int displayIdx = 0;
    for (int i = 0; i < demos.length; i++) {
      final d = demos[i];
      final q = d.question;
      if (q == null) continue;
      final typeId = d.capability.typeId;
      if (allowed != null && !allowed.contains(typeId)) continue;
      displayIdx++;
      final title = '$displayIdx. ${d.capability.titleEn}';
      list.add(
        _StudioItem(
          'Quiz_$typeId',
          title,
          'quiz_renderer ($typeId)',
          () {
            final course = LearningTopic(
              id: 'studio_$typeId',
              title: title,
              courseCode: 'QUIZ-$displayIdx',
              category: d.capability.category.name,
              summary: d.capability.titleMs,
              videoUrl: '',
              videoDuration: '0:00',
              keyNotes: const [],
              questions: [q],
            );
            final ch = LearnChapter(
              id: 'ch_$typeId',
              number: 1,
              title: title,
              description: d.capability.titleMs,
              assessments: const [],
            );
            return GlassSkeuoDraftFrame(
              key: ValueKey('q_${typeId}_${k}_${q.question.hashCode}'),
              isDark: _studioDark,
              accentKey: _studioAccent,
              child: LearnQuizEngineScreen(
                course: course,
                chapter: ch,
                assessment: LearnQuizAssessment(
                  id: 'asg_$typeId',
                  title: title,
                  kind: LearnAssessmentKind.practiceExercise,
                  questions: [q],
                  config: const GamificationConfig(
                    enableXp: true,
                    xpPerCorrectAnswer: 15,
                    enableHearts: true,
                    randomizeQuestions: false,
                  ),
                ),
              ),
            );
          },
        ),
      );
    }
    return list;
  }

  List<_StudioItem>? _cachedPatterns;
  String? _cachedPatternsKey;
  List<_StudioItem>? _cachedAllQuizzes;
  String? _cachedAllQuizzesKey;
  int _quizPage = 0;
  bool _quizScrollAll = false;
  static const int _quizPageSize = 4;

  List<_StudioItem> _getQuizItemsCached({required bool uniquePatternsOnly}) {
    final key = '${_studioDark}_$_studioAccent';
    if (uniquePatternsOnly) {
      if (_cachedPatterns != null && _cachedPatternsKey == key) {
        return _cachedPatterns!;
      }
      _cachedPatterns = _buildAll61QuizItems(uniquePatternsOnly: true);
      _cachedPatternsKey = key;
      return _cachedPatterns!;
    } else {
      if (_cachedAllQuizzes != null && _cachedAllQuizzesKey == key) {
        return _cachedAllQuizzes!;
      }
      _cachedAllQuizzes = _buildAll61QuizItems();
      _cachedAllQuizzesKey = key;
      return _cachedAllQuizzes!;
    }
  }

  @override
  Widget build(BuildContext context) {
    final items = switch (_board) {
      'drafts' => _buildDraftItems(),
      'learn_home' => _homeItems,
      'learn_subject' => _subjectItems,
      'learn_play' => _playItems,
      'learn_save' => _saveItems,
      'learn_profile' => _profileItems,
      'app_quiz_patterns' => _getQuizItemsCached(uniquePatternsOnly: true),
      'app_quiz_types' => _getQuizItemsCached(uniquePatternsOnly: false),
      'app_all' => [..._cloudItems, ..._homeItems, ..._subjectItems, ..._playItems, ..._profileItems, ..._quizItems],
      _ => _cloudItems,
    };

    final isQuizBoard =
        _board == 'app_quiz_patterns' || _board == 'app_quiz_types';
    final totalPages =
        isQuizBoard ? (items.length / _quizPageSize).ceil().clamp(1, 99) : 1;
    final safePage = _quizPage.clamp(0, totalPages - 1);
    final visibleItems = (isQuizBoard && !_quizScrollAll)
        ? items.sublist(
            safePage * _quizPageSize,
            ((safePage + 1) * _quizPageSize).clamp(0, items.length),
          )
        : items;

    return Scaffold(
      backgroundColor: const Color(0xFF0B0E17),
      body: Column(
        children: [
          if (isQuizBoard)
            Container(
              height: 44,
              padding: const EdgeInsets.symmetric(horizontal: 16),
              decoration: const BoxDecoration(
                color: Color(0xFF101420),
                border: Border(
                  bottom: BorderSide(color: Color(0xFF1E2638), width: 1),
                ),
              ),
              child: Row(
                children: [
                  if (!_quizScrollAll) ...[
                    IconButton(
                      visualDensity: VisualDensity.compact,
                      tooltip: 'Previous 4',
                      onPressed: safePage > 0
                          ? () => setState(() => _quizPage = safePage - 1)
                          : null,
                      icon: const Icon(Icons.chevron_left_rounded,
                          size: 20, color: Color(0xFFCBD5E1)),
                    ),
                    Expanded(
                      child: SingleChildScrollView(
                        scrollDirection: Axis.horizontal,
                        child: Row(
                          children: [
                            for (int p = 0; p < totalPages; p++)
                              Padding(
                                padding: const EdgeInsets.only(right: 6),
                                child: GestureDetector(
                                  onTap: () => setState(() => _quizPage = p),
                                  child: Container(
                                    padding: const EdgeInsets.symmetric(
                                      horizontal: 10,
                                      vertical: 5,
                                    ),
                                    decoration: BoxDecoration(
                                      color: p == safePage
                                          ? const Color(0xFF3898EC)
                                          : const Color(0xFF181E2E),
                                      borderRadius: BorderRadius.circular(8),
                                      border: Border.all(
                                        color: p == safePage
                                            ? const Color(0xFF3898EC)
                                            : const Color(0xFF283146),
                                      ),
                                    ),
                                    child: Text(
                                      '${p * _quizPageSize + 1}–${((p + 1) * _quizPageSize).clamp(1, items.length)}',
                                      style: TextStyle(
                                        fontSize: 11.5,
                                        fontWeight: FontWeight.w700,
                                        color: p == safePage
                                            ? Colors.white
                                            : const Color(0xFF94A3B8),
                                      ),
                                    ),
                                  ),
                                ),
                              ),
                          ],
                        ),
                      ),
                    ),
                    IconButton(
                      visualDensity: VisualDensity.compact,
                      tooltip: 'Next 4',
                      onPressed: safePage < totalPages - 1
                          ? () => setState(() => _quizPage = safePage + 1)
                          : null,
                      icon: const Icon(Icons.chevron_right_rounded,
                          size: 20, color: Color(0xFFCBD5E1)),
                    ),
                  ] else
                    const Expanded(
                      child: Text(
                        'Showing all quizzes (scroll mode)',
                        style: TextStyle(
                          fontSize: 12,
                          color: Color(0xFF94A3B8),
                          fontWeight: FontWeight.w600,
                        ),
                      ),
                    ),
                  const SizedBox(width: 8),
                  GestureDetector(
                    onTap: () =>
                        setState(() => _quizScrollAll = !_quizScrollAll),
                    child: Container(
                      padding: const EdgeInsets.symmetric(
                        horizontal: 10,
                        vertical: 5,
                      ),
                      decoration: BoxDecoration(
                        color: const Color(0xFF181E2E),
                        borderRadius: BorderRadius.circular(8),
                        border: Border.all(color: const Color(0xFF283146)),
                      ),
                      child: Text(
                        _quizScrollAll ? 'Fast Page Mode (4)' : 'Scroll All',
                        style: const TextStyle(
                          fontSize: 11.5,
                          fontWeight: FontWeight.w700,
                          color: Color(0xFFCBD5E1),
                        ),
                      ),
                    ),
                  ),
                ],
              ),
            ),
          Expanded(
            child: LayoutBuilder(
              builder: (context, constraints) {
                final cols = constraints.maxWidth >= 1100
                    ? 4
                    : (constraints.maxWidth >= 760 ? 3 : 2);
                return GridView.builder(
                  key: ValueKey('${_board}_${_quizScrollAll ? 'all' : safePage}'),
                  cacheExtent: 120,
                  addAutomaticKeepAlives: false,
                  addRepaintBoundaries: true,
                  padding: const EdgeInsets.all(18),
                  gridDelegate: SliverGridDelegateWithFixedCrossAxisCount(
                    crossAxisCount: cols,
                    crossAxisSpacing: 16,
                    mainAxisSpacing: 20,
                    childAspectRatio: 390 / 905,
                  ),
                  itemCount: visibleItems.length,
                  itemBuilder: (context, idx) {
                    final item = visibleItems[idx];
              return Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Padding(
                    padding: const EdgeInsets.only(bottom: 7, left: 2, right: 2),
                    child: Row(
                      children: [
                        Expanded(
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              Text(
                                item.title,
                                maxLines: 1,
                                overflow: TextOverflow.ellipsis,
                                style: const TextStyle(
                                  color: Color(0xFFF1F5F9),
                                  fontSize: 12.5,
                                  fontWeight: FontWeight.w700,
                                ),
                              ),
                              Text(
                                '@${item.id}',
                                maxLines: 1,
                                overflow: TextOverflow.ellipsis,
                                style: const TextStyle(
                                  color: Color(0xFF94A3B8),
                                  fontSize: 10.5,
                                ),
                              ),
                            ],
                          ),
                        ),
                        const SizedBox(width: 6),
                        InkWell(
                          onTap: () => _mention(item),
                          borderRadius: BorderRadius.circular(7),
                          child: Container(
                            padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 4),
                            decoration: BoxDecoration(
                              color: const Color(0xFF151B2E),
                              borderRadius: BorderRadius.circular(7),
                              border: Border.all(color: const Color(0x5538BDF8)),
                            ),
                            child: const Text(
                              '@Mention',
                              style: TextStyle(
                                color: Color(0xFF38BDF8),
                                fontSize: 10.5,
                                fontWeight: FontWeight.w700,
                              ),
                            ),
                          ),
                        ),
                      ],
                    ),
                  ),
                  Expanded(
                    child: RepaintBoundary(
                      child: Container(
                        decoration: BoxDecoration(
                        borderRadius: BorderRadius.circular(14),
                        border: Border.all(color: const Color(0x3394A3B8), width: 1),
                      ),
                      clipBehavior: Clip.antiAlias,
                      child: FittedBox(
                        fit: BoxFit.contain,
                        alignment: Alignment.topCenter,
                        child: SizedBox(
                          width: 390,
                          height: 844,
                          child: MediaQuery(
                            data: const MediaQueryData(
                              size: Size(390, 844),
                              padding: EdgeInsets.only(top: 10, bottom: 10),
                            ),
                            child: item.builder(),
                          ),
                        ),
                      ),
                    ),
                    ),
                  ),
                ],
              );
            },
          );
        },
      ),
          ),
        ],
      ),
    );
  }
}
