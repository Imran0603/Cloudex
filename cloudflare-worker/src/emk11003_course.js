/**
 * Built-in Official Course: EMK11003 Computer Programming (C Programming, UniMAP)
 * Structured into 4 Chapters -> 14 Granular Micro-Topics -> 60 Exam-Grade Questions
 * Supports Teach-First cards + Interleaved Review Engine + Matched Three.js 3D Models
 */

function qMcq(id, en, ms, options, correctIndex, expEn, expMs, extra = {}) {
  return {
    id,
    type: 'multiple_choice',
    questionText: { en, ms },
    options,
    correctIndex,
    explanation: { en: expEn, ms: expMs },
    points: extra.points || 15,
    difficulty: extra.difficulty || 'medium',
    ...(extra.visualEngine ? { visualEngine: extra.visualEngine } : {}),
    ...(extra.visualPreset ? { visualPreset: extra.visualPreset } : {}),
  };
}

const RAW_CHAPTERS = [
  {
    id: 'emk_ch1',
    title: { en: 'Ch 1: Introduction to Computer Programming', ms: 'Bab 1: Pengenalan Pengaturcaraan Komputer' },
    summary: {
      en: 'Computer hardware (CPU, RAM, ROM), programming languages, flowcharts, C program structure, identifiers, data types, operators, printf/scanf, and debugging.',
      ms: 'Perkakasan komputer (CPU, RAM, ROM), bahasa pengaturcaraan, carta alir, struktur program C, pengecam, jenis data, operator, printf/scanf, dan penyahpepijatan.',
    },
    cheatsheet: [
      {
        type: 'keypoint',
        title: { en: 'CPU & Machine Cycle', ms: 'CPU & Kitaran Mesin' },
        content: {
          en: 'CPU = Control Unit (CU) + Arithmetic Logic Unit (ALU) + Registers. Machine Cycle order: **Fetch -> Decode -> Execute -> Store**. RAM is volatile (lost when power off); ROM is non-volatile.',
          ms: 'CPU = Unit Kawalan (CU) + Unit Aritmetik Logik (ALU) + Daftar. Urutan Kitaran Mesin: **Fetch -> Decode -> Execute -> Store**. RAM bersifat meruap (hilang bila kuasa mati); ROM kekal.',
        },
      },
      {
        type: 'formula',
        title: { en: 'C Data Types & Sizes', ms: 'Jenis Data C & Saiz Bait' },
        content: {
          en: '`char` = 1 byte (`%c`) | `bool` = 1 byte | `int` = 4 bytes (`%d`) | `float` = 4 bytes (`%f`) | `double` = 8 bytes (`%lf` in `scanf`, `%f` in `printf`)',
          ms: '`char` = 1 bait (`%c`) | `bool` = 1 bait | `int` = 4 bait (`%d`) | `float` = 4 bait (`%f`) | `double` = 8 bait (`%lf` dalam `scanf`, `%f` dalam `printf`)',
        },
      },
      {
        type: 'keypoint',
        title: { en: 'Valid Identifier Rules (MTE Favourite)', ms: 'Peraturan Pengecam Sah (Soalan Popular MTE)' },
        content: {
          en: 'Must start with a letter (A-Z, a-z) or underscore `_`. Cannot start with a digit (`1record` INVALID), cannot contain spaces (`name and address` INVALID), and cannot be a C keyword (`return` INVALID). Case-sensitive!',
          ms: 'Mesti bermula dengan huruf (A-Z, a-z) atau garis bawah `_`. Tidak boleh mula dengan nombor (`1record` TIDAK SAH), tiada ruang kosong (`name and address` TIDAK SAH), bukan kata kunci C (`return` TIDAK SAH). Peka huruf besar/kecil!',
        },
      },
    ],
    microTopics: [
      {
        id: 'emk_1_1',
        code: '1.1',
        title: { en: 'Hardware, CPU & Memory', ms: 'Perkakasan, CPU & Memori' },
        visualEngine: 'three3d',
        visualPreset: 'cpu_3d',
        teachCard: {
          en: 'A computer has **Hardware** (physical parts: CPU, RAM, I/O) and **Software** (System Software like OS/Compiler vs Application Software like Word/Browser).\nThe **CPU** has 3 main parts: **CU** (directs operations), **ALU** (math & logic), and **Registers** (fast temporary storage). It runs the **Machine Cycle**: Fetch -> Decode -> Execute -> Store.',
          ms: 'Komputer terdiri daripada **Perkakasan** (fizikal: CPU, RAM, I/O) dan **Perisian** (Perisian Sistem seperti OS/Pengkompil vs Perisian Aplikasi seperti Word/Pelayar).\n**CPU** mempunyai 3 bahagian utama: **CU** (kawal operasi), **ALU** (kiraan & logik), dan **Registers** (storan sementara pantas). Ia jalankan **Kitaran Mesin**: Fetch -> Decode -> Execute -> Store.',
          code: 'CPU = Control Unit (CU) + ALU + Registers\nRAM = Volatile (hilang bila kuasa mati)\nROM = Non-volatile (kekal, simpan arahan boot)',
          tip: {
            en: 'Exam tip: Remember the exact Machine Cycle order (Fetch -> Decode -> Execute -> Store) and that RAM is volatile while ROM is non-volatile.',
            ms: 'Tip peperiksaan: Hafal urutan tepat Kitaran Mesin (Fetch -> Decode -> Execute -> Store) dan RAM adalah volatile manakala ROM adalah non-volatile.',
          },
        },
        questions: [
          qMcq(
            'emk_1_1_q1',
            'Which part of the CPU performs mathematical calculations and logical comparisons?',
            'Bahagian CPU manakah yang melakukan pengiraan matematik dan perbandingan logik?',
            [
              { en: 'Arithmetic Logic Unit (ALU)', ms: 'Unit Aritmetik Logik (ALU)' },
              { en: 'Control Unit (CU)', ms: 'Unit Kawalan (CU)' },
              { en: 'Read-Only Memory (ROM)', ms: 'Memori Baca Sahaja (ROM)' },
              { en: 'Secondary Storage', ms: 'Storan Sekunder' },
            ],
            0,
            'ALU handles all arithmetic (+, -, *, /) and logical comparisons (<, >, ==), whereas CU fetches and coordinates instructions.',
            'ALU mengendalikan semua pengiraan aritmetik (+, -, *, /) dan perbandingan logik, manakala CU mengawal aliran arahan.',
            { visualEngine: 'three3d', visualPreset: 'cpu_3d' }
          ),
          qMcq(
            'emk_1_1_q2',
            'What is the correct sequence of the CPU Machine Cycle?',
            'Apakah urutan yang betul bagi Kitaran Mesin CPU?',
            [
              { en: 'Fetch -> Decode -> Execute -> Store', ms: 'Fetch -> Decode -> Execute -> Store' },
              { en: 'Decode -> Fetch -> Store -> Execute', ms: 'Decode -> Fetch -> Store -> Execute' },
              { en: 'Execute -> Fetch -> Decode -> Store', ms: 'Execute -> Fetch -> Decode -> Store' },
              { en: 'Store -> Fetch -> Execute -> Decode', ms: 'Store -> Fetch -> Execute -> Decode' },
            ],
            0,
            'The CPU always fetches an instruction from RAM, decodes it in CU, executes it in ALU, and stores the result back.',
            'CPU sentiasa mengambil (Fetch) arahan dari RAM, menyahkod (Decode), melaksanakan (Execute), dan menyimpan (Store) hasilnya.'
          ),
          qMcq(
            'emk_1_1_q3',
            'Which statement accurately compares RAM and ROM?',
            'Pernyataan manakah yang tepat membandingkan RAM dan ROM?',
            [
              { en: 'RAM is volatile (loses data when power is off), while ROM is non-volatile.', ms: 'RAM bersifat meruap (data hilang bila kuasa mati), manakala ROM kekal.' },
              { en: 'ROM is volatile, while RAM keeps data permanently without power.', ms: 'ROM bersifat meruap, manakala RAM menyimpan data secara kekal.' },
              { en: 'Both RAM and ROM are secondary storage devices like HDDs.', ms: 'Kedua-dua RAM dan ROM ialah peranti storan sekunder seperti HDD.' },
              { en: 'RAM can only be read and never written to during program execution.', ms: 'RAM hanya boleh dibaca dan tidak boleh ditulis semasa program berjalan.' },
            ],
            0,
            'RAM (Random Access Memory) is temporary/volatile main memory; ROM (Read-Only Memory) retains startup instructions permanently.',
            'RAM ialah memori utama sementara (volatile); ROM menyimpan arahan permulaan secara kekal (non-volatile).'
          ),
          qMcq(
            'emk_1_1_q4',
            'Windows OS, Linux, and C Compilers are classified under which software category?',
            'OS Windows, Linux, dan Pengkompil C dikelaskan di bawah kategori perisian yang mana?',
            [
              { en: 'System Software', ms: 'Perisian Sistem (System Software)' },
              { en: 'Application Software', ms: 'Perisian Aplikasi (Application Software)' },
              { en: 'Firmware Hardware', ms: 'Perkakasan Firmware' },
              { en: 'Peripheral Drivers Only', ms: 'Pemandu Peranti Sahaja' },
            ],
            0,
            'System software manages hardware and provides a platform for other programs (OS, compilers, utilities).',
            'Perisian sistem mengurus perkakasan dan menyediakan platform untuk program lain (OS, pengkompil, utiliti).'
          ),
        ],
      },
      {
        id: 'emk_1_2',
        code: '1.2',
        title: { en: 'Languages, Compiler & Flowcharts', ms: 'Bahasa, Pengkompil & Carta Alir' },
        visualEngine: 'svg',
        teachCard: {
          en: 'Programming languages have 3 levels: **Machine Language** (binary 0s & 1s), **Assembly Language** (mnemonics like ADD, MOV), and **High-Level Language** (C, Java, Python).\nA **Compiler** translates C source code into machine code. Before coding, we design an **Algorithm** using **Pseudocode** or a **Flowchart**.',
          ms: 'Bahasa pengaturcaraan ada 3 tahap: **Bahasa Mesin** (binari 0 & 1), **Bahasa Himpunan** (mnemonik seperti ADD, MOV), dan **Bahasa Aras Tinggi** (C, Java, Python).\n**Pengkompil (Compiler)** menterjemah kod sumber C kepada kod mesin. Sebelum mengekod, kita reka **Algoritma** guna **Pseudokod** atau **Carta Alir**.',
          code: 'Flowchart Symbols:\n[ Oval ]          = Start / End\n/ Parallelogram / = Input / Output (scanf, printf)\n[ Rectangle ]     = Process (sum = a + b)\n< Diamond >       = Decision (if / loop condition)',
          tip: {
            en: 'Exam tip: Never mix up Parallelogram (Input/Output) and Rectangle (Process/Calculation)! Diamond is always for a Yes/No Decision.',
            ms: 'Tip peperiksaan: Jangan keliru antara Segi Empat Selari (Input/Output) dan Segi Empat Tepat (Proses/Kiraan)! Berlian sentiasa untuk Keputusan (Ya/Tidak).',
          },
        },
        questions: [
          qMcq(
            'emk_1_2_q1',
            'What is the primary job of a C Compiler?',
            'Apakah tugas utama Pengkompil (Compiler) C?',
            [
              { en: 'Translate high-level C source code into machine language (object/executable code)', ms: 'Menterjemah kod sumber C aras tinggi kepada bahasa mesin (kod objek/boleh laksana)' },
              { en: 'Convert binary machine code back into English pseudocode', ms: 'Menukar kod mesin binari kembali kepada pseudokod Bahasa Inggeris' },
              { en: 'Increase RAM size during program execution', ms: 'Menambah saiz RAM semasa program dijalankan' },
              { en: 'Draw flowcharts automatically from keyboard input', ms: 'Melukis carta alir secara automatik daripada input papan kekunci' },
            ],
            0,
            'CPUs only understand binary machine language, so the compiler translates C source code into machine instructions.',
            'CPU hanya faham bahasa mesin binari, jadi pengkompil menterjemah kod sumber C kepada arahan mesin.'
          ),
          qMcq(
            'emk_1_2_q2',
            'In a standard flowchart, which shape represents an Input or Output step (such as reading a number or printing a result)?',
            'Dalam carta alir piawai, bentuk manakah yang mewakili langkah Input atau Output (seperti membaca nombor atau mencetak hasil)?',
            [
              { en: 'Parallelogram', ms: 'Segi Empat Selari (Parallelogram)' },
              { en: 'Rectangle', ms: 'Segi Empat Tepat (Rectangle)' },
              { en: 'Diamond', ms: 'Berlian (Diamond)' },
              { en: 'Oval / Terminator', ms: 'Bujur / Terminator (Oval)' },
            ],
            0,
            'Parallelogram = Input/Output, Rectangle = Process, Diamond = Decision, Oval = Start/End.',
            'Segi Empat Selari = Input/Output, Segi Empat Tepat = Proses, Berlian = Keputusan, Bujur = Mula/Tamat.'
          ),
          qMcq(
            'emk_1_2_q3',
            'Which flowchart symbol is used for a conditional branch such as `if (mark >= 50)`?',
            'Simbol carta alir manakah yang digunakan untuk cabang syarat seperti `if (mark >= 50)`?',
            [
              { en: 'Diamond', ms: 'Berlian (Diamond)' },
              { en: 'Rectangle', ms: 'Segi Empat Tepat (Rectangle)' },
              { en: 'Parallelogram', ms: 'Segi Empat Selari (Parallelogram)' },
              { en: 'Circle', ms: 'Bulatan (Circle)' },
            ],
            0,
            'A diamond has one entry and typically two exit arrows (True/Yes and False/No) for decisions.',
            'Bentuk berlian mempunyai satu laluan masuk dan dua laluan keluar (Benar/Ya dan Palsu/Tidak) untuk keputusan.'
          ),
          qMcq(
            'emk_1_2_q4',
            'Which programming language level consists strictly of binary digits (0s and 1s) directly understood by the CPU?',
            'Tahap bahasa pengaturcaraan manakah yang hanya terdiri daripada digit binari (0 dan 1) yang difahami terus oleh CPU?',
            [
              { en: 'Machine Language', ms: 'Bahasa Mesin (Machine Language)' },
              { en: 'Assembly Language', ms: 'Bahasa Himpunan (Assembly Language)' },
              { en: 'High-Level Language', ms: 'Bahasa Aras Tinggi (High-Level Language)' },
              { en: 'Pseudocode', ms: 'Pseudokod' },
            ],
            0,
            'Machine language is pure binary (0s and 1s). Assembly uses short mnemonics like ADD/SUB; C is a high-level language.',
            'Bahasa mesin ialah binari tulen (0 dan 1). Bahasa himpunan guna mnemonik seperti ADD/SUB; C ialah bahasa aras tinggi.'
          ),
        ],
      },
      {
        id: 'emk_1_3',
        code: '1.3',
        title: { en: 'C Structure, Identifiers & Data Types', ms: 'Struktur C, Pengecam & Jenis Data' },
        visualEngine: 'three3d',
        visualPreset: 'cpu_3d',
        teachCard: {
          en: 'Every C program starts execution at `int main(void)` and includes header files like `#include <stdio.h>`. Statements end with a semicolon `;` and blocks are grouped in `{ }`.\n**Identifier rules**: Start with letter or `_`; only letters, digits, `_`; NO spaces; NO keywords (`return`, `int`).\n**Data Type sizes**: `char` (1B), `int` (4B), `float` (4B), `double` (8B).',
          ms: 'Setiap program C bermula di `int main(void)` dan menyertakan fail pengepala seperti `#include <stdio.h>`. Setiap pernyataan berakhir dengan koma bertitik `;` dan blok dibungkus dalam `{ }`.\n**Peraturan Pengecam**: Mula dengan huruf atau `_`; hanya huruf, digit, `_`; TIADA ruang; BUKAN kata kunci (`return`, `int`).\n**Saiz Jenis Data**: `char` (1B), `int` (4B), `float` (4B), `double` (8B).',
          code: '#include <stdio.h>\nint main(void) {\n    int record1 = 10;   // VALID\n    double gpa = 3.85;  // 8 bytes\n    // int 1record;     // INVALID (starts with digit)\n    // int return;      // INVALID (C keyword)\n    return 0;\n}',
          tip: {
            en: 'UniMAP MTE 2015/2016 asked directly whether `return`, `record1`, `1record`, `Name`, and `name and address` are valid identifiers!',
            ms: 'Soalan MTE UniMAP 2015/2016 pernah tanya secara terus sama ada `return`, `record1`, `1record`, `Name`, dan `name and address` ialah pengecam yang sah!',
          },
        },
        questions: [
          qMcq(
            'emk_1_3_q1',
            '[MTE 2015/2016] Which of the following is a VALID identifier in C?',
            '[MTE 2015/2016] Antara berikut, manakah pengecam (identifier) yang SAH dalam C?',
            [
              { en: '`record1`', ms: '`record1`' },
              { en: '`1record`', ms: '`1record`' },
              { en: '`return`', ms: '`return`' },
              { en: '`name and address`', ms: '`name and address`' },
            ],
            0,
            '`record1` starts with a letter and has only letters/digits. `1record` starts with a digit, `return` is a keyword, and `name and address` has spaces.',
            '`record1` bermula dengan huruf dan tiada ruang. `1record` mula dengan nombor, `return` ialah kata kunci C, dan `name and address` ada ruang kosong.'
          ),
          qMcq(
            'emk_1_3_q2',
            'How many bytes of memory does a standard `double` variable occupy compared to a `char` variable in C?',
            'Berapa bait memori yang digunakan oleh pemboleh ubah `double` berbanding `char` dalam C?',
            [
              { en: '`double` = 8 bytes, `char` = 1 byte', ms: '`double` = 8 bait, `char` = 1 bait' },
              { en: '`double` = 4 bytes, `char` = 2 bytes', ms: '`double` = 4 bait, `char` = 2 bait' },
              { en: '`double` = 2 bytes, `char` = 1 byte', ms: '`double` = 2 bait, `char` = 1 bait' },
              { en: '`double` = 8 bytes, `char` = 4 bytes', ms: '`double` = 8 bait, `char` = 4 bait' },
            ],
            0,
            'Standard sizes: `char` = 1 byte, `int` = 4 bytes, `float` = 4 bytes, `double` = 8 bytes.',
            'Saiz piawai: `char` = 1 bait, `int` = 4 bait, `float` = 4 bait, `double` = 8 bait.'
          ),
          qMcq(
            'emk_1_3_q3',
            'Which preprocessor directive is required to use `printf()` and `scanf()` in a C program?',
            'Arahan prapemproses (preprocessor directive) manakah yang diperlukan untuk menggunakan `printf()` dan `scanf()`?',
            [
              { en: '`#include <stdio.h>`', ms: '`#include <stdio.h>`' },
              { en: '`#include <math.h>`', ms: '`#include <math.h>`' },
              { en: '`#define stdio`', ms: '`#define stdio`' },
              { en: '`import stdio.h;`', ms: '`import stdio.h;`' },
            ],
            0,
            '`stdio.h` stands for Standard Input Output Header and provides `printf` and `scanf`. Note: no semicolon after `#include`.',
            '`stdio.h` bermaksud Standard Input Output Header dan membekalkan `printf` serta `scanf`. Tiada koma bertitik selepas `#include`.'
          ),
          qMcq(
            'emk_1_3_q4',
            'Which of the following is a valid multi-line comment in C?',
            'Antara berikut, manakah komen berbilang baris yang sah dalam C?',
            [
              { en: '`/* Calculate average mark */`', ms: '`/* Kira purata markah */`' },
              { en: '`// Calculate /* average`', ms: '`// Kira /* purata`' },
              { en: '`<!-- Calculate average -->`', ms: '`<!-- Kira purata -->`' },
              { en: '`# Calculate average #`', ms: '`# Kira purata #`' },
            ],
            0,
            'C uses `/* ... */` for multi-line comments and `//` for single-line comments.',
            'C menggunakan `/* ... */` untuk komen berbilang baris dan `//` untuk komen satu baris.'
          ),
        ],
      },
      {
        id: 'emk_1_4',
        code: '1.4',
        title: { en: 'Operators, printf/scanf & Debugging', ms: 'Operator, printf/scanf & Penyahpepijatan' },
        visualEngine: 'three3d',
        visualPreset: 'cpu_3d',
        teachCard: {
          en: '**Integer Division**: `5 / 2` evaluates to `2` (decimal truncated), and `5 % 2` (modulus) gives remainder `1`.\n**Input/Output**: `scanf("%d", &num);` MUST have `&` before normal variables! Use `%lf` to read `double` in `scanf`.\n**3 Error Types**: **Syntax error** (caught by compiler, e.g. missing `;`), **Run-time error** (crashes while running, e.g. divide by 0), **Logic error** (runs fine, wrong output!).',
          ms: '**Pembahagian Integer**: `5 / 2` menghasilkan `2` (perpuluhan dibuang), dan `5 % 2` (modulus) memberi baki `1`.\n**Input/Output**: `scanf("%d", &num);` MESTI ada `&` di depan pemboleh ubah biasa! Guna `%lf` untuk baca `double` dalam `scanf`.\n**3 Jenis Ralat**: **Ralat Sintaks** (dikesan pengkompil, cth lupa `;`), **Ralat Masa Larian** (terhenti semasa jalan, cth bahagi 0), **Ralat Logik** (jalan tanpa ralat tetapi jawapan salah!).',
          code: 'int a = 7, b = 2;\nprintf("Div=%d Rem=%d\\n", a / b, a % b); // Div=3 Rem=1\ndouble x;\nscanf("%lf", &x); // MUST use &x and %lf',
          tip: {
            en: 'Exam tip: Watch out for `=` (assignment) vs `==` (comparison), and never forget `&` in `scanf`!',
            ms: 'Tip peperiksaan: Bezakan `=` (umpukan) dengan `==` (perbandingan), dan jangan sesekali lupa `&` dalam `scanf`!',
          },
        },
        questions: [
          qMcq(
            'emk_1_4_q1',
            'What is the output of `printf("%d %d", 11 / 4, 11 % 4);` in C?',
            'Apakah output bagi `printf("%d %d", 11 / 4, 11 % 4);` dalam C?',
            [
              { en: '`2 3`', ms: '`2 3`' },
              { en: '`2.75 3`', ms: '`2.75 3`' },
              { en: '`3 2`', ms: '`3 2`' },
              { en: '`2 1`', ms: '`2 1`' },
            ],
            0,
            'Both 11 and 4 are integers, so `11 / 4` truncates to `2`, and `11 % 4` gives the remainder `3`.',
            'Kedua-dua 11 dan 4 ialah integer, jadi `11 / 4` dibundar ke bawah menjadi `2`, dan baki `11 % 4` ialah `3`.'
          ),
          qMcq(
            'emk_1_4_q2',
            'Which `scanf` statement correctly reads a `double` value into variable `price`?',
            'Pernyataan `scanf` manakah yang betul untuk membaca nilai `double` ke dalam pemboleh ubah `price`?',
            [
              { en: '`scanf("%lf", &price);`', ms: '`scanf("%lf", &price);`' },
              { en: '`scanf("%lf", price);`', ms: '`scanf("%lf", price);`' },
              { en: '`scanf("%d", &price);`', ms: '`scanf("%d", &price);`' },
              { en: '`scanf("%c", &price);`', ms: '`scanf("%c", &price);`' },
            ],
            0,
            'Reading a `double` in `scanf` requires `%lf` and the address-of operator `&` before `price`.',
            'Membaca `double` dalam `scanf` memerlukan `%lf` dan operator alamat `&` di depan `price`.'
          ),
          qMcq(
            'emk_1_4_q3',
            'A C program compiles and runs without crashing, but prints `area = 10` instead of `area = 25` because the programmer wrote `side + side` instead of `side * side`. What type of error is this?',
            'Satu program C berjaya dikompil dan berjalan tanpa terhenti, tetapi mencetak `area = 10` bukannya `area = 25` kerana pengaturcara menulis `side + side` bukan `side * side`. Apakah jenis ralat ini?',
            [
              { en: 'Logic Error', ms: 'Ralat Logik (Logic Error)' },
              { en: 'Syntax Error', ms: 'Ralat Sintaks (Syntax Error)' },
              { en: 'Run-time Error', ms: 'Ralat Masa Larian (Run-time Error)' },
              { en: 'Linker Error', ms: 'Ralat Pautan (Linker Error)' },
            ],
            0,
            'A logic error produces valid syntax and runs without crashing, but computes the wrong result due to a flawed formula or algorithm.',
            'Ralat logik mempunyai sintaks yang sah dan tidak menyebabkan crash, tetapi memberi output salah kerana formula/logik silap.'
          ),
          qMcq(
            'emk_1_4_q4',
            'Given `int x = 5;`, what is the value of `x` after executing `x += 3 * 2;`?',
            'Diberi `int x = 5;`, apakah nilai `x` selepas melaksanakan `x += 3 * 2;`?',
            [
              { en: '`11`', ms: '`11`' },
              { en: '`16`', ms: '`16`' },
              { en: '`10`', ms: '`10`' },
              { en: '`6`', ms: '`6`' },
            ],
            0,
            'Multiplication has higher precedence: `3 * 2 = 6`, then `x = x + 6 = 5 + 6 = 11`.',
            'Pendaraban mempunyai keutamaan lebih tinggi: `3 * 2 = 6`, kemudian `x = x + 6 = 5 + 6 = 11`.'
          ),
        ],
      },
    ],
  },
  {
    id: 'emk_ch2',
    title: { en: 'Ch 2: Program Control Structures', ms: 'Bab 2: Struktur Kawalan Program' },
    summary: {
      en: 'Selection (if, if-else, nested if, ternary ?:, switch-case) and Repetition (while, do-while, for, nested loops, break).',
      ms: 'Pilihan (if, if-else, nested if, ternary ?:, switch-case) dan Pengulangan (while, do-while, for, gelung bersarang, break).',
    },
    cheatsheet: [
      {
        type: 'keypoint',
        title: { en: 'The Semicolon Trap in if()', ms: 'Perangkap Koma Bertitik pada if()' },
        content: {
          en: '`if (score >= 90); printf("A");` has a semicolon right after `if(...)`! That creates an empty body, so `printf("A")` ALWAYS runs regardless of `score`.',
          ms: '`if (score >= 90); printf("A");` mempunyai `;` terus selepas `if(...)`! Itu menjadikan badan `if` kosong, jadi `printf("A")` SENTIASA dicetak tidak kira nilai `score`.',
        },
      },
      {
        type: 'formula',
        title: { en: 'while vs do-while vs for', ms: 'while vs do-while vs for' },
        content: {
          en: '`while`: pre-test (0 or more times) | `do { ... } while(cond);`: post-test (**at least 1 time**, ends with `;`!) | `for (init; cond; update)`: best for counter-controlled loops.',
          ms: '`while`: uji sebelum masuk (0 atau lebih kali) | `do { ... } while(syarat);`: uji selepas (**sekurang-kurangnya 1 kali**, berakhir dengan `;`!) | `for (mula; syarat; kemaskini)`: terbaik untuk gelung berkaunter.',
        },
      },
      {
        type: 'keypoint',
        title: { en: 'Switch Fall-Through', ms: 'Fall-Through dalam Switch' },
        content: {
          en: 'Without `break;` at the end of a `case`, execution falls through and runs all subsequent cases until a `break;` or the closing `}` is reached.',
          ms: 'Tanpa `break;` di hujung sesuatu `case`, pelaksanaan akan terus jatuh (fall-through) ke `case` seterusnya sehingga jumpa `break;` atau penutup `}`.',
        },
      },
    ],
    microTopics: [
      {
        id: 'emk_2_1',
        code: '2.1',
        title: { en: 'Selection: if, if-else & Common Traps', ms: 'Pilihan: if, if-else & Perangkap Biasa' },
        visualEngine: 'three3d',
        visualPreset: 'loop_3d',
        teachCard: {
          en: '**One-way `if`** runs a block only if the condition is true (non-zero). Use `{ }` for compound statements (2+ lines).\n**Two-way `if..else`** picks one of two paths. **Multi-selection `if..else if..else`** checks conditions top-to-bottom and executes ONLY the first true branch.',
          ms: '**`if` satu hala** menjalankan blok hanya jika syarat benar (bukan sifar). Guna `{ }` untuk pernyataan majmuk (2+ baris).\n**`if..else` dua hala** memilih salah satu laluan. **Pelbagai pilihan `if..else if..else`** menyemak syarat dari atas ke bawah dan jalankan HANYA cabang benar pertama.',
          code: 'if (score >= 80) {\n    printf("Grade A\\n");\n} else if (score >= 50) {\n    printf("Pass\\n");\n} else {\n    printf("Fail\\n");\n}',
          tip: {
            en: 'Classic exam trap: `if (x = 5)` ASSIGNS 5 (always true!), whereas `if (x == 5)` COMPARES x to 5. Also watch for stray `;` after `if (...)`!',
            ms: 'Perangkap klasik exam: `if (x = 5)` MENGUMPUK 5 (sentiasa benar!), manakala `if (x == 5)` MEMBANDINGKAN x dengan 5. Berhati-hati juga dengan `;` selepas `if (...)`!',
          },
        },
        questions: [
          qMcq(
            'emk_2_1_q1',
            'What is printed when `int score = 40;` runs:\n`if (score >= 90);`\n`    printf("Excellent");`',
            'Apakah yang dicetak apabila `int score = 40;` menjalankan:\n`if (score >= 90);`\n`    printf("Excellent");`',
            [
              { en: '`Excellent` (because the semicolon terminates the `if` statement early)', ms: '`Excellent` (kerana koma bertitik menamatkan `if` lebih awal)' },
              { en: 'Nothing is printed because 40 is less than 90', ms: 'Tiada apa dicetak kerana 40 kurang daripada 90' },
              { en: 'Syntax error during compilation', ms: 'Ralat sintaks semasa kompilasi' },
              { en: 'Run-time crash', ms: 'Ralat masa larian' },
            ],
            0,
            'The stray semicolon `;` acts as an empty body for `if`, making `printf("Excellent");` an unconditional next statement.',
            'Koma bertitik `;` selepas `if` menjadi badan kosong, menjadikan `printf("Excellent");` berjalan tanpa syarat.',
            { visualEngine: 'three3d', visualPreset: 'loop_3d' }
          ),
          qMcq(
            'emk_2_1_q2',
            'When must curly braces `{ }` be used inside an `if` or `else` branch?',
            'Bilakah kurungan kerinting `{ }` mesti digunakan dalam cabang `if` atau `else`?',
            [
              { en: 'Whenever two or more statements must execute together as a compound block', ms: 'Apabila dua atau lebih pernyataan perlu dilaksanakan bersama sebagai satu blok majmuk' },
              { en: 'Only when using `float` variables', ms: 'Hanya apabila menggunakan pemboleh ubah `float`' },
              { en: 'Never; indentation alone groups statements in C', ms: 'Tidak pernah; inden sahaja sudah mengumpulkan pernyataan dalam C' },
              { en: 'Only inside `else`, never inside `if`', ms: 'Hanya dalam `else`, tidak pernah dalam `if`' },
            ],
            0,
            'Unlike Python, C ignores indentation. Without `{ }`, only the very first statement belongs to the `if` condition.',
            'Tidak seperti Python, C tidak mengikut inden. Tanpa `{ }`, hanya baris pernyataan pertama terikat pada syarat `if`.'
          ),
          qMcq(
            'emk_2_1_q3',
            'In `if (m >= 80) printf("A"); else if (m >= 60) printf("B"); else printf("C");`, what prints if `m = 85`?',
            'Dalam `if (m >= 80) printf("A"); else if (m >= 60) printf("B"); else printf("C");`, apakah output jika `m = 85`?',
            [
              { en: '`A` only', ms: '`A` sahaja' },
              { en: '`AB`', ms: '`AB`' },
              { en: '`ABC`', ms: '`ABC`' },
              { en: '`B` only', ms: '`B` sahaja' },
            ],
            0,
            'In an `if..else if..else` chain, once `m >= 80` is true, `"A"` prints and all remaining `else if`/`else` branches are skipped.',
            'Dalam rantaian `if..else if..else`, sebaik sahaja `m >= 80` benar, `"A"` dicetak dan cabang selebihnya dilangkau.'
          ),
          qMcq(
            'emk_2_1_q4',
            'In C, which value is treated as FALSE inside an `if (condition)` test?',
            'Dalam C, nilai manakah yang dianggap PALSU (FALSE) di dalam ujian `if (syarat)`?',
            [
              { en: '`0` (zero)', ms: '`0` (sifar)' },
              { en: '`-1`', ms: '`-1`' },
              { en: '`1`', ms: '`1`' },
              { en: 'Any negative number', ms: 'Mana-mana nombor negatif' },
            ],
            0,
            'In C, `0` is FALSE and any non-zero value (positive or negative) is TRUE.',
            'Dalam C, `0` adalah PALSU dan sebarang nilai bukan sifar (positif atau negatif) adalah BENAR.'
          ),
        ],
      },
      {
        id: 'emk_2_2',
        code: '2.2',
        title: { en: 'Nested if & Conditional Operator (?:)', ms: 'if Bersarang & Operator Bersyarat (?:)' },
        visualEngine: 'three3d',
        visualPreset: 'loop_3d',
        teachCard: {
          en: 'A **Nested `if`** places one `if` inside another. Rule: an `else` ALWAYS pairs with the nearest unmatched `if` unless `{ }` forces otherwise.\nThe **Ternary Conditional Operator `?:`** is a compact `if..else`: `result = (a > b) ? a : b;`',
          ms: '**`if` Bersarang (Nested `if`)** meletakkan satu `if` di dalam `if` lain. Peraturan: `else` SENTIASA berpasangan dengan `if` terdekat melainkan `{ }` mengubahnya.\n**Operator Bersyarat Ternary `?:`** ialah singkatan `if..else`: `result = (a > b) ? a : b;`',
          code: 'int max = (a > b) ? a : b;\n// Equivalent to:\n// if (a > b) max = a; else max = b;\nprintf("%s", (grade >= 60) ? "Passed" : "Failed");',
          tip: {
            en: 'Exam tip: Remember the syntax `(condition) ? value_if_true : value_if_false`. The `?` comes before `:`.',
            ms: 'Tip peperiksaan: Ingat sintaks `(syarat) ? nilai_jika_benar : nilai_jika_palsu`. Tanda `?` sentiasa sebelum `:`.',
          },
        },
        questions: [
          qMcq(
            'emk_2_2_q1',
            'What is the value of `res` after:\n`int a = 12, b = 20;`\n`int res = (a > b) ? a + 5 : b - 4;`',
            'Apakah nilai `res` selepas:\n`int a = 12, b = 20;`\n`int res = (a > b) ? a + 5 : b - 4;`',
            [
              { en: '`16`', ms: '`16`' },
              { en: '`17`', ms: '`17`' },
              { en: '`12`', ms: '`12`' },
              { en: '`20`', ms: '`20`' },
            ],
            0,
            'Since `12 > 20` is false, the expression after `:` runs: `b - 4 = 20 - 4 = 16`.',
            'Oleh kerana `12 > 20` palsu, ungkapan selepas `:` dilaksanakan: `b - 4 = 20 - 4 = 16`.'
          ),
          qMcq(
            'emk_2_2_q2',
            'In C, when there are nested `if` statements without braces `{ }`, which `if` does an `else` belong to?',
            'Dalam C, apabila terdapat `if` bersarang tanpa `{ }`, `else` terikat kepada `if` yang mana?',
            [
              { en: 'The nearest preceding unmatched `if`', ms: '`if` terdekat sebelumnya yang belum berpasangan' },
              { en: 'The outermost `if` always', ms: '`if` paling luar sentiasa' },
              { en: 'Whichever `if` has the same visual indentation', ms: 'Mana-mana `if` yang mempunyai inden visual sama' },
              { en: 'It causes a compiler error', ms: 'Ia menyebabkan ralat pengkompil' },
            ],
            0,
            'This is the dangling-else rule: `else` binds to the closest unmatched `if` unless `{ }` explicitly closes the inner `if`.',
            'Mengikut peraturan dangling-else, `else` sentiasa mengikat `if` terdekat yang belum berpasangan melainkan `{ }` digunakan.'
          ),
          qMcq(
            'emk_2_2_q3',
            'What prints for `int x = 5, y = 10;`?\n`if (x > 0)`\n`  if (y < 5) printf("P");`\n`  else printf("Q");`',
            'Apakah output bagi `int x = 5, y = 10;`?\n`if (x > 0)`\n`  if (y < 5) printf("P");`\n`  else printf("Q");`',
            [
              { en: '`Q`', ms: '`Q`' },
              { en: '`P`', ms: '`P`' },
              { en: '`PQ`', ms: '`PQ`' },
              { en: 'Nothing', ms: 'Tiada output' },
            ],
            0,
            '`x > 0` is true so we enter the inner `if`. `y < 5` (10 < 5) is false, so its paired `else` prints `"Q"`.',
            '`x > 0` benar jadi masuk ke `if` dalaman. `y < 5` (10 < 5) palsu, maka `else` mencetak `"Q"`.'
          ),
          qMcq(
            'emk_2_2_q4',
            'Which ternary statement is equivalent to: `if (num % 2 == 0) printf("Even"); else printf("Odd");`?',
            'Pernyataan ternary manakah yang setara dengan: `if (num % 2 == 0) printf("Even"); else printf("Odd");`?',
            [
              { en: '`printf("%s", (num % 2 == 0) ? "Even" : "Odd");`', ms: '`printf("%s", (num % 2 == 0) ? "Even" : "Odd");`' },
              { en: '`printf("%s", (num % 2 == 0) : "Even" ? "Odd");`', ms: '`printf("%s", (num % 2 == 0) : "Even" ? "Odd");`' },
              { en: '`printf("%s", "Even" ? (num % 2 == 0) : "Odd");`', ms: '`printf("%s", "Even" ? (num % 2 == 0) : "Odd");`' },
              { en: '`printf("%d", (num % 2 == 0) ? "Even" : "Odd");`', ms: '`printf("%d", (num % 2 == 0) ? "Even" : "Odd");`' },
            ],
            0,
            'Condition comes first, then `? trueExpr : falseExpr`, and strings use `%s`.',
            'Syarat di depan, diikuti `? nilaiBenar : nilaiPalsu`, dan rentetan guna `%s`.'
          ),
        ],
      },
      {
        id: 'emk_2_3',
        code: '2.3',
        title: { en: 'Repetition: while, do-while & for Loops', ms: 'Pengulangan: Gelung while, do-while & for' },
        visualEngine: 'three3d',
        visualPreset: 'loop_3d',
        teachCard: {
          en: '**3 Loop Types**:\n1. `while (cond)` - checks condition BEFORE body (0+ runs). Can be **Counter**, **Sentinel** (stops at special value like -1), or **Flag** controlled.\n2. `do { ... } while (cond);` - checks AFTER body (runs **at least once**, ends with `;`).\n3. `for (init; cond; update)` - compact counter loop. `break;` exits the loop immediately.',
          ms: '**3 Jenis Gelung**:\n1. `while (syarat)` - semak syarat SEBELUM badan (jalan 0+ kali). Boleh dikawal oleh **Kaunter**, **Sentinel** (henti pada nilai khas cth -1), atau **Bendera (Flag)**.\n2. `do { ... } while (syarat);` - semak SELEPAS badan (jalan **sekurang-kurangnya sekali**, tamat dengan `;`).\n3. `for (mula; syarat; kemaskini)` - gelung kaunter ringkas. `break;` keluar terus daripada gelung.',
          code: '// Converting for -> while (MTE 2015/2016):\nfor (int i = 1; i <= 5; i++) { sum += i; }\n\nint i = 1;\nwhile (i <= 5) {\n    sum += i;\n    i++;\n}',
          tip: {
            en: 'UniMAP MTE 2015/2016 asked students to convert a `for` loop into a `while` loop! Always put init BEFORE `while` and update AT THE END of the `while` body.',
            ms: 'MTE UniMAP 2015/2016 pernah suruh tukar gelung `for` kepada `while`! Sentiasa letak permulaan SEBELUM `while` dan kemaskini DI HUJUNG badan `while`.',
          },
        },
        questions: [
          qMcq(
            'emk_2_3_q1',
            'What is the key difference between a `while` loop and a `do-while` loop?',
            'Apakah perbezaan utama antara gelung `while` dan gelung `do-while`?',
            [
              { en: '`do-while` checks the condition at the end, so its body executes at least once.', ms: '`do-while` menyemak syarat di hujung, jadi badannya dilaksanakan sekurang-kurangnya sekali.' },
              { en: '`while` always executes at least once even if the condition is false.', ms: '`while` sentiasa dilaksanakan sekurang-kurangnya sekali walaupun syarat palsu.' },
              { en: '`do-while` cannot use counter variables.', ms: '`do-while` tidak boleh menggunakan pemboleh ubah kaunter.' },
              { en: '`do-while` never needs a semicolon after `while (cond)`.', ms: '`do-while` tidak memerlukan koma bertitik selepas `while (syarat)`.' },
            ],
            0,
            'Because `do-while` is a post-test loop, the body runs once before the condition is evaluated.',
            'Kerana `do-while` ialah gelung pasca-ujian, badannya dijalankan sekali dahulu sebelum syarat disemak.',
            { visualEngine: 'three3d', visualPreset: 'loop_3d' }
          ),
          qMcq(
            'emk_2_3_q2',
            '[MTE 2015/2016] How many times does this loop execute?\n`for (int i = 1; i <= 10; i += 2)`',
            '[MTE 2015/2016] Berapa kalikah gelung ini dilaksanakan?\n`for (int i = 1; i <= 10; i += 2)`',
            [
              { en: '5 times (`i = 1, 3, 5, 7, 9`)', ms: '5 kali (`i = 1, 3, 5, 7, 9`)' },
              { en: '10 times (`i = 1..10`)', ms: '10 kali (`i = 1..10`)' },
              { en: '6 times (`i = 1, 3, 5, 7, 9, 11`)', ms: '6 kali (`i = 1, 3, 5, 7, 9, 11`)' },
              { en: '4 times (`i = 2, 4, 6, 8`)', ms: '4 kali (`i = 2, 4, 6, 8`)' },
            ],
            0,
            'Starting at 1 and incrementing by 2 gives 1, 3, 5, 7, 9 (5 iterations). At 11, `11 <= 10` is false so it stops.',
            'Bermula pada 1 dan bertambah 2 memberi 1, 3, 5, 7, 9 (5 ulangan). Pada 11, syarat `11 <= 10` palsu lalu berhenti.'
          ),
          qMcq(
            'emk_2_3_q3',
            'A loop keeps asking the user for exam scores until the user types `-1` to stop. What kind of `while` loop is this?',
            'Satu gelung terus meminta markah daripada pengguna sehingga pengguna menaip `-1` untuk berhenti. Apakah jenis gelung `while` ini?',
            [
              { en: 'Sentinel-controlled `while` loop', ms: 'Gelung `while` kawalan Sentinel (Sentinel-controlled)' },
              { en: 'Counter-controlled `while` loop', ms: 'Gelung `while` kawalan Kaunter (Counter-controlled)' },
              { en: 'Infinite hardware loop', ms: 'Gelung perkakasan infiniti' },
              { en: 'Nested switch loop', ms: 'Gelung switch bersarang' },
            ],
            0,
            'A sentinel value (like `-1` or `0`) is a special dummy input that signals the end of data entry.',
            'Nilai sentinel (seperti `-1`) ialah input khas yang menandakan tamatnya kemasukan data.'
          ),
          qMcq(
            'emk_2_3_q4',
            'What is the output of:\n`int x = 10;`\n`do { printf("%d ", x); x++; } while (x < 5);`',
            'Apakah output bagi:\n`int x = 10;`\n`do { printf("%d ", x); x++; } while (x < 5);`',
            [
              { en: '`10`', ms: '`10`' },
              { en: 'Nothing is printed', ms: 'Tiada apa dicetak' },
              { en: '`10 11`', ms: '`10 11`' },
              { en: 'Infinite loop', ms: 'Gelung infiniti' },
            ],
            0,
            '`do-while` runs the body first (printing `10` and making `x = 11`), then checks `11 < 5` (false) and stops.',
            '`do-while` menjalankan badan dahulu (cetak `10`, `x` jadi `11`), kemudian menyemak `11 < 5` (palsu) lalu berhenti.'
          ),
        ],
      },
      {
        id: 'emk_2_4',
        code: '2.4',
        title: { en: 'Switch-Case & Fall-Through', ms: 'Switch-Case & Fall-Through' },
        visualEngine: 'three3d',
        visualPreset: 'loop_3d',
        teachCard: {
          en: '`switch (expr)` selects one branch based on an **integer or `char`** expression (never `float` or `double`!).\nEach `case` should end with `break;`. If `break;` is omitted, execution **falls through** into the next `case`! `default:` runs when no `case` matches.',
          ms: '`switch (ungkapan)` memilih cabang berdasarkan ungkapan **integer atau `char`** (tidak boleh `float` atau `double`!).\nSetiap `case` patut diakhiri dengan `break;`. Jika `break;` tiada, pelaksanaan akan **jatuh terus (fall-through)** ke `case` berikutnya! `default:` berjalan jika tiada `case` sepadan.',
          code: 'switch (grade) {\n    case \'A\': printf("Excellent"); break;\n    case \'B\': printf("Good"); break;\n    default:  printf("Try again");\n}',
          tip: {
            en: 'Exam tip: Always trace `switch` line by line and check whether every `case` has a `break;`!',
            ms: 'Tip peperiksaan: Sentiasa jejak kod `switch` baris demi baris dan periksa sama ada setiap `case` mempunyai `break;`!',
          },
        },
        questions: [
          qMcq(
            'emk_2_4_q1',
            'What is printed when `int k = 2;` runs?\n`switch (k) {`\n`  case 1: printf("A"); break;`\n`  case 2: printf("B");`\n`  case 3: printf("C"); break;`\n`  default: printf("D");`\n`}`',
            'Apakah output apabila `int k = 2;` dijalankan?\n`switch (k) {`\n`  case 1: printf("A"); break;`\n`  case 2: printf("B");`\n`  case 3: printf("C"); break;`\n`  default: printf("D");`\n`}`',
            [
              { en: '`BC`', ms: '`BC`' },
              { en: '`B`', ms: '`B`' },
              { en: '`BCD`', ms: '`BCD`' },
              { en: '`C`', ms: '`C`' },
            ],
            0,
            '`case 2` prints `B` and has NO `break;`, so it falls through to `case 3`, prints `C`, and stops at `break;`.',
            '`case 2` mencetak `B` tetapi TIADA `break;`, jadi ia jatuh ke `case 3`, mencetak `C`, lalu berhenti pada `break;`.'
          ),
          qMcq(
            'emk_2_4_q2',
            'Which data type is NOT allowed as the controlling expression of a `switch (expr)` in C?',
            'Jenis data manakah yang TIDAK DIBENARKAN sebagai ungkapan kawalan `switch (expr)` dalam C?',
            [
              { en: '`float` / `double`', ms: '`float` / `double`' },
              { en: '`int`', ms: '`int`' },
              { en: '`char`', ms: '`char`' },
              { en: '`short`', ms: '`short`' },
            ],
            0,
            'C `switch` only supports integral types (`int`, `char`, `short`, `long`, `enum`), never floating-point types.',
            '`switch` dalam C hanya menyokong jenis kamiran (`int`, `char`, `short`), bukan nombor perpuluhan (`float`/`double`).'
          ),
          qMcq(
            'emk_2_4_q3',
            'What is the purpose of the `default:` label inside a `switch` statement?',
            'Apakah tujuan label `default:` di dalam pernyataan `switch`?',
            [
              { en: 'It executes when none of the `case` constants match the switch expression.', ms: 'Ia dilaksanakan apabila tiada satu pun nilai `case` sepadan dengan ungkapan switch.' },
              { en: 'It always executes first before checking any `case`.', ms: 'Ia sentiasa dilaksanakan dahulu sebelum menyemak sebarang `case`.' },
              { en: 'It exits the entire `main()` function immediately.', ms: 'Ia menamatkan keseluruhan fungsi `main()` serta-merta.' },
              { en: 'It is mandatory or the program will not compile.', ms: 'Ia wajib ada atau program tidak boleh dikompil.' },
            ],
            0,
            '`default:` is optional and acts like the final `else` catch-all when no `case` matches.',
            '`default:` adalah pilihan dan bertindak seperti `else` terakhir apabila tiada `case` yang padan.'
          ),
          qMcq(
            'emk_2_4_q4',
            'What does a `break;` statement do inside a `for` loop or `switch` block?',
            'Apakah yang dilakukan oleh pernyataan `break;` di dalam gelung `for` atau blok `switch`?',
            [
              { en: 'Immediately exits the enclosing loop or `switch` block', ms: 'Keluar serta-merta daripada gelung atau blok `switch` tersebut' },
              { en: 'Skips only the current iteration and continues the next', ms: 'Melangkau ulangan semasa sahaja dan terus ke ulangan seterusnya' },
              { en: 'Restarts the program from `main()`', ms: 'Memulakan semula program dari `main()`' },
              { en: 'Pauses the CPU for 1 second', ms: 'Memberhentikan CPU selama 1 saat' },
            ],
            0,
            '`break;` immediately terminates the innermost enclosing loop or `switch`. (`continue;` skips to the next iteration.)',
            '`break;` menamatkan gelung atau `switch` terdekat serta-merta. (`continue;` pula melangkau ke ulangan seterusnya.)'
          ),
        ],
      },
    ],
  },
  {
    id: 'emk_ch3',
    title: { en: 'Ch 3: Functions', ms: 'Bab 3: Fungsi (Functions)' },
    summary: {
      en: 'Predefined vs user-defined functions, prototypes, 4 return/argument types, and Call by Value vs Call by Reference (with MTE past-year questions).',
      ms: 'Fungsi pradefinisi vs takrifan pengguna, prototaip, 4 jenis pulangan/argumen, dan Panggilan mengikut Nilai vs Rujukan (dengan soalan MTE tahun lepas).',
    },
    cheatsheet: [
      {
        type: 'keypoint',
        title: { en: 'Prototype vs Definition vs Call', ms: 'Prototaip vs Definisi vs Panggilan' },
        content: {
          en: '**Prototype** (above `main`): `int add(int a, int b);` (HAS `;`).\n**Call** (inside `main`): `ans = add(x, y);` (NO types).\n**Definition** (below `main`): `int add(int a, int b) { return a + b; }` (NO `;` after header).',
          ms: '**Prototaip** (atas `main`): `int add(int a, int b);` (ADA `;`).\n**Panggilan** (dalam `main`): `ans = add(x, y);` (TIADA jenis data).\n**Definisi** (bawah `main`): `int add(int a, int b) { return a + b; }` (TIADA `;` selepas kepala fungsi).',
        },
      },
      {
        type: 'formula',
        title: { en: 'Call by Value vs Call by Reference', ms: 'Call by Value vs Call by Reference' },
        content: {
          en: '**Call by Value**: passes a COPY (`fn(x)`). Original variable in `main()` is UNCHANGED.\n**Call by Reference**: passes ADDRESS (`fn(&x)`), receives POINTER (`void fn(int *p)`), modifies original via `*p = ...`. Allows returning **multiple results**!',
          ms: '**Call by Value**: hantar SALINAN (`fn(x)`). Pemboleh ubah asal dalam `main()` TIDAK BERUBAH.\n**Call by Reference**: hantar ALAMAT (`fn(&x)`), terima POINTER (`void fn(int *p)`), ubah nilai asal guna `*p = ...`. Boleh pulangkan **lebih daripada satu nilai**!',
        },
      },
    ],
    microTopics: [
      {
        id: 'emk_3_1',
        code: '3.1',
        title: { en: 'Predefined Functions & Function Anatomy', ms: 'Fungsi Pradefinisi & Anatomi Fungsi' },
        visualEngine: 'three3d',
        visualPreset: 'func_3d',
        teachCard: {
          en: 'C has **Predefined (Library) Functions** like `sqrt(x)`, `pow(x, y)` in `<math.h>`, `printf`/`scanf` in `<stdio.h>`, and `strlen` in `<string.h>`.\n**User-Defined Functions** have 3 parts: **Prototype** (ends with `;`), **Call** (uses arguments, no data types), and **Definition** (contains `{ body }`, NO `;` after header).',
          ms: 'C ada **Fungsi Pradefinisi (Pustaka)** seperti `sqrt(x)`, `pow(x, y)` dalam `<math.h>`, `printf`/`scanf` dalam `<stdio.h>`, dan `strlen` dalam `<string.h>`.\n**Fungsi Takrifan Pengguna** ada 3 bahagian: **Prototaip** (tamat dengan `;`), **Panggilan** (guna argumen, tiada jenis data), dan **Definisi** (ada `{ badan }`, TIADA `;` selepas kepala).',
          code: '#include <math.h>\nint square(int n);        // 1. Prototype (with ;)\nint main(void) {\n    int r = square(5);    // 2. Call (no types)\n    double root = sqrt(16.0);\n    return 0;\n}\nint square(int n) {       // 3. Definition (no ;)\n    return n * n;\n}',
          tip: {
            en: 'Exam tip: A semicolon after a function definition header (`int square(int n); { ... }`) is a syntax error! Only the prototype has `;`.',
            ms: 'Tip peperiksaan: Koma bertitik selepas kepala definisi fungsi (`int square(int n); { ... }`) ialah ralat sintaks! Hanya prototaip ada `;`.',
          },
        },
        questions: [
          qMcq(
            'emk_3_1_q1',
            'Which header file provides predefined mathematical functions like `sqrt()` and `pow()`?',
            'Fail pengepala manakah yang menyediakan fungsi matematik pradefinisi seperti `sqrt()` dan `pow()`?',
            [
              { en: '`#include <math.h>`', ms: '`#include <math.h>`' },
              { en: '`#include <stdio.h>`', ms: '`#include <stdio.h>`' },
              { en: '`#include <string.h>`', ms: '`#include <string.h>`' },
              { en: '`#include <ctype.h>`', ms: '`#include <ctype.h>`' },
            ],
            0,
            '`math.h` contains `sqrt`, `pow`, `fabs`, `sin`, `cos`, etc.',
            '`math.h` mengandungi `sqrt`, `pow`, `fabs`, `sin`, `cos`, dan lain-lain.',
            { visualEngine: 'three3d', visualPreset: 'func_3d' }
          ),
          qMcq(
            'emk_3_1_q2',
            'Which of the following is a valid **function prototype**?',
            'Antara berikut, manakah **prototaip fungsi** yang sah?',
            [
              { en: '`float calcArea(float radius);`', ms: '`float calcArea(float radius);`' },
              { en: '`float calcArea(float radius) { return 3.14 * radius * radius; }`', ms: '`float calcArea(float radius) { return 3.14 * radius * radius; }`' },
              { en: '`calcArea(5.0);`', ms: '`calcArea(5.0);`' },
              { en: '`float calcArea(radius);`', ms: '`float calcArea(radius);`' },
            ],
            0,
            'A prototype declares return type, function name, parameter types, and ends with a semicolon `;`.',
            'Prototaip mengisytiharkan jenis pulangan, nama fungsi, jenis parameter, dan berakhir dengan koma bertitik `;`.'
          ),
          qMcq(
            'emk_3_1_q3',
            'Which line correctly **calls** a function declared as `int sum(int a, int b);`?',
            'Baris manakah yang **memanggil** fungsi `int sum(int a, int b);` dengan betul?',
            [
              { en: '`total = sum(x, y);`', ms: '`total = sum(x, y);`' },
              { en: '`total = int sum(int x, int y);`', ms: '`total = int sum(int x, int y);`' },
              { en: '`total = sum(int x, int y);`', ms: '`total = sum(int x, int y);`' },
              { en: '`int sum(x, y);`', ms: '`int sum(x, y);`' },
            ],
            0,
            'When calling a function, you NEVER write parameter data types (`int`) inside the parentheses.',
            'Semasa memanggil fungsi, JANGAN tulis jenis data (`int`) di dalam kurungan.'
          ),
          qMcq(
            'emk_3_1_q4',
            'Why do programmers break a large C program into multiple user-defined functions?',
            'Mengapakah pengaturcara memecahkan program C yang besar kepada beberapa fungsi takrifan pengguna?',
            [
              { en: 'Modularity, code reuse, and easier debugging/maintenance', ms: 'Modulariti, guna semula kod, dan memudahkan penyahpepijatan/penyelenggaraan' },
              { en: 'Because C does not allow more than 10 lines inside `main()`', ms: 'Kerana C tidak membenarkan lebih daripada 10 baris dalam `main()`' },
              { en: 'To remove the need for `#include <stdio.h>`', ms: 'Untuk membuang keperluan `#include <stdio.h>`' },
              { en: 'Because `for` loops only work outside `main()`', ms: 'Kerana gelung `for` hanya berfungsi di luar `main()`' },
            ],
            0,
            'Divide-and-conquer modularity makes code reusable, readable, and much easier to test and debug.',
            'Modulariti menjadikan kod boleh diguna semula, lebih tersusun, dan mudah diuji serta dinyahpepijat.'
          ),
        ],
      },
      {
        id: 'emk_3_2',
        code: '3.2',
        title: { en: '4 Return & Argument Function Types', ms: '4 Jenis Pulangan & Argumen Fungsi' },
        visualEngine: 'three3d',
        visualPreset: 'func_3d',
        teachCard: {
          en: 'Functions come in **4 combinations**:\n1. **No arg, No return**: `void greet(void)`\n2. **With arg, No return**: `void display(int total)`\n3. **No arg, With return**: `int getInput(void)`\n4. **With arg, With return**: `float calcBMI(float w, float h)`\nUse `void` when a function returns nothing. A `return` statement can only return **one** value directly.',
          ms: 'Fungsi mempunyai **4 kombinasi**:\n1. **Tiada argumen, Tiada pulangan**: `void greet(void)`\n2. **Ada argumen, Tiada pulangan**: `void display(int total)`\n3. **Tiada argumen, Ada pulangan**: `int getInput(void)`\n4. **Ada argumen, Ada pulangan**: `float calcBMI(float w, float h)`\nGuna `void` jika fungsi tidak memulangkan nilai. Pernyataan `return` hanya boleh memulangkan **satu** nilai secara terus.',
          code: 'void fnDisplay(int s) { printf("Sum = %d", s); } // Arg, No return\nint fnSum(int a, int b) { return a + b; }        // Arg, Return',
          tip: {
            en: 'Exam tip: If a question says "displays the result without returning a value", its return type MUST be `void`!',
            ms: 'Tip peperiksaan: Jika soalan sebut "paparkan hasil tanpa memulangkan nilai", jenis pulangan MESTI `void`!',
          },
        },
        questions: [
          qMcq(
            'emk_3_2_q1',
            'Which category describes `void fndisplay(int sum, float avg);`?',
            'Kategori manakah yang menerangkan `void fndisplay(int sum, float avg);`?',
            [
              { en: 'With arguments, no return value', ms: 'Ada argumen, tiada nilai pulangan' },
              { en: 'No arguments, with return value', ms: 'Tiada argumen, ada nilai pulangan' },
              { en: 'With arguments, with return value', ms: 'Ada argumen, ada nilai pulangan' },
              { en: 'No arguments, no return value', ms: 'Tiada argumen, tiada nilai pulangan' },
            ],
            0,
            'The return type is `void` (no return value) and it receives two parameters (`int sum, float avg`).',
            'Jenis pulangannya `void` (tiada nilai pulangan) dan ia menerima dua parameter (`int sum, float avg`).'
          ),
          qMcq(
            'emk_3_2_q2',
            'Which prototype represents a function with **no arguments** that **returns a `double`**?',
            'Prototaip manakah yang mewakili fungsi **tiada argumen** tetapi **memulangkan `double`**?',
            [
              { en: '`double readSalary(void);`', ms: '`double readSalary(void);`' },
              { en: '`void readSalary(double s);`', ms: '`void readSalary(double s);`' },
              { en: '`void readSalary(void);`', ms: '`void readSalary(void);`' },
              { en: '`int readSalary(double s);`', ms: '`int readSalary(double s);`' },
            ],
            0,
            'Return type `double` before the name, and `(void)` inside parentheses for no arguments.',
            'Jenis pulangan `double` di hadapan nama fungsi, dan `(void)` di dalam kurungan bagi tiada argumen.'
          ),
          qMcq(
            'emk_3_2_q3',
            'How many values can a single `return` statement send back directly to the caller in C?',
            'Berapa banyak nilai yang boleh dipulangkan secara terus oleh satu pernyataan `return` dalam C?',
            [
              { en: 'At most 1 value', ms: 'Maksimum 1 nilai sahaja' },
              { en: 'Up to 2 values separated by a comma', ms: 'Sehingga 2 nilai dipisahkan koma' },
              { en: 'Unlimited values', ms: 'Tiada had nilai' },
              { en: 'Always 0 values', ms: 'Sentiasa 0 nilai' },
            ],
            0,
            'A `return` statement returns at most one value. To return multiple results, C uses Call by Reference (pointers).',
            'Pernyataan `return` hanya memulangkan maksimum 1 nilai. Untuk pulangkan banyak hasil, C gunakan Call by Reference (pointer).'
          ),
          qMcq(
            'emk_3_2_q4',
            'What happens immediately when a `return expr;` statement executes inside a function?',
            'Apakah yang berlaku serta-merta apabila pernyataan `return expr;` dilaksanakan dalam sesuatu fungsi?',
            [
              { en: 'The function exits immediately and sends the value of `expr` back to the caller.', ms: 'Fungsi tamat serta-merta dan menghantar nilai `expr` kembali kepada pemanggil.' },
              { en: 'The function continues executing remaining lines after `return`.', ms: 'Fungsi meneruskan baris kod yang tinggal selepas `return`.' },
              { en: 'The value is printed automatically to the screen.', ms: 'Nilai dicetak secara automatik ke skrin.' },
              { en: 'The entire C program terminates even if called from `main()`.', ms: 'Keseluruhan program C tamat walaupun dipanggil dari `main()`.' },
            ],
            0,
            '`return` immediately hands control and the computed value back to the calling statement.',
            '`return` serta-merta mengembalikan kawalan dan nilai yang dikira kepada pemanggil fungsi.'
          ),
        ],
      },
      {
        id: 'emk_3_3',
        code: '3.3',
        title: { en: 'Call by Value vs Call by Reference (MTE)', ms: 'Call by Value vs Call by Reference (MTE)' },
        visualEngine: 'three3d',
        visualPreset: 'func_3d',
        teachCard: {
          en: '**Call by Value**: Sends a COPY of the variable (`fn(a)`). Changing the parameter inside the function does NOT affect the original in `main()`.\n**Call by Reference**: Sends the MEMORY ADDRESS (`fn(&a, &b)`). The function receives pointers (`void fn(int *p, int *q)`) and updates originals via `*p = ...`. This lets a function return **2 or more results**!',
          ms: '**Call by Value**: Menghantar SALINAN pemboleh ubah (`fn(a)`). Mengubah parameter dalam fungsi TIDAK mengubah nilai asal dalam `main()`.\n**Call by Reference**: Menghantar ALAMAT MEMORI (`fn(&a, &b)`). Fungsi menerima pointer (`void fn(int *p, int *q)`) dan mengubah nilai asal guna `*p = ...`. Ini membolehkan fungsi memulangkan **2 atau lebih hasil**!',
          code: '// UniMAP MTE 2015/2016 pattern:\nvoid fncalculate(int a, int b, int *sum, float *avg) {\n    *sum = a + b;\n    *avg = *sum / 2.0;\n}\n// Called in main as:\nfncalculate(num1, num2, &total, &average);',
          tip: {
            en: 'MTE 2014/2015 & 2015/2016 exam rule: Whenever a function must compute BOTH sum and average (2 outputs), use `void` + pointer parameters (`*sum`, `*avg`) and pass `&total, &average` in `main()`!',
            ms: 'Peraturan MTE 2014/2015 & 2015/2016: Bila fungsi perlu kira DUA output (cth jumlah & purata), guna `void` + parameter pointer (`*sum`, `*avg`) dan hantar `&total, &average` dalam `main()`!',
          },
        },
        questions: [
          qMcq(
            'emk_3_3_q1',
            'What is printed by this **Call by Value** code?\n`void addTen(int x) { x = x + 10; }`\n`int main(void) { int a = 5; addTen(a); printf("%d", a); }`',
            'Apakah output bagi kod **Call by Value** ini?\n`void addTen(int x) { x = x + 10; }`\n`int main(void) { int a = 5; addTen(a); printf("%d", a); }`',
            [
              { en: '`5` (original `a` is unchanged)', ms: '`5` (nilai asal `a` tidak berubah)' },
              { en: '`15`', ms: '`15`' },
              { en: '`10`', ms: '`10`' },
              { en: '`0`', ms: '`0`' },
            ],
            0,
            'Call by Value only passes a copy of `a` into `x`. Modifying `x` does not change `a` in `main()`.',
            'Call by Value hanya menghantar salinan `a` ke `x`. Mengubah `x` tidak mengubah `a` dalam `main()`.',
            { visualEngine: 'three3d', visualPreset: 'func_3d' }
          ),
          qMcq(
            'emk_3_3_q2',
            'What is printed by this **Call by Reference** code?\n`void addTen(int *x) { *x = *x + 10; }`\n`int main(void) { int a = 5; addTen(&a); printf("%d", a); }`',
            'Apakah output bagi kod **Call by Reference** ini?\n`void addTen(int *x) { *x = *x + 10; }`\n`int main(void) { int a = 5; addTen(&a); printf("%d", a); }`',
            [
              { en: '`15` (original `a` is updated via pointer `*x`)', ms: '`15` (nilai asal `a` dikemaskini melalui pointer `*x`)' },
              { en: '`5`', ms: '`5`' },
              { en: 'Memory address of `a`', ms: 'Alamat memori `a`' },
              { en: 'Compiler error', ms: 'Ralat pengkompil' },
            ],
            0,
            '`&a` passes the address of `a` into `int *x`, and `*x = *x + 10` writes `15` directly into `a`!',
            '`&a` menghantar alamat `a` ke `int *x`, dan `*x = *x + 10` menulis `15` terus ke dalam `a`!',
            { visualEngine: 'three3d', visualPreset: 'func_3d' }
          ),
          qMcq(
            'emk_3_3_q3',
            '[MTE 2015/2016] `fncalculate` receives two `int` inputs and sends back BOTH `sum` and `avg` via Call by Reference. Which prototype is correct?',
            '[MTE 2015/2016] `fncalculate` menerima dua input `int` dan memulangkan KEDUA-DUA `sum` dan `avg` melalui Call by Reference. Prototaip manakah yang betul?',
            [
              { en: '`void fncalculate(int a, int b, int *sum, float *avg);`', ms: '`void fncalculate(int a, int b, int *sum, float *avg);`' },
              { en: '`int, float fncalculate(int a, int b);`', ms: '`int, float fncalculate(int a, int b);`' },
              { en: '`void fncalculate(int a, int b, int sum, float avg);`', ms: '`void fncalculate(int a, int b, int sum, float avg);`' },
              { en: '`void fncalculate(int &a, int &b, int &sum, float &avg);`', ms: '`void fncalculate(int &a, int &b, int &sum, float &avg);`' },
            ],
            0,
            'Input-only parameters are passed by value (`int a, int b`), while output parameters use pointers (`int *sum, float *avg`).',
            'Parameter input dihantar mengikut nilai (`int a, int b`), manakala parameter output menggunakan pointer (`int *sum, float *avg`).'
          ),
          qMcq(
            'emk_3_3_q4',
            '[MTE 2014/2015] Given prototype `void fninput(int *n1, int *n2);`, how should `main()` call it with `int x, y;`?',
            '[MTE 2014/2015] Diberi prototaip `void fninput(int *n1, int *n2);`, bagaimanakah `main()` patut memanggilnya dengan `int x, y;`?',
            [
              { en: '`fninput(&x, &y);`', ms: '`fninput(&x, &y);`' },
              { en: '`fninput(*x, *y);`', ms: '`fninput(*x, *y);`' },
              { en: '`fninput(x, y);`', ms: '`fninput(x, y);`' },
              { en: '`fninput(int *x, int *y);`', ms: '`fninput(int *x, int *y);`' },
            ],
            0,
            'Because `fninput` expects `int *` pointers, `main()` must pass the addresses of `x` and `y` using `&x, &y`.',
            'Kerana `fninput` menjangkakan pointer `int *`, `main()` mesti menghantar alamat `x` dan `y` menggunakan `&x, &y`.'
          ),
          qMcq(
            'emk_3_3_q5',
            'Inside `void fninput(int *n1)`, which `scanf` call correctly stores user input into the variable pointed to by `n1`?',
            'Di dalam `void fninput(int *n1)`, panggilan `scanf` manakah yang betul untuk menyimpan input pengguna ke dalam pemboleh ubah yang ditunjuk oleh `n1`?',
            [
              { en: '`scanf("%d", n1);` (because `n1` already holds the address!)', ms: '`scanf("%d", n1);` (kerana `n1` sudah pun menyimpan alamat!)' },
              { en: '`scanf("%d", &n1);`', ms: '`scanf("%d", &n1);`' },
              { en: '`scanf("%d", *n1);`', ms: '`scanf("%d", *n1);`' },
              { en: '`scanf("%p", *n1);`', ms: '`scanf("%p", *n1);`' },
            ],
            0,
            'Since `n1` is already a pointer holding the address of the target `int`, pass `n1` directly to `scanf` without `&`.',
            'Kerana `n1` sudah pun merupakan pointer yang menyimpan alamat `int` sasaran, hantar `n1` terus kepada `scanf` tanpa `&`.'
          ),
        ],
      },
    ],
  },
  {
    id: 'emk_ch4',
    title: { en: 'Ch 4: Pointers', ms: 'Bab 4: Penunjuk (Pointers)' },
    summary: {
      en: 'Pointer declaration & initialization, & vs *, Call by Reference, const qualifier, pointer arithmetic, pointer-array equivalence, and UniMAP Final Exam traces.',
      ms: 'Pengisytiharan & permulaan pointer, & vs *, Call by Reference, kelayakan const, aritmetik pointer, kesetaraan pointer-tatasusunan, dan jejak Peperiksaan Akhir UniMAP.',
    },
    cheatsheet: [
      {
        type: 'formula',
        title: { en: 'Core Pointer Operators', ms: 'Operator Teras Pointer' },
        content: {
          en: '`int y = 5; int *yPtr = &y;`\n`&y` = address of `y` | `yPtr` = address of `y` | `*yPtr` = value of `y` (`5`) | `&*yPtr == *&yPtr == yPtr`',
          ms: '`int y = 5; int *yPtr = &y;`\n`&y` = alamat `y` | `yPtr` = alamat `y` | `*yPtr` = nilai `y` (`5`) | `&*yPtr == *&yPtr == yPtr`',
        },
      },
      {
        type: 'formula',
        title: { en: 'Pointer Arithmetic & Arrays', ms: 'Aritmetik Pointer & Tatasusunan' },
        content: {
          en: 'If `int *vPtr` is at `3000` (4-byte `int`), `vPtr += 2` moves to **`3000 + 2 * 4 = 3008`**!\nFor array `b` with `bPtr = b`: **`b[i] == *(b + i) == bPtr[i] == *(bPtr + i)`**.',
          ms: 'Jika `int *vPtr` pada `3000` (`int` 4-bait), `vPtr += 2` bergerak ke **`3000 + 2 * 4 = 3008`**!\nBagi tatasusunan `b` dengan `bPtr = b`: **`b[i] == *(b + i) == bPtr[i] == *(bPtr + i)`**.',
        },
      },
      {
        type: 'keypoint',
        title: { en: 'const Qualifier (Read Right-to-Left)', ms: 'Kelayakan const (Baca Kanan-ke-Kiri)' },
        content: {
          en: '`const int *p`: pointer to **constant data** (cannot change `*p`, can move `p`).\n`int *const p`: **constant pointer** to non-constant data (can change `*p`, cannot move `p`).\n`const int *const p`: BOTH pointer and data are constant!',
          ms: '`const int *p`: pointer kepada **data malar** (tak boleh ubah `*p`, boleh alih `p`).\n`int *const p`: **pointer malar** kepada data boleh ubah (boleh ubah `*p`, tak boleh alih `p`).\n`const int *const p`: KEDUA-DUA pointer dan data adalah malar!',
        },
      },
    ],
    microTopics: [
      {
        id: 'emk_4_1',
        code: '4.1',
        title: { en: 'Pointer Basics, & and * Operators', ms: 'Asas Pointer, Operator & dan *' },
        visualEngine: 'three3d',
        visualPreset: 'pointer_3d',
        teachCard: {
          en: 'A **pointer** is a variable whose value is the **memory address** of another variable (indirect reference).\nAlways initialize unused pointers to `NULL` (or `0`).\n- `&` (Address operator): gets the memory address of a variable.\n- `*` (Indirection / Dereference operator): accesses the VALUE stored at that address.\n- `&` and `*` are inverses: `&*yPtr == *&yPtr == yPtr`.',
          ms: '**Pointer** ialah pemboleh ubah yang nilainya ialah **alamat memori** bagi pemboleh ubah lain (rujukan tidak langsung).\nSentiasa mulakan pointer yang belum digunakan dengan `NULL` (atau `0`).\n- `&` (Operator Alamat): mendapatkan alamat memori pemboleh ubah.\n- `*` (Operator Nyahrujuk / Indirection): mengakses NILAI yang disimpan di alamat tersebut.\n- `&` dan `*` saling berlawanan: `&*yPtr == *&yPtr == yPtr`.',
          code: 'int y = 5;\nint *yPtr = NULL; // Safe initialization\nyPtr = &y;        // yPtr stores address of y\nprintf("%d", *yPtr); // Prints 5 (dereferencing)',
          tip: {
            en: 'Exam tip: In `int *p1, p2;`, ONLY `p1` is a pointer! `p2` is a regular `int`. You must write `int *p1, *p2;` for two pointers.',
            ms: 'Tip peperiksaan: Dalam `int *p1, p2;`, HANYA `p1` ialah pointer! `p2` ialah `int` biasa. Anda mesti tulis `int *p1, *p2;` untuk dua pointer.',
          },
        },
        questions: [
          qMcq(
            'emk_4_1_q1',
            'What does a pointer variable directly store in memory?',
            'Apakah yang disimpan secara langsung oleh pemboleh ubah pointer dalam memori?',
            [
              { en: 'The memory address of another variable', ms: 'Alamat memori bagi pemboleh ubah lain' },
              { en: 'A copy of an entire array', ms: 'Salinan keseluruhan tatasusunan' },
              { en: 'Only floating-point decimal numbers', ms: 'Hanya nombor perpuluhan terapung' },
              { en: 'The name of the C source file', ms: 'Nama fail sumber C' },
            ],
            0,
            'A pointer holds a memory address, allowing indirect access to the variable stored at that address.',
            'Pointer menyimpan alamat memori, membolehkan capaian tidak langsung kepada pemboleh ubah di alamat tersebut.',
            { visualEngine: 'three3d', visualPreset: 'pointer_3d' }
          ),
          qMcq(
            'emk_4_1_q2',
            'Given `int y = 5; int *yPtr = &y;`, what does `*yPtr` evaluate to?',
            'Diberi `int y = 5; int *yPtr = &y;`, apakah nilai bagi `*yPtr`?',
            [
              { en: '`5` (the value of `y`)', ms: '`5` (nilai bagi `y`)' },
              { en: 'The memory address of `y`', ms: 'Alamat memori bagi `y`' },
              { en: 'The memory address of `yPtr`', ms: 'Alamat memori bagi `yPtr`' },
              { en: '`NULL`', ms: '`NULL`' },
            ],
            0,
            'The `*` indirection operator dereferences `yPtr` to fetch the value stored at `y`, which is `5`.',
            'Operator nyahrujuk `*` mengambil nilai yang disimpan di alamat yang ditunjuk oleh `yPtr`, iaitu `5`.'
          ),
          qMcq(
            'emk_4_1_q3',
            'Which statement declares TWO `int` pointers `p1` and `p2` correctly?',
            'Pernyataan manakah yang mengisytiharkan DUA pointer `int` iaitu `p1` dan `p2` dengan betul?',
            [
              { en: '`int *p1, *p2;`', ms: '`int *p1, *p2;`' },
              { en: '`int *p1, p2;`', ms: '`int *p1, p2;`' },
              { en: '`int &p1, &p2;`', ms: '`int &p1, &p2;`' },
              { en: '`pointer int p1, p2;`', ms: '`pointer int p1, p2;`' },
            ],
            0,
            'The `*` binds only to the immediately following variable name, so each pointer needs its own `*`.',
            'Tanda `*` hanya terikat pada nama pemboleh ubah tepat selepasnya, jadi setiap pointer perlukan `*` sendiri.'
          ),
          qMcq(
            'emk_4_1_q4',
            'Given `int a = 7; int *aPtr = &a;`, what is the relationship between `&*aPtr` and `*&aPtr`?',
            'Diberi `int a = 7; int *aPtr = &a;`, apakah hubungan antara `&*aPtr` dan `*&aPtr`?',
            [
              { en: 'They are equal, and both equal `aPtr` (the address of `a`).', ms: 'Kedua-duanya sama, dan kedua-duanya bersamaan dengan `aPtr` (alamat `a`).' },
              { en: '`&*aPtr` equals `7` while `*&aPtr` equals `NULL`.', ms: '`&*aPtr` sama dengan `7` manakala `*&aPtr` sama dengan `NULL`.' },
              { en: 'Both cause a syntax error in C.', ms: 'Kedua-duanya menyebabkan ralat sintaks dalam C.' },
              { en: 'Both equal the value `7`.', ms: 'Kedua-duanya bersamaan dengan nilai `7`.' },
            ],
            0,
            '`&` and `*` are inverse operators, so `&*aPtr` and `*&aPtr` cancel out and both produce `aPtr` (the address of `a`).',
            '`&` dan `*` ialah operator songsang, maka `&*aPtr` dan `*&aPtr` saling membatalkan dan kedua-duanya memberi `aPtr`.'
          ),
          qMcq(
            'emk_4_1_q5',
            'To what safe value should a newly declared pointer be initialized if it does not yet point to any variable?',
            'Apakah nilai selamat untuk memulakan pointer yang baru diisytiharkan jika ia belum menunjuk ke mana-mana pemboleh ubah?',
            [
              { en: '`NULL` (or `0`)', ms: '`NULL` (atau `0`)' },
              { en: '`-1`', ms: '`-1`' },
              { en: '`1000`', ms: '`1000`' },
              { en: 'Leave it uninitialized', ms: 'Biarkan tanpa nilai awal' },
            ],
            0,
            'Initializing pointers to `NULL` (or `0`) prevents dangling/wild pointer bugs.',
            'Memulakan pointer kepada `NULL` (atau `0`) mengelakkan ralat pointer liar (wild pointer).'
          ),
        ],
      },
      {
        id: 'emk_4_2',
        code: '4.2',
        title: { en: 'Pointers in Functions & const Qualifier', ms: 'Pointer dalam Fungsi & Kelayakan const' },
        visualEngine: 'three3d',
        visualPreset: 'pointer_3d',
        teachCard: {
          en: '**`cubeByReference(&number)`** passes `&number` to `void cubeByReference(int *nPtr)` where `*nPtr = *nPtr * *nPtr * *nPtr;` updates `number` directly!\n**`const` Qualifier** enforces the Principle of Least Privilege:\n- `const int *p`: data is constant (`*p = 5` ERROR), pointer can move.\n- `int *const p`: pointer is constant (`p = &y` ERROR), data can change.\n- `const int *const p`: neither pointer nor data can change.',
          ms: '**`cubeByReference(&number)`** menghantar `&number` ke `void cubeByReference(int *nPtr)` di mana `*nPtr = *nPtr * *nPtr * *nPtr;` mengemaskini `number` secara langsung!\n**Kelayakan `const`**:\n- `const int *p`: data malar (`*p = 5` RALAT), pointer boleh dialih.\n- `int *const p`: pointer malar (`p = &y` RALAT), data boleh diubah.\n- `const int *const p`: kedua-dua pointer dan data tidak boleh diubah.',
          code: 'void cubeByReference(int *nPtr) {\n    *nPtr = (*nPtr) * (*nPtr) * (*nPtr);\n}\n// In main: int num = 5; cubeByReference(&num); // num is now 125',
          tip: {
            en: 'Exam trick: Read `const` declarations from RIGHT to LEFT! `int *const ptr` = "ptr is a constant pointer to an int".',
            ms: 'Trik peperiksaan: Baca pengisytiharan `const` dari KANAN ke KIRI! `int *const ptr` = "ptr ialah pointer malar kepada int".',
          },
        },
        questions: [
          qMcq(
            'emk_4_2_q1',
            'Given `int num = 3;` and `void cubeByReference(int *nPtr) { *nPtr = (*nPtr) * (*nPtr) * (*nPtr); }`, what is `num` after `cubeByReference(&num);`?',
            'Diberi `int num = 3;` dan `void cubeByReference(int *nPtr) { *nPtr = (*nPtr) * (*nPtr) * (*nPtr); }`, apakah nilai `num` selepas `cubeByReference(&num);`?',
            [
              { en: '`27`', ms: '`27`' },
              { en: '`3`', ms: '`3`' },
              { en: '`9`', ms: '`9`' },
              { en: 'Compiler error', ms: 'Ralat pengkompil' },
            ],
            0,
            '`cubeByReference` modifies `num` directly via `*nPtr`, computing `3 * 3 * 3 = 27`.',
            '`cubeByReference` mengubah `num` secara terus melalui `*nPtr`, menghasilkan `3 * 3 * 3 = 27`.',
            { visualEngine: 'three3d', visualPreset: 'func_3d' }
          ),
          qMcq(
            'emk_4_2_q2',
            'Given `const int *ptr = &x;`, which operation will cause a **compilation error**?',
            'Diberi `const int *ptr = &x;`, operasi manakah yang akan menyebabkan **ralat kompilasi**?',
            [
              { en: '`*ptr = 20;` (trying to modify constant data)', ms: '`*ptr = 20;` (cuba mengubah data malar)' },
              { en: '`ptr = &y;` (pointing to another variable)', ms: '`ptr = &y;` (menunjuk ke pemboleh ubah lain)' },
              { en: '`printf("%d", *ptr);` (reading the value)', ms: '`printf("%d", *ptr);` (membaca nilai)' },
              { en: '`ptr++;` (advancing the pointer)', ms: '`ptr++;` (menggerakkan pointer)' },
            ],
            0,
            '`const int *ptr` is a non-constant pointer to CONSTANT data, so `*ptr` is read-only.',
            '`const int *ptr` ialah pointer boleh ubah kepada data MALAR, jadi `*ptr` hanya boleh dibaca.'
          ),
          qMcq(
            'emk_4_2_q3',
            'Given `int *const ptr = &x;`, which statement is TRUE?',
            'Diberi `int *const ptr = &x;`, pernyataan manakah yang BENAR?',
            [
              { en: '`*ptr = 99;` is allowed, but `ptr = &y;` is a compilation error.', ms: '`*ptr = 99;` dibenarkan, tetapi `ptr = &y;` ialah ralat kompilasi.' },
              { en: '`ptr = &y;` is allowed, but `*ptr = 99;` is a compilation error.', ms: '`ptr = &y;` dibenarkan, tetapi `*ptr = 99;` ialah ralat kompilasi.' },
              { en: 'Both `*ptr = 99;` and `ptr = &y;` are allowed.', ms: 'Kedua-dua `*ptr = 99;` dan `ptr = &y;` dibenarkan.' },
              { en: 'Neither `*ptr = 99;` nor `ptr = &y;` is allowed.', ms: 'Tiada satu pun antara `*ptr = 99;` atau `ptr = &y;` dibenarkan.' },
            ],
            0,
            'Reading right-to-left: `ptr` is a CONSTANT pointer to a non-constant `int`, so it always points to `x`, but `x` can be changed via `*ptr`.',
            'Baca kanan-ke-kiri: `ptr` ialah pointer MALAR kepada `int` biasa, jadi ia kekal menunjuk kepada `x`, tetapi nilai `x` boleh diubah.'
          ),
          qMcq(
            'emk_4_2_q4',
            'Which declaration gives the **least privilege** (neither the pointer address nor the pointed data can be modified)?',
            'Pengisytiharan manakah yang memberi **keistimewaan paling minimum** (alamat pointer dan data kedua-duanya tidak boleh diubah)?',
            [
              { en: '`const int *const ptr = &x;`', ms: '`const int *const ptr = &x;`' },
              { en: '`int *ptr = &x;`', ms: '`int *ptr = &x;`' },
              { en: '`const int *ptr = &x;`', ms: '`const int *ptr = &x;`' },
              { en: '`int *const ptr = &x;`', ms: '`int *const ptr = &x;`' },
            ],
            0,
            '`const int *const ptr` makes both the pointer itself and the integer it points to read-only.',
            '`const int *const ptr` menjadikan kedua-dua pointer dan data integer bersifat baca-sahaja.'
          ),
          qMcq(
            'emk_4_2_q5',
            'Why is `const char *sPtr` often used in function parameters like `void printCharacters(const char *sPtr)`?',
            'Mengapakah `const char *sPtr` sering digunakan dalam parameter fungsi seperti `void printCharacters(const char *sPtr)`?',
            [
              { en: 'To prevent the function from accidentally modifying the original string', ms: 'Untuk menghalang fungsi daripada secara tidak sengaja mengubah rentetan asal' },
              { en: 'To make the string execute twice as fast', ms: 'Untuk menjadikan rentetan berjalan dua kali ganda lebih pantas' },
              { en: 'Because `char` pointers cannot be passed without `const`', ms: 'Kerana pointer `char` tidak boleh dihantar tanpa `const`' },
              { en: 'To delete the string after printing', ms: 'Untuk memadam rentetan selepas dicetak' },
            ],
            0,
            'Using `const` enforces the Principle of Least Privilege so a read-only function cannot corrupt caller data.',
            'Penggunaan `const` menguatkuasakan Prinsip Keistimewaan Minimum supaya fungsi bacaan tidak merosakkan data asal.'
          ),
        ],
      },
      {
        id: 'emk_4_3',
        code: '4.3',
        title: { en: 'Pointer Arithmetic, Arrays & Final Exam Traces', ms: 'Aritmetik Pointer, Tatasusunan & Jejak Peperiksaan Akhir' },
        visualEngine: 'three3d',
        visualPreset: 'pointer_3d',
        teachCard: {
          en: '**Pointer Arithmetic**: Adding `n` to a pointer adds `n * sizeof(type)` bytes! Example: if `int *vPtr` is at `3000` (4-byte `int`), `vPtr += 2` moves to **`3008`** (`3000 + 2*4`).\n**Pointer & Array Equivalence**: An array name `b` is a constant pointer to `&b[0]`. So `bPtr = b;` means:\n`b[3] == *(b + 3) == bPtr[3] == *(bPtr + 3)`.\n**Array of Pointers**: `const char *suit[4] = {"Hearts", "Diamonds", "Clubs", "Spades"};`.',
          ms: '**Aritmetik Pointer**: Menambah `n` kepada pointer menambah `n * sizeof(jenis)` bait! Contoh: jika `int *vPtr` di `3000` (`int` 4-bait), `vPtr += 2` bergerak ke **`3008`** (`3000 + 2*4`).\n**Kesetaraan Pointer & Tatasusunan**: Nama tatasusunan `b` ialah pointer kepada `&b[0]`. Jadi dengan `bPtr = b;`:\n`b[3] == *(b + 3) == bPtr[3] == *(bPtr + 3)`.\n**Tatasusunan Pointer**: `const char *suit[4] = {"Hearts", "Diamonds", "Clubs", "Spades"};`.',
          code: '// UniMAP Final Exam 2014/2015:\nfloat balance[5] = {1000.0, 2.0, 3.4, 17.0, 50.0};\nfloat *p = balance;\n// *(p + 2) == 3.4   (value at index 2)\n// (p + 2)  == address of balance[2]',
          tip: {
            en: 'UniMAP Final Exam 2017/2018 & 2014/2015 tested pointer tracing! Carefully distinguish `*(p + i)` (VALUE) from `(p + i)` (ADDRESS) and watch `*point1` vs `*point2`!',
            ms: 'Peperiksaan Akhir UniMAP 2017/2018 & 2014/2015 menguji jejak pointer! Bezakan betul-betul antara `*(p + i)` (NILAI) dengan `(p + i)` (ALAMAT)!',
          },
        },
        questions: [
          qMcq(
            'emk_4_3_q1',
            'Suppose `int v[5];` starts at memory address `3000`, each `int` takes `4` bytes, and `int *vPtr = v;`. What address does `vPtr` hold after `vPtr += 2;`?',
            'Andaikan `int v[5];` bermula pada alamat memori `3000`, setiap `int` bersaiz `4` bait, dan `int *vPtr = v;`. Apakah alamat yang dipegang `vPtr` selepas `vPtr += 2;`?',
            [
              { en: '`3008` (`3000 + 2 * 4`)', ms: '`3008` (`3000 + 2 * 4`)' },
              { en: '`3002` (`3000 + 2`)', ms: '`3002` (`3000 + 2`)' },
              { en: '`3004` (`3000 + 4`)', ms: '`3004` (`3000 + 4`)' },
              { en: '`3016` (`3000 + 4 * 4`)', ms: '`3016` (`3000 + 4 * 4`)' },
            ],
            0,
            'Pointer arithmetic scales by `sizeof(int)` (4 bytes): `3000 + 2 * 4 = 3008` (the address of `v[2]`).',
            'Aritmetik pointer diskalakan mengikut `sizeof(int)` (4 bait): `3000 + 2 * 4 = 3008` (alamat bagi `v[2]`).',
            { visualEngine: 'three3d', visualPreset: 'pointer_3d' }
          ),
          qMcq(
            'emk_4_3_q2',
            'Given `int b[5] = {10, 20, 30, 40, 50}; int *bPtr = b;`, which expression is NOT equal to `40`?',
            'Diberi `int b[5] = {10, 20, 30, 40, 50}; int *bPtr = b;`, ungkapan manakah yang TIDAK bersamaan dengan `40`?',
            [
              { en: '`*bPtr + 3` (this equals `10 + 3 = 13`!)', ms: '`*bPtr + 3` (ini bersamaan `10 + 3 = 13`!)' },
              { en: '`*(bPtr + 3)`', ms: '`*(bPtr + 3)`' },
              { en: '`bPtr[3]`', ms: '`bPtr[3]`' },
              { en: '`*(b + 3)`', ms: '`*(b + 3)`' },
            ],
            0,
            'Because `*` has higher precedence than `+`, `*bPtr + 3` dereferences `b[0]` (10) first and adds 3 = `13`. Always use parentheses `*(bPtr + 3)`!',
            'Kerana `*` lebih utama daripada `+`, `*bPtr + 3` mengambil `b[0]` (10) dahulu lalu tambah 3 = `13`. Sentiasa guna kurungan `*(bPtr + 3)`!'
          ),
          qMcq(
            'emk_4_3_q3',
            '[Final Exam 2014/2015] Given `float balance[5] = {1000.0, 2.0, 3.4, 17.0, 50.0}; float *p = balance;`, what does `printf("%.1f", *(p + 3));` output?',
            '[Peperiksaan Akhir 2014/2015] Diberi `float balance[5] = {1000.0, 2.0, 3.4, 17.0, 50.0}; float *p = balance;`, apakah output `printf("%.1f", *(p + 3));`?',
            [
              { en: '`17.0`', ms: '`17.0`' },
              { en: '`3.4`', ms: '`3.4`' },
              { en: '`50.0`', ms: '`50.0`' },
              { en: 'Memory address of `balance[3]`', ms: 'Alamat memori `balance[3]`' },
            ],
            0,
            '`*(p + 3)` accesses `balance[3]` (0-indexed: 0->1000.0, 1->2.0, 2->3.4, 3->17.0).',
            '`*(p + 3)` mengakses `balance[3]` (indeks mula dari 0: 0->1000.0, 1->2.0, 2->3.4, 3->17.0).'
          ),
          qMcq(
            'emk_4_3_q4',
            '[Final Exam 2017/2018] Trace the output of:\n`int a = 5, b = 10, total;`\n`int *point1 = &a, *point2 = &b;`\n`*point1 = *point1 + 3;`\n`total = *point1 + *point2;`\n`printf("%d %d", a, total);`',
            '[Peperiksaan Akhir 2017/2018] Jejak output bagi:\n`int a = 5, b = 10, total;`\n`int *point1 = &a, *point2 = &b;`\n`*point1 = *point1 + 3;`\n`total = *point1 + *point2;`\n`printf("%d %d", a, total);`',
            [
              { en: '`8 18`', ms: '`8 18`' },
              { en: '`5 18`', ms: '`5 18`' },
              { en: '`8 15`', ms: '`8 15`' },
              { en: '`5 15`', ms: '`5 15`' },
            ],
            0,
            '`*point1` modifies `a` from 5 to `8`. Then `total = 8 + 10 = 18`. So `a` is `8` and `total` is `18`.',
            '`*point1` mengubah `a` daripada 5 kepada `8`. Kemudian `total = 8 + 10 = 18`. Jadi `a` ialah `8` dan `total` ialah `18`.'
          ),
          qMcq(
            'emk_4_3_q5',
            'If `int *vPtr` points to `v[0]` (address `3000`) and `int *vPtr2` points to `v[2]` (address `3008`), what is the value of `vPtr2 - vPtr`?',
            'Jika `int *vPtr` menunjuk ke `v[0]` (alamat `3000`) dan `int *vPtr2` menunjuk ke `v[2]` (alamat `3008`), apakah nilai `vPtr2 - vPtr`?',
            [
              { en: '`2` (number of array elements between them)', ms: '`2` (bilangan elemen tatasusunan antara keduanya)' },
              { en: '`8` (difference in raw bytes)', ms: '`8` (beza dalam bait mentah)' },
              { en: '`3008`', ms: '`3008`' },
              { en: 'Compiler error (pointers cannot be subtracted)', ms: 'Ralat pengkompil (pointer tidak boleh ditolak)' },
            ],
            0,
            'Subtracting two pointers into the same array returns the number of elements between them: `(3008 - 3000) / 4 = 2`.',
            'Menolak dua pointer dalam tatasusunan yang sama memulangkan bilangan elemen di antaranya: `(3008 - 3000) / 4 = 2`.'
          ),
        ],
      },
    ],
  },
];

// Build full chapter objects with backward-compatible quizzes, subtopics & noteBlocks
const BUILT_CHAPTERS = RAW_CHAPTERS.map((ch) => {
  const allChQuestions = ch.microTopics.flatMap((mt) => mt.questions);
  return {
    id: ch.id,
    title: ch.title,
    summary: ch.summary,
    subtopics: ch.microTopics.map((mt) => ({
      en: `${mt.code} ${mt.title.en}`,
      ms: `${mt.code} ${mt.title.ms}`,
    })),
    microTopics: ch.microTopics,
    cheatsheet: ch.cheatsheet,
    lessonBlocks: ch.microTopics.flatMap((mt) => [
      {
        type: 'heading',
        title: `${mt.code} ${mt.title.en} / ${mt.title.ms}`,
      },
      {
        type: 'callout',
        title: `${mt.code} Core Concept`,
        content: mt.teachCard.en,
      },
      {
        type: 'code',
        title: `${mt.code} C Code Pattern`,
        content: mt.teachCard.code,
      },
    ]),
    quizzes: ch.microTopics.map((mt) => ({
      id: `${mt.id}_quiz`,
      title: {
        en: `${mt.code} ${mt.title.en}`,
        ms: `${mt.code} ${mt.title.ms}`,
      },
      questions: mt.questions,
    })),
    chapterTest: {
      id: `${ch.id}_exam`,
      title: {
        en: `${ch.title.en} - Full Chapter Test`,
        ms: `${ch.title.ms} - Ujian Penuh Bab`,
      },
      questions: allChQuestions,
    },
  };
});

export const EMK11003_COURSE = {
  id: 'emk11003_c_programming',
  courseCode: 'EMK11003',
  code: 'EMK11003',
  title: {
    en: 'EMK11003 Computer Programming (C)',
    ms: 'EMK11003 Pengaturcaraan Komputer (C)',
  },
  description: {
    en: 'Complete C Programming exam prep: 4 chapters, 14 micro-topics, 60 questions with Teach-First cards, automatic review mixing, and 3D C memory/CPU models.',
    ms: 'Persediaan lengkap peperiksaan C Programming: 4 bab, 14 subtopik kecil, 60 soalan dengan kad nota dahulu, ulangkaji bercampur automatik, dan model 3D CPU/memori C.',
  },
  category: 'Computer Science & Engineering',
  educationLevel: 'Undergraduate (UniMAP)',
  semester: 'Sem 1',
  academicYear: '2026',
  author: 'CloudeX Official',
  status: 'published',
  isBuiltIn: true,
  chapters: BUILT_CHAPTERS,
};

export const EMK11003_SUMMARY = {
  id: EMK11003_COURSE.id,
  courseCode: EMK11003_COURSE.courseCode,
  code: EMK11003_COURSE.code,
  title: EMK11003_COURSE.title,
  description: EMK11003_COURSE.description,
  category: EMK11003_COURSE.category,
  educationLevel: EMK11003_COURSE.educationLevel,
  semester: EMK11003_COURSE.semester,
  academicYear: EMK11003_COURSE.academicYear,
  author: EMK11003_COURSE.author,
  status: 'published',
  chapterCount: BUILT_CHAPTERS.length,
  questionCount: BUILT_CHAPTERS.reduce(
    (sum, ch) => sum + ch.microTopics.reduce((s, mt) => s + mt.questions.length, 0),
    0
  ),
  updatedAt: '2026-11-23T14:55:00.000Z',
};
