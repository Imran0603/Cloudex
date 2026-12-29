import 'dart:convert';

enum ChatMessageType {
  text,
  image,
  video,
  audio,
  voiceNote,
  file,
  cloudFile,
  poll,
  checklist,
  contactCard,
  callEvent,
  system,
}

enum VanishModeOption {
  off(0, 'Off', 'Off'),
  viewOnce(-1, 'After Reading', 'Read'),
  minute1(60, '1 Minute', '1m'),
  hour1(3600, '1 Hour', '1h'),
  hours24(86400, '24 Hours', '24h'),
  days7(604800, '7 Days', '7d');

  final int seconds;
  final String label;
  final String shortTag;

  const VanishModeOption(this.seconds, this.label, this.shortTag);

  static VanishModeOption fromSeconds(int seconds) {
    for (final opt in VanishModeOption.values) {
      if (opt.seconds == seconds) return opt;
    }
    return VanishModeOption.off;
  }
}

class ChatPeer {
  final String cloudexId;
  final String username;
  final String displayName;
  final String avatarUrl;
  final bool online;
  final int lastSeenMs;
  final String statusNote;
  final int statusUpdatedAtMs;

  const ChatPeer({
    required this.cloudexId,
    required this.username,
    required this.displayName,
    this.avatarUrl = '',
    this.online = false,
    this.lastSeenMs = 0,
    this.statusNote = '',
    this.statusUpdatedAtMs = 0,
  });

  bool get isSavedMessages => cloudexId.startsWith('saved__');

  ChatPeer copyWith({
    String? username,
    String? displayName,
    String? avatarUrl,
    bool? online,
    int? lastSeenMs,
    String? statusNote,
    int? statusUpdatedAtMs,
  }) {
    return ChatPeer(
      cloudexId: cloudexId,
      username: username ?? this.username,
      displayName: displayName ?? this.displayName,
      avatarUrl: avatarUrl ?? this.avatarUrl,
      online: online ?? this.online,
      lastSeenMs: lastSeenMs ?? this.lastSeenMs,
      statusNote: statusNote ?? this.statusNote,
      statusUpdatedAtMs: statusUpdatedAtMs ?? this.statusUpdatedAtMs,
    );
  }

  Map<String, dynamic> toJson() => {
        'cloudexId': cloudexId,
        'username': username,
        'displayName': displayName,
        'avatarUrl': avatarUrl,
        'online': online,
        'lastSeen': lastSeenMs,
        if (statusNote.isNotEmpty) 'statusNote': statusNote,
        if (statusUpdatedAtMs > 0) 'statusUpdatedAt': statusUpdatedAtMs,
      };

  factory ChatPeer.fromJson(Map<String, dynamic> json) {
    final cid = json['cloudexId']?.toString() ?? 'BYTEX-00000';
    return ChatPeer(
      cloudexId: cid,
      username: json['username']?.toString() ?? cid.toLowerCase(),
      displayName: json['displayName']?.toString() ?? cid,
      avatarUrl: json['avatarUrl']?.toString() ?? '',
      online: json['online'] == true,
      lastSeenMs: (json['lastSeen'] as num?)?.toInt() ?? 0,
      statusNote: json['statusNote']?.toString() ?? '',
      statusUpdatedAtMs: (json['statusUpdatedAt'] as num?)?.toInt() ?? 0,
    );
  }
}

class ChatPollOption {
  final String id;
  final String text;
  final List<String> voterIds;

  const ChatPollOption({
    required this.id,
    required this.text,
    this.voterIds = const [],
  });

  ChatPollOption copyWith({List<String>? voterIds}) => ChatPollOption(
        id: id,
        text: text,
        voterIds: voterIds ?? this.voterIds,
      );

  Map<String, dynamic> toJson() => {
        'id': id,
        'text': text,
        'voterIds': voterIds,
      };

  factory ChatPollOption.fromJson(Map<String, dynamic> json) {
    final rawVoters = json['voterIds'];
    return ChatPollOption(
      id: json['id']?.toString() ?? '',
      text: json['text']?.toString() ?? '',
      voterIds: rawVoters is List
          ? rawVoters.map((e) => e.toString()).toList()
          : const [],
    );
  }
}

class ChatPollData {
  final String question;
  final List<ChatPollOption> options;
  final bool allowMultiple;
  final bool anonymous;
  final bool closed;

  const ChatPollData({
    required this.question,
    required this.options,
    this.allowMultiple = false,
    this.anonymous = false,
    this.closed = false,
  });

  int get totalVotes => options.fold<int>(0, (s, o) => s + o.voterIds.length);

  int get uniqueVoterCount {
    final all = <String>{};
    for (final o in options) {
      all.addAll(o.voterIds);
    }
    return all.length;
  }

  Map<String, dynamic> toJson() => {
        'question': question,
        'options': options.map((o) => o.toJson()).toList(),
        'allowMultiple': allowMultiple,
        'anonymous': anonymous,
        'closed': closed,
      };

  factory ChatPollData.fromJson(Map<String, dynamic> json) {
    final rawOpts = json['options'];
    return ChatPollData(
      question: json['question']?.toString() ?? '',
      options: rawOpts is List
          ? rawOpts
              .whereType<Map>()
              .map((e) => ChatPollOption.fromJson(Map<String, dynamic>.from(e)))
              .toList()
          : const [],
      allowMultiple: json['allowMultiple'] == true,
      anonymous: json['anonymous'] == true,
      closed: json['closed'] == true,
    );
  }
}

class ChatChecklistItem {
  final String id;
  final String text;
  final bool done;
  final String checkedBy;
  final int checkedAtMs;

  const ChatChecklistItem({
    required this.id,
    required this.text,
    this.done = false,
    this.checkedBy = '',
    this.checkedAtMs = 0,
  });

  ChatChecklistItem copyWith({
    bool? done,
    String? checkedBy,
    int? checkedAtMs,
  }) =>
      ChatChecklistItem(
        id: id,
        text: text,
        done: done ?? this.done,
        checkedBy: checkedBy ?? this.checkedBy,
        checkedAtMs: checkedAtMs ?? this.checkedAtMs,
      );

  Map<String, dynamic> toJson() => {
        'id': id,
        'text': text,
        'done': done,
        if (checkedBy.isNotEmpty) 'checkedBy': checkedBy,
        if (checkedAtMs > 0) 'checkedAt': checkedAtMs,
      };

  factory ChatChecklistItem.fromJson(Map<String, dynamic> json) {
    return ChatChecklistItem(
      id: json['id']?.toString() ?? '',
      text: json['text']?.toString() ?? '',
      done: json['done'] == true,
      checkedBy: json['checkedBy']?.toString() ?? '',
      checkedAtMs: (json['checkedAt'] as num?)?.toInt() ?? 0,
    );
  }
}

class ChatChecklistData {
  final String title;
  final List<ChatChecklistItem> items;

  const ChatChecklistData({
    required this.title,
    required this.items,
  });

  int get completedCount => items.where((i) => i.done).length;

  Map<String, dynamic> toJson() => {
        'title': title,
        'items': items.map((i) => i.toJson()).toList(),
      };

  factory ChatChecklistData.fromJson(Map<String, dynamic> json) {
    final rawItems = json['items'];
    return ChatChecklistData(
      title: json['title']?.toString() ?? 'Checklist',
      items: rawItems is List
          ? rawItems
              .whereType<Map>()
              .map((e) =>
                  ChatChecklistItem.fromJson(Map<String, dynamic>.from(e)))
              .toList()
          : const [],
    );
  }
}

class ChatContactCardData {
  final String cloudexId;
  final String username;
  final String displayName;
  final String statusNote;

  const ChatContactCardData({
    required this.cloudexId,
    required this.username,
    required this.displayName,
    this.statusNote = '',
  });

  Map<String, dynamic> toJson() => {
        'cloudexId': cloudexId,
        'username': username,
        'displayName': displayName,
        if (statusNote.isNotEmpty) 'statusNote': statusNote,
      };

  factory ChatContactCardData.fromJson(Map<String, dynamic> json) {
    final cid = json['cloudexId']?.toString() ?? '';
    return ChatContactCardData(
      cloudexId: cid,
      username: json['username']?.toString() ?? cid.toLowerCase(),
      displayName: json['displayName']?.toString() ?? cid,
      statusNote: json['statusNote']?.toString() ?? '',
    );
  }
}

class ScheduledChatMessage {
  final String id;
  final String threadId;
  final String senderId;
  final String recipientId;
  final String msgType;
  final String body;
  final bool silent;
  final int deliverAtMs;
  final int createdAtMs;

  const ScheduledChatMessage({
    required this.id,
    required this.threadId,
    required this.senderId,
    required this.recipientId,
    this.msgType = 'text',
    required this.body,
    this.silent = false,
    required this.deliverAtMs,
    required this.createdAtMs,
  });

  DateTime get deliverAt => DateTime.fromMillisecondsSinceEpoch(deliverAtMs);

  factory ScheduledChatMessage.fromJson(Map<String, dynamic> json) {
    return ScheduledChatMessage(
      id: json['id']?.toString() ?? '',
      threadId: json['threadId']?.toString() ?? '',
      senderId: json['senderId']?.toString() ?? '',
      recipientId: json['recipientId']?.toString() ?? '',
      msgType: json['msgType']?.toString() ?? 'text',
      body: json['body']?.toString() ?? '',
      silent: json['silent'] == true,
      deliverAtMs: (json['deliverAt'] as num?)?.toInt() ?? 0,
      createdAtMs: (json['createdAt'] as num?)?.toInt() ?? 0,
    );
  }
}

class StarredMessageEntry {
  final int starredAtMs;
  final String threadId;
  final String senderName;
  final ChatMessage message;

  const StarredMessageEntry({
    required this.starredAtMs,
    required this.threadId,
    required this.senderName,
    required this.message,
  });

  factory StarredMessageEntry.fromJson(Map<String, dynamic> json) {
    return StarredMessageEntry(
      starredAtMs: (json['starredAt'] as num?)?.toInt() ?? 0,
      threadId: json['threadId']?.toString() ?? '',
      senderName: json['senderName']?.toString() ?? 'CloudeX User',
      message: ChatMessage.fromJson(
        Map<String, dynamic>.from(json['message'] as Map? ?? const {}),
      ),
    );
  }
}

class ChatAttachment {
  final String filename;
  final String mimeType;
  final int sizeBytes;
  final String? mediaPath;
  final String? encryptionKeyBase64;
  final String? associatedData;
  final String? cloudDownloadUrl;
  final int? durationMs;
  final List<double>? waveform;

  const ChatAttachment({
    required this.filename,
    required this.mimeType,
    required this.sizeBytes,
    this.mediaPath,
    this.encryptionKeyBase64,
    this.associatedData,
    this.cloudDownloadUrl,
    this.durationMs,
    this.waveform,
  });

  Map<String, dynamic> toJson() => {
        'filename': filename,
        'mimeType': mimeType,
        'sizeBytes': sizeBytes,
        if (mediaPath != null) 'mediaPath': mediaPath,
        if (encryptionKeyBase64 != null)
          'encryptionKeyBase64': encryptionKeyBase64,
        if (associatedData != null) 'associatedData': associatedData,
        if (cloudDownloadUrl != null) 'cloudDownloadUrl': cloudDownloadUrl,
        if (durationMs != null) 'durationMs': durationMs,
        if (waveform != null) 'waveform': waveform,
      };

  factory ChatAttachment.fromJson(Map<String, dynamic> json) {
    final rawWave = json['waveform'];
    final waveform = rawWave is List
        ? rawWave.map((e) => (e as num).toDouble()).toList()
        : null;
    return ChatAttachment(
      filename: json['filename']?.toString() ?? 'file',
      mimeType: json['mimeType']?.toString() ?? 'application/octet-stream',
      sizeBytes: (json['sizeBytes'] as num?)?.toInt() ?? 0,
      mediaPath: json['mediaPath']?.toString(),
      encryptionKeyBase64: json['encryptionKeyBase64']?.toString(),
      associatedData: json['associatedData']?.toString(),
      cloudDownloadUrl: json['cloudDownloadUrl']?.toString(),
      durationMs: (json['durationMs'] as num?)?.toInt(),
      waveform: waveform,
    );
  }

  String get formattedSize {
    if (sizeBytes < 1024) return '$sizeBytes B';
    if (sizeBytes < 1024 * 1024) {
      return '${(sizeBytes / 1024).toStringAsFixed(1)} KB';
    }
    return '${(sizeBytes / (1024 * 1024)).toStringAsFixed(1)} MB';
  }
}

class ChatReplyPreview {
  final String messageId;
  final String senderId;
  final String senderName;
  final String previewText;
  final ChatMessageType msgType;

  const ChatReplyPreview({
    required this.messageId,
    required this.senderId,
    required this.senderName,
    required this.previewText,
    required this.msgType,
  });

  Map<String, dynamic> toJson() => {
        'messageId': messageId,
        'senderId': senderId,
        'senderName': senderName,
        'previewText': previewText,
        'msgType': msgType.name,
      };

  factory ChatReplyPreview.fromJson(Map<String, dynamic> json) {
    final typeName = json['msgType']?.toString() ?? 'text';
    final msgType = ChatMessageType.values.firstWhere(
      (e) => e.name == typeName,
      orElse: () => ChatMessageType.text,
    );
    return ChatReplyPreview(
      messageId: json['messageId']?.toString() ?? '',
      senderId: json['senderId']?.toString() ?? '',
      senderName: json['senderName']?.toString() ?? '',
      previewText: json['previewText']?.toString() ?? '',
      msgType: msgType,
    );
  }
}

class ChatMessage {
  final String id;
  final String threadId;
  final String senderId;
  final String recipientId;
  final ChatMessageType msgType;
  final String body;
  final ChatAttachment? attachment;
  final ChatPollData? poll;
  final ChatChecklistData? checklist;
  final ChatContactCardData? contactCard;
  final ChatReplyPreview? replyTo;
  final String? forwardedFrom;
  final Map<String, List<String>> reactions;
  final String status;
  final bool edited;
  final bool deletedForEveryone;
  final bool pinned;
  final bool silent;
  final bool viewOnce;
  final List<String> viewedBy;
  final int? expiresAtMs;
  final int createdAtMs;

  const ChatMessage({
    required this.id,
    required this.threadId,
    required this.senderId,
    required this.recipientId,
    required this.msgType,
    this.body = '',
    this.attachment,
    this.poll,
    this.checklist,
    this.contactCard,
    this.replyTo,
    this.forwardedFrom,
    this.reactions = const {},
    this.status = 'sent',
    this.edited = false,
    this.deletedForEveryone = false,
    this.pinned = false,
    this.silent = false,
    this.viewOnce = false,
    this.viewedBy = const [],
    this.expiresAtMs,
    required this.createdAtMs,
  });

  bool get isExpired =>
      expiresAtMs != null &&
      DateTime.now().millisecondsSinceEpoch >= expiresAtMs!;

  DateTime get createdAt => DateTime.fromMillisecondsSinceEpoch(createdAtMs);

  Map<String, dynamic>? get structuredMediaJson {
    if (poll != null) return poll!.toJson();
    if (checklist != null) return checklist!.toJson();
    if (contactCard != null) return contactCard!.toJson();
    return attachment?.toJson();
  }

  ChatMessage copyWith({
    String? id,
    String? body,
    ChatAttachment? attachment,
    ChatPollData? poll,
    ChatChecklistData? checklist,
    ChatContactCardData? contactCard,
    bool clearAttachment = false,
    Map<String, List<String>>? reactions,
    String? status,
    bool? edited,
    bool? deletedForEveryone,
    bool? pinned,
    bool? silent,
    List<String>? viewedBy,
    int? expiresAtMs,
  }) {
    return ChatMessage(
      id: id ?? this.id,
      threadId: threadId,
      senderId: senderId,
      recipientId: recipientId,
      msgType: deletedForEveryone == true ? ChatMessageType.text : msgType,
      body: body ?? this.body,
      attachment: clearAttachment ? null : (attachment ?? this.attachment),
      poll: poll ?? this.poll,
      checklist: checklist ?? this.checklist,
      contactCard: contactCard ?? this.contactCard,
      replyTo: replyTo,
      forwardedFrom: forwardedFrom,
      reactions: reactions ?? this.reactions,
      status: status ?? this.status,
      edited: edited ?? this.edited,
      deletedForEveryone: deletedForEveryone ?? this.deletedForEveryone,
      pinned: pinned ?? this.pinned,
      silent: silent ?? this.silent,
      viewOnce: viewOnce,
      viewedBy: viewedBy ?? this.viewedBy,
      expiresAtMs: expiresAtMs ?? this.expiresAtMs,
      createdAtMs: createdAtMs,
    );
  }

  String get previewSummary {
    if (deletedForEveryone) return 'Message removed';
    switch (msgType) {
      case ChatMessageType.text:
      case ChatMessageType.system:
        return body;
      case ChatMessageType.image:
        return body.isNotEmpty
            ? 'Photo: $body'
            : (viewOnce ? 'View-once photo' : 'Photo');
      case ChatMessageType.video:
        return body.isNotEmpty
            ? 'Video: $body'
            : (viewOnce ? 'View-once video' : 'Video');
      case ChatMessageType.voiceNote:
        return 'Voice message';
      case ChatMessageType.audio:
        return 'Audio: ${attachment?.filename ?? 'track'}';
      case ChatMessageType.file:
        return 'File: ${attachment?.filename ?? 'document'}';
      case ChatMessageType.cloudFile:
        return 'CloudeX File: ${attachment?.filename ?? 'cloud item'}';
      case ChatMessageType.poll:
        final q = poll?.question.trim() ?? body.trim();
        return 'Poll: ${q.isNotEmpty ? q : 'Live Poll'}';
      case ChatMessageType.checklist:
        final t = checklist?.title.trim() ?? body.trim();
        return 'Checklist: ${t.isNotEmpty ? t : 'Shared Tasks'}';
      case ChatMessageType.contactCard:
        final n = contactCard?.displayName.trim() ?? body.trim();
        return 'Contact: ${n.isNotEmpty ? n : 'CloudeX User'}';
      case ChatMessageType.callEvent:
        try {
          final map = jsonDecode(body) as Map<String, dynamic>;
          final isVideo = map['callType'] == 'video';
          final kind = isVideo ? 'Video call' : 'Audio call';
          final st = map['status']?.toString() ?? 'ended';
          if (st == 'declined') return 'Declined $kind';
          if (st == 'missed') return 'Missed $kind';
          return kind;
        } catch (_) {
          return 'Call';
        }
    }
  }

  Map<String, dynamic> toJson() => {
        'id': id,
        'threadId': threadId,
        'senderId': senderId,
        'recipientId': recipientId,
        'msgType': msgType.name,
        'body': body,
        'media': structuredMediaJson,
        'replyTo': replyTo?.toJson(),
        'forwardedFrom': forwardedFrom,
        'reactions': reactions,
        'status': status,
        'edited': edited,
        'deletedForEveryone': deletedForEveryone,
        'pinned': pinned,
        'silent': silent,
        'viewOnce': viewOnce,
        'viewedBy': viewedBy,
        'expiresAt': expiresAtMs,
        'createdAt': createdAtMs,
      };

  factory ChatMessage.fromJson(Map<String, dynamic> json) {
    final typeName = json['msgType']?.toString() ?? 'text';
    final msgType = ChatMessageType.values.firstWhere(
      (e) => e.name == typeName,
      orElse: () => ChatMessageType.text,
    );

    final rawReact = json['reactions'];
    final reactions = <String, List<String>>{};
    if (rawReact is Map) {
      rawReact.forEach((k, v) {
        if (v is List) {
          reactions[k.toString()] = v.map((e) => e.toString()).toList();
        }
      });
    }

    final rawViewed = json['viewedBy'];
    final viewedBy = rawViewed is List
        ? rawViewed.map((e) => e.toString()).toList()
        : <String>[];

    final Map<String, dynamic>? mediaMap = json['media'] is Map<String, dynamic>
        ? json['media'] as Map<String, dynamic>
        : (json['media'] is Map
            ? Map<String, dynamic>.from(json['media'] as Map)
            : null);

    ChatAttachment? parsedAttachment;
    ChatPollData? parsedPoll;
    ChatChecklistData? parsedChecklist;
    ChatContactCardData? parsedContact;

    if (mediaMap != null) {
      if (msgType == ChatMessageType.poll) {
        parsedPoll = ChatPollData.fromJson(mediaMap);
      } else if (msgType == ChatMessageType.checklist) {
        parsedChecklist = ChatChecklistData.fromJson(mediaMap);
      } else if (msgType == ChatMessageType.contactCard) {
        parsedContact = ChatContactCardData.fromJson(mediaMap);
      } else {
        parsedAttachment = ChatAttachment.fromJson(mediaMap);
      }
    }

    return ChatMessage(
      id: json['id']?.toString() ?? '',
      threadId: json['threadId']?.toString() ?? '',
      senderId: json['senderId']?.toString() ?? '',
      recipientId: json['recipientId']?.toString() ?? '',
      msgType: msgType,
      body: json['body']?.toString() ?? '',
      attachment: parsedAttachment,
      poll: parsedPoll,
      checklist: parsedChecklist,
      contactCard: parsedContact,
      replyTo: json['replyTo'] is Map<String, dynamic>
          ? ChatReplyPreview.fromJson(json['replyTo'] as Map<String, dynamic>)
          : (json['replyTo'] is Map
              ? ChatReplyPreview.fromJson(
                  Map<String, dynamic>.from(json['replyTo'] as Map),
                )
              : null),
      forwardedFrom: json['forwardedFrom']?.toString(),
      reactions: reactions,
      status: json['status']?.toString() ?? 'sent',
      edited: json['edited'] == true,
      deletedForEveryone: json['deletedForEveryone'] == true,
      pinned: json['pinned'] == true,
      silent: json['silent'] == true,
      viewOnce: json['viewOnce'] == true,
      viewedBy: viewedBy,
      expiresAtMs: (json['expiresAt'] as num?)?.toInt(),
      createdAtMs: (json['createdAt'] as num?)?.toInt() ??
          DateTime.now().millisecondsSinceEpoch,
    );
  }
}

class GroupMemberInfo {
  final String cloudexId;
  final String username;
  final String displayName;
  final String avatarUrl;
  final bool online;
  final int lastSeenMs;
  final String role;
  final int joinedAtMs;

  const GroupMemberInfo({
    required this.cloudexId,
    required this.username,
    required this.displayName,
    this.avatarUrl = '',
    this.online = false,
    this.lastSeenMs = 0,
    this.role = 'member',
    this.joinedAtMs = 0,
  });

  bool get isAdmin => role == 'admin';

  GroupMemberInfo copyWith({
    bool? online,
    int? lastSeenMs,
    String? role,
  }) {
    return GroupMemberInfo(
      cloudexId: cloudexId,
      username: username,
      displayName: displayName,
      avatarUrl: avatarUrl,
      online: online ?? this.online,
      lastSeenMs: lastSeenMs ?? this.lastSeenMs,
      role: role ?? this.role,
      joinedAtMs: joinedAtMs,
    );
  }

  Map<String, dynamic> toJson() => {
        'cloudexId': cloudexId,
        'username': username,
        'displayName': displayName,
        'avatarUrl': avatarUrl,
        'online': online,
        'lastSeen': lastSeenMs,
        'role': role,
        'joinedAt': joinedAtMs,
      };

  factory GroupMemberInfo.fromJson(Map<String, dynamic> json) {
    return GroupMemberInfo(
      cloudexId: json['cloudexId']?.toString() ?? '',
      username: json['username']?.toString() ?? '',
      displayName: json['displayName']?.toString() ??
          json['username']?.toString() ??
          'Member',
      avatarUrl: json['avatarUrl']?.toString() ?? '',
      online: json['online'] == true,
      lastSeenMs: (json['lastSeen'] as num?)?.toInt() ?? 0,
      role: json['role']?.toString() ?? 'member',
      joinedAtMs: (json['joinedAt'] as num?)?.toInt() ?? 0,
    );
  }
}

class MessengerPreferences {
  final bool readReceipts;
  final bool showOnline;
  final int defaultVanishSeconds;
  final String accentTheme;
  final String textScale;
  final bool reducedMotion;

  // Extended Privacy & Profile Controls
  final String profilePhotoVisibility; // everyone | friends | nobody
  final String searchVisibility; // everyone | id_only | nobody
  final String lastSeenVisibility; // everyone | friends | nobody
  final String groupAddPermission; // everyone | friends | nobody
  final String callsPermission; // everyone | friends | silence_unknown | nobody
  final bool showTypingIndicator;
  final bool biometricAppLock;
  final bool linkPreviews;
  final String forwardAttribution; // everyone | friends | nobody
  final bool screenshotProtection;
  final String mediaAutoDownload; // wifi | always | never
  final String customAvatarPath;

  const MessengerPreferences({
    this.readReceipts = true,
    this.showOnline = true,
    this.defaultVanishSeconds = 0,
    this.accentTheme = 'mono',
    this.textScale = 'standard',
    this.reducedMotion = false,
    this.profilePhotoVisibility = 'everyone',
    this.searchVisibility = 'everyone',
    this.lastSeenVisibility = 'friends',
    this.groupAddPermission = 'friends',
    this.callsPermission = 'friends',
    this.showTypingIndicator = true,
    this.biometricAppLock = false,
    this.linkPreviews = true,
    this.forwardAttribution = 'friends',
    this.screenshotProtection = false,
    this.mediaAutoDownload = 'wifi',
    this.customAvatarPath = '',
  });

  double get fontScaleFactor {
    switch (textScale) {
      case 'compact':
        return 0.90;
      case 'large':
        return 1.15;
      default:
        return 1.0;
    }
  }

  MessengerPreferences copyWith({
    bool? readReceipts,
    bool? showOnline,
    int? defaultVanishSeconds,
    String? accentTheme,
    String? textScale,
    bool? reducedMotion,
    String? profilePhotoVisibility,
    String? searchVisibility,
    String? lastSeenVisibility,
    String? groupAddPermission,
    String? callsPermission,
    bool? showTypingIndicator,
    bool? biometricAppLock,
    bool? linkPreviews,
    String? forwardAttribution,
    bool? screenshotProtection,
    String? mediaAutoDownload,
    String? customAvatarPath,
  }) {
    return MessengerPreferences(
      readReceipts: readReceipts ?? this.readReceipts,
      showOnline: showOnline ?? this.showOnline,
      defaultVanishSeconds:
          defaultVanishSeconds ?? this.defaultVanishSeconds,
      accentTheme: accentTheme ?? this.accentTheme,
      textScale: textScale ?? this.textScale,
      reducedMotion: reducedMotion ?? this.reducedMotion,
      profilePhotoVisibility:
          profilePhotoVisibility ?? this.profilePhotoVisibility,
      searchVisibility: searchVisibility ?? this.searchVisibility,
      lastSeenVisibility: lastSeenVisibility ?? this.lastSeenVisibility,
      groupAddPermission: groupAddPermission ?? this.groupAddPermission,
      callsPermission: callsPermission ?? this.callsPermission,
      showTypingIndicator: showTypingIndicator ?? this.showTypingIndicator,
      biometricAppLock: biometricAppLock ?? this.biometricAppLock,
      linkPreviews: linkPreviews ?? this.linkPreviews,
      forwardAttribution: forwardAttribution ?? this.forwardAttribution,
      screenshotProtection: screenshotProtection ?? this.screenshotProtection,
      mediaAutoDownload: mediaAutoDownload ?? this.mediaAutoDownload,
      customAvatarPath: customAvatarPath ?? this.customAvatarPath,
    );
  }

  Map<String, dynamic> toJson() => {
        'readReceipts': readReceipts,
        'showOnline': showOnline,
        'defaultVanishSeconds': defaultVanishSeconds,
        'accentTheme': accentTheme,
        'textScale': textScale,
        'reducedMotion': reducedMotion,
        'profilePhotoVisibility': profilePhotoVisibility,
        'searchVisibility': searchVisibility,
        'lastSeenVisibility': lastSeenVisibility,
        'groupAddPermission': groupAddPermission,
        'callsPermission': callsPermission,
        'showTypingIndicator': showTypingIndicator,
        'biometricAppLock': biometricAppLock,
        'linkPreviews': linkPreviews,
        'forwardAttribution': forwardAttribution,
        'screenshotProtection': screenshotProtection,
        'mediaAutoDownload': mediaAutoDownload,
        'customAvatarPath': customAvatarPath,
      };

  factory MessengerPreferences.fromJson(Map<String, dynamic> json) {
    return MessengerPreferences(
      readReceipts: json['readReceipts'] != false,
      showOnline: json['showOnline'] != false,
      defaultVanishSeconds:
          (json['defaultVanishSeconds'] as num?)?.toInt() ?? 0,
      accentTheme: json['accentTheme']?.toString() ?? 'mono',
      textScale: json['textScale']?.toString() ?? 'standard',
      reducedMotion: json['reducedMotion'] == true,
      profilePhotoVisibility:
          json['profilePhotoVisibility']?.toString() ?? 'everyone',
      searchVisibility: json['searchVisibility']?.toString() ?? 'everyone',
      lastSeenVisibility: json['lastSeenVisibility']?.toString() ?? 'friends',
      groupAddPermission: json['groupAddPermission']?.toString() ?? 'friends',
      callsPermission: json['callsPermission']?.toString() ?? 'friends',
      showTypingIndicator: json['showTypingIndicator'] != false,
      biometricAppLock: json['biometricAppLock'] == true,
      linkPreviews: json['linkPreviews'] != false,
      forwardAttribution: json['forwardAttribution']?.toString() ?? 'friends',
      screenshotProtection: json['screenshotProtection'] == true,
      mediaAutoDownload: json['mediaAutoDownload']?.toString() ?? 'wifi',
      customAvatarPath: json['customAvatarPath']?.toString() ?? '',
    );
  }
}

class SmartInviteLink {
  final String code;
  final String kind;
  final String targetId;
  final String creatorId;
  final String creatorName;
  final String title;
  final Map<String, dynamic> payload;
  final int? expiresAtMs;
  final int usesCount;
  final int createdAtMs;

  const SmartInviteLink({
    required this.code,
    required this.kind,
    required this.targetId,
    required this.creatorId,
    required this.creatorName,
    required this.title,
    this.payload = const {},
    this.expiresAtMs,
    this.usesCount = 0,
    required this.createdAtMs,
  });

  String get shareUrl => 'https://cloudex.bytex.work/invite/$code';

  bool get isExpired =>
      expiresAtMs != null &&
      expiresAtMs! < DateTime.now().millisecondsSinceEpoch;

  factory SmartInviteLink.fromJson(Map<String, dynamic> json) {
    return SmartInviteLink(
      code: json['code']?.toString() ?? '',
      kind: json['kind']?.toString() ?? 'friend',
      targetId: json['targetId']?.toString() ?? '',
      creatorId: json['creatorId']?.toString() ?? '',
      creatorName: json['creatorName']?.toString() ?? 'CloudeX User',
      title: json['title']?.toString() ?? 'CloudeX Invite',
      payload: json['payload'] is Map
          ? Map<String, dynamic>.from(json['payload'] as Map)
          : const {},
      expiresAtMs: (json['expiresAt'] as num?)?.toInt(),
      usesCount: (json['usesCount'] as num?)?.toInt() ?? 0,
      createdAtMs: (json['createdAt'] as num?)?.toInt() ??
          DateTime.now().millisecondsSinceEpoch,
    );
  }
}

enum SharedMediaKind { cloudFile, media, link }

class SharedMediaEntry {
  final String id;
  final String threadId;
  final SharedMediaKind kind;
  final String title;
  final String subtitle;
  final String senderName;
  final int timestampMs;
  final String? url;
  final int? sizeBytes;
  final ChatMessage message;

  const SharedMediaEntry({
    required this.id,
    required this.threadId,
    required this.kind,
    required this.title,
    required this.subtitle,
    required this.senderName,
    required this.timestampMs,
    this.url,
    this.sizeBytes,
    required this.message,
  });
}

class GlobalMessageSearchHit {
  final String threadId;
  final String senderName;
  final ChatMessage message;

  const GlobalMessageSearchHit({
    required this.threadId,
    required this.senderName,
    required this.message,
  });

  factory GlobalMessageSearchHit.fromJson(Map<String, dynamic> json) {
    return GlobalMessageSearchHit(
      threadId: json['threadId']?.toString() ?? '',
      senderName: json['senderName']?.toString() ?? 'User',
      message: ChatMessage.fromJson(
        Map<String, dynamic>.from(json['message'] as Map? ?? const {}),
      ),
    );
  }
}

class ChatThreadSummary {
  final String threadId;
  final ChatPeer peer;
  final bool isGroup;
  final String groupName;
  final String avatarColor;
  final List<GroupMemberInfo> members;
  final int vanishSeconds;
  final int updatedAtMs;
  final int unreadCount;
  final bool isPinned;
  final bool isArchived;
  final bool isMuted;
  final bool markedUnread;
  final bool isLocked;
  final ChatMessage? lastMessage;
  final bool isPeerTyping;

  const ChatThreadSummary({
    required this.threadId,
    required this.peer,
    this.isGroup = false,
    this.groupName = '',
    this.avatarColor = '#0A6CFF',
    this.members = const [],
    this.vanishSeconds = 0,
    required this.updatedAtMs,
    this.unreadCount = 0,
    this.isPinned = false,
    this.isArchived = false,
    this.isMuted = false,
    this.markedUnread = false,
    this.isLocked = false,
    this.lastMessage,
    this.isPeerTyping = false,
  });

  String get displayTitle =>
      isGroup && groupName.trim().isNotEmpty ? groupName : peer.displayName;
  int get memberCount => isGroup ? members.length : 2;
  bool get hasUnread => unreadCount > 0 || markedUnread;
  VanishModeOption get vanishMode => VanishModeOption.fromSeconds(vanishSeconds);

  ChatThreadSummary copyWith({
    ChatPeer? peer,
    bool? isGroup,
    String? groupName,
    String? avatarColor,
    List<GroupMemberInfo>? members,
    int? vanishSeconds,
    int? updatedAtMs,
    int? unreadCount,
    bool? isPinned,
    bool? isArchived,
    bool? isMuted,
    bool? markedUnread,
    bool? isLocked,
    ChatMessage? lastMessage,
    bool clearLastMessage = false,
    bool? isPeerTyping,
  }) {
    return ChatThreadSummary(
      threadId: threadId,
      peer: peer ?? this.peer,
      isGroup: isGroup ?? this.isGroup,
      groupName: groupName ?? this.groupName,
      avatarColor: avatarColor ?? this.avatarColor,
      members: members ?? this.members,
      vanishSeconds: vanishSeconds ?? this.vanishSeconds,
      updatedAtMs: updatedAtMs ?? this.updatedAtMs,
      unreadCount: unreadCount ?? this.unreadCount,
      isPinned: isPinned ?? this.isPinned,
      isArchived: isArchived ?? this.isArchived,
      isMuted: isMuted ?? this.isMuted,
      markedUnread: markedUnread ?? this.markedUnread,
      isLocked: isLocked ?? this.isLocked,
      lastMessage:
          clearLastMessage ? null : (lastMessage ?? this.lastMessage),
      isPeerTyping: isPeerTyping ?? this.isPeerTyping,
    );
  }

  Map<String, dynamic> toJson() => {
        'threadId': threadId,
        'peer': peer.toJson(),
        'isGroup': isGroup,
        'groupName': groupName,
        'avatarColor': avatarColor,
        'members': members.map((m) => m.toJson()).toList(),
        'vanishSeconds': vanishSeconds,
        'updatedAt': updatedAtMs,
        'unreadCount': unreadCount,
        'pinned': isPinned,
        'archived': isArchived,
        'muted': isMuted,
        'markedUnread': markedUnread,
        'locked': isLocked,
        'lastMessage': lastMessage?.toJson(),
      };

  factory ChatThreadSummary.fromJson(Map<String, dynamic> json) {
    final rawMembers = json['members'];
    final membersList = rawMembers is List
        ? rawMembers
            .whereType<Map>()
            .map((e) => GroupMemberInfo.fromJson(Map<String, dynamic>.from(e)))
            .toList()
        : const <GroupMemberInfo>[];
    return ChatThreadSummary(
      threadId: json['threadId']?.toString() ?? '',
      peer: ChatPeer.fromJson(
        Map<String, dynamic>.from(json['peer'] as Map? ?? const {}),
      ),
      isGroup: json['isGroup'] == true ||
          (json['threadId']?.toString().startsWith('grp_') == true),
      groupName: json['groupName']?.toString() ?? '',
      avatarColor: json['avatarColor']?.toString() ?? '#0A6CFF',
      members: membersList,
      vanishSeconds: (json['vanishSeconds'] as num?)?.toInt() ?? 0,
      updatedAtMs: (json['updatedAt'] as num?)?.toInt() ??
          DateTime.now().millisecondsSinceEpoch,
      unreadCount: (json['unreadCount'] as num?)?.toInt() ?? 0,
      isPinned: json['pinned'] == true,
      isArchived: json['archived'] == true,
      isMuted: json['muted'] == true,
      markedUnread: json['markedUnread'] == true,
      isLocked: json['locked'] == true,
      lastMessage: json['lastMessage'] is Map
          ? ChatMessage.fromJson(
              Map<String, dynamic>.from(json['lastMessage'] as Map),
            )
          : null,
    );
  }
}

class CallLogEntry {
  final String callId;
  final String callerId;
  final String callerName;
  final String calleeId;
  final String calleeName;
  final ChatPeer peer;
  final bool isOutgoing;
  final String callType;
  final String status;
  final int startedAtMs;
  final int? endedAtMs;
  final int durationSec;

  const CallLogEntry({
    required this.callId,
    required this.callerId,
    required this.callerName,
    required this.calleeId,
    required this.calleeName,
    required this.peer,
    required this.isOutgoing,
    required this.callType,
    required this.status,
    required this.startedAtMs,
    this.endedAtMs,
    this.durationSec = 0,
  });

  bool get isVideo => callType == 'video';

  factory CallLogEntry.fromJson(Map<String, dynamic> json) {
    return CallLogEntry(
      callId: json['callId']?.toString() ?? '',
      callerId: json['callerId']?.toString() ?? '',
      callerName: json['callerName']?.toString() ?? '',
      calleeId: json['calleeId']?.toString() ?? '',
      calleeName: json['calleeName']?.toString() ?? '',
      peer: ChatPeer.fromJson(
        Map<String, dynamic>.from(json['peer'] as Map? ?? const {}),
      ),
      isOutgoing: json['isOutgoing'] == true,
      callType: json['callType']?.toString() ?? 'audio',
      status: json['status']?.toString() ?? 'ended',
      startedAtMs: (json['startedAt'] as num?)?.toInt() ?? 0,
      endedAtMs: (json['endedAt'] as num?)?.toInt(),
      durationSec: (json['durationSec'] as num?)?.toInt() ?? 0,
    );
  }
}

class IncomingCallSignal {
  final String callId;
  final String callerId;
  final String callerName;
  final String calleeId;
  final String calleeName;
  final String callType;
  final Map<String, dynamic>? offer;
  final List<Map<String, dynamic>> callerIce;
  final int createdAtMs;

  const IncomingCallSignal({
    required this.callId,
    required this.callerId,
    required this.callerName,
    required this.calleeId,
    required this.calleeName,
    required this.callType,
    this.offer,
    this.callerIce = const [],
    required this.createdAtMs,
  });

  bool get isVideo => callType == 'video';

  factory IncomingCallSignal.fromJson(Map<String, dynamic> json) {
    final rawIce = json['callerIce'];
    final ice = rawIce is List
        ? rawIce.map((e) => Map<String, dynamic>.from(e as Map)).toList()
        : <Map<String, dynamic>>[];
    return IncomingCallSignal(
      callId: json['callId']?.toString() ?? '',
      callerId: json['callerId']?.toString() ?? '',
      callerName: json['callerName']?.toString() ?? 'CloudeX User',
      calleeId: json['calleeId']?.toString() ?? '',
      calleeName: json['calleeName']?.toString() ?? '',
      callType: json['callType']?.toString() ?? 'audio',
      offer: json['offer'] is Map
          ? Map<String, dynamic>.from(json['offer'] as Map)
          : null,
      callerIce: ice,
      createdAtMs: (json['createdAt'] as num?)?.toInt() ??
          DateTime.now().millisecondsSinceEpoch,
    );
  }
}
