import 'package:flutter/services.dart';
import 'package:flutter_local_notifications/flutter_local_notifications.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:wakelock_plus/wakelock_plus.dart';

/// Service to handle CPU wakelocks and persistent status bar notifications
/// during long-running uploads so the upload is never killed by Android Doze Mode
/// or screen-off battery optimization.
class BackgroundUploadService {
  static final FlutterLocalNotificationsPlugin _notificationsPlugin =
      FlutterLocalNotificationsPlugin();

  static bool _isInitialized = false;
  static int _activeUploadCount = 0;
  static int _lastNotifProgress = -1;
  static DateTime _lastNotifTime = DateTime.fromMillisecondsSinceEpoch(0);
  static const MethodChannel _foregroundChannel =
      MethodChannel('com.bytex.cloudex/audio_player');
  static final Set<String> _activeTransferIds = <String>{};

  static const int _uploadNotificationId = 8881;
  static const String _channelId = 'cloudex_background_upload';
  static const String _channelName = 'CloudeX File Uploads';
  static const String _channelDesc =
      'Notifications for background file uploads to cloud storage';

  /// Initialize local notification channels
  static Future<void> init() async {
    if (_isInitialized) return;

    try {
      const AndroidInitializationSettings initializationSettingsAndroid =
          AndroidInitializationSettings('@mipmap/ic_launcher');

      const InitializationSettings initializationSettings =
          InitializationSettings(
        android: initializationSettingsAndroid,
      );

      await _notificationsPlugin.initialize(
        settings: initializationSettings,
      );

      final androidImpl =
          _notificationsPlugin.resolvePlatformSpecificImplementation<
              AndroidFlutterLocalNotificationsPlugin>();
      await androidImpl?.requestNotificationsPermission();
      _isInitialized = true;
    } catch (_) {
      _isInitialized = false;
    }
  }

  static Future<bool> _alertsEnabled() async {
    try {
      final prefs = await SharedPreferences.getInstance();
      return prefs.getBool('pref_notify_transfers') ?? true;
    } catch (_) {
      return true;
    }
  }

  /// Keep CPU awake and start sticky ongoing notification
  static Future<void> startUpload(
    String filename, {
    String? transferId,
  }) async {
    await init();
    final key = transferId ?? 'file:$filename';
    await startBackgroundTask(key, body: filename);

    try {
      await WakelockPlus.enable();
    } catch (_) {}

    if (!_isInitialized) return;
    if (!await _alertsEnabled()) return;

    _lastNotifProgress = 0;
    _lastNotifTime = DateTime.now();

    const AndroidNotificationDetails androidDetails =
        AndroidNotificationDetails(
      _channelId,
      _channelName,
      channelDescription: _channelDesc,
      importance: Importance.low,
      priority: Priority.low,
      ongoing: true,
      onlyAlertOnce: true,
      showProgress: true,
      maxProgress: 100,
      progress: 0,
      icon: '@mipmap/ic_launcher',
    );

    const NotificationDetails notifDetails =
        NotificationDetails(android: androidDetails);

    try {
      await _notificationsPlugin.show(
        id: _uploadNotificationId,
        title: 'CloudeX: Uploading...',
        body: filename,
        notificationDetails: notifDetails,
      );
    } catch (_) {}
  }

  /// Throttled notification progress update
  static Future<void> updateProgress(
    String filename,
    double progress,
    String statusText, {
    String? transferId,
  }) async {
    if (_activeTransferIds.isNotEmpty) {
      await _setForegroundTask(
        active: true,
        body: statusText.isNotEmpty ? statusText : filename,
      );
    }
    if (!_isInitialized) return;
    if (!await _alertsEnabled()) return;

    final int currentPct = (progress * 100).clamp(0, 100).toInt();
    final now = DateTime.now();

    // Throttle notification updates (min 2% delta or 1 sec elapsed) to prevent notification queue lock
    if ((currentPct - _lastNotifProgress).abs() < 2 &&
        now.difference(_lastNotifTime).inMilliseconds < 1000 &&
        currentPct < 100) {
      return;
    }

    _lastNotifProgress = currentPct;
    _lastNotifTime = now;

    final AndroidNotificationDetails androidDetails =
        AndroidNotificationDetails(
      _channelId,
      _channelName,
      channelDescription: _channelDesc,
      importance: Importance.low,
      priority: Priority.low,
      ongoing: currentPct < 100,
      onlyAlertOnce: true,
      showProgress: currentPct < 100,
      maxProgress: 100,
      progress: currentPct,
      icon: '@mipmap/ic_launcher',
    );

    final NotificationDetails notifDetails =
        NotificationDetails(android: androidDetails);

    try {
      await _notificationsPlugin.show(
        id: _uploadNotificationId,
        title: 'CloudeX ($currentPct%): $filename',
        body: statusText.isNotEmpty ? statusText : '$currentPct% complete',
        notificationDetails: notifDetails,
      );
    } catch (_) {}
  }

  /// Release wakelock and show completion notification
  static Future<void> completeUpload(
    String filename, {
    bool isSuccess = true,
    String? error,
    String? customTitle,
    String? transferId,
    bool showNotification = true,
  }) async {
    final key = transferId ?? 'file:$filename';
    await finishBackgroundTask(key);

    if (_activeUploadCount == 0) {
      try {
        await WakelockPlus.disable();
      } catch (_) {}
    }

    if (!_isInitialized) return;
    if (!showNotification || !await _alertsEnabled()) return;

    const AndroidNotificationDetails androidDetails =
        AndroidNotificationDetails(
      _channelId,
      _channelName,
      channelDescription: _channelDesc,
      importance: Importance.defaultImportance,
      priority: Priority.defaultPriority,
      ongoing: false,
      autoCancel: true,
      icon: '@mipmap/ic_launcher',
    );

    const NotificationDetails notifDetails =
        NotificationDetails(android: androidDetails);

    try {
      if (isSuccess) {
        await _notificationsPlugin.show(
          id: _uploadNotificationId,
          title: customTitle ?? 'Upload Complete ✨',
          body: filename,
          notificationDetails: notifDetails,
        );
      } else {
        await _notificationsPlugin.show(
          id: _uploadNotificationId,
          title: 'Upload Interrupted ⚠️',
          body: '$filename: ${error ?? "Data transfer error"}',
          notificationDetails: notifDetails,
        );
      }
    } catch (_) {}
  }

  static Future<void> startBackgroundTask(
    String id, {
    required String body,
  }) async {
    final wasIdle = _activeTransferIds.isEmpty;
    _activeTransferIds.add(id);
    _activeUploadCount = _activeTransferIds.length;
    if (wasIdle) {
      await _setForegroundTask(active: true, body: body);
    } else {
      await updateBackgroundTask(id, body: body);
    }
  }

  static Future<void> updateBackgroundTask(
    String id, {
    required String body,
  }) async {
    if (_activeTransferIds.contains(id)) {
      await _setForegroundTask(active: true, body: body);
    }
  }

  static Future<void> finishBackgroundTask(String id) async {
    _activeTransferIds.remove(id);
    _activeUploadCount = _activeTransferIds.length;
    if (_activeTransferIds.isEmpty) {
      await _setForegroundTask(active: false);
    } else {
      await _setForegroundTask(
        active: true,
        body: '${_activeTransferIds.length} transfers still running',
      );
    }
  }

  static Future<void> _setForegroundTask({
    required bool active,
    String? body,
  }) async {
    try {
      await _foregroundChannel.invokeMethod('setCloudSyncNotification', {
        'active': active,
        'title': 'CloudeX Transfer',
        'body': body ?? 'Finishing file transfer…',
      });
    } catch (_) {}
  }
}
