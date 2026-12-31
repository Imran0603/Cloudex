import 'package:flutter/cupertino.dart';
import 'package:flutter/material.dart';
import 'package:provider/provider.dart';
import '../services/ai_autonomous_agent_service.dart';
import '../services/ai_chat_sessions_service.dart';
import '../services/ai_mcp_client_service.dart';
import '../services/cloud_state.dart';
import '../services/system_notice_service.dart';
import '../theme/app_tokens.dart';
import 'liquid_glass.dart';

/// Clean Adaptive Liquid Glass 4-Tab Autonomous Hub:
/// 0: Automasi (Morning Briefing, Mod Fokus, Rutin Malam, Custom Workflows)
/// 1: MCP (Connect Remote Model Context Protocol JSON-RPC 2.0 Servers)
/// 2: RAG Fail (Pin Public Cloud Storage Files as Personal Knowledge Base)
/// 3: Sejarah (ChatGPT-style Multi-Session Chat History)
class AiAutonomousHubSheet extends StatefulWidget {
  final int initialTab;
  final void Function(String prompt) onRunPrompt;
  final void Function(String sessionId) onSelectSession;
  final VoidCallback onCreateNewSession;

  const AiAutonomousHubSheet({
    super.key,
    this.initialTab = 0,
    required this.onRunPrompt,
    required this.onSelectSession,
    required this.onCreateNewSession,
  });

  static Future<void> show(
    BuildContext context, {
    int initialTab = 0,
    required void Function(String prompt) onRunPrompt,
    required void Function(String sessionId) onSelectSession,
    required VoidCallback onCreateNewSession,
  }) {
    return showModalBottomSheet<void>(
      context: context,
      isScrollControlled: true,
      backgroundColor: Colors.transparent,
      builder: (_) => AiAutonomousHubSheet(
        initialTab: initialTab,
        onRunPrompt: onRunPrompt,
        onSelectSession: onSelectSession,
        onCreateNewSession: onCreateNewSession,
      ),
    );
  }

  @override
  State<AiAutonomousHubSheet> createState() => _AiAutonomousHubSheetState();
}

class _AiAutonomousHubSheetState extends State<AiAutonomousHubSheet> {
  final _agent = AiAutonomousAgentService.instance;
  final _mcp = AiMcpClientService.instance;
  final _sessions = AiChatSessionsService.instance;

  late int _tab;
  bool _connectingMcp = false;

  @override
  void initState() {
    super.initState();
    _tab = widget.initialTab;
    Future.wait([
      _agent.ensureLoaded(),
      _mcp.ensureLoaded(),
      _sessions.ensureLoaded(),
    ]).then((_) {
      if (mounted) setState(() {});
    });
  }

  Future<void> _showAddMcpDialog() async {
    final nameCtrl = TextEditingController();
    final urlCtrl = TextEditingController();
    final tokenCtrl = TextEditingController();
    final ok = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: const Text('Sambung Pelayan MCP'),
        content: SingleChildScrollView(
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              TextField(
                controller: nameCtrl,
                decoration: const InputDecoration(
                  labelText: 'Nama Pelayan (cth: GitHub MCP)',
                  border: OutlineInputBorder(),
                ),
              ),
              const SizedBox(height: 10),
              TextField(
                controller: urlCtrl,
                decoration: const InputDecoration(
                  labelText: 'URL MCP (https://.../mcp)',
                  border: OutlineInputBorder(),
                ),
              ),
              const SizedBox(height: 10),
              TextField(
                controller: tokenCtrl,
                obscureText: true,
                decoration: const InputDecoration(
                  labelText: 'Bearer Token (Pilihan)',
                  border: OutlineInputBorder(),
                ),
              ),
            ],
          ),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(ctx, false),
            child: const Text('Batal'),
          ),
          FilledButton(
            onPressed: () => Navigator.pop(ctx, true),
            child: const Text('Sambung'),
          ),
        ],
      ),
    );
    final name = nameCtrl.text.trim();
    final url = urlCtrl.text.trim();
    final token = tokenCtrl.text.trim();
    nameCtrl.dispose();
    urlCtrl.dispose();
    tokenCtrl.dispose();

    if (ok == true && url.startsWith('http')) {
      setState(() => _connectingMcp = true);
      final cfg = await _mcp.addAndConnectServer(
        name: name,
        url: url,
        bearerToken: token.isEmpty ? null : token,
      );
      if (mounted) {
        setState(() => _connectingMcp = false);
        SystemNoticeService.instance.show(
          'MCP: ${cfg.discoveredTools.length} tool ditemui',
        );
      }
    }
  }

  Future<void> _showAddAutomationDialog() async {
    final titleCtrl = TextEditingController();
    final promptCtrl = TextEditingController();
    final ok = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: const Text('Automasi Baharu'),
        content: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            TextField(
              controller: titleCtrl,
              decoration: const InputDecoration(
                labelText: 'Nama Automasi',
                border: OutlineInputBorder(),
              ),
            ),
            const SizedBox(height: 10),
            TextField(
              controller: promptCtrl,
              maxLines: 3,
              decoration: const InputDecoration(
                labelText: 'Arahan berbilang langkah untuk AI',
                border: OutlineInputBorder(),
              ),
            ),
          ],
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(ctx, false),
            child: const Text('Batal'),
          ),
          FilledButton(
            onPressed: () => Navigator.pop(ctx, true),
            child: const Text('Simpan'),
          ),
        ],
      ),
    );
    final t = titleCtrl.text.trim();
    final p = promptCtrl.text.trim();
    titleCtrl.dispose();
    promptCtrl.dispose();
    if (ok == true && t.isNotEmpty && p.isNotEmpty) {
      await _agent.addWorkflow(title: t, description: p, prompt: p);
      if (mounted) setState(() {});
      SystemNoticeService.instance.show('Automasi disimpan');
    }
  }

  @override
  Widget build(BuildContext context) {
    final palette = AppPalette.of(context);
    final isDark = palette.isDark;
    final sheetBg = isDark
        ? const Color(0xFF12141A).withValues(alpha: 0.92)
        : const Color(0xFFF7F8FA).withValues(alpha: 0.94);
    final hairline = isDark
        ? Colors.white.withValues(alpha: 0.10)
        : Colors.black.withValues(alpha: 0.08);
    final surface = isDark
        ? Colors.white.withValues(alpha: 0.06)
        : Colors.black.withValues(alpha: 0.04);

    return FractionallySizedBox(
      heightFactor: 0.86,
      child: LiquidGlass(
        blur: 24,
        borderRadius: const BorderRadius.vertical(top: Radius.circular(28)),
        tintColor: sheetBg,
        padding: EdgeInsets.zero,
        enableJellyFeedback: false,
        child: SafeArea(
          top: false,
          child: Column(
            children: [
              const SizedBox(height: 10),
              Container(
                width: 38,
                height: 4,
                decoration: BoxDecoration(
                  color: palette.secondaryText.withValues(alpha: 0.35),
                  borderRadius: BorderRadius.circular(99),
                ),
              ),
              Padding(
                padding: const EdgeInsets.fromLTRB(18, 14, 18, 10),
                child: Row(
                  children: [
                    Expanded(
                      child: Text(
                        'Pusat Agent, MCP & Sejarah',
                        style: TextStyle(
                          fontSize: 17,
                          fontWeight: FontWeight.w700,
                          color: palette.primaryText,
                        ),
                      ),
                    ),
                    if (_tab == 0)
                      LiquidGlassCircleButton(
                        icon: CupertinoIcons.add,
                        size: 34,
                        iconSize: 16,
                        onTap: _showAddAutomationDialog,
                      )
                    else if (_tab == 1)
                      LiquidGlassCircleButton(
                        icon: _connectingMcp
                            ? CupertinoIcons.hourglass
                            : CupertinoIcons.add,
                        size: 34,
                        iconSize: 16,
                        onTap: _showAddMcpDialog,
                      )
                    else if (_tab == 3)
                      LiquidGlassCircleButton(
                        icon: CupertinoIcons.square_pencil,
                        size: 34,
                        iconSize: 16,
                        onTap: () {
                          Navigator.pop(context);
                          widget.onCreateNewSession();
                        },
                      ),
                  ],
                ),
              ),
              Padding(
                padding: const EdgeInsets.symmetric(horizontal: 18),
                child: Container(
                  padding: const EdgeInsets.all(3),
                  decoration: BoxDecoration(
                    color: surface,
                    borderRadius: BorderRadius.circular(12),
                    border: Border.all(color: hairline),
                  ),
                  child: Row(
                    children: [
                      _seg('Automasi', 0, palette),
                      _seg('MCP', 1, palette),
                      _seg('RAG Fail', 2, palette),
                      _seg('Sejarah', 3, palette),
                    ],
                  ),
                ),
              ),
              const SizedBox(height: 12),
              Expanded(
                child: _tab == 0
                    ? _buildAutomationsTab(palette, surface, hairline)
                    : _tab == 1
                        ? _buildMcpTab(palette, surface, hairline)
                        : _tab == 2
                            ? _buildRagTab(palette, surface, hairline)
                            : _buildSessionsTab(palette, surface, hairline),
              ),
            ],
          ),
        ),
      ),
    );
  }

  Widget _seg(String label, int idx, AppPalette palette) {
    final selected = _tab == idx;
    final isDark = palette.isDark;
    return Expanded(
      child: GestureDetector(
        onTap: () => setState(() => _tab = idx),
        child: Container(
          padding: const EdgeInsets.symmetric(vertical: 8),
          decoration: BoxDecoration(
            color: selected
                ? (isDark ? Colors.white : Colors.black)
                : Colors.transparent,
            borderRadius: BorderRadius.circular(9),
          ),
          alignment: Alignment.center,
          child: Text(
            label,
            style: TextStyle(
              fontSize: 11.5,
              fontWeight: FontWeight.w600,
              color: selected
                  ? (isDark ? Colors.black : Colors.white)
                  : palette.secondaryText,
            ),
          ),
        ),
      ),
    );
  }

  Widget _buildAutomationsTab(
    AppPalette palette,
    Color surface,
    Color hairline,
  ) {
    final isDark = palette.isDark;
    return ListView.separated(
      padding: const EdgeInsets.fromLTRB(18, 0, 18, 22),
      itemCount: _agent.workflows.length,
      separatorBuilder: (_, __) => const SizedBox(height: 8),
      itemBuilder: (_, idx) {
        final w = _agent.workflows[idx];
        return Container(
          padding: const EdgeInsets.all(13),
          decoration: BoxDecoration(
            color: surface,
            borderRadius: BorderRadius.circular(14),
            border: Border.all(color: hairline),
          ),
          child: Row(
            children: [
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      w.title,
                      style: TextStyle(
                        fontSize: 13.5,
                        fontWeight: FontWeight.w600,
                        color: palette.primaryText,
                      ),
                    ),
                    const SizedBox(height: 3),
                    Text(
                      w.description,
                      maxLines: 2,
                      overflow: TextOverflow.ellipsis,
                      style: TextStyle(
                        fontSize: 11.5,
                        color: palette.secondaryText,
                      ),
                    ),
                  ],
                ),
              ),
              const SizedBox(width: 10),
              GestureDetector(
                onTap: () {
                  _agent.markWorkflowRun(w.id);
                  Navigator.pop(context);
                  widget.onRunPrompt(w.prompt);
                },
                child: Container(
                  padding: const EdgeInsets.symmetric(
                    horizontal: 12,
                    vertical: 7,
                  ),
                  decoration: BoxDecoration(
                    color: isDark ? Colors.white : Colors.black,
                    borderRadius: BorderRadius.circular(999),
                  ),
                  child: Text(
                    'Jalankan',
                    style: TextStyle(
                      fontSize: 11.5,
                      fontWeight: FontWeight.w600,
                      color: isDark ? Colors.black : Colors.white,
                    ),
                  ),
                ),
              ),
            ],
          ),
        );
      },
    );
  }

  Widget _buildMcpTab(AppPalette palette, Color surface, Color hairline) {
    if (_mcp.servers.isEmpty) {
      return Center(
        child: Padding(
          padding: const EdgeInsets.all(24),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              Icon(
                CupertinoIcons.link,
                size: 32,
                color: palette.secondaryText,
              ),
              const SizedBox(height: 10),
              Text(
                'Tiada Pelayan MCP Disambung',
                style: TextStyle(
                  fontSize: 14.5,
                  fontWeight: FontWeight.w600,
                  color: palette.primaryText,
                ),
              ),
              const SizedBox(height: 4),
              Text(
                'Tekan + di atas untuk sambung mana-mana pelayan MCP HTTP / JSON-RPC 2.0 (GitHub, Notion, Linear, n8n, atau pelayan sendiri).',
                textAlign: TextAlign.center,
                style: TextStyle(fontSize: 12, color: palette.secondaryText),
              ),
            ],
          ),
        ),
      );
    }

    return ListView.separated(
      padding: const EdgeInsets.fromLTRB(18, 0, 18, 22),
      itemCount: _mcp.servers.length,
      separatorBuilder: (_, __) => const SizedBox(height: 8),
      itemBuilder: (_, idx) {
        final s = _mcp.servers[idx];
        return Container(
          padding: const EdgeInsets.all(13),
          decoration: BoxDecoration(
            color: surface,
            borderRadius: BorderRadius.circular(14),
            border: Border.all(color: hairline),
          ),
          child: Row(
            children: [
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      s.name,
                      style: TextStyle(
                        fontSize: 13.5,
                        fontWeight: FontWeight.w600,
                        color: palette.primaryText,
                      ),
                    ),
                    const SizedBox(height: 2),
                    Text(
                      '${s.discoveredTools.length} tools · ${s.url}',
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: TextStyle(
                        fontSize: 11.5,
                        color: palette.secondaryText,
                      ),
                    ),
                  ],
                ),
              ),
              CupertinoSwitch(
                value: s.enabled,
                activeTrackColor: palette.primaryAccent,
                onChanged: (v) async {
                  await _mcp.toggleServer(s.id, v);
                  if (mounted) setState(() {});
                },
              ),
              IconButton(
                icon: Icon(
                  CupertinoIcons.trash,
                  size: 16,
                  color: palette.secondaryText,
                ),
                onPressed: () async {
                  await _mcp.removeServer(s.id);
                  if (mounted) setState(() {});
                },
              ),
            ],
          ),
        );
      },
    );
  }

  Widget _buildRagTab(AppPalette palette, Color surface, Color hairline) {
    CloudState? cs;
    try {
      cs = context.read<CloudState>();
    } catch (_) {}
    final files = cs?.publicActiveFiles ?? const [];
    if (files.isEmpty) {
      return Center(
        child: Text(
          'Tiada fail awam dalam Cloud Storage.',
          style: TextStyle(fontSize: 13, color: palette.secondaryText),
        ),
      );
    }

    return ListView.separated(
      padding: const EdgeInsets.fromLTRB(18, 0, 18, 22),
      itemCount: files.length > 40 ? 40 : files.length,
      separatorBuilder: (_, __) => const SizedBox(height: 8),
      itemBuilder: (_, idx) {
        final f = files[idx];
        final pinned = _agent.pinnedRagFileIds.contains(f.id);
        return Container(
          padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 10),
          decoration: BoxDecoration(
            color: surface,
            borderRadius: BorderRadius.circular(14),
            border: Border.all(color: hairline),
          ),
          child: Row(
            children: [
              Icon(
                CupertinoIcons.doc_text,
                size: 18,
                color: pinned ? palette.primaryAccent : palette.secondaryText,
              ),
              const SizedBox(width: 10),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      f.filename,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: TextStyle(
                        fontSize: 13,
                        fontWeight: FontWeight.w600,
                        color: palette.primaryText,
                      ),
                    ),
                    Text(
                      '${f.formattedSize} · ${pinned ? "Aktif dalam RAG" : "Cloud Awam"}',
                      style: TextStyle(
                        fontSize: 11,
                        color: palette.secondaryText,
                      ),
                    ),
                  ],
                ),
              ),
              CupertinoSwitch(
                value: pinned,
                activeTrackColor: palette.primaryAccent,
                onChanged: (_) async {
                  await _agent.togglePinnedRagFile(f.id);
                  if (mounted) setState(() {});
                },
              ),
            ],
          ),
        );
      },
    );
  }

  Widget _buildSessionsTab(AppPalette palette, Color surface, Color hairline) {
    final list = _sessions.sessions;
    return ListView.separated(
      padding: const EdgeInsets.fromLTRB(18, 0, 18, 22),
      itemCount: list.length,
      separatorBuilder: (_, __) => const SizedBox(height: 8),
      itemBuilder: (_, idx) {
        final s = list[idx];
        final isActive = s.id == _sessions.activeSessionId;
        return GestureDetector(
          onTap: () {
            Navigator.pop(context);
            widget.onSelectSession(s.id);
          },
          child: Container(
            padding: const EdgeInsets.all(12),
            decoration: BoxDecoration(
              color: isActive
                  ? palette.primaryAccent.withValues(alpha: 0.14)
                  : surface,
              borderRadius: BorderRadius.circular(14),
              border: Border.all(
                color: isActive ? palette.primaryAccent : hairline,
              ),
            ),
            child: Row(
              children: [
                Icon(
                  s.pinned
                      ? CupertinoIcons.pin_fill
                      : CupertinoIcons.chat_bubble_2,
                  size: 16,
                  color: isActive ? palette.primaryAccent : palette.secondaryText,
                ),
                const SizedBox(width: 10),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        s.title,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: TextStyle(
                          fontSize: 13.5,
                          fontWeight: FontWeight.w600,
                          color: palette.primaryText,
                        ),
                      ),
                      Text(
                        '${s.messageCount} mesej',
                        style: TextStyle(
                          fontSize: 11,
                          color: palette.secondaryText,
                        ),
                      ),
                    ],
                  ),
                ),
                IconButton(
                  icon: Icon(
                    s.pinned ? CupertinoIcons.pin_slash : CupertinoIcons.pin,
                    size: 16,
                    color: palette.secondaryText,
                  ),
                  onPressed: () async {
                    await _sessions.togglePin(s.id);
                    if (mounted) setState(() {});
                  },
                ),
                IconButton(
                  icon: Icon(
                    CupertinoIcons.trash,
                    size: 16,
                    color: palette.secondaryText,
                  ),
                  onPressed: () async {
                    await _sessions.deleteSession(s.id);
                    if (mounted) setState(() {});
                  },
                ),
              ],
            ),
          ),
        );
      },
    );
  }
}
