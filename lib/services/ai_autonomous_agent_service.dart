import 'dart:convert';
import 'package:shared_preferences/shared_preferences.dart';
import '../task/services/task_store.dart';
import 'ai_device_control_service.dart';
import 'ai_mcp_client_service.dart';
import 'ai_tool_ecosystem_service.dart';
import 'ai_web_search_service.dart';
import 'cloud_state.dart';
import 'cloudex_ai_app_agent.dart';
import 'learn_service.dart';

class AiAutomationWorkflow {
  final String id;
  final String title;
  final String description;
  final String prompt;
  final bool enabled;
  final DateTime? lastRunAt;

  const AiAutomationWorkflow({
    required this.id,
    required this.title,
    required this.description,
    required this.prompt,
    this.enabled = true,
    this.lastRunAt,
  });

  AiAutomationWorkflow copyWith({bool? enabled, DateTime? lastRunAt}) =>
      AiAutomationWorkflow(
        id: id,
        title: title,
        description: description,
        prompt: prompt,
        enabled: enabled ?? this.enabled,
        lastRunAt: lastRunAt ?? this.lastRunAt,
      );

  Map<String, dynamic> toJson() => {
        'id': id,
        'title': title,
        'description': description,
        'prompt': prompt,
        'enabled': enabled,
        if (lastRunAt != null) 'lastRunAt': lastRunAt!.toIso8601String(),
      };

  factory AiAutomationWorkflow.fromJson(Map<String, dynamic> j) =>
      AiAutomationWorkflow(
        id: (j['id'] ?? '').toString(),
        title: (j['title'] ?? '').toString(),
        description: (j['description'] ?? '').toString(),
        prompt: (j['prompt'] ?? '').toString(),
        enabled: j['enabled'] != false,
        lastRunAt: j['lastRunAt'] != null
            ? DateTime.tryParse(j['lastRunAt'].toString())
            : null,
      );
}

class AiAgentStepLog {
  final String title;
  final bool success;
  final String detail;

  const AiAgentStepLog({
    required this.title,
    required this.success,
    required this.detail,
  });
}

class AiAutonomousPlanResult {
  final List<AiAgentStepLog> steps;
  final String aggregatedContext;
  final List<AiRichMediaCard> mediaCards;
  final List<AiWebSource> webSources;

  const AiAutonomousPlanResult({
    required this.steps,
    required this.aggregatedContext,
    this.mediaCards = const [],
    this.webSources = const [],
  });
}

/// Autonomous Multi-Step AI Agent, Automation Workflows, Proactive Morning
/// Briefing, and Personal Cloud Storage RAG Knowledge Base.
class AiAutonomousAgentService {
  AiAutonomousAgentService._();
  static final AiAutonomousAgentService instance = AiAutonomousAgentService._();

  static const String _prefsKey = 'cloudex_ai_automations_rag_v1';

  bool _loaded = false;
  final List<AiAutomationWorkflow> _workflows = [];
  final Set<String> _pinnedRagFileIds = {};

  List<AiAutomationWorkflow> get workflows => List.unmodifiable(_workflows);
  Set<String> get pinnedRagFileIds => Set.unmodifiable(_pinnedRagFileIds);

  Future<void> ensureLoaded() async {
    if (_loaded) return;
    _loaded = true;
    try {
      final prefs = await SharedPreferences.getInstance();
      final raw = prefs.getString(_prefsKey);
      if (raw != null && raw.isNotEmpty) {
        final decoded = jsonDecode(raw);
        if (decoded is Map) {
          final w = decoded['workflows'];
          if (w is List) {
            _workflows
              ..clear()
              ..addAll(
                w
                    .whereType<Map>()
                    .map((m) => AiAutomationWorkflow.fromJson(Map<String, dynamic>.from(m)))
                    .where((e) => e.title.isNotEmpty),
              );
          }
          final rag = decoded['pinnedRagFileIds'];
          if (rag is List) {
            _pinnedRagFileIds
              ..clear()
              ..addAll(rag.map((e) => e.toString()));
          }
        }
      }
      if (_workflows.isEmpty) _seedDefaultWorkflows();
    } catch (_) {
      if (_workflows.isEmpty) _seedDefaultWorkflows();
    }
  }

  void _seedDefaultWorkflows() {
    _workflows.addAll(const [
      AiAutomationWorkflow(
        id: 'auto_morning_briefing',
        title: 'Ringkasan Pagi Pintar',
        description: 'Semak Task tertunggak, streak Learn, bateri, lokasi & cuaca semasa.',
        prompt:
            'Berikan Ringkasan Pagi Pintar aku: semak semua Task aktif & tertunggak, streak CloudeX Learn, status bateri, lokasi aku sekarang dan cuaca terkini.',
      ),
      AiAutomationWorkflow(
        id: 'auto_focus_mode',
        title: 'Mod Fokus Kerja',
        description: 'Turunkan volume ke 20%, jeda muzik & susun 3 task paling penting.',
        prompt:
            'Jalankan Mod Fokus: set volume 20%, pause lagu, dan susun 3 task paling penting hari ini dengan jadual Pomodoro.',
      ),
      AiAutomationWorkflow(
        id: 'auto_night_routine',
        title: 'Rutin Malam Automatik',
        description: 'Set penggera 6:30 pagi, semak bateri & cadang persediaan esok.',
        prompt:
            'Jalankan Rutin Malam: set alarm 6:30 pagi, semak status bateri phone, dan ringkaskan tugasan untuk esok.',
      ),
      AiAutomationWorkflow(
        id: 'auto_nearby_plan',
        title: 'Cari Tempat Menarik Berdekatan',
        description: 'Baca GPS semasa, cari kafe/tempat makan terbaik & beri pin Google Maps.',
        prompt:
            'Semak lokasi aku sekarang dan cari 3 tempat makan atau kafe menarik berdekatan aku bersama pautan peta.',
      ),
    ]);
  }

  Future<void> _save() async {
    try {
      final prefs = await SharedPreferences.getInstance();
      await prefs.setString(
        _prefsKey,
        jsonEncode({
          'workflows': _workflows.map((w) => w.toJson()).toList(),
          'pinnedRagFileIds': _pinnedRagFileIds.toList(),
        }),
      );
    } catch (_) {}
  }

  Future<void> addWorkflow({
    required String title,
    required String description,
    required String prompt,
  }) async {
    await ensureLoaded();
    _workflows.insert(
      0,
      AiAutomationWorkflow(
        id: 'auto_${DateTime.now().microsecondsSinceEpoch}',
        title: title.trim(),
        description: description.trim().isEmpty ? prompt.trim() : description.trim(),
        prompt: prompt.trim(),
      ),
    );
    await _save();
  }

  Future<void> deleteWorkflow(String id) async {
    await ensureLoaded();
    _workflows.removeWhere((w) => w.id == id);
    await _save();
  }

  Future<void> markWorkflowRun(String id) async {
    await ensureLoaded();
    final idx = _workflows.indexWhere((w) => w.id == id);
    if (idx >= 0) {
      _workflows[idx] = _workflows[idx].copyWith(lastRunAt: DateTime.now());
      await _save();
    }
  }

  Future<void> togglePinnedRagFile(String fileId) async {
    await ensureLoaded();
    if (_pinnedRagFileIds.contains(fileId)) {
      _pinnedRagFileIds.remove(fileId);
    } else {
      _pinnedRagFileIds.add(fileId);
    }
    await _save();
  }

  /// Searches the user's pinned Personal Knowledge Base (public Cloud Storage
  /// files only — never Private Vault or Trash) for relevant context.
  String buildPersonalRagContext({
    required String userPrompt,
    required CloudState? cloudState,
    bool compact = false,
  }) {
    if (cloudState == null || _pinnedRagFileIds.isEmpty) return '';
    final lower = userPrompt.toLowerCase();
    final tokens = lower
        .replaceAll(RegExp(r'[^a-z0-9\s]'), ' ')
        .split(RegExp(r'\s+'))
        .where((w) => w.length >= 3)
        .toList();

    final pinned = cloudState.publicActiveFiles
        .where((f) => _pinnedRagFileIds.contains(f.id))
        .toList();
    if (pinned.isEmpty) return '';

    final buf = StringBuffer('Pangkalan Pengetahuan Peribadi (Personal RAG):\n');
    int added = 0;
    for (final f in pinned) {
      final textBlob = [
        f.filename,
        if ((f.aiSummary ?? '').isNotEmpty) f.aiSummary!,
        if ((f.aiDescription ?? '').isNotEmpty) f.aiDescription!,
        if ((f.extractedText ?? '').isNotEmpty) f.extractedText!,
      ].join(' ');
      final matches = tokens.isEmpty ||
          tokens.any((t) => textBlob.toLowerCase().contains(t));
      if (!matches) continue;
      final cap = compact ? 220 : 520;
      final snippet =
          textBlob.length > cap ? '${textBlob.substring(0, cap)}...' : textBlob;
      buf.writeln('- [${f.filename}]: $snippet');
      added++;
      if (added >= (compact ? 2 : 4)) break;
    }
    return added > 0 ? buf.toString().trim() : '';
  }

  /// Builds a crisp real-time Morning Briefing context from Task + Learn + Device.
  Future<String> buildProactiveBriefingContext() async {
    final buf = StringBuffer('Ringkasan Proaktif Harian CloudeX:\n');
    try {
      await CloudeXTaskStore.instance.ensureLoaded();
      final open = CloudeXTaskStore.instance.activeTasks
          .where((t) => !t.isCompleted)
          .toList();
      final now = DateTime.now();
      final overdue =
          open.where((t) => t.dueDate != null && t.dueDate!.isBefore(now)).length;
      buf.writeln(
        '- Task: ${open.length} aktif ($overdue tertunggak). Utama: ${open.take(3).map((t) => t.title).join(", ")}.',
      );
    } catch (_) {}
    try {
      final learn = LearnService.instance;
      buf.writeln(
        '- CloudeX Learn: ${learn.totalXp} XP, Streak ${learn.streakDays} hari.',
      );
    } catch (_) {}
    try {
      final status = await AiDeviceControlService.instance.getDeviceStatus();
      if (status.isNotEmpty) {
        buf.writeln(
          '- Telefon: Bateri ${status['batteryPercent']}% (${status['isCharging'] == true ? "dicas" : "bateri"}), Volume ${status['mediaVolumePercent']}%.',
        );
      }
    } catch (_) {}
    return buf.toString().trim();
  }

  /// Detects if [prompt] is a compound multi-step autonomous request and
  /// executes each step sequentially (Device -> Tool -> MCP -> App -> Web).
  Future<AiAutonomousPlanResult?> tryRunMultiStepAgent({
    required String prompt,
    required CloudState? cloudState,
    required void Function(String status) onStatus,
  }) async {
    final lower = prompt.toLowerCase();
    final isBriefing = RegExp(
      r'\b(ringkasan pagi|morning briefing|mod fokus|rutin malam|automasi|automation)\b',
    ).hasMatch(lower);

    // Count distinct actionable intents so normal sentences containing "dan"
    // (e.g. "apa itu X dan Y") NEVER false-trigger multi-step agent or GPS!
    int actionIntentCount = 0;
    final wantsDevice = RegExp(
      r'\b(volume|lampu suluh|flashlight|alarm|penggera|timer|pemasa|buka whatsapp|buka youtube|buka wifi|bateri|lokasi aku|lokasi saya|berdekatan aku)\b',
    ).hasMatch(lower);
    final wantsApp = RegExp(
      r'\b(buat task|tambah task|siapkan task|pause lagu|henti lagu|mainkan lagu|next lagu|susun .*task)\b',
    ).hasMatch(lower);
    final wantsWeb = RegExp(
      r'\b(cari di web|cari di internet|cuaca|berita|berdekatan aku|kafe terbaik|peta|google maps)\b',
    ).hasMatch(lower);
    final wantsTool = RegExp(
      r'\b(kira bmi|pinjaman|emi|password|uuid|sha256|base64|qr code|kod qr|pomodoro)\b',
    ).hasMatch(lower);

    if (wantsDevice) actionIntentCount++;
    if (wantsApp) actionIntentCount++;
    if (wantsWeb) actionIntentCount++;
    if (wantsTool) actionIntentCount++;

    if (!isBriefing && actionIntentCount < 2) return null;

    final steps = <AiAgentStepLog>[];
    final contextParts = <String>[];
    final mediaCards = <AiRichMediaCard>[];
    final webSources = <AiWebSource>[];

    // Step 1: Proactive Briefing data if requested
    if (isBriefing) {
      onStatus('Agent [1/4]: Mengumpul data Task, Learn & Telefon...');
      final brief = await buildProactiveBriefingContext();
      contextParts.add(brief);
      steps.add(const AiAgentStepLog(
        title: 'Kumpul Ringkasan Harian',
        success: true,
        detail: 'Task, Learn & Status Telefon',
      ));
    }

    // Step 2: Device Control & GPS Location (only when requested or briefing)
    if (wantsDevice || isBriefing) {
      onStatus('Agent [2/4]: Semak lokasi GPS & kawalan telefon...');
      final deviceOutcome =
          await AiDeviceControlService.instance.tryHandlePrompt(prompt);
      if (deviceOutcome != null) {
        contextParts.add(deviceOutcome.contextForAi);
        mediaCards.addAll(deviceOutcome.mediaCards);
        steps.add(AiAgentStepLog(
          title: 'Kawalan Telefon / GPS',
          success: true,
          detail: deviceOutcome.actionSummary,
        ));
      }
    }

    // Step 3: 120+ Tool Ecosystem & MCP Server Call
    if (wantsTool || lower.contains('mcp')) {
      onStatus('Agent [3/4]: Jalankan Tools & MCP...');
      final toolRes = await AiToolEcosystemService.instance
          .resolveAndRunToolForPrompt(prompt);
      if (toolRes != null) {
        contextParts.add(toolRes.contextOutput);
        mediaCards.addAll(toolRes.mediaCards);
        steps.add(AiAgentStepLog(
          title: toolRes.tool.name,
          success: true,
          detail: toolRes.autoDownloaded ? 'Auto-pasang & laksana' : 'Dilaksana',
        ));
      }
      final mcpOut =
          await AiMcpClientService.instance.tryInvokeMatchingMcpTool(prompt);
      if (mcpOut != null) {
        contextParts.add(mcpOut);
        steps.add(const AiAgentStepLog(
          title: 'MCP Remote Tool',
          success: true,
          detail: 'Data diterima dari pelayan MCP',
        ));
      }
    }

    // Step 4: Live Web Search if location/nearby/weather/news needed
    if (wantsWeb || isBriefing) {
      onStatus('Agent [4/4]: Carian web & peta langsung...');
      var searchPrompt = prompt;
      if (lower.contains('berdekatan') || lower.contains('cuaca') || lower.contains('lokasi aku')) {
        final loc = await AiDeviceControlService.instance.getCurrentLocation();
        if (loc != null &&
            loc.city.isNotEmpty &&
            !lower.contains(loc.city.toLowerCase())) {
          searchPrompt = '$prompt ${loc.city} Malaysia';
        }
      }
      final web = await AiWebSearchService.instance.search(
        prompt: searchPrompt,
        maxResults: 4,
      );
      if (web != null) {
        webSources.addAll(web.sources);
        mediaCards.addAll(web.media);
        contextParts.add(web.buildContextForAi(compact: false));
        steps.add(AiAgentStepLog(
          title: 'Carian Web & Media',
          success: true,
          detail: '${web.sources.length} sumber, ${web.media.length} kad',
        ));
      }
    }

    // Also run any direct Music/Task app actions inside compound prompt
    if (wantsApp || isBriefing) {
      final appActions = await CloudexAiAppAgent.instance
          .executeDirectOrTaggedActions(
        userPrompt: prompt,
        aiReply: '',
        threadId: 'cloudex_ai_agent',
        senderName: 'CloudeX Agent',
      );
      for (final act in appActions) {
        steps.add(AiAgentStepLog(title: 'Tindakan App', success: true, detail: act));
        contextParts.add('Tindakan App Dilaksana: $act');
      }
    }

    if (steps.isEmpty) return null;

    final checklist = steps
        .map((s) => '- [${s.success ? "OK" : "GAGAL"}] ${s.title}: ${s.detail}')
        .join('\n');
    return AiAutonomousPlanResult(
      steps: steps,
      aggregatedContext:
          'Log Pelaksanaan Autonomous Agent (${steps.length} langkah selesai):\n$checklist\n\n${contextParts.join("\n\n")}',
      mediaCards: mediaCards,
      webSources: webSources,
    );
  }
}
