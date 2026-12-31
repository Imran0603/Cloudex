import 'package:flutter/foundation.dart';
import 'package:flutter_local_notifications/flutter_local_notifications.dart';
import 'package:shared_preferences/shared_preferences.dart';

/// Unified CloudeX & eLearning System Notification Service.
/// Delivers real Android system tray & heads-up notifications for:
/// - OTA updates & background APK download progress
/// - CloudeX Cloud file uploads, deletions, and sync events
/// - CloudeX eLearning reminders, subject enrollments, new quiz updates, and course enrollments
class OtaNotificationService {
  static final FlutterLocalNotificationsPlugin _notificationsPlugin =
      FlutterLocalNotificationsPlugin();

  static bool _isInitialized = false;

  static const int otaNotificationId = 9991;
  static const int agentNotificationId = 9992;
  static const int otaProgressNotificationId = 9993;
  static const int cloudEventNotificationId = 9994;
  static const int elearningNotificationId = 9995;

  static const String _otaChannelId = 'cloudex_ota_updates_v2';
  static const String _otaChannelName = 'CloudeX Updates (OTA)';
  static const String _otaChannelDesc =
      'Notifications and background downloads for CloudeX OTA updates';

  static const String _agentChannelId = 'cloudex_agent_bridge_v2';
  static const String _agentChannelName = 'Antigravity Studio';
  static const String _agentChannelDesc =
      'Notifications for task status and messages from Antigravity Agent';

  static const String _cloudChannelId = 'cloudex_cloud_alerts_v2';
  static const String _cloudChannelName = 'CloudeX Cloud Activity';
  static const String _cloudChannelDesc =
      'Immediate alerts for file uploads, downloads, deletions, and cloud sync';

  static const String _learnChannelId = 'cloudex_elearning_v2';
  static const String _learnChannelName = 'CloudeX eLearning';
  static const String _learnChannelDesc =
      'Quiz reminders, subject enrollment, and course activity notifications';

  static ValueNotifier<String?> onNotificationPayload =
      ValueNotifier<String?>(null);

  /// Initialize local notification channels and request Android 13+ permission.
  static Future<void> init() async {
    if (_isInitialized) return;

    const AndroidInitializationSettings androidSettings =
        AndroidInitializationSettings('@mipmap/ic_launcher');

    const DarwinInitializationSettings iosSettings =
        DarwinInitializationSettings(
      requestAlertPermission: true,
      requestBadgePermission: true,
      requestSoundPermission: true,
    );

    const InitializationSettings initSettings = InitializationSettings(
      android: androidSettings,
      iOS: iosSettings,
    );

    try {
      await _notificationsPlugin.initialize(
        settings: initSettings,
        onDidReceiveNotificationResponse: (NotificationResponse response) {
          if (response.payload != null && response.payload!.isNotEmpty) {
            onNotificationPayload.value = response.payload;
          }
        },
      );

      final iosImpl =
          _notificationsPlugin.resolvePlatformSpecificImplementation<
              IOSFlutterLocalNotificationsPlugin>();
      await iosImpl?.requestPermissions(
        alert: true,
        badge: true,
        sound: true,
      );

      final androidImpl =
          _notificationsPlugin.resolvePlatformSpecificImplementation<
              AndroidFlutterLocalNotificationsPlugin>();
      if (androidImpl != null) {
        await androidImpl.requestNotificationsPermission();
        // Explicitly register high-priority channels so Xiaomi HyperOS / Android 13+ displays them reliably
        await androidImpl.createNotificationChannel(
          const AndroidNotificationChannel(
            _otaChannelId,
            _otaChannelName,
            description: _otaChannelDesc,
            importance: Importance.max,
            enableVibration: true,
            playSound: true,
          ),
        );
        await androidImpl.createNotificationChannel(
          const AndroidNotificationChannel(
            _cloudChannelId,
            _cloudChannelName,
            description: _cloudChannelDesc,
            importance: Importance.max,
            enableVibration: true,
            playSound: true,
          ),
        );
        await androidImpl.createNotificationChannel(
          const AndroidNotificationChannel(
            _learnChannelId,
            _learnChannelName,
            description: _learnChannelDesc,
            importance: Importance.max,
            enableVibration: true,
            playSound: true,
          ),
        );
        try {
          await androidImpl.deleteNotificationChannel(channelId: _agentChannelId);
          await androidImpl.deleteNotificationChannel(channelId: 'cloudex_agent_bridge_v1');
        } catch (_) {}
      }
      _isInitialized = true;
      try {
        final launchDetails =
            await _notificationsPlugin.getNotificationAppLaunchDetails();
        final launchPayload = launchDetails?.notificationResponse?.payload;
        if ((launchDetails?.didNotificationLaunchApp ?? false) &&
            launchPayload != null &&
            launchPayload.isNotEmpty) {
          onNotificationPayload.value = launchPayload;
        }
      } catch (_) {}
    } catch (e) {
      debugPrint('[OtaNotificationService] init failed: $e');
    }
  }

  /// Post a high-priority OTA update available notification once per [versionCode]
  /// (shares deduplication key with native Android [OtaBackgroundCheckJobService]).
  static Future<void> notifyUpdateAvailableOnce({
    required int versionCode,
    required String versionName,
    required String notes,
  }) async {
    if (!await _prefEnabled('pref_notify_ota')) return;
    try {
      final prefs = await SharedPreferences.getInstance();
      final lastCode = prefs.getInt('last_notified_ota_version_code') ?? 0;
      if (versionCode <= lastCode) return;
      await showUpdateReadyNotification(
        versionName: versionName,
        notes: notes,
      );
      await prefs.setInt('last_notified_ota_version_code', versionCode);
    } catch (e) {
      debugPrint('[OtaNotificationService] notifyUpdateAvailableOnce error: $e');
    }
  }

  static Future<bool> _prefEnabled(String key) async {
    try {
      final prefs = await SharedPreferences.getInstance();
      return prefs.getBool(key) ?? true;
    } catch (_) {
      return true;
    }
  }

  /// Show heads-up banner when an OTA build is completed and ready to install.
  static Future<void> showUpdateReadyNotification({
    required String versionName,
    required String notes,
    String? apkFilePath,
  }) async {
    if (!await _prefEnabled('pref_notify_ota')) return;
    await init();

    final AndroidNotificationDetails androidDetails =
        AndroidNotificationDetails(
      _otaChannelId,
      _otaChannelName,
      channelDescription: _otaChannelDesc,
      importance: Importance.max,
      priority: Priority.high,
      showWhen: true,
      enableVibration: true,
      playSound: true,
      category: AndroidNotificationCategory.status,
      styleInformation: BigTextStyleInformation(
        notes.isNotEmpty
            ? '$notes\n\nTap to install now.'
            : 'A new version is ready to install on your device.',
        contentTitle: 'CloudeX Update Ready (v$versionName)',
        summaryText: 'CloudeX OTA',
      ),
    );

    try {
      await _notificationsPlugin.show(
        id: otaNotificationId,
        title: 'CloudeX Update Ready (v$versionName)',
        body: apkFilePath != null
            ? 'Download complete! Tap to install v$versionName.'
            : 'A new update is available. Tap to download.',
        notificationDetails: NotificationDetails(
          android: androidDetails,
          iOS: const DarwinNotificationDetails(
            presentAlert: true,
            presentBadge: true,
            presentSound: true,
          ),
        ),
        payload: apkFilePath != null
            ? 'ota_install_file:$apkFilePath'
            : 'ota_install',
      );
    } catch (_) {}
  }

  /// Ongoing Android progress notification for background OTA APK download.
  static Future<void> showOtaDownloadProgress({
    required String versionName,
    required int progressPercent,
    String? detail,
  }) async {
    await init();

    final AndroidNotificationDetails androidDetails =
        AndroidNotificationDetails(
      _otaChannelId,
      _otaChannelName,
      channelDescription: _otaChannelDesc,
      importance: Importance.low,
      priority: Priority.low,
      onlyAlertOnce: true,
      ongoing: progressPercent < 100,
      showProgress: true,
      maxProgress: 100,
      progress: progressPercent.clamp(0, 100),
      category: AndroidNotificationCategory.progress,
    );

    try {
      await _notificationsPlugin.show(
        id: otaProgressNotificationId,
        title: 'Downloading CloudeX v$versionName',
        body: detail ?? '$progressPercent% downloaded in background',
        notificationDetails: NotificationDetails(
          android: androidDetails,
          iOS: const DarwinNotificationDetails(
            presentAlert: true,
            presentBadge: true,
            presentSound: true,
          ),
        ),
        payload: 'ota_install',
      );
    } catch (_) {}
  }

  static Future<void> cancelOtaDownloadProgress() async {
    try {
      await _notificationsPlugin.cancel(id: otaProgressNotificationId);
    } catch (_) {}
  }

  /// Post a real system notification for CloudeX Cloud events (upload done, delete, sync).
  static Future<void> showCloudNotification({
    required String title,
    required String body,
    String payload = 'open_cloud',
  }) async {
    final lower = '${title.toLowerCase()} ${payload.toLowerCase()}';
    final isFriendOrShare =
        lower.contains('friend') || lower.contains('share');
    final prefKey =
        isFriendOrShare ? 'pref_notify_friends' : 'pref_notify_transfers';
    if (!await _prefEnabled(prefKey)) return;
    await init();

    const AndroidNotificationDetails androidDetails =
        AndroidNotificationDetails(
      _cloudChannelId,
      _cloudChannelName,
      channelDescription: _cloudChannelDesc,
      importance: Importance.max,
      priority: Priority.max,
      showWhen: true,
      enableVibration: true,
      playSound: true,
      onlyAlertOnce: false,
      category: AndroidNotificationCategory.status,
    );

    try {
      await _notificationsPlugin.show(
        id: cloudEventNotificationId,
        title: title,
        body: body,
        notificationDetails: const NotificationDetails(
          android: androidDetails,
          iOS: DarwinNotificationDetails(
            presentAlert: true,
            presentBadge: true,
            presentSound: true,
          ),
        ),
        payload: payload,
      );
    } catch (_) {}
  }

  /// Post a real system notification for CloudeX eLearning events
  /// (subject enrollment, quiz reminder, new quiz update, student enrolled).
  static Future<void> showELearningNotification({
    required String title,
    required String body,
    String payload = 'open_elearning',
  }) async {
    await init();

    final AndroidNotificationDetails androidDetails =
        AndroidNotificationDetails(
      _learnChannelId,
      _learnChannelName,
      channelDescription: _learnChannelDesc,
      importance: Importance.high,
      priority: Priority.high,
      showWhen: true,
      enableVibration: true,
      playSound: true,
      styleInformation: BigTextStyleInformation(
        body,
        contentTitle: title,
        summaryText: 'CloudeX eLearning',
      ),
    );

    try {
      await _notificationsPlugin.show(
        id: elearningNotificationId,
        title: title,
        body: body,
        notificationDetails: NotificationDetails(
          android: androidDetails,
          iOS: const DarwinNotificationDetails(
            presentAlert: true,
            presentBadge: true,
            presentSound: true,
          ),
        ),
        payload: payload,
      );
    } catch (_) {}
  }

  /// Show heads-up banner for agent comment or major milestone update.
  static Future<void> showAgentMessageNotification({
    required String title,
    required String message,
    String? taskId,
  }) async {
    await init();

    final AndroidNotificationDetails androidDetails =
        AndroidNotificationDetails(
      _agentChannelId,
      _agentChannelName,
      channelDescription: _agentChannelDesc,
      importance: Importance.high,
      priority: Priority.high,
      showWhen: true,
      enableVibration: true,
      playSound: true,
      styleInformation: BigTextStyleInformation(
        message,
        contentTitle: title,
        summaryText: 'Antigravity Studio',
      ),
    );

    try {
      await _notificationsPlugin.show(
        id: agentNotificationId,
        title: title,
        body: message,
        notificationDetails: NotificationDetails(
          android: androidDetails,
          iOS: const DarwinNotificationDetails(
            presentAlert: true,
            presentBadge: true,
            presentSound: true,
          ),
        ),
        payload: taskId != null ? 'open_task:$taskId' : 'open_studio',
      );
    } catch (_) {}
  }

  /// Show a local heads-up reminder notification for a CloudeX Task.
  static Future<void> showTaskReminderNotification({
    required String taskId,
    required String title,
    required String body,
  }) async {
    await init();

    const AndroidNotificationDetails androidDetails = AndroidNotificationDetails(
      'cloudex_task_reminders_v1',
      'CloudeX Task Reminders',
      channelDescription: 'Due date alerts and reminders from CloudeX Task',
      importance: Importance.high,
      priority: Priority.high,
      showWhen: true,
      enableVibration: true,
      playSound: true,
    );

    try {
      await _notificationsPlugin.show(
        id: 9996 + (taskId.hashCode.abs() % 200),
        title: title,
        body: body,
        notificationDetails: const NotificationDetails(
          android: androidDetails,
          iOS: DarwinNotificationDetails(
            presentAlert: true,
            presentBadge: true,
            presentSound: true,
          ),
        ),
        payload: 'open_task:$taskId',
      );
    } catch (_) {}
  }
}
