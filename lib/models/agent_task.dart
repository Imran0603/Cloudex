/// Represents an attachment (image, screenshot, document, or code snippet)
class AgentAttachment {
  final String name;
  final String url;
  final String localPath;
  final String type; // 'image' | 'video' | 'file'
  final int size;

  AgentAttachment({
    required this.name,
    required this.url,
    this.localPath = '',
    required this.type,
    this.size = 0,
  });

  Map<String, dynamic> toJson() => {
        'name': name,
        'url': url,
        'localPath': localPath,
        'type': type,
        'size': size,
      };

  factory AgentAttachment.fromJson(Map<String, dynamic> json) =>
      AgentAttachment(
        name: json['name'] as String? ?? 'attachment',
        url: json['url'] as String? ?? '',
        localPath: json['localPath'] as String? ?? '',
        type: json['type'] as String? ?? 'file',
        size: json['size'] as int? ?? 0,
      );
}

/// Represents an execution log entry inside Antigravity Studio
class AgentLog {
  final String time;
  final String message;
  final String type; // 'info' | 'code' | 'success' | 'warning'

  AgentLog({
    required this.time,
    required this.message,
    this.type = 'info',
  });

  Map<String, dynamic> toJson() => {
        'time': time,
        'message': message,
        'type': type,
      };

  factory AgentLog.fromJson(Map<String, dynamic> json) => AgentLog(
        time: json['time'] as String? ?? '',
        message: json['message'] as String? ?? '',
        type: json['type'] as String? ?? 'info',
      );
}

/// Represents a message/comment in the Antigravity task discussion thread
class AgentComment {
  final String id;
  final String sender; // 'User' | 'Antigravity Agent' | 'Gemini Flash AI'
  final String message;
  final String time;
  final String? avatarUrl;
  final List<String> imagePaths;

  AgentComment({
    required this.id,
    required this.sender,
    required this.message,
    required this.time,
    this.avatarUrl,
    this.imagePaths = const [],
  });

  bool get isAgent =>
      sender.toLowerCase() != 'user' &&
      sender.toLowerCase() != 'anda' &&
      sender.toLowerCase() != 'me';

  Map<String, dynamic> toJson() => {
        'id': id,
        'sender': sender,
        'message': message,
        'time': time,
        if (avatarUrl != null) 'avatarUrl': avatarUrl,
        if (imagePaths.isNotEmpty) 'imagePaths': imagePaths,
      };

  factory AgentComment.fromJson(Map<String, dynamic> json) => AgentComment(
        id: json['id'] as String? ?? '',
        sender: json['sender'] as String? ?? 'Antigravity Agent',
        message: json['message'] as String? ?? '',
        time: json['time'] as String? ?? '',
        avatarUrl: json['avatarUrl'] as String?,
        imagePaths: (json['imagePaths'] as List<dynamic>?)
                ?.map((e) => e.toString())
                .toList() ??
            const [],
      );
}

/// Full Agent Task representing a feature request, bug fix, or UI change
class AgentTask {
  final String id;
  final DateTime createdAt;
  final DateTime updatedAt;
  final String prompt;
  final List<AgentAttachment> attachments;
  final String
      status; // 'pending' | 'analyzing' | 'coding' | 'building' | 'completed' | 'failed'
  final double progress; // 0.0 - 1.0
  final String currentStep;
  final List<AgentLog> logs;
  final List<AgentComment> comments;
  final String otaVersion;
  final int otaVersionCode;
  final bool isOtaReady;

  AgentTask({
    required this.id,
    required this.createdAt,
    required this.updatedAt,
    required this.prompt,
    required this.attachments,
    this.status = 'pending',
    this.progress = 0.0,
    this.currentStep = 'Menunggu giliran...',
    required this.logs,
    required this.comments,
    this.otaVersion = '',
    this.otaVersionCode = 0,
    this.isOtaReady = false,
  });

  bool get isCompleted => status == 'completed' || isOtaReady;
  bool get isInProgress => !isCompleted && status != 'failed';

  AgentTask copyWith({
    String? prompt,
    List<AgentAttachment>? attachments,
    String? status,
    double? progress,
    String? currentStep,
    List<AgentLog>? logs,
    List<AgentComment>? comments,
    String? otaVersion,
    int? otaVersionCode,
    bool? isOtaReady,
    DateTime? updatedAt,
  }) {
    return AgentTask(
      id: id,
      createdAt: createdAt,
      updatedAt: updatedAt ?? DateTime.now(),
      prompt: prompt ?? this.prompt,
      attachments: attachments ?? this.attachments,
      status: status ?? this.status,
      progress: progress ?? this.progress,
      currentStep: currentStep ?? this.currentStep,
      logs: logs ?? this.logs,
      comments: comments ?? this.comments,
      otaVersion: otaVersion ?? this.otaVersion,
      otaVersionCode: otaVersionCode ?? this.otaVersionCode,
      isOtaReady: isOtaReady ?? this.isOtaReady,
    );
  }

  Map<String, dynamic> toJson() => {
        'id': id,
        'createdAt': createdAt.toIso8601String(),
        'updatedAt': updatedAt.toIso8601String(),
        'prompt': prompt,
        'attachments': attachments.map((a) => a.toJson()).toList(),
        'status': status,
        'progress': progress,
        'currentStep': currentStep,
        'logs': logs.map((l) => l.toJson()).toList(),
        'comments': comments.map((c) => c.toJson()).toList(),
        'otaVersion': otaVersion,
        'otaVersionCode': otaVersionCode,
        'isOtaReady': isOtaReady,
      };

  factory AgentTask.fromJson(Map<String, dynamic> json) {
    return AgentTask(
      id: json['id'] as String? ??
          'task_${DateTime.now().millisecondsSinceEpoch}',
      createdAt: json['createdAt'] != null
          ? DateTime.tryParse(json['createdAt'] as String) ?? DateTime.now()
          : DateTime.now(),
      updatedAt: json['updatedAt'] != null
          ? DateTime.tryParse(json['updatedAt'] as String) ?? DateTime.now()
          : DateTime.now(),
      prompt: json['prompt'] as String? ?? '',
      attachments: (json['attachments'] as List<dynamic>? ?? [])
          .map((e) => AgentAttachment.fromJson(e as Map<String, dynamic>))
          .toList(),
      status: json['status'] as String? ?? 'pending',
      progress: (json['progress'] as num?)?.toDouble() ?? 0.0,
      currentStep: json['currentStep'] as String? ?? 'Memproses...',
      logs: (json['logs'] as List<dynamic>? ?? [])
          .map((e) => AgentLog.fromJson(e as Map<String, dynamic>))
          .toList(),
      comments: (json['comments'] as List<dynamic>? ?? [])
          .map((e) => AgentComment.fromJson(e as Map<String, dynamic>))
          .toList(),
      otaVersion: json['otaVersion'] as String? ?? '',
      otaVersionCode: json['otaVersionCode'] as int? ?? 0,
      isOtaReady: json['isOtaReady'] as bool? ?? false,
    );
  }
}
