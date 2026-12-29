import 'dart:convert';
import 'dart:math';
import 'package:flutter/foundation.dart';
import 'package:http/http.dart' as http;
import 'package:shared_preferences/shared_preferences.dart';
import '../models/messenger_models.dart';
import 'account_service.dart';
import 'backend_gateway_service.dart';
import 'messenger_service.dart';

class BotCommandRule {
  final String command; // e.g. "/start", "/help"
  final String description;
  final String replyText;

  const BotCommandRule({
    required this.command,
    required this.description,
    required this.replyText,
  });

  Map<String, dynamic> toJson() => {
        'command': command,
        'description': description,
        'replyText': replyText,
      };

  factory BotCommandRule.fromJson(Map<String, dynamic> json) {
    return BotCommandRule(
      command: json['command']?.toString() ?? '/start',
      description: json['description']?.toString() ?? '',
      replyText: json['replyText']?.toString() ?? '',
    );
  }
}

class CloudeXBot {
  final String botId; // e.g. "BOT-482910"
  final String name;
  final String username; // always ends with _bot
  final String description;
  final String apiToken;
  final String webhookUrl;
  final String ownerId;
  final List<BotCommandRule> commands;
  final bool enabled;
  final int createdAtMs;

  const CloudeXBot({
    required this.botId,
    required this.name,
    required this.username,
    required this.description,
    required this.apiToken,
    this.webhookUrl = '',
    required this.ownerId,
    required this.commands,
    this.enabled = true,
    required this.createdAtMs,
  });

  String get apiBaseUrl => 'https://cloudex.bytex.work/bot/$apiToken';

  CloudeXBot copyWith({
    String? name,
    String? description,
    String? apiToken,
    String? webhookUrl,
    List<BotCommandRule>? commands,
    bool? enabled,
  }) {
    return CloudeXBot(
      botId: botId,
      name: name ?? this.name,
      username: username,
      description: description ?? this.description,
      apiToken: apiToken ?? this.apiToken,
      webhookUrl: webhookUrl ?? this.webhookUrl,
      ownerId: ownerId,
      commands: commands ?? this.commands,
      enabled: enabled ?? this.enabled,
      createdAtMs: createdAtMs,
    );
  }

  Map<String, dynamic> toJson() => {
        'botId': botId,
        'name': name,
        'username': username,
        'description': description,
        'apiToken': apiToken,
        'webhookUrl': webhookUrl,
        'ownerId': ownerId,
        'commands': commands.map((c) => c.toJson()).toList(),
        'enabled': enabled,
        'createdAtMs': createdAtMs,
      };

  factory CloudeXBot.fromJson(Map<String, dynamic> json) {
    final rawCmds = json['commands'] as List<dynamic>? ?? const [];
    return CloudeXBot(
      botId: json['botId']?.toString() ?? '',
      name: json['name']?.toString() ?? 'CloudeX Bot',
      username: json['username']?.toString() ?? 'custom_bot',
      description: json['description']?.toString() ?? '',
      apiToken: json['apiToken']?.toString() ?? '',
      webhookUrl: json['webhookUrl']?.toString() ?? '',
      ownerId: json['ownerId']?.toString() ?? '',
      commands: rawCmds
          .whereType<Map<String, dynamic>>()
          .map(BotCommandRule.fromJson)
          .toList(),
      enabled: json['enabled'] != false,
      createdAtMs: (json['createdAtMs'] as num?)?.toInt() ??
          DateTime.now().millisecondsSinceEpoch,
    );
  }
}

/// Telegram BotFather-style Bot Maker service for CloudeX Messages.
/// Lets users create bots, issue/revoke Bot API tokens, configure slash commands
/// & external webhooks, and chat directly with their bots.
class BotMakerService extends ChangeNotifier {
  static final BotMakerService instance = BotMakerService._internal();
  BotMakerService._internal();

  static const String _storageKey = 'cloudex_user_bots_v1';
  static const String _apiOrigin = 'https://cloudex.bytex.work';
  final List<CloudeXBot> _bots = [];
  bool _loaded = false;

  List<CloudeXBot> get bots => List.unmodifiable(_bots);

  Future<void> ensureLoaded({bool forceRemote = false}) async {
    if (!_loaded) {
      _loaded = true;
      try {
        final prefs = await SharedPreferences.getInstance();
        final raw = prefs.getString(_storageKey);
        if (raw != null && raw.isNotEmpty) {
          final decoded = jsonDecode(raw);
          if (decoded is List) {
            _bots
              ..clear()
              ..addAll(decoded
                  .whereType<Map<String, dynamic>>()
                  .map(CloudeXBot.fromJson));
          }
        }
        notifyListeners();
      } catch (_) {}
    }
    if (forceRemote || _bots.isEmpty) {
      await syncFromServer();
    } else {
      // Background refresh from Cloudflare Edge DO
      syncFromServer();
    }
  }

  Future<void> syncFromServer() async {
    final ownerId = AccountService.instance.account.cloudexId;
    if (ownerId.isEmpty) return;
    try {
      final res = await http
          .get(Uri.parse(
              '$_apiOrigin/messenger/bots/list?ownerId=${Uri.encodeComponent(ownerId)}'))
          .timeout(const Duration(seconds: 8));
      if (res.statusCode == 200) {
        final data = jsonDecode(res.body);
        if (data is Map && data['ok'] == true && data['bots'] is List) {
          final remote = (data['bots'] as List)
              .whereType<Map<String, dynamic>>()
              .map(CloudeXBot.fromJson)
              .toList();
          if (remote.isNotEmpty) {
            _bots
              ..clear()
              ..addAll(remote);
            await _persist();
            notifyListeners();
          }
        }
      }
    } catch (_) {}
  }

  /// Calls the live public Bot HTTP API `GET /bot/<token>/getMe`
  Future<Map<String, dynamic>> testGetMe(CloudeXBot bot) async {
    final res = await http
        .get(Uri.parse('${bot.apiBaseUrl}/getMe'))
        .timeout(const Duration(seconds: 10));
    return {
      'statusCode': res.statusCode,
      'body': res.body,
    };
  }

  /// Calls the live public Bot HTTP API `POST /bot/<token>/sendMessage`
  Future<Map<String, dynamic>> testSendApiMessage({
    required CloudeXBot bot,
    required String chatId,
    required String text,
  }) async {
    final res = await http
        .post(
          Uri.parse('${bot.apiBaseUrl}/sendMessage'),
          headers: const {'Content-Type': 'application/json'},
          body: jsonEncode({'chat_id': chatId, 'text': text}),
        )
        .timeout(const Duration(seconds: 10));
    return {
      'statusCode': res.statusCode,
      'body': res.body,
    };
  }

  static String normalizeBotUsername(String raw) {
    var clean = raw
        .trim()
        .toLowerCase()
        .replaceAll('@', '')
        .replaceAll(RegExp(r'[^a-z0-9_]'), '_');
    clean = clean.replaceAll(RegExp(r'_+'), '_').replaceAll(RegExp(r'^_|_$'), '');
    if (clean.isEmpty) clean = 'my_cloudex';
    if (!clean.endsWith('_bot') && !clean.endsWith('bot')) {
      clean = '${clean}_bot';
    }
    return clean;
  }

  static String generateBotToken(String botId) {
    final rng = Random.secure();
    const chars = 'abcdefghijklmnopqrstuvwxyzABCDEFGHIJKLMNOPQRSTUVWXYZ0123456789';
    final secret =
        List.generate(32, (_) => chars[rng.nextInt(chars.length)]).join();
    return 'cdxbot_${botId.replaceAll('BOT-', '')}_$secret';
  }

  Future<CloudeXBot> createBot({
    required String name,
    required String username,
    String description = '',
    String webhookUrl = '',
  }) async {
    await ensureLoaded();
    final ownerId = AccountService.instance.account.cloudexId;
    CloudeXBot? createdFromServer;

    // 1. Create on Cloudflare Production Bot Platform first
    try {
      final res = await http
          .post(
            Uri.parse('$_apiOrigin/messenger/bots/create'),
            headers: const {'Content-Type': 'application/json'},
            body: jsonEncode({
              'ownerId': ownerId,
              'name': name.trim().isEmpty ? 'CloudeX Bot' : name.trim(),
              'username': normalizeBotUsername(username),
              'description': description.trim(),
              'webhookUrl': webhookUrl.trim(),
            }),
          )
          .timeout(const Duration(seconds: 10));
      if (res.statusCode == 200) {
        final data = jsonDecode(res.body);
        if (data is Map && data['ok'] == true && data['bot'] is Map<String, dynamic>) {
          createdFromServer = CloudeXBot.fromJson(data['bot'] as Map<String, dynamic>);
        }
      }
    } catch (_) {}

    final rng = Random.secure();
    final numId = 100000 + rng.nextInt(899999);
    final botId = 'BOT-$numId';
    final cleanUser = normalizeBotUsername(username);
    final token = generateBotToken(botId);

    final bot = createdFromServer ??
        CloudeXBot(
          botId: botId,
          name: name.trim().isEmpty ? 'CloudeX Bot' : name.trim(),
          username: cleanUser,
          description: description.trim().isEmpty
              ? 'Custom CloudeX bot powered by Bot API.'
              : description.trim(),
          apiToken: token,
          webhookUrl: webhookUrl.trim(),
          ownerId: ownerId,
          commands: [
            BotCommandRule(
              command: '/start',
              description: 'Start interacting with this bot',
              replyText:
                  'Hello! I am ${name.trim().isEmpty ? 'CloudeX Bot' : name.trim()} (@$cleanUser). Type /help to see available commands.',
            ),
            const BotCommandRule(
              command: '/help',
              description: 'Show available bot commands',
              replyText:
                  'Available commands:\n/start - Start\n/help - Help\n/status - Bot status',
            ),
            const BotCommandRule(
              command: '/status',
              description: 'Check bot online status',
              replyText: 'Bot is online and ready to receive messages & API webhooks.',
            ),
          ],
          createdAtMs: DateTime.now().millisecondsSinceEpoch,
        );

    _bots.removeWhere((b) => b.botId == bot.botId);
    _bots.insert(0, bot);
    await _persist();
    notifyListeners();

    // Register bot handle in Cloudflare directory (best-effort)
    try {
      await BackendGatewayService.instance.registerUserViaWorker(
        CloudeXAccount(
          cloudexId: bot.botId,
          username: bot.username,
          displayName: '${bot.name} [BOT]',
          email: '${bot.username}@bot.cloudex.bytex.work',
          authMethod: 'Bot API',
          isSignedIn: true,
          createdAt: DateTime.now(),
          lastSyncedAt: DateTime.now(),
        ),
      );
    } catch (_) {}

    return bot;
  }

  Future<void> updateBot(CloudeXBot updated) async {
    final idx = _bots.indexWhere((b) => b.botId == updated.botId);
    if (idx < 0) return;
    _bots[idx] = updated;
    await _persist();
    notifyListeners();
    try {
      await http
          .post(
            Uri.parse('$_apiOrigin/messenger/bots/update'),
            headers: const {'Content-Type': 'application/json'},
            body: jsonEncode({
              'botId': updated.botId,
              'ownerId': updated.ownerId,
              'name': updated.name,
              'description': updated.description,
              'webhookUrl': updated.webhookUrl,
              'commands': updated.commands.map((c) => c.toJson()).toList(),
              'enabled': updated.enabled,
            }),
          )
          .timeout(const Duration(seconds: 8));
    } catch (_) {}
  }

  Future<CloudeXBot?> regenerateToken(String botId) async {
    final idx = _bots.indexWhere((b) => b.botId == botId);
    if (idx < 0) return null;
    CloudeXBot updated = _bots[idx].copyWith(apiToken: generateBotToken(botId));
    try {
      final res = await http
          .post(
            Uri.parse('$_apiOrigin/messenger/bots/revoke-token'),
            headers: const {'Content-Type': 'application/json'},
            body: jsonEncode({
              'botId': botId,
              'ownerId': _bots[idx].ownerId,
            }),
          )
          .timeout(const Duration(seconds: 8));
      if (res.statusCode == 200) {
        final data = jsonDecode(res.body);
        if (data is Map && data['ok'] == true && data['bot'] is Map<String, dynamic>) {
          updated = CloudeXBot.fromJson(data['bot'] as Map<String, dynamic>);
        }
      }
    } catch (_) {}
    _bots[idx] = updated;
    await _persist();
    notifyListeners();
    return updated;
  }

  Future<void> deleteBot(String botId) async {
    final ownerId = AccountService.instance.account.cloudexId;
    _bots.removeWhere((b) => b.botId == botId);
    await _persist();
    notifyListeners();
    try {
      await http
          .post(
            Uri.parse('$_apiOrigin/messenger/bots/delete'),
            headers: const {'Content-Type': 'application/json'},
            body: jsonEncode({'botId': botId, 'ownerId': ownerId}),
          )
          .timeout(const Duration(seconds: 8));
    } catch (_) {}
  }

  CloudeXBot? findBotById(String botId) {
    for (final b in _bots) {
      if (b.botId == botId) return b;
    }
    return null;
  }

  ChatPeer peerForBot(CloudeXBot bot) {
    return ChatPeer(
      cloudexId: bot.botId,
      username: bot.username,
      displayName: '${bot.name} [BOT]',
      online: bot.enabled,
    );
  }

  /// Evaluates an incoming user message sent to [botId] via local command rules
  /// or the bot's configured HTTPS Webhook URL, returning the bot's reply text.
  Future<String?> resolveBotReply({
    required String botId,
    required String senderId,
    required String text,
  }) async {
    await ensureLoaded();
    final bot = findBotById(botId);
    if (bot == null || !bot.enabled) return null;

    final trimmed = text.trim();
    final lower = trimmed.toLowerCase();

    // 1. Check slash commands / exact triggers first
    for (final rule in bot.commands) {
      final cmd = rule.command.trim().toLowerCase();
      if (cmd.isNotEmpty &&
          (lower == cmd || lower.startsWith('$cmd '))) {
        return rule.replyText;
      }
    }

    // 2. Forward to external Webhook URL if configured
    if (bot.webhookUrl.startsWith('http://') ||
        bot.webhookUrl.startsWith('https://')) {
      try {
        final res = await http
            .post(
              Uri.parse(bot.webhookUrl),
              headers: {
                'Content-Type': 'application/json',
                'Authorization': 'Bearer ${bot.apiToken}',
              },
              body: jsonEncode({
                'botId': bot.botId,
                'botUsername': bot.username,
                'from': senderId,
                'text': trimmed,
                'timestamp': DateTime.now().millisecondsSinceEpoch,
              }),
            )
            .timeout(const Duration(seconds: 8));
        if (res.statusCode >= 200 && res.statusCode < 300) {
          final body = jsonDecode(res.body);
          if (body is Map<String, dynamic>) {
            final reply = body['reply']?.toString() ?? body['text']?.toString();
            if (reply != null && reply.trim().isNotEmpty) {
              return reply.trim();
            }
          }
        }
      } catch (e) {
        return 'Webhook error: $e';
      }
    }

    // 3. Friendly fallback listing available commands
    final cmdList = bot.commands.map((c) => c.command).join(', ');
    return 'Message received by ${bot.name}. Try commands: $cmdList';
  }

  /// Injects the bot's automatic reply directly into the local conversation thread.
  Future<void> triggerBotReplyInThread({
    required String threadId,
    required String botId,
    required String userText,
  }) async {
    final myId = AccountService.instance.account.cloudexId;
    final reply = await resolveBotReply(
      botId: botId,
      senderId: myId,
      text: userText,
    );
    if (reply == null || reply.isEmpty) return;

    await Future<void>.delayed(const Duration(milliseconds: 280));
    final msg = ChatMessage(
      id: 'botmsg_${DateTime.now().millisecondsSinceEpoch}',
      threadId: threadId,
      senderId: botId,
      recipientId: myId,
      body: reply,
      msgType: ChatMessageType.text,
      createdAtMs: DateTime.now().millisecondsSinceEpoch,
      status: 'delivered',
    );
    await MessengerService.instance.injectLocalBotMessage(
      threadId: threadId,
      botPeer: peerForBot(findBotById(botId)!),
      message: msg,
    );
  }

  Future<void> _persist() async {
    try {
      final prefs = await SharedPreferences.getInstance();
      await prefs.setString(
        _storageKey,
        jsonEncode(_bots.map((b) => b.toJson()).toList()),
      );
    } catch (_) {}
  }
}
