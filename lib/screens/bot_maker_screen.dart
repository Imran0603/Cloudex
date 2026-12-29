import 'package:flutter/cupertino.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import '../services/bot_maker_service.dart';
import '../widgets/liquid_glass.dart';
import 'chat_conversation_screen.dart';

/// Telegram BotFather-style Bot Maker screen for CloudeX Messages.
/// Users can create custom bots (@..._bot), get/revoke Bot API tokens,
/// define slash commands & auto-replies, configure HTTPS webhooks, copy API code,
/// and chat directly with their bots.
class BotMakerScreen extends StatefulWidget {
  const BotMakerScreen({super.key});

  @override
  State<BotMakerScreen> createState() => _BotMakerScreenState();
}

class _BotMakerScreenState extends State<BotMakerScreen> {
  final BotMakerService _botService = BotMakerService.instance;

  @override
  void initState() {
    super.initState();
    _botService.ensureLoaded();
  }

  Future<void> _showCreateBotSheet() async {
    final isDark = Theme.of(context).brightness == Brightness.dark;
    final bg = isDark ? const Color(0xFF14161B) : Colors.white;
    final primary = isDark ? Colors.white : const Color(0xFF111318);
    final muted = isDark ? const Color(0xFF98989F) : const Color(0xFF636366);

    final nameCtrl = TextEditingController();
    final userCtrl = TextEditingController();
    final descCtrl = TextEditingController();
    final webhookCtrl = TextEditingController();

    await showModalBottomSheet<void>(
      context: context,
      isScrollControlled: true,
      backgroundColor: bg,
      shape: const RoundedRectangleBorder(
        borderRadius: BorderRadius.vertical(top: Radius.circular(22)),
      ),
      builder: (ctx) => SafeArea(
        child: Padding(
          padding: EdgeInsets.fromLTRB(
            18,
            16,
            18,
            18 + MediaQuery.of(ctx).viewInsets.bottom,
          ),
          child: SingleChildScrollView(
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  'Create New Bot',
                  style: TextStyle(
                    color: primary,
                    fontSize: 19,
                    fontWeight: FontWeight.w700,
                  ),
                ),
                const SizedBox(height: 4),
                Text(
                  'Get your own Bot API token, slash commands, and webhook endpoint.',
                  style: TextStyle(color: muted, fontSize: 12.5),
                ),
                const SizedBox(height: 14),
                TextField(
                  controller: nameCtrl,
                  style: TextStyle(color: primary, fontSize: 14),
                  decoration: InputDecoration(
                    labelText: 'Bot Name (e.g. Study Helper)',
                    labelStyle: TextStyle(color: muted),
                    isDense: true,
                    border: OutlineInputBorder(
                      borderRadius: BorderRadius.circular(10),
                    ),
                  ),
                ),
                const SizedBox(height: 10),
                TextField(
                  controller: userCtrl,
                  style: TextStyle(color: primary, fontSize: 14),
                  decoration: InputDecoration(
                    labelText: 'Bot Username (ends with _bot)',
                    prefixText: '@',
                    labelStyle: TextStyle(color: muted),
                    isDense: true,
                    border: OutlineInputBorder(
                      borderRadius: BorderRadius.circular(10),
                    ),
                  ),
                ),
                const SizedBox(height: 10),
                TextField(
                  controller: descCtrl,
                  style: TextStyle(color: primary, fontSize: 14),
                  decoration: InputDecoration(
                    labelText: 'Description (optional)',
                    labelStyle: TextStyle(color: muted),
                    isDense: true,
                    border: OutlineInputBorder(
                      borderRadius: BorderRadius.circular(10),
                    ),
                  ),
                ),
                const SizedBox(height: 10),
                TextField(
                  controller: webhookCtrl,
                  style: TextStyle(color: primary, fontSize: 14),
                  decoration: InputDecoration(
                    labelText: 'Webhook URL (optional, https://...)',
                    labelStyle: TextStyle(color: muted),
                    isDense: true,
                    border: OutlineInputBorder(
                      borderRadius: BorderRadius.circular(10),
                    ),
                  ),
                ),
                const SizedBox(height: 16),
                SizedBox(
                  width: double.infinity,
                  child: CupertinoButton(
                    color: isDark
                        ? const Color(0xFFF4F4F6)
                        : const Color(0xFF18181B),
                    borderRadius: BorderRadius.circular(12),
                    padding: const EdgeInsets.symmetric(vertical: 12),
                    onPressed: () async {
                      if (nameCtrl.text.trim().isEmpty) return;
                      final bot = await _botService.createBot(
                        name: nameCtrl.text,
                        username: userCtrl.text.isEmpty
                            ? nameCtrl.text
                            : userCtrl.text,
                        description: descCtrl.text,
                        webhookUrl: webhookCtrl.text,
                      );
                      if (ctx.mounted) {
                        Navigator.pop(ctx);
                        _showBotDetailSheet(bot);
                      }
                    },
                    child: Text(
                      'Create Bot & Generate API Token',
                      style: TextStyle(
                        color: isDark ? const Color(0xFF111318) : Colors.white,
                        fontWeight: FontWeight.w700,
                        fontSize: 14,
                      ),
                    ),
                  ),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }

  Future<void> _showBotDetailSheet(CloudeXBot initialBot) async {
    final isDark = Theme.of(context).brightness == Brightness.dark;
    final bg = isDark ? const Color(0xFF14161B) : Colors.white;
    final cardBg = isDark ? const Color(0xFF1C1E24) : const Color(0xFFF4F4F6);
    final primary = isDark ? Colors.white : const Color(0xFF111318);
    final muted = isDark ? const Color(0xFF98989F) : const Color(0xFF636366);
    final divider = isDark ? const Color(0xFF2C2C2E) : const Color(0xFFE5E5EA);

    final cmdCtrl = TextEditingController();
    final replyCtrl = TextEditingController();
    final webhookCtrl = TextEditingController(text: initialBot.webhookUrl);

    await showModalBottomSheet<void>(
      context: context,
      isScrollControlled: true,
      backgroundColor: bg,
      shape: const RoundedRectangleBorder(
        borderRadius: BorderRadius.vertical(top: Radius.circular(22)),
      ),
      builder: (ctx) => AnimatedBuilder(
        animation: _botService,
        builder: (ctx, _) {
          final bot = _botService.findBotById(initialBot.botId) ?? initialBot;
          final curlSnippet =
              'curl -X POST "${bot.apiBaseUrl}/sendMessage" \\\n'
              '  -H "Content-Type: application/json" \\\n'
              '  -d \'{"chat_id":"BYTEX-57752","text":"Hello from ${bot.name}!"}\'';

          return SafeArea(
            child: ConstrainedBox(
              constraints: BoxConstraints(
                maxHeight: MediaQuery.of(ctx).size.height * 0.88,
              ),
              child: Padding(
                padding: EdgeInsets.fromLTRB(
                  18,
                  16,
                  18,
                  18 + MediaQuery.of(ctx).viewInsets.bottom,
                ),
                child: SingleChildScrollView(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Row(
                        children: [
                          Expanded(
                            child: Column(
                              crossAxisAlignment: CrossAxisAlignment.start,
                              children: [
                                Text(
                                  bot.name,
                                  style: TextStyle(
                                    color: primary,
                                    fontSize: 19,
                                    fontWeight: FontWeight.w700,
                                  ),
                                ),
                                Text(
                                  '@${bot.username} · ${bot.botId}',
                                  style: TextStyle(color: muted, fontSize: 12.5),
                                ),
                              ],
                            ),
                          ),
                          IconButton(
                            onPressed: () => Navigator.pop(ctx),
                            icon: Icon(CupertinoIcons.xmark_circle_fill,
                                color: muted),
                          ),
                        ],
                      ),
                      const SizedBox(height: 12),

                      // API Token Card
                      Text(
                        'BOT API TOKEN',
                        style: TextStyle(
                          color: muted,
                          fontSize: 11,
                          fontWeight: FontWeight.w700,
                          letterSpacing: 0.6,
                        ),
                      ),
                      const SizedBox(height: 6),
                      Container(
                        padding: const EdgeInsets.all(12),
                        decoration: BoxDecoration(
                          color: cardBg,
                          borderRadius: BorderRadius.circular(12),
                          border: Border.all(color: divider),
                        ),
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            SelectableText(
                              bot.apiToken,
                              style: TextStyle(
                                color: primary,
                                fontFamily: 'monospace',
                                fontSize: 12,
                              ),
                            ),
                            const SizedBox(height: 8),
                            Row(
                              children: [
                                OutlinedButton.icon(
                                  onPressed: () {
                                    Clipboard.setData(
                                        ClipboardData(text: bot.apiToken));
                                    ScaffoldMessenger.of(ctx).showSnackBar(
                                      const SnackBar(
                                          content: Text('Bot API token copied.')),
                                    );
                                  },
                                  icon: Icon(CupertinoIcons.doc_on_doc,
                                      size: 14, color: primary),
                                  label: Text('Copy Token',
                                      style: TextStyle(
                                          color: primary, fontSize: 12)),
                                ),
                                const SizedBox(width: 8),
                                OutlinedButton.icon(
                                  onPressed: () =>
                                      _botService.regenerateToken(bot.botId),
                                  icon: Icon(CupertinoIcons.refresh,
                                      size: 14, color: primary),
                                  label: Text('Revoke & New',
                                      style: TextStyle(
                                          color: primary, fontSize: 12)),
                                ),
                              ],
                            ),
                          ],
                        ),
                      ),
                      const SizedBox(height: 14),

                      // Webhook URL
                      Text(
                        'WEBHOOK URL (OPTIONAL)',
                        style: TextStyle(
                          color: muted,
                          fontSize: 11,
                          fontWeight: FontWeight.w700,
                          letterSpacing: 0.6,
                        ),
                      ),
                      const SizedBox(height: 6),
                      Row(
                        children: [
                          Expanded(
                            child: TextField(
                              controller: webhookCtrl,
                              style: TextStyle(color: primary, fontSize: 13),
                              decoration: InputDecoration(
                                hintText: 'https://your-server.com/webhook',
                                hintStyle: TextStyle(color: muted),
                                isDense: true,
                                border: OutlineInputBorder(
                                  borderRadius: BorderRadius.circular(10),
                                ),
                              ),
                            ),
                          ),
                          const SizedBox(width: 8),
                          OutlinedButton(
                            onPressed: () async {
                              await _botService.updateBot(
                                bot.copyWith(webhookUrl: webhookCtrl.text.trim()),
                              );
                              if (ctx.mounted) {
                                ScaffoldMessenger.of(ctx).showSnackBar(
                                  const SnackBar(
                                      content: Text('Webhook URL saved.')),
                                );
                              }
                            },
                            child: Text('Save', style: TextStyle(color: primary)),
                          ),
                        ],
                      ),
                      const SizedBox(height: 14),

                      // Slash Commands & Auto-Replies
                      Text(
                        'SLASH COMMANDS & AUTO-REPLIES',
                        style: TextStyle(
                          color: muted,
                          fontSize: 11,
                          fontWeight: FontWeight.w700,
                          letterSpacing: 0.6,
                        ),
                      ),
                      const SizedBox(height: 6),
                      for (final rule in bot.commands)
                        Container(
                          margin: const EdgeInsets.only(bottom: 6),
                          padding: const EdgeInsets.symmetric(
                              horizontal: 10, vertical: 8),
                          decoration: BoxDecoration(
                            color: cardBg,
                            borderRadius: BorderRadius.circular(10),
                            border: Border.all(color: divider),
                          ),
                          child: Row(
                            children: [
                              Expanded(
                                child: Column(
                                  crossAxisAlignment: CrossAxisAlignment.start,
                                  children: [
                                    Text(
                                      rule.command,
                                      style: TextStyle(
                                        color: primary,
                                        fontWeight: FontWeight.w700,
                                        fontFamily: 'monospace',
                                        fontSize: 13,
                                      ),
                                    ),
                                    Text(
                                      rule.replyText,
                                      maxLines: 2,
                                      overflow: TextOverflow.ellipsis,
                                      style: TextStyle(
                                          color: muted, fontSize: 12),
                                    ),
                                  ],
                                ),
                              ),
                              IconButton(
                                icon: Icon(CupertinoIcons.trash,
                                    size: 16, color: muted),
                                onPressed: () {
                                  final next = bot.commands
                                      .where((c) => c.command != rule.command)
                                      .toList();
                                  _botService
                                      .updateBot(bot.copyWith(commands: next));
                                },
                              ),
                            ],
                          ),
                        ),
                      const SizedBox(height: 6),
                      Row(
                        children: [
                          SizedBox(
                            width: 96,
                            child: TextField(
                              controller: cmdCtrl,
                              style: TextStyle(color: primary, fontSize: 13),
                              decoration: InputDecoration(
                                hintText: '/promo',
                                hintStyle: TextStyle(color: muted),
                                isDense: true,
                                border: OutlineInputBorder(
                                  borderRadius: BorderRadius.circular(10),
                                ),
                              ),
                            ),
                          ),
                          const SizedBox(width: 6),
                          Expanded(
                            child: TextField(
                              controller: replyCtrl,
                              style: TextStyle(color: primary, fontSize: 13),
                              decoration: InputDecoration(
                                hintText: 'Auto-reply text...',
                                hintStyle: TextStyle(color: muted),
                                isDense: true,
                                border: OutlineInputBorder(
                                  borderRadius: BorderRadius.circular(10),
                                ),
                              ),
                            ),
                          ),
                          const SizedBox(width: 6),
                          IconButton(
                            onPressed: () {
                              var cmd = cmdCtrl.text.trim();
                              final rep = replyCtrl.text.trim();
                              if (cmd.isEmpty || rep.isEmpty) return;
                              if (!cmd.startsWith('/')) cmd = '/$cmd';
                              final next = [
                                ...bot.commands
                                    .where((c) => c.command != cmd),
                                BotCommandRule(
                                  command: cmd,
                                  description: 'Custom command',
                                  replyText: rep,
                                ),
                              ];
                              _botService
                                  .updateBot(bot.copyWith(commands: next));
                              cmdCtrl.clear();
                              replyCtrl.clear();
                            },
                            icon: Icon(CupertinoIcons.add_circled_solid,
                                color: primary),
                          ),
                        ],
                      ),
                      const SizedBox(height: 14),

                      // API Quick Example
                      Text(
                        'REST API EXAMPLE (cURL)',
                        style: TextStyle(
                          color: muted,
                          fontSize: 11,
                          fontWeight: FontWeight.w700,
                          letterSpacing: 0.6,
                        ),
                      ),
                      const SizedBox(height: 6),
                      Container(
                        width: double.infinity,
                        padding: const EdgeInsets.all(10),
                        decoration: BoxDecoration(
                          color: cardBg,
                          borderRadius: BorderRadius.circular(10),
                          border: Border.all(color: divider),
                        ),
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            SelectableText(
                              curlSnippet,
                              style: TextStyle(
                                color: primary,
                                fontFamily: 'monospace',
                                fontSize: 11.5,
                              ),
                            ),
                            const SizedBox(height: 6),
                            Wrap(
                              spacing: 8,
                              runSpacing: 6,
                              children: [
                                TextButton.icon(
                                  onPressed: () {
                                    Clipboard.setData(
                                        ClipboardData(text: curlSnippet));
                                    ScaffoldMessenger.of(ctx).showSnackBar(
                                      const SnackBar(
                                          content: Text('cURL snippet copied.')),
                                    );
                                  },
                                  icon: Icon(CupertinoIcons.doc_on_doc,
                                      size: 14, color: primary),
                                  label: Text('Copy cURL',
                                      style: TextStyle(
                                          color: primary, fontSize: 12)),
                                ),
                                OutlinedButton.icon(
                                  onPressed: () async {
                                    try {
                                      final res = await _botService.testGetMe(bot);
                                      if (!ctx.mounted) return;
                                      showCupertinoDialog<void>(
                                        context: ctx,
                                        builder: (dCtx) => CupertinoAlertDialog(
                                          title: Text(
                                              'GET /getMe · HTTP ${res['statusCode']}'),
                                          content: Padding(
                                            padding: const EdgeInsets.only(top: 8),
                                            child: Text(
                                              res['body']?.toString() ?? '',
                                              style: const TextStyle(
                                                fontFamily: 'monospace',
                                                fontSize: 11,
                                              ),
                                            ),
                                          ),
                                          actions: [
                                            CupertinoDialogAction(
                                              onPressed: () => Navigator.pop(dCtx),
                                              child: const Text('OK'),
                                            ),
                                          ],
                                        ),
                                      );
                                    } catch (e) {
                                      if (ctx.mounted) {
                                        ScaffoldMessenger.of(ctx).showSnackBar(
                                          SnackBar(content: Text('API Error: $e')),
                                        );
                                      }
                                    }
                                  },
                                  icon: Icon(CupertinoIcons.bolt_fill,
                                      size: 14, color: primary),
                                  label: Text('Live Test getMe',
                                      style: TextStyle(
                                          color: primary, fontSize: 12)),
                                ),
                              ],
                            ),
                          ],
                        ),
                      ),
                      const SizedBox(height: 14),

                      Row(
                        children: [
                          Expanded(
                            child: CupertinoButton(
                              color: isDark
                                  ? const Color(0xFFF4F4F6)
                                  : const Color(0xFF18181B),
                              borderRadius: BorderRadius.circular(12),
                              padding: const EdgeInsets.symmetric(vertical: 11),
                              onPressed: () {
                                Navigator.pop(ctx);
                                Navigator.of(context).push(
                                  CupertinoPageRoute(
                                    builder: (_) => ChatConversationScreen(
                                      peer: _botService.peerForBot(bot),
                                    ),
                                  ),
                                );
                              },
                              child: Text(
                                'Test Bot in Chat',
                                style: TextStyle(
                                  color: isDark
                                      ? const Color(0xFF111318)
                                      : Colors.white,
                                  fontWeight: FontWeight.w700,
                                  fontSize: 14,
                                ),
                              ),
                            ),
                          ),
                          const SizedBox(width: 8),
                          IconButton(
                            tooltip: 'Delete bot',
                            onPressed: () async {
                              await _botService.deleteBot(bot.botId);
                              if (ctx.mounted) Navigator.pop(ctx);
                            },
                            icon: const Icon(CupertinoIcons.trash,
                                color: Color(0xFFFF453A)),
                          ),
                        ],
                      ),
                    ],
                  ),
                ),
              ),
            ),
          );
        },
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final isDark = Theme.of(context).brightness == Brightness.dark;
    final bg = isDark ? const Color(0xFF000000) : const Color(0xFFFFFFFF);
    final surface = isDark ? const Color(0xFF1C1C1E) : const Color(0xFFF2F2F7);
    final primary = isDark ? Colors.white : const Color(0xFF111318);
    final muted = isDark ? const Color(0xFF98989F) : const Color(0xFF636366);
    final divider = isDark ? const Color(0xFF2C2C2E) : const Color(0xFFE5E5EA);

    return AnimatedBuilder(
      animation: _botService,
      builder: (context, _) {
        final bots = _botService.bots;
        return Scaffold(
          backgroundColor: bg,
          body: SafeArea(
            child: Stack(
              children: [
                Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Padding(
                      padding: const EdgeInsets.fromLTRB(18, 20, 18, 12),
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text(
                            'Bot Maker',
                            style: TextStyle(
                              color: primary,
                              fontSize: 28,
                              fontWeight: FontWeight.w700,
                              letterSpacing: -0.5,
                            ),
                          ),
                          const SizedBox(height: 4),
                          Text(
                            'Create custom bots, generate API tokens, set slash commands & webhooks.',
                            style: TextStyle(color: muted, fontSize: 13),
                          ),
                        ],
                      ),
                    ),
                    Expanded(
                      child: bots.isEmpty
                          ? Center(
                              child: Padding(
                                padding: const EdgeInsets.all(28),
                                child: Column(
                                  mainAxisSize: MainAxisSize.min,
                                  children: [
                                    Icon(CupertinoIcons.command,
                                        size: 44, color: muted),
                                    const SizedBox(height: 12),
                                    Text(
                                      'No Bots Yet',
                                      style: TextStyle(
                                        color: primary,
                                        fontSize: 17,
                                        fontWeight: FontWeight.w700,
                                      ),
                                    ),
                                    const SizedBox(height: 6),
                                    Text(
                                      'Tap + below to create your first CloudeX bot and get your Bot API token.',
                                      textAlign: TextAlign.center,
                                      style: TextStyle(
                                          color: muted, fontSize: 13.5),
                                    ),
                                  ],
                                ),
                              ),
                            )
                          : ListView.separated(
                              padding: const EdgeInsets.fromLTRB(16, 4, 16, 96),
                              itemCount: bots.length,
                              separatorBuilder: (_, __) =>
                                  const SizedBox(height: 10),
                              itemBuilder: (_, idx) {
                                final b = bots[idx];
                                return GestureDetector(
                                  onTap: () => _showBotDetailSheet(b),
                                  child: LiquidGlass(
                                    materialLevel: 1,
                                    blur: 16,
                                    refractStrength: 6.0,
                                    chromaticStrength: 0.35,
                                    enableJellyFeedback: false,
                                    customShadows: const [],
                                    borderRadius: BorderRadius.circular(16),
                                    tintColor: surface.withValues(
                                        alpha: isDark ? 0.68 : 0.86),
                                    border: Border.all(color: divider),
                                    padding: const EdgeInsets.all(14),
                                    child: Row(
                                      children: [
                                        CircleAvatar(
                                          radius: 22,
                                          backgroundColor: isDark
                                              ? const Color(0xFF2C2C30)
                                              : const Color(0xFF18181B),
                                          child: const Icon(
                                            CupertinoIcons.command,
                                            color: Colors.white,
                                            size: 19,
                                          ),
                                        ),
                                        const SizedBox(width: 12),
                                        Expanded(
                                          child: Column(
                                            crossAxisAlignment:
                                                CrossAxisAlignment.start,
                                            children: [
                                              Text(
                                                b.name,
                                                style: TextStyle(
                                                  color: primary,
                                                  fontSize: 15,
                                                  fontWeight: FontWeight.w700,
                                                ),
                                              ),
                                              Text(
                                                '@${b.username} · ${b.commands.length} commands',
                                                style: TextStyle(
                                                    color: muted, fontSize: 12),
                                              ),
                                            ],
                                          ),
                                        ),
                                        Icon(CupertinoIcons.chevron_forward,
                                            size: 16, color: muted),
                                      ],
                                    ),
                                  ),
                                );
                              },
                            ),
                    ),
                  ],
                ),
                Positioned(
                  right: 18,
                  bottom: 18,
                  child: GestureDetector(
                    onTap: _showCreateBotSheet,
                    child: LiquidGlass(
                      materialLevel: 3,
                      blur: 22,
                      refractStrength: 10.0,
                      chromaticStrength: 0.5,
                      enableJellyFeedback: false,
                      borderRadius: BorderRadius.circular(999),
                      tintColor: (isDark
                              ? const Color(0xFF2C2C30)
                              : const Color(0xFF18181B))
                          .withValues(alpha: 0.90),
                      padding: const EdgeInsets.all(16),
                      child: const Icon(
                        CupertinoIcons.add,
                        color: Colors.white,
                        size: 24,
                      ),
                    ),
                  ),
                ),
              ],
            ),
          ),
        );
      },
    );
  }
}
