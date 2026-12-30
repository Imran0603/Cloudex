import 'dart:async';
import 'dart:io';
import 'dart:ui' show PlatformDispatcher;
import 'package:flutter/foundation.dart' show FlutterError, debugPrint, kIsWeb;
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:provider/provider.dart';
import 'package:receive_sharing_intent/receive_sharing_intent.dart';
import 'theme/app_theme.dart';
import 'services/cloud_state.dart';
import 'screens/home_screen.dart';
import 'screens/gallery_screen.dart';
import 'screens/library_screen.dart';
import 'screens/media_space_screen.dart';
import 'screens/docs_space_screen.dart';
import 'screens/music_studio_screen.dart';
import 'screens/storage_manager_screen.dart';
import 'screens/trash_screen.dart';
import 'screens/private_vault_screen.dart';
import 'screens/friends_sharing_screen.dart';
import 'screens/chat_conversation_screen.dart';
import 'screens/profile_screen.dart';
import 'screens/learning_hub_screen.dart';
import 'screens/learn_play_screen.dart';
import 'screens/learn_math_labs_screen.dart';
import 'screens/learn_simulators_screen.dart';
import 'screens/learn_codelab_studio_screen.dart';
import 'screens/learn_arcade_modes_screen.dart';
import 'screens/learn_all_quiz_sandbox_screen.dart';
import 'screens/learn_analytics_screen.dart';
import 'screens/learn_profile_screen.dart';
import 'screens/learn_social_screens.dart';
import 'screens/btx_quiz_demo_lab_screen.dart';
import 'screens/linked_devices_screen.dart';
import 'studio/studio_multi_board.dart';
import 'package:flutter/gestures.dart';
import 'widgets/ai_smart_name_dialog.dart';
import 'widgets/liquid_glass.dart';
import 'widgets/liquid_optical_field.dart';
import 'widgets/liquid_navbar.dart';
import 'widgets/now_playing_sheet.dart';
import 'services/bytex_audio_playback_service.dart';
import 'widgets/adaptive_layout.dart';
import 'widgets/incoming_share_dialog.dart';
import 'widgets/incoming_call_overlay.dart';
import 'services/background_upload_service.dart';
import 'models/messenger_models.dart';
import 'services/messenger_service.dart';
import 'services/ota_notification_service.dart';
import 'services/ota_update_service.dart';
import 'services/system_notice_service.dart';
import 'services/remote_ui_config_service.dart';
import 'services/appearance_service.dart';
import 'services/account_service.dart';
import 'services/social_media_download_service.dart';
import 'services/video_metadata_service.dart';
import 'services/cloud_op_queue.dart';
import 'services/device_performance_service.dart';
import 'screens/cloudex_auth_screen.dart';
import 'screens/onboarding_screen.dart';
import 'screens/version_history_screen.dart';
import 'screens/btx_studio_screen.dart';
import 'screens/webrtc_call_screen.dart';
import 'services/webrtc_call_service.dart';

final GlobalKey<NavigatorState> rootNavigatorKey = GlobalKey<NavigatorState>();

void main() async {
  WidgetsFlutterBinding.ensureInitialized();
  // Initialize Adaptive Hardware + Live Frame-Time & Memory-Pressure Engine
  // (profiles RAM, CPU clock/cores, GPU renderer & Android performance class,
  // decoupling RAM cache limits from GPU visual tier).
  await DevicePerformanceService.instance.initialize();
  // Prevent unhandled async / network / player exceptions from force-closing the app
  FlutterError.onError = (FlutterErrorDetails details) {
    FlutterError.presentError(details);
    debugPrint('[CloudeX FlutterError] ${details.exception}');
  };
  PlatformDispatcher.instance.onError = (Object error, StackTrace stack) {
    debugPrint('[CloudeX UnhandledAsync] $error');
    return true;
  };
  GestureBinding.instance.pointerRouter.addGlobalRoute((event) {
    if (event is PointerDownEvent) {
      CompactActionSheet.lastTapGlobalPosition = event.position;
    }
  });
  unawaited(VideoMetadataService().warmDiskCacheIndex());
  unawaited(CloudOpQueue.instance.ensureLoaded());
  unawaited(SystemChrome.setEnabledSystemUIMode(SystemUiMode.immersiveSticky));
  SystemChrome.setSystemUIOverlayStyle(
    const SystemUiOverlayStyle(
      statusBarColor: Colors.transparent,
      statusBarIconBrightness: Brightness.light,
      systemNavigationBarColor: Colors.transparent,
      systemNavigationBarIconBrightness: Brightness.light,
    ),
  );

  final cloudState = CloudState();
  final appearance = AppearanceService();
  final accountService = AccountService.instance;
  final remoteUiConfig = RemoteUiConfigService();

  // Run only fast local state restoration in parallel so Flutter renders frame 1
  // immediately without waiting for network calls or notification permissions.
  await Future.wait([
    LiquidGlassShader.init().catchError((_) {}),
    cloudState.init(syncRemote: false),
    appearance.initialize(),
    accountService.ensureInitialized(),
  ]);

  await cloudState.reloadCredentialsFromStorage(syncRemote: false);
  await remoteUiConfig.initialize(
    repoId: OtaUpdateService.systemOtaRepoId,
    token: '',
    installedVersionCode: OtaUpdateService.currentVersionCode,
  );

  accountService.addListener(() {
    unawaited(cloudState.reloadCredentialsFromStorage());
    unawaited(MessengerService.instance.initializeForCurrentAccount());
  });

  runApp(
    MultiProvider(
      providers: [
        ChangeNotifierProvider.value(value: cloudState),
        ChangeNotifierProvider.value(value: remoteUiConfig),
        ChangeNotifierProvider.value(value: appearance),
        ChangeNotifierProvider.value(value: accountService),
        ChangeNotifierProvider.value(value: DevicePerformanceService.instance),
      ],
      child: const BytexCloudApp(),
    ),
  );

  // Defer notification setup, remote file sync, messenger socket, and OTA check
  // until after the first frame is drawn on screen.
  WidgetsBinding.instance.addPostFrameCallback((_) {
    unawaited(BackgroundUploadService.init().catchError((_) {}));
    unawaited(OtaNotificationService.init().catchError((_) {}));
    unawaited(cloudState.refreshFiles());
    unawaited(SocialBackgroundQueueService.instance.restoreQueue(cloudState));
    unawaited(MessengerService.instance.initializeForCurrentAccount());
    unawaited(
      OtaUpdateService.getInstalledVersion().then(
        (_) => remoteUiConfig.refresh(),
      ),
    );
  });
}

Widget? _resolveStudioScreen() {
  if (!kIsWeb) return null;
  final board = Uri.base.queryParameters['studioBoard'];
  const validBoards = {
    'drafts', 'app_all', 'app_cloud', 'learn_home', 'learn_subject',
    'learn_play', 'learn_save', 'learn_profile', 'app_quiz_types',
    'app_quiz_patterns',
  };
  if (board != null && validBoards.contains(board)) {
    return StudioMultiBoard(initialBoard: board);
  }
  final name = Uri.base.queryParameters['studioScreen'];
  if (name == null || name.isEmpty) return null;
  switch (name) {
    case 'home': return const HomeScreen();
    case 'gallery': return const GalleryScreen();
    case 'library': return const LibraryScreen();
    case 'pc_link': return const PcCloudLinkScreen();
    case 'docs_space': return const DocsSpaceScreen();
    case 'music_studio': return const MusicStudioScreen();
    case 'storage_manager': return const StorageManagerScreen();
    case 'trash': return const TrashScreen();
    case 'private_vault': return const PrivateVaultScreen();
    case 'friends_sharing': return const FriendsSharingScreen();
    case 'profile': return const ProfileScreen();
    case 'auth': return const CloudeXAuthScreen(isFirstTimeSetup: true);
    case 'onboarding': return OnboardingScreen(onCompleted: () {});
    case 'learning_hub': return const LearningHubScreen();
    case 'learn_play': return const LearnPlayScreen();
    case 'learn_math_labs': return const LearnMathLabsScreen();
    case 'learn_simulators': return const LearnSimulatorsScreen();
    case 'learn_codelab': return const LearnCodeLabStudioScreen();
    case 'learn_arcade': return const LearnArcadeModesScreen();
    case 'learn_all_quiz_sandbox': return const LearnAllQuizSandboxScreen();
    case 'learn_analytics': return const LearnAnalyticsScreen();
    case 'learn_profile': return const LearnProfileScreen();
    case 'btx_studio': return const BtxStudioScreen();
    case 'btx_demo_lab': return const BtxQuizDemoLabScreen();
    case 'learn_groups': return const LearnStudyGroupsScreen();
    case 'learn_leaderboard': return const LearnLeaderboardScreen();
    case 'linked_devices': return const LinkedDevicesScreen();
    default: return null;
  }
}

class BytexCloudApp extends StatelessWidget {
  final Widget? homeOverride;

  const BytexCloudApp({super.key, this.homeOverride});

  @override
  Widget build(BuildContext context) {
    final appearance = context.watch<AppearanceService>();
    final accountService = context.watch<AccountService>();
    final studioOverride = _resolveStudioScreen();
    final effectiveOverride = homeOverride ?? studioOverride;
    final showFirstTimeSetup = effectiveOverride == null &&
        !kIsWeb &&
        !accountService.hasCompletedFirstTimeSetup &&
        !accountService.account.isSignedIn;

    return MaterialApp(
      navigatorKey: rootNavigatorKey,
      title: 'CloudeX',
      debugShowCheckedModeBanner: false,
      scrollBehavior: const MaterialScrollBehavior().copyWith(
        scrollbars: false,
      ),
      locale: const Locale('en'),
      themeMode: appearance.themeMode,
      theme: AppTheme.lightThemeWithAccent(
        appearance.lightAccentColor,
      ).copyWith(
        scrollbarTheme: const ScrollbarThemeData(
          thickness: WidgetStatePropertyAll(0),
          thumbVisibility: WidgetStatePropertyAll(false),
          trackVisibility: WidgetStatePropertyAll(false),
        ),
      ),
      darkTheme: AppTheme.darkThemeWithAccent(
        appearance.accentColor,
      ).copyWith(
        scrollbarTheme: const ScrollbarThemeData(
          thickness: WidgetStatePropertyAll(0),
          thumbVisibility: WidgetStatePropertyAll(false),
          trackVisibility: WidgetStatePropertyAll(false),
        ),
      ),
      builder: (context, child) {
        return LiquidOpticalFieldScope(
          child: IncomingCallOverlay(
            navigatorKey: rootNavigatorKey,
            child: SystemNoticeOverlay(
              child: CloudexFloatingMessenger(
                child: child ?? const SizedBox.shrink(),
              ),
            ),
          ),
        );
      },
      home: effectiveOverride ??
          AnimatedSwitcher(
            duration: const Duration(milliseconds: 350),
            child: showFirstTimeSetup
                ? const _FirstTimeEntryFlow(
                    key: ValueKey('first_time_entry'),
                  )
                : const RootNavigationContainer(
                    key: ValueKey('root_nav'),
                  ),
          ),
    );
  }
}

/// First-time install flow: shows [OnboardingScreen] (with top-right Skip)
/// once on fresh install, then smoothly transitions to [CloudeXAuthScreen].
class _FirstTimeEntryFlow extends StatefulWidget {
  const _FirstTimeEntryFlow({super.key});

  @override
  State<_FirstTimeEntryFlow> createState() => _FirstTimeEntryFlowState();
}

class _FirstTimeEntryFlowState extends State<_FirstTimeEntryFlow> {
  bool? _onboardingCompleted;

  @override
  void initState() {
    super.initState();
    _loadOnboardingState();
  }

  Future<void> _loadOnboardingState() async {
    final completed = await OnboardingScreen.hasCompleted();
    if (!mounted) return;
    setState(() => _onboardingCompleted = completed);
  }

  @override
  Widget build(BuildContext context) {
    final completed = _onboardingCompleted;
    if (completed == null) {
      final isDark = Theme.of(context).brightness == Brightness.dark;
      return Scaffold(
        backgroundColor:
            isDark ? const Color(0xFF000000) : const Color(0xFFF6F7F9),
      );
    }

    return AnimatedSwitcher(
      duration: const Duration(milliseconds: 320),
      switchInCurve: Curves.easeOutCubic,
      switchOutCurve: Curves.easeInCubic,
      child: completed
          ? const CloudeXAuthScreen(
              key: ValueKey('first_time_auth'),
              isFirstTimeSetup: true,
            )
          : OnboardingScreen(
              key: const ValueKey('first_time_onboarding'),
              onCompleted: () {
                if (!mounted) return;
                setState(() => _onboardingCompleted = true);
              },
            ),
    );
  }
}

class RootNavigationContainer extends StatefulWidget {
  const RootNavigationContainer({super.key});

  @override
  State<RootNavigationContainer> createState() =>
      _RootNavigationContainerState();
}

class _RootNavigationContainerState extends State<RootNavigationContainer> {
  int _currentIndex = 0;
  late final PageController _pageController;
  StreamSubscription? _intentSub;

  @override
  void initState() {
    super.initState();
    _pageController = PageController();
    _initSharingListener();
  }

  void _selectPage(int index, {required bool animate}) {
    if (index == _currentIndex) return;
    setState(() => _currentIndex = index);
    if (animate) {
      _pageController.animateToPage(
        index,
        duration: const Duration(milliseconds: 460),
        curve: Curves.easeInOutCubic,
      );
    } else {
      _pageController.jumpToPage(index);
    }
  }

  static const MethodChannel _btxIntentChannel =
      MethodChannel('com.bytex.cloudex/btx_intent');

  void _initSharingListener() {
    if (kIsWeb) return;
    // Listen for shared media while app is running in foreground/background
    _intentSub = ReceiveSharingIntent.instance.getMediaStream().listen(
        (List<SharedMediaFile> value) {
      if (value.isNotEmpty && mounted) {
        IncomingShareDialog.show(context, value);
      }
    }, onError: (err) {
      debugPrint("ReceiveSharingIntent error: $err");
    });

    // Listen for .btx files or OTA update notification taps via Android Intent
    _btxIntentChannel.setMethodCallHandler((call) async {
      if (call.method == 'onBtxFileReceived' &&
          call.arguments is String &&
          mounted) {
        final path = call.arguments as String;
        if (path.isNotEmpty) {
          await BtxStudioScreen.launchImportFlowWithFile(context, File(path));
        }
      } else if (call.method == 'onOpenOtaUpdate' && mounted) {
        Navigator.of(context).push(
          MaterialPageRoute(builder: (_) => const VersionHistoryScreen()),
        );
      } else if (call.method == 'onOpenMusicPlayer' && mounted) {
        _openActiveMusicPlayerFromNotification();
      } else if (call.method == 'onIncomingVirtualCallDial' &&
          call.arguments is Map &&
          mounted) {
        final args = Map<String, dynamic>.from(call.arguments as Map);
        unawaited(_launchVirtualNumberCall(
          args['number']?.toString() ?? '',
          isVideo: args['isVideo'] == true,
        ));
      } else if (call.method == 'onOpenChatThread' && mounted) {
        if (call.arguments is Map) {
          final m = Map<String, dynamic>.from(call.arguments as Map);
          unawaited(_openNotifiedChatThread(
            m['threadId']?.toString() ?? '',
            senderNameHint: m['senderName']?.toString() ?? '',
            senderAvatarHint: m['senderAvatarUrl']?.toString() ?? '',
          ));
        } else if (call.arguments is String) {
          unawaited(_openNotifiedChatThread(call.arguments as String));
        }
      } else if (call.method == 'onIncomingCallAction' &&
          call.arguments is Map &&
          mounted) {
        unawaited(_handleNotifiedCallAction(
          Map<String, dynamic>.from(call.arguments as Map),
        ));
      } else if (call.method == 'onMemoryTrim' && call.arguments is num) {
        DevicePerformanceService.instance
            .handleNativeMemoryTrim((call.arguments as num).toInt());
      }
    });

    // Get shared media / .btx file / OTA notification intent when launched cold
    WidgetsBinding.instance.addPostFrameCallback((_) {
      ReceiveSharingIntent.instance
          .getInitialMedia()
          .then((List<SharedMediaFile> value) {
        if (value.isNotEmpty && mounted) {
          IncomingShareDialog.show(context, value);
          ReceiveSharingIntent.instance.reset();
        }
      });
      _btxIntentChannel.invokeMethod<String>('getInitialBtxFile').then((path) {
        if (path != null && path.isNotEmpty && mounted) {
          BtxStudioScreen.launchImportFlowWithFile(context, File(path));
        }
      }).catchError((_) {});
      _btxIntentChannel.invokeMethod<bool>('getInitialOtaOpen').then((open) {
        if (open == true && mounted) {
          Navigator.of(context).push(
            MaterialPageRoute(builder: (_) => const VersionHistoryScreen()),
          );
        }
      }).catchError((_) {});
      _btxIntentChannel
          .invokeMethod<bool>('getInitialMusicPlayerOpen')
          .then((open) {
        if (open == true && mounted) {
          _openActiveMusicPlayerFromNotification();
        }
      }).catchError((_) {});
      _btxIntentChannel
          .invokeMapMethod<String, dynamic>('getInitialVirtualCallDial')
          .then((dial) {
        if (dial != null && mounted) {
          unawaited(_launchVirtualNumberCall(
            dial['number']?.toString() ?? '',
            isVideo: dial['isVideo'] == true,
          ));
        }
      }).catchError((_) {});
      _btxIntentChannel
          .invokeMapMethod<String, dynamic>('getInitialMessengerLaunch')
          .then((launch) {
        if (launch == null || !mounted) return;
        final callAct = launch['callAction'];
        if (callAct is Map) {
          unawaited(_handleNotifiedCallAction(
            Map<String, dynamic>.from(callAct),
          ));
          return;
        }
        final chatMeta = launch['chatMeta'];
        final tid = launch['threadId']?.toString() ?? '';
        if (chatMeta is Map) {
          final m = Map<String, dynamic>.from(chatMeta);
          final metaTid = (m['threadId']?.toString() ?? '').trim();
          if (metaTid.isNotEmpty) {
            unawaited(_openNotifiedChatThread(
              metaTid,
              senderNameHint: m['senderName']?.toString() ?? '',
              senderAvatarHint: m['senderAvatarUrl']?.toString() ?? '',
            ));
            return;
          }
        }
        if (tid.isNotEmpty) {
          unawaited(_openNotifiedChatThread(tid));
        }
      }).catchError((_) {});
    });
  }

  bool _isMusicSheetOpenFromNotif = false;

  void _openActiveMusicPlayerFromNotification() {
    if (!mounted ||
        kIsWeb ||
        _isMusicSheetOpenFromNotif ||
        NowPlayingSheet.isOpen) {
      return;
    }
    final playback = BytexAudioPlaybackService.instance;
    final track = playback.currentTrack;
    if (track == null) return;
    _isMusicSheetOpenFromNotif = true;
    showModalBottomSheet<void>(
      context: context,
      isScrollControlled: true,
      backgroundColor: Colors.transparent,
      builder: (ctx) => NowPlayingSheet(
        playbackService: playback,
        initialFile: track,
        playlist: playback.playlist.isNotEmpty ? playback.playlist : [track],
        onPlayFile: (f) => playback.playTrack(
          track: f,
          playlist: playback.playlist.isNotEmpty ? playback.playlist : [f],
        ),
      ),
    ).whenComplete(() {
      _isMusicSheetOpenFromNotif = false;
    });
  }

  Future<void> _openNotifiedChatThread(
    String threadId, {
    String senderNameHint = '',
    String senderAvatarHint = '',
  }) async {
    final cleanTid = threadId.trim();
    if (cleanTid.isEmpty || !mounted) return;

    if (AccountService.instance.account.cloudexId.isEmpty) {
      try {
        await AccountService.instance.ensureInitialized();
      } catch (_) {}
    }
    await MessengerService.instance.initializeForCurrentAccount();
    if (!mounted) return;

    // Already viewing this exact conversation — do not push a duplicate screen.
    if (MessengerService.instance.activeOpenThreadId == cleanTid) {
      return;
    }

    final nav = rootNavigatorKey.currentState ?? Navigator.of(context);
    void openConversation(ChatPeer peer, String tid) {
      nav.push(
        MaterialPageRoute(
          builder: (_) => ChatConversationScreen(
            peer: peer,
            threadIdOverride: tid,
          ),
        ),
      );
    }

    ChatThreadSummary? thread = MessengerService.instance.threadById(cleanTid);
    if (thread == null) {
      // Try matching by peer cloudexId in case threadId is a direct peer ID
      for (final t in MessengerService.instance.threads) {
        if (t.peer.cloudexId == cleanTid) {
          thread = t;
          break;
        }
      }
    }
    if (thread == null) {
      // Quick bootstrap attempt on cold start so real peer profile loads when online
      try {
        await MessengerService.instance
            .bootstrap(quiet: true)
            .timeout(const Duration(milliseconds: 1800));
      } catch (_) {}
      if (!mounted) return;
      thread = MessengerService.instance.threadById(cleanTid);
    }

    if (thread != null) {
      openConversation(thread.peer, thread.threadId);
      return;
    }

    final cleanHintName = senderNameHint.trim();
    final cleanHintAvatar = senderAvatarHint.trim();

    if (cleanTid.startsWith('saved__')) {
      final savedPeer = MessengerService.instance.savedMessagesPeerForCurrentUser();
      openConversation(savedPeer, cleanTid);
      return;
    }

    if (cleanTid.startsWith('grp_')) {
      openConversation(
        ChatPeer(
          cloudexId: cleanTid,
          username: cleanTid,
          displayName: cleanHintName.isNotEmpty ? cleanHintName : 'Group Chat',
          avatarUrl: cleanHintAvatar,
        ),
        cleanTid,
      );
      return;
    }

    if (cleanTid.contains('__')) {
      final myId = AccountService.instance.account.cloudexId;
      final parts = cleanTid.split('__').where((s) => s.trim().isNotEmpty).toList();
      final peerId = parts.firstWhere(
        (p) => p != myId,
        orElse: () => parts.isNotEmpty ? parts.first : '',
      );
      if (peerId.isNotEmpty) {
        openConversation(
          ChatPeer(
            cloudexId: peerId,
            username: peerId.toLowerCase(),
            displayName: cleanHintName.isNotEmpty ? cleanHintName : peerId,
            avatarUrl: cleanHintAvatar,
          ),
          cleanTid,
        );
        return;
      }
    }

    // Direct peerId fallback (never dump user onto generic Friends list when a specific thread/peer was tapped)
    openConversation(
      ChatPeer(
        cloudexId: cleanTid,
        username: cleanTid.toLowerCase(),
        displayName: cleanHintName.isNotEmpty ? cleanHintName : cleanTid,
        avatarUrl: cleanHintAvatar,
      ),
      cleanTid,
    );
  }

  Future<void> _handleNotifiedCallAction(Map<String, dynamic> action) async {
    final callId = action['callId']?.toString() ?? '';
    final callerId = action['callerId']?.toString() ?? '';
    final callerName = action['callerName']?.toString() ?? 'CloudeX Caller';
    final isVideo = action['isVideo'] == true;
    final autoAnswer = action['autoAnswer'] == true;
    if (callId.isEmpty || !mounted) return;
    final sig = IncomingCallSignal(
      callId: callId,
      callerId: callerId,
      callerName: callerName,
      calleeId: AccountService.instance.account.cloudexId,
      calleeName: AccountService.instance.account.displayName,
      callType: isVideo ? 'video' : 'audio',
      createdAtMs: DateTime.now().millisecondsSinceEpoch,
    );
    if (autoAnswer) {
      MessengerService.instance.clearIncomingCall(callId);
      final ok = await WebRtcCallService.instance.acceptIncomingCall(sig);
      if (ok && mounted) {
        Navigator.of(context).push(
          MaterialPageRoute(builder: (_) => const WebRtcCallScreen()),
        );
      }
    } else {
      // Immediately render the full Answer/Decline incoming call overlay
      // even on cold start before network bootstrap finishes.
      MessengerService.instance.presentIncomingCall(sig);
      unawaited(MessengerService.instance.bootstrap(quiet: true));
    }
  }

  Future<void> _launchVirtualNumberCall(
    String number, {
    bool isVideo = false,
  }) async {
    final clean = number.trim();
    if (clean.isEmpty || !mounted) return;
    final ok = await WebRtcCallService.instance
        .startCallByVirtualNumber(clean, isVideo: isVideo);
    if (ok && mounted) {
      Navigator.of(context).push(
        MaterialPageRoute(builder: (_) => const WebRtcCallScreen()),
      );
    }
  }

  @override
  void dispose() {
    _intentSub?.cancel();
    _pageController.dispose();
    super.dispose();
  }

  final List<Widget> _screens = const [
    _KeepAlivePage(child: HomeScreen()),
    _KeepAlivePage(child: GalleryScreen()),
    _KeepAlivePage(child: LibraryScreen()),
  ];

  @override
  Widget build(BuildContext context) {
    final motionEnabled =
        context.watch<RemoteUiConfigService>().config.animationsEnabled &&
            !context.watch<AppearanceService>().reduceMotion &&
            !MediaQuery.disableAnimationsOf(context);
    final palette = AppPalette.of(context);
    final useSidebar = AdaptiveLayout.useSidebarRail(context);
    final cloudState = context.watch<CloudState>();
    final acc = context.watch<AccountService>().account;
    const quota8Tb = 8 * 1024 * 1024 * 1024 * 1024;
    final usedFrac = cloudState.totalStorageBytes > 0
        ? (cloudState.totalStorageBytes / quota8Tb).clamp(0.03, 1.0)
        : 0.0;

    final pageView = ValueListenableBuilder<bool>(
      valueListenable: CloudState.shellSwipeLocked,
      builder: (_, swipeLocked, __) => PageView(
        controller: _pageController,
        physics: swipeLocked
            ? const NeverScrollableScrollPhysics()
            : const BouncingScrollPhysics(),
        onPageChanged: (index) {
          if (index != _currentIndex) setState(() => _currentIndex = index);
        },
        children: _screens,
      ),
    );

    if (useSidebar) {
      return Scaffold(
        backgroundColor: palette.background,
        body: Row(
          children: [
            TabletNavigationRail(
              currentIndex: _currentIndex,
              onIndexChanged: (i) => _selectPage(i, animate: motionEnabled),
              storageLabel: cloudState.formattedTotalStorage,
              storageFraction: usedFrac,
              userLabel: acc.displayName.isNotEmpty
                  ? acc.displayName
                  : (acc.username.isNotEmpty ? acc.username : 'Account'),
              onProfileTap: () => Navigator.of(context).push(
                MaterialPageRoute(builder: (_) => const ProfileScreen()),
              ),
              workspaces: [
                TabletSidebarDestination(
                  icon: Icons.school_rounded,
                  label: 'eLearning',
                  onTap: () => Navigator.of(context).push(
                    MaterialPageRoute(builder: (_) => const LearningHubScreen()),
                  ),
                ),
                TabletSidebarDestination(
                  icon: Icons.chat_bubble_rounded,
                  label: 'Cloudhat Chat',
                  onTap: () => Navigator.of(context).push(
                    MaterialPageRoute(
                        builder: (_) => const FriendsSharingScreen()),
                  ),
                ),
                TabletSidebarDestination(
                  icon: Icons.computer_rounded,
                  label: 'PC Cloud Link',
                  onTap: () => Navigator.of(context).push(
                    MaterialPageRoute(
                        builder: (_) => const PcCloudLinkScreen()),
                  ),
                ),
                TabletSidebarDestination(
                  icon: Icons.description_rounded,
                  label: 'Docs Space',
                  onTap: () => Navigator.of(context).push(
                    MaterialPageRoute(builder: (_) => const DocsSpaceScreen()),
                  ),
                ),
                TabletSidebarDestination(
                  icon: Icons.music_note_rounded,
                  label: 'Music Studio',
                  onTap: () => Navigator.of(context).push(
                    MaterialPageRoute(builder: (_) => const MusicStudioScreen()),
                  ),
                ),
                TabletSidebarDestination(
                  icon: Icons.qr_code_2_rounded,
                  label: 'Linked Devices',
                  onTap: () => Navigator.of(context).push(
                    MaterialPageRoute(
                        builder: (_) => const LinkedDevicesScreen()),
                  ),
                ),
              ],
            ),
            Expanded(child: pageView),
          ],
        ),
      );
    }

    return Scaffold(
      backgroundColor: palette.background,
      body: Stack(
        children: [
          pageView,
          Positioned(
            left: 0,
            right: 0,
            bottom: 0,
            child: ValueListenableBuilder<bool>(
              valueListenable: CloudSelectionDock.isActiveNotifier,
              builder: (_, selecting, child) {
                return IgnorePointer(
                  ignoring: selecting,
                  child: AnimatedSlide(
                    offset: selecting ? const Offset(0, 1.35) : Offset.zero,
                    duration: const Duration(milliseconds: 220),
                    curve: Curves.easeOutCubic,
                    child: AnimatedOpacity(
                      opacity: selecting ? 0.0 : 1.0,
                      duration: const Duration(milliseconds: 180),
                      child: child,
                    ),
                  ),
                );
              },
              child: LiquidNavBar(
                currentIndex: _currentIndex,
                onIndexChanged: (i) => _selectPage(i, animate: motionEnabled),
              ),
            ),
          ),
        ],
      ),
    );
  }
}

class _KeepAlivePage extends StatefulWidget {
  final Widget child;

  const _KeepAlivePage({required this.child});

  @override
  State<_KeepAlivePage> createState() => _KeepAlivePageState();
}

class _KeepAlivePageState extends State<_KeepAlivePage>
    with AutomaticKeepAliveClientMixin {
  @override
  bool get wantKeepAlive => true;

  @override
  Widget build(BuildContext context) {
    super.build(context);
    return widget.child;
  }
}
