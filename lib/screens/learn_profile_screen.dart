import 'dart:convert';
import 'dart:io';
import 'dart:math' as math;
import 'dart:ui' as ui;
import 'package:file_picker/file_picker.dart';
import 'package:flutter/cupertino.dart';
import 'package:flutter/foundation.dart' show kIsWeb;
import 'package:flutter/material.dart';
import 'package:provider/provider.dart';
import 'package:shared_preferences/shared_preferences.dart';
import '../models/quiz_learning_model.dart';
import '../services/account_service.dart';
import '../services/cloud_state.dart';
import '../services/friends_sharing_service.dart';
import '../services/learn_service.dart';
import '../services/learn_social_service.dart';
import '../theme/learn_design_system.dart';
import 'btx_creator_prompt_screen.dart';
import 'btx_studio_screen.dart';
import 'cloudex_auth_screen.dart';
import 'learn_analytics_screen.dart';
import 'learn_management_screen.dart';
import 'learn_social_screens.dart';
import 'profile_screen.dart';

/// CloudeX Learn Profile Screen upgraded to Solid Midnight Design System v1.0 (Section 10).
/// Preserves profile picture, cover image, username, verification indicator,
/// learning streak, XP and level, rank progression stepper, analytics,
/// application settings, account settings, and BTX settings.
class LearnProfileScreen extends StatefulWidget {
  const LearnProfileScreen({super.key});

  @override
  State<LearnProfileScreen> createState() => _LearnProfileScreenState();
}

class _LearnProfileScreenState extends State<LearnProfileScreen> {
  static const String _bannerPrefsKey = 'learn_profile_banner_path_v1';
  final LearnService _learn = LearnService.instance;
  String? _bannerPath;

  @override
  void initState() {
    super.initState();
    AccountService.instance.addListener(_onAccountChanged);
    FriendsSharingService.instance.addListener(_onAccountChanged);
    _loadBanner();
  }

  @override
  void dispose() {
    AccountService.instance.removeListener(_onAccountChanged);
    FriendsSharingService.instance.removeListener(_onAccountChanged);
    super.dispose();
  }

  void _onAccountChanged() {
    if (mounted) setState(() {});
  }

  ImageProvider? _resolveAvatarImage(String? avatarPath) {
    if (avatarPath == null || avatarPath.trim().isEmpty) return null;
    if (avatarPath.startsWith('data:image/')) {
      final comma = avatarPath.indexOf(',');
      if (comma != -1) {
        try {
          return MemoryImage(base64Decode(avatarPath.substring(comma + 1)));
        } catch (_) {
          return null;
        }
      }
      return null;
    }
    if (!kIsWeb && File(avatarPath).existsSync()) {
      return FileImage(File(avatarPath));
    }
    return null;
  }

  Future<void> _loadBanner() async {
    if (kIsWeb) return;
    final prefs = await SharedPreferences.getInstance();
    final saved = prefs.getString(_bannerPrefsKey);
    if (saved != null &&
        saved.isNotEmpty &&
        File(saved).existsSync() &&
        mounted) {
      setState(() => _bannerPath = saved);
    }
  }

  Future<void> _pickBannerImage() async {
    if (kIsWeb) return;
    final res = await FilePicker.platform.pickFiles(type: FileType.image);
    final path = res?.files.single.path;
    if (path == null || path.isEmpty) return;
    final prefs = await SharedPreferences.getInstance();
    await prefs.setString(_bannerPrefsKey, path);
    if (mounted) setState(() => _bannerPath = path);
  }

  Future<void> _pickAvatarImage() async {
    final res = await FilePicker.platform.pickFiles(
      type: FileType.image,
      allowMultiple: false,
      withData: kIsWeb,
    );
    if (res == null || res.files.isEmpty) return;
    final picked = res.files.single;
    if (kIsWeb) {
      final bytes = picked.bytes;
      if (bytes == null || bytes.isEmpty) return;
      final ext = (picked.extension ?? 'png').toLowerCase();
      final mime = ext == 'jpg' || ext == 'jpeg'
          ? 'image/jpeg'
          : (ext == 'webp' ? 'image/webp' : 'image/png');
      await AccountService.instance
          .updateProfile(avatarPath: 'data:$mime;base64,${base64Encode(bytes)}');
      if (mounted) setState(() {});
      return;
    }
    final path = picked.path;
    if (path == null || path.isEmpty) return;
    await AccountService.instance.updateProfile(avatarPath: path);
    if (mounted) setState(() {});
  }

  @override
  Widget build(BuildContext context) {
    final c = LearnColors.of(context);
    final account = AccountService.instance.account;
    final cloud = context.watch<CloudState>();
    final level = _learn.levelInfo;
    final hasBanner =
        !kIsWeb && _bannerPath != null && File(_bannerPath!).existsSync();
    final avatarProvider = _resolveAvatarImage(account.avatarPath);
    final hasAvatar = avatarProvider != null;

    final displayName = account.displayName.trim().isEmpty
        ? 'Student'
        : account.displayName.trim();
    final handle = account.username.trim().isEmpty
        ? 'student'
        : account.username.trim().toLowerCase();
    final rankLabel = level.level <= 2 ? 'Beginner' : level.title;

    final langBadge = switch (_learn.preferredLanguage) {
      LearnLanguage.ms => 'MS',
      LearnLanguage.bilingual => 'EN + MS',
      LearnLanguage.en => 'EN',
    };
    final sizeBadge = switch (_learn.textScalePreset) {
      LearnTextScalePreset.small => 'Small',
      LearnTextScalePreset.standard => 'Default',
      LearnTextScalePreset.large => 'Large',
    };

    return Center(
      child: ConstrainedBox(
        constraints: BoxConstraints(
          maxWidth: LearnResponsive.maxContentWidth(context),
        ),
        child: ListView(
          physics: const BouncingScrollPhysics(),
          padding: EdgeInsets.fromLTRB(16, 12, 16, c.glassSkeuoDraft ? 104 : 32),
          children: [
            _buildProfileHeaderCard(
              c: c,
              hasBanner: hasBanner,
              hasAvatar: hasAvatar,
              avatarPath: account.avatarPath,
              displayName: displayName,
              handle: handle,
              rankLabel: rankLabel,
              level: level.level,
              totalXp: _learn.totalXp,
              streakDays: _learn.streakDays,
              isSignedIn: account.isSignedIn,
            ),
            const SizedBox(height: 20),

            _ProfileSectionHeader(title: 'Settings', c: c),
            _GroupedSettingsCard(
              c: c,
              rows: [
                _GroupedSettingsRow(
                  icon: CupertinoIcons.globe,
                  title: 'Language',
                  trailingValue: langBadge,
                  onTap: _pickLanguage,
                ),
                _GroupedSettingsRow(
                  icon: CupertinoIcons.moon,
                  title: 'Appearance',
                  trailingValue: c.isDark ? 'Dark' : 'Light',
                  onTap: () => LearnThemeSelectorSheet.show(context),
                ),
                _GroupedSettingsRow(
                  icon: CupertinoIcons.textformat_size,
                  title: 'Text Size',
                  trailingValue: sizeBadge,
                  onTap: _pickTextSize,
                ),
              ],
            ),
            const SizedBox(height: 18),

            if (c.glassSkeuoDraft) ...[
              _ProfileSectionHeader(title: 'Community', c: c),
              _GroupedSettingsCard(
                c: c,
                rows: [
                  _GroupedSettingsRow(
                    icon: CupertinoIcons.person_3,
                    title: 'Study Groups',
                    trailingValue: 'Rooms',
                    onTap: () {
                      Navigator.of(context).push(
                        LearnMotion.route(const LearnStudyGroupsScreen()),
                      );
                    },
                  ),
                  _GroupedSettingsRow(
                    icon: CupertinoIcons.chart_bar,
                    title: 'Leaderboard',
                    trailingValue: 'Rankings',
                    onTap: () {
                      Navigator.of(context).push(
                        LearnMotion.route(const LearnLeaderboardScreen()),
                      );
                    },
                  ),
                ],
              ),
              const SizedBox(height: 18),
            ],

            _ProfileSectionHeader(title: 'Account', c: c),
            _GroupedSettingsCard(
              c: c,
              rows: [
                _GroupedSettingsRow(
                  icon: CupertinoIcons.person_crop_circle,
                  title: 'CloudeX Account',
                  trailingValue:
                      account.isSignedIn ? '@${account.username}' : 'Sign In',
                  onTap: _openAuthSheet,
                ),
                _GroupedSettingsRow(
                  icon: CupertinoIcons.cloud,
                  title: 'Bind HuggingFace Dataset',
                  trailingValue: cloud.isConnected ? 'Bound' : cloud.repoId,
                  onTap: () => _openBindHfDialog(cloud),
                ),
              ],
            ),
            const SizedBox(height: 18),

            _ProfileSectionHeader(title: 'BTX Studio', c: c),
            _GroupedSettingsCard(
              c: c,
              rows: [
                _GroupedSettingsRow(
                  icon: CupertinoIcons.folder,
                  title: 'BTX Studio Management',
                  onTap: () {
                    Navigator.of(context).push(
                      LearnMotion.route(const BtxStudioScreen()),
                    );
                  },
                ),
                _GroupedSettingsRow(
                  icon: CupertinoIcons.square_pencil,
                  title: 'BTX Creator Prompt',
                  onTap: () {
                    Navigator.of(context).push(
                      LearnMotion.route(const BtxCreatorPromptScreen()),
                    );
                  },
                ),
                if (_learn.currentRole.canManageCourses)
                  _GroupedSettingsRow(
                    icon: CupertinoIcons.slider_horizontal_3,
                    title: 'Course & Study Management',
                    trailingValue: '${_learn.dailyXpGoal} XP',
                    onTap: _openMorePreferencesSheet,
                  ),
              ],
            ),
          ],
        ),
      ),
    );
  }

  Widget _buildProfileHeaderCard({
    required LearnColors c,
    required bool hasBanner,
    required bool hasAvatar,
    required String? avatarPath,
    required String displayName,
    required String handle,
    required String rankLabel,
    required int level,
    required int totalXp,
    required int streakDays,
    required bool isSignedIn,
  }) {
    final isDark = c.isDark;
    final nextMilestone = totalXp < 150
        ? 150
        : totalXp < 450
            ? 450
            : totalXp < 900
                ? 900
                : 1500;
    final progress = (totalXp / nextMilestone).clamp(0.0, 1.0);
    final followingCount = LearnSocialService.instance.followingCount;
    final followersCount = LearnSocialService.instance.followersCount;

    final isDraft = c.glassSkeuoDraft;
    final accent = isDraft ? c.primary : c.secondaryBlue;
    return Container(
      padding: const EdgeInsets.all(16),
      decoration: BoxDecoration(
        color: isDraft ? c.surface : (isDark ? const Color(0xFF141923) : Colors.white),
        gradient: isDraft
            ? LinearGradient(
                begin: Alignment.topCenter,
                end: Alignment.bottomCenter,
                colors: isDark
                    ? const [Color(0xFF232934), Color(0xFF171B23)]
                    : const [Color(0xFFFFFFFF), Color(0xFFF0F3F8)],
              )
            : null,
        borderRadius: BorderRadius.circular(16),
        border: Border.all(
          color: isDraft
              ? c.divider
              : (isDark ? const Color(0xFF232C3B) : const Color(0xFFD5DDE8)),
        ),
        boxShadow: isDraft
            ? [
                BoxShadow(
                  color: isDark ? const Color(0x66000000) : const Color(0x1E1E293B),
                  offset: const Offset(0, 6),
                  blurRadius: 14,
                  spreadRadius: -2,
                ),
              ]
            : null,
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          // Top identity row: Avatar + Name/@handle + Edit button
          Row(
            children: [
              GestureDetector(
                onTap: _pickAvatarImage,
                child: Stack(
                  clipBehavior: Clip.none,
                  children: [
                    Container(
                      width: 60,
                      height: 60,
                      decoration: BoxDecoration(
                        color: isDark
                            ? const Color(0xFF1E2635)
                            : const Color(0xFFE6ECF4),
                        shape: BoxShape.circle,
                        border: Border.all(
                          color: isDark
                              ? const Color(0xFF2E384B)
                              : const Color(0xFFCBD5E1),
                          width: 1.5,
                        ),
                        image: hasAvatar
                            ? DecorationImage(
                                image: _resolveAvatarImage(avatarPath)!,
                                fit: BoxFit.cover,
                              )
                            : null,
                      ),
                      child: hasAvatar
                          ? null
                          : Icon(
                              CupertinoIcons.person_fill,
                              color: c.textSecondary,
                              size: 28,
                            ),
                    ),
                    Positioned(
                      bottom: -1,
                      right: -1,
                      child: Container(
                        width: 22,
                        height: 22,
                        decoration: BoxDecoration(
                          color: accent,
                          shape: BoxShape.circle,
                          border: Border.all(
                            color: isDraft
                                ? c.surface
                                : (isDark ? const Color(0xFF141923) : Colors.white),
                            width: 2,
                          ),
                        ),
                        child: const Icon(
                          CupertinoIcons.camera_fill,
                          size: 10,
                          color: Colors.white,
                        ),
                      ),
                    ),
                  ],
                ),
              ),
              const SizedBox(width: 14),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Row(
                      children: [
                        Flexible(
                          child: Text(
                            displayName,
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: TextStyle(
                              fontSize: 17,
                              fontWeight: FontWeight.w700,
                              color: c.textPrimary,
                            ),
                          ),
                        ),
                        if (isSignedIn) ...[
                          const SizedBox(width: 5),
                          Icon(
                            CupertinoIcons.checkmark_seal_fill,
                            color: accent,
                            size: 15,
                          ),
                        ],
                      ],
                    ),
                    const SizedBox(height: 2),
                    Text(
                      '@$handle',
                      style: TextStyle(fontSize: 13, color: c.textMuted),
                    ),
                  ],
                ),
              ),
              GestureDetector(
                onTap: _openEditProfileDialog,
                child: Container(
                  padding:
                      const EdgeInsets.symmetric(horizontal: 12, vertical: 7),
                  decoration: BoxDecoration(
                    color: isDraft
                        ? c.surfaceSecondary
                        : (isDark ? const Color(0xFF1E2635) : const Color(0xFFF1F5F9)),
                    borderRadius: BorderRadius.circular(9),
                    border: Border.all(
                      color: isDraft
                          ? c.divider
                          : (isDark ? const Color(0xFF2E384B) : const Color(0xFFD5DDE8)),
                    ),
                  ),
                  child: Text(
                    'Edit',
                    style: TextStyle(
                      fontSize: 12.5,
                      fontWeight: FontWeight.w600,
                      color: c.textPrimary,
                    ),
                  ),
                ),
              ),
            ],
          ),
          const SizedBox(height: 16),

          // Compact 3-stat strip
          Container(
            padding: const EdgeInsets.symmetric(vertical: 10),
            decoration: BoxDecoration(
              color: isDraft
                  ? c.surfaceSecondary
                  : (isDark ? const Color(0xFF10141C) : const Color(0xFFF6F8FB)),
              borderRadius: BorderRadius.circular(11),
              border: isDraft ? Border.all(color: c.divider, width: 0.8) : null,
            ),
            child: Row(
              children: [
                Expanded(
                  child: GestureDetector(
                    behavior: HitTestBehavior.opaque,
                    onTap: () => Navigator.of(context).push(
                      LearnMotion.route(
                          const LearnSocialConnectionsScreen(initialTab: 0)),
                    ),
                    child: Column(
                      children: [
                        Text(
                          '$followingCount',
                          style: TextStyle(
                            fontSize: 15,
                            fontWeight: FontWeight.w700,
                            color: c.textPrimary,
                          ),
                        ),
                        const SizedBox(height: 2),
                        Text('Following',
                            style: TextStyle(fontSize: 11, color: c.textMuted)),
                      ],
                    ),
                  ),
                ),
                Container(
                  width: 1,
                  height: 24,
                  color: isDark
                      ? const Color(0xFF232C3B)
                      : const Color(0xFFE2E8F0),
                ),
                Expanded(
                  child: GestureDetector(
                    behavior: HitTestBehavior.opaque,
                    onTap: () => Navigator.of(context).push(
                      LearnMotion.route(
                          const LearnSocialConnectionsScreen(initialTab: 1)),
                    ),
                    child: Column(
                      children: [
                        Text(
                          '$followersCount',
                          style: TextStyle(
                            fontSize: 15,
                            fontWeight: FontWeight.w700,
                            color: c.textPrimary,
                          ),
                        ),
                        const SizedBox(height: 2),
                        Text('Followers',
                            style: TextStyle(fontSize: 11, color: c.textMuted)),
                      ],
                    ),
                  ),
                ),
                Container(
                  width: 1,
                  height: 24,
                  color: isDark
                      ? const Color(0xFF232C3B)
                      : const Color(0xFFE2E8F0),
                ),
                Expanded(
                  child: Column(
                    children: [
                      Text(
                        '${streakDays}d',
                        style: TextStyle(
                          fontSize: 15,
                          fontWeight: FontWeight.w700,
                          color: c.textPrimary,
                        ),
                      ),
                      const SizedBox(height: 2),
                      Text('Streak',
                          style: TextStyle(fontSize: 11, color: c.textMuted)),
                    ],
                  ),
                ),
              ],
            ),
          ),
          const SizedBox(height: 14),

          // Clean Level & XP progress bar
          Row(
            children: [
              Expanded(
                child: Text(
                  'Level $level · $rankLabel',
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: TextStyle(
                    fontSize: 13,
                    fontWeight: FontWeight.w700,
                    color: c.textPrimary,
                  ),
                ),
              ),
              const SizedBox(width: 8),
              Text(
                '$totalXp / $nextMilestone XP',
                maxLines: 1,
                style: TextStyle(
                  fontFamily: 'Roboto Mono',
                  fontSize: 11.5,
                  color: c.textMuted,
                ),
              ),
            ],
          ),
          const SizedBox(height: 7),
          ClipRRect(
            borderRadius: BorderRadius.circular(4),
            child: LinearProgressIndicator(
              value: progress,
              minHeight: 6,
              backgroundColor: isDraft
                  ? c.surfaceElevated
                  : (isDark ? const Color(0xFF222A39) : const Color(0xFFE2E8F0)),
              valueColor: AlwaysStoppedAnimation<Color>(accent),
            ),
          ),
          const SizedBox(height: 14),

          // Two crisp action buttons
          Row(
            children: [
              Expanded(
                child: GestureDetector(
                  onTap: () => Navigator.of(context).push(
                    LearnMotion.route(
                        const LearnSocialConnectionsScreen(initialTab: 2)),
                  ),
                  child: Container(
                    height: 40,
                    alignment: Alignment.center,
                    decoration: BoxDecoration(
                      color: isDraft
                          ? c.surfaceSecondary
                          : (isDark ? const Color(0xFF1D2432) : const Color(0xFFF1F5F9)),
                      borderRadius: BorderRadius.circular(10),
                      border: Border.all(
                        color: isDraft
                            ? c.divider
                            : (isDark ? const Color(0xFF2E384A) : const Color(0xFFCBD5E1)),
                      ),
                    ),
                    child: Row(
                      mainAxisAlignment: MainAxisAlignment.center,
                      children: [
                        Icon(CupertinoIcons.person_add,
                            size: 15, color: c.textPrimary),
                        const SizedBox(width: 6),
                        Flexible(
                          child: Text(
                            'Friends (${FriendsSharingService.instance.acceptedFriends.length})',
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: TextStyle(
                              fontSize: 13,
                              fontWeight: FontWeight.w600,
                              color: c.textPrimary,
                            ),
                          ),
                        ),
                      ],
                    ),
                  ),
                ),
              ),
              const SizedBox(width: 10),
              Expanded(
                child: GestureDetector(
                  onTap: () => Navigator.of(context).push(
                    LearnMotion.route(
                      const Scaffold(
                        body: SafeArea(child: LearnAnalyticsScreen()),
                      ),
                    ),
                  ),
                  child: Container(
                    height: 40,
                    alignment: Alignment.center,
                    decoration: BoxDecoration(
                      color: accent,
                      borderRadius: BorderRadius.circular(10),
                      border: isDraft
                          ? Border(bottom: BorderSide(color: c.primaryPressed, width: 2.5))
                          : null,
                    ),
                    child: Row(
                      mainAxisAlignment: MainAxisAlignment.center,
                      children: [
                        Icon(
                          CupertinoIcons.chart_bar_alt_fill,
                          size: 15,
                          color: isDraft ? c.onPrimary : Colors.white,
                        ),
                        const SizedBox(width: 6),
                        Flexible(
                          child: Text(
                            'Analytics',
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: TextStyle(
                              fontSize: 13,
                              fontWeight: FontWeight.w700,
                              color: isDraft ? c.onPrimary : Colors.white,
                            ),
                          ),
                        ),
                      ],
                    ),
                  ),
                ),
              ),
            ],
          ),
        ],
      ),
    );
  }

  Future<void> _openEditProfileDialog() async {
    final account = AccountService.instance.account;
    final nameCtrl = TextEditingController(text: account.displayName);
    final userCtrl = TextEditingController(text: account.username);
    await showCupertinoDialog<void>(
      context: context,
      builder: (ctx) => CupertinoAlertDialog(
        title: const Text('Edit Profile'),
        content: Column(
          children: [
            const SizedBox(height: 10),
            CupertinoTextField(
              controller: nameCtrl,
              placeholder: 'Display Name',
            ),
            const SizedBox(height: 8),
            CupertinoTextField(
              controller: userCtrl,
              placeholder: 'Username (without @)',
            ),
            const SizedBox(height: 10),
            Row(
              children: [
                Expanded(
                  child: CupertinoButton(
                    padding: const EdgeInsets.symmetric(vertical: 6),
                    onPressed: () {
                      Navigator.of(ctx).pop();
                      _pickAvatarImage();
                    },
                    child: const Text(
                      'Change Avatar',
                      style: TextStyle(fontSize: 13),
                    ),
                  ),
                ),
                Expanded(
                  child: CupertinoButton(
                    padding: const EdgeInsets.symmetric(vertical: 6),
                    onPressed: () {
                      Navigator.of(ctx).pop();
                      _pickBannerImage();
                    },
                    child: const Text(
                      'Change Background',
                      style: TextStyle(fontSize: 13),
                    ),
                  ),
                ),
              ],
            ),
          ],
        ),
        actions: [
          CupertinoDialogAction(
            child: const Text('Cancel'),
            onPressed: () => Navigator.of(ctx).pop(),
          ),
          CupertinoDialogAction(
            isDefaultAction: true,
            child: const Text('Save'),
            onPressed: () async {
              await AccountService.instance.updateProfile(
                displayName: nameCtrl.text.trim(),
                username: userCtrl.text.trim(),
              );
              if (ctx.mounted) Navigator.of(ctx).pop();
              if (mounted) setState(() {});
            },
          ),
        ],
      ),
    );
    nameCtrl.dispose();
    userCtrl.dispose();
  }

  Future<void> _openAuthSheet() async {
    final account = AccountService.instance.account;
    if (account.isSignedIn) {
      await Navigator.of(context).push(
        CupertinoPageRoute(
          builder: (_) => const AccountInformationScreen(),
        ),
      );
    } else {
      await CloudeXAuthScreen.show(context);
    }
    if (mounted) setState(() {});
  }

  Future<void> _openBindHfDialog(CloudState cloud) async {
    final repoCtrl = TextEditingController(text: cloud.repoId);
    final tokenCtrl = TextEditingController(text: cloud.hfToken);
    await showCupertinoDialog<void>(
      context: context,
      builder: (ctx) => CupertinoAlertDialog(
        title: const Text('Bind HuggingFace Dataset'),
        content: Column(
          children: [
            const SizedBox(height: 10),
            CupertinoTextField(
              controller: repoCtrl,
              placeholder: 'Dataset Repo ID (e.g. username/dataset)',
            ),
            const SizedBox(height: 8),
            CupertinoTextField(
              controller: tokenCtrl,
              placeholder: 'HuggingFace Access Token (hf_...)',
              obscureText: true,
            ),
          ],
        ),
        actions: [
          CupertinoDialogAction(
            child: const Text('Cancel'),
            onPressed: () => Navigator.of(ctx).pop(),
          ),
          CupertinoDialogAction(
            isDefaultAction: true,
            child: const Text('Bind Dataset'),
            onPressed: () async {
              await cloud.connectHuggingFace(
                tokenCtrl.text.trim(),
                repoCtrl.text.trim(),
              );
              if (ctx.mounted) Navigator.of(ctx).pop();
              if (mounted) setState(() {});
            },
          ),
        ],
      ),
    );
    repoCtrl.dispose();
    tokenCtrl.dispose();
  }

  void _openMorePreferencesSheet() {
    showCupertinoModalPopup<void>(
      context: context,
      builder: (ctx) => CupertinoActionSheet(
        title: const Text('Course & Study Management'),
        actions: [
          CupertinoActionSheetAction(
            onPressed: () {
              Navigator.of(ctx).pop();
              Navigator.of(context).push(
                CupertinoPageRoute(
                  builder: (_) => const LearnManagementScreen(),
                ),
              );
            },
            child: const Text('Open Course & Role Manager'),
          ),
          CupertinoActionSheetAction(
            onPressed: () {
              Navigator.of(ctx).pop();
              _pickDailyGoal();
            },
            child: Text('Daily XP Goal (${_learn.dailyXpGoal} XP)'),
          ),
          CupertinoActionSheetAction(
            onPressed: () {
              Navigator.of(ctx).pop();
              _pickExplanationLevel();
            },
            child: Text('Explanation Depth (${_learn.explanationLevel.name})'),
          ),
          CupertinoActionSheetAction(
            onPressed: () async {
              await _learn.setSoundEnabled(!_learn.soundEnabled);
              if (ctx.mounted) Navigator.of(ctx).pop();
              if (mounted) setState(() {});
            },
            child: Text(
              'Quiz Sound Effects: ${_learn.soundEnabled ? "ON" : "OFF"}',
            ),
          ),
          CupertinoActionSheetAction(
            onPressed: () async {
              await _learn.setHeartsEnabled(!_learn.heartsEnabled);
              if (ctx.mounted) Navigator.of(ctx).pop();
              if (mounted) setState(() {});
            },
            child: Text(
              'Heart System in Quizzes: ${_learn.heartsEnabled ? "ON" : "OFF"}',
            ),
          ),
        ],
        cancelButton: CupertinoActionSheetAction(
          onPressed: () => Navigator.of(ctx).pop(),
          child: const Text('Close'),
        ),
      ),
    );
  }

  void _pickLanguage() {
    showCupertinoModalPopup<void>(
      context: context,
      builder: (ctx) => CupertinoActionSheet(
        title: const Text('Preferred Learning Language'),
        actions: [
          for (final l in LearnLanguage.values)
            CupertinoActionSheetAction(
              onPressed: () async {
                await _learn.setPreferredLanguage(l);
                if (ctx.mounted) Navigator.of(ctx).pop();
                if (mounted) setState(() {});
              },
              child: Text(switch (l) {
                LearnLanguage.en => 'English (EN)',
                LearnLanguage.ms => 'Bahasa Melayu (MS)',
                LearnLanguage.bilingual => 'Bilingual (EN + MS)',
              }),
            ),
        ],
        cancelButton: CupertinoActionSheetAction(
          onPressed: () => Navigator.of(ctx).pop(),
          child: const Text('Cancel'),
        ),
      ),
    );
  }

  void _pickTextSize() {
    showCupertinoModalPopup<void>(
      context: context,
      builder: (ctx) => CupertinoActionSheet(
        title: const Text('Reading & Quiz Text Size'),
        actions: [
          for (final p in LearnTextScalePreset.values)
            CupertinoActionSheetAction(
              onPressed: () async {
                await _learn.setTextScalePreset(p);
                if (ctx.mounted) Navigator.of(ctx).pop();
                if (mounted) setState(() {});
              },
              child: Text(switch (p) {
                LearnTextScalePreset.small => 'Small (90%)',
                LearnTextScalePreset.standard => 'Default (100%)',
                LearnTextScalePreset.large => 'Large (118%)',
              }),
            ),
        ],
        cancelButton: CupertinoActionSheetAction(
          onPressed: () => Navigator.of(ctx).pop(),
          child: const Text('Cancel'),
        ),
      ),
    );
  }

  void _pickDailyGoal() {
    showCupertinoModalPopup<void>(
      context: context,
      builder: (ctx) => CupertinoActionSheet(
        title: const Text('Select Daily XP Goal'),
        actions: [
          for (final xp in [50, 100, 150, 250])
            CupertinoActionSheetAction(
              onPressed: () async {
                await _learn.setDailyXpGoal(xp);
                if (ctx.mounted) Navigator.of(ctx).pop();
                if (mounted) setState(() {});
              },
              child: Text('$xp XP / day'),
            ),
        ],
        cancelButton: CupertinoActionSheetAction(
          onPressed: () => Navigator.of(ctx).pop(),
          child: const Text('Cancel'),
        ),
      ),
    );
  }

  void _pickExplanationLevel() {
    showCupertinoModalPopup<void>(
      context: context,
      builder: (ctx) => CupertinoActionSheet(
        title: const Text('Default Explanation Depth'),
        actions: [
          for (final lv in LearnExplanationLevel.values)
            CupertinoActionSheetAction(
              onPressed: () async {
                await _learn.setExplanationLevel(lv);
                if (ctx.mounted) Navigator.of(ctx).pop();
                if (mounted) setState(() {});
              },
              child: Text(switch (lv) {
                LearnExplanationLevel.simple => 'Simple Summary',
                LearnExplanationLevel.standard => 'Standard Breakdown',
                LearnExplanationLevel.detailed => 'Detailed Academic Solution',
              }),
            ),
        ],
        cancelButton: CupertinoActionSheetAction(
          onPressed: () => Navigator.of(ctx).pop(),
          child: const Text('Cancel'),
        ),
      ),
    );
  }
}

/// 4-stage milestone stepper using Solid Midnight semantic colors (Section 3 & 10).
class _MilestoneStepper extends StatelessWidget {
  final int activeStage;
  final LearnColors c;

  const _MilestoneStepper({
    required this.activeStage,
    required this.c,
  });

  @override
  Widget build(BuildContext context) {
    const stages = [
      ('Beginner', '0-150'),
      ('Explorer', '150-450'),
      ('Scholar', '450-900'),
      ('Master', '900+'),
    ];

    return Column(
      children: [
        Row(
          children: [
            for (int i = 0; i < stages.length; i++) ...[
              Container(
                width: 18,
                height: 18,
                decoration: BoxDecoration(
                  color: i < activeStage
                      ? c.success
                      : i == activeStage
                          ? c.primary
                          : c.surfaceElevated,
                  shape: BoxShape.circle,
                  border: Border.all(
                    color: i < activeStage
                        ? c.success
                        : i == activeStage
                            ? c.primary
                            : c.divider,
                    width: 1.5,
                  ),
                ),
                child: i <= activeStage
                    ? Icon(
                        CupertinoIcons.checkmark,
                        size: 10,
                        color: i == activeStage
                            ? c.onPrimary
                            : (c.isDark ? c.onPrimary : Colors.white),
                      )
                    : null,
              ),
              if (i < stages.length - 1)
                Expanded(
                  child: Container(
                    height: 2.5,
                    color: i < activeStage ? c.success : c.divider,
                  ),
                ),
            ],
          ],
        ),
        const SizedBox(height: 6),
        Row(
          mainAxisAlignment: MainAxisAlignment.spaceBetween,
          children: [
            for (int i = 0; i < stages.length; i++)
              Expanded(
                child: Column(
                  crossAxisAlignment: i == 0
                      ? CrossAxisAlignment.start
                      : i == stages.length - 1
                          ? CrossAxisAlignment.end
                          : CrossAxisAlignment.center,
                  children: [
                    Text(
                      stages[i].$1,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: TextStyle(
                        color:
                            i == activeStage ? c.primary : c.textSecondary,
                        fontSize: 11,
                        fontWeight:
                            i == activeStage ? FontWeight.w700 : FontWeight.w600,
                      ),
                    ),
                    Text(
                      stages[i].$2,
                      style: LearnTypography.metadata(c),
                    ),
                  ],
                ),
              ),
          ],
        ),
      ],
    );
  }
}

/// Compact tappable Following / Followers stat link inside the Profile header.
class _ProfileSocialStatLink extends StatelessWidget {
  final int count;
  final String label;
  final LearnColors c;
  final VoidCallback onTap;

  const _ProfileSocialStatLink({
    required this.count,
    required this.label,
    required this.c,
    required this.onTap,
  });

  @override
  Widget build(BuildContext context) {
    return GestureDetector(
      onTap: onTap,
      behavior: HitTestBehavior.opaque,
      child: RichText(
        text: TextSpan(
          children: [
            TextSpan(
              text: '$count ',
              style: TextStyle(
                color: c.textPrimary,
                fontSize: 12.5,
                fontWeight: FontWeight.w800,
              ),
            ),
            TextSpan(
              text: label,
              style: TextStyle(
                color: c.textSecondary,
                fontSize: 12,
                fontWeight: FontWeight.w500,
              ),
            ),
          ],
        ),
      ),
    );
  }
}

/// Downward-falling cover smoke/mist backdrop that preserves the cover image's
/// exact colors while progressively blurring and dissolving downward into the card surface.
class _ProfileCoverSmokeBackdrop extends StatefulWidget {
  final String? bannerPath;
  final Color fallbackColor;
  final Color surfaceColor;

  const _ProfileCoverSmokeBackdrop({
    required this.bannerPath,
    required this.fallbackColor,
    required this.surfaceColor,
  });

  @override
  State<_ProfileCoverSmokeBackdrop> createState() =>
      _ProfileCoverSmokeBackdropState();
}

class _ProfileCoverSmokeBackdropState extends State<_ProfileCoverSmokeBackdrop>
    with SingleTickerProviderStateMixin {
  late final AnimationController _controller;

  @override
  void initState() {
    super.initState();
    _controller = AnimationController(
      vsync: this,
      duration: const Duration(seconds: 9),
    );
    if (!kIsWeb && !Platform.environment.containsKey('FLUTTER_TEST')) {
      _controller.repeat();
    }
  }

  @override
  void dispose() {
    _controller.dispose();
    super.dispose();
  }

  Widget _buildBaseArtwork() {
    if (widget.bannerPath != null) {
      return Image.file(
        File(widget.bannerPath!),
        fit: BoxFit.cover,
        alignment: Alignment.topCenter,
      );
    }
    return DecoratedBox(
      decoration: BoxDecoration(color: widget.fallbackColor),
    );
  }

  @override
  Widget build(BuildContext context) {
    final reduce = LearnMotion.reduceMotion(context);
    final artwork = _buildBaseArtwork();

    return Stack(
      fit: StackFit.expand,
      children: [
        // Layer 1: Sharp upper cover image fading smoothly downward
        ShaderMask(
          blendMode: BlendMode.dstIn,
          shaderCallback: (bounds) => const LinearGradient(
            begin: Alignment.topCenter,
            end: Alignment.bottomCenter,
            colors: [
              Colors.white,
              Colors.white,
              Color(0x99FFFFFF),
              Color(0x00FFFFFF),
            ],
            stops: [0.0, 0.38, 0.62, 0.88],
          ).createShader(bounds),
          child: artwork,
        ),

        // Layer 2: Blurred downward-falling smoke/mist bleeding using the exact cover colors
        AnimatedBuilder(
          animation: _controller,
          builder: (context, child) {
            final t = reduce ? 0.0 : _controller.value;
            // Subtle downward drift + gentle horizontal sway
            final dy = reduce ? 6.0 : (math.sin(t * 2 * math.pi) * 6.0 + 8.0);
            final dx = reduce ? 0.0 : (math.cos(t * 2 * math.pi) * 4.0);
            return Transform.translate(
              offset: Offset(dx, dy),
              child: child,
            );
          },
          child: ShaderMask(
            blendMode: BlendMode.dstIn,
            shaderCallback: (bounds) => const LinearGradient(
              begin: Alignment.topCenter,
              end: Alignment.bottomCenter,
              colors: [
                Color(0x00FFFFFF),
                Color(0xB8FFFFFF),
                Color(0x66FFFFFF),
                Color(0x1EFFFFFF),
                Color(0x00FFFFFF),
              ],
              stops: [0.24, 0.46, 0.70, 0.88, 1.0],
            ).createShader(bounds),
            child: ImageFiltered(
              imageFilter: ui.ImageFilter.blur(sigmaX: 16, sigmaY: 20),
              child: artwork,
            ),
          ),
        ),

        // Layer 3: Soft bottom readability blend into surfaceColor so text keeps AA contrast
        DecoratedBox(
          decoration: BoxDecoration(
            gradient: LinearGradient(
              begin: Alignment.topCenter,
              end: Alignment.bottomCenter,
              colors: [
                Colors.black.withValues(alpha: widget.bannerPath != null ? 0.14 : 0.0),
                widget.surfaceColor.withValues(alpha: 0.12),
                widget.surfaceColor.withValues(alpha: 0.68),
                widget.surfaceColor,
              ],
              stops: const [0.0, 0.45, 0.76, 1.0],
            ),
          ),
        ),
      ],
    );
  }
}

class _ProfileSectionHeader extends StatelessWidget {
  final String title;
  final LearnColors c;
  const _ProfileSectionHeader({required this.title, required this.c});

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.only(left: 4, bottom: 7),
      child: Text(
        title,
        style: TextStyle(
          fontSize: 12.5,
          fontWeight: FontWeight.w700,
          color: c.textMuted,
        ),
      ),
    );
  }
}

class _GroupedSettingsRow {
  final IconData icon;
  final String title;
  final String? trailingValue;
  final VoidCallback onTap;

  const _GroupedSettingsRow({
    required this.icon,
    required this.title,
    this.trailingValue,
    required this.onTap,
  });
}

class _GroupedSettingsCard extends StatelessWidget {
  final LearnColors c;
  final List<_GroupedSettingsRow> rows;

  const _GroupedSettingsCard({required this.c, required this.rows});

  @override
  Widget build(BuildContext context) {
    final isDark = c.isDark;
    final isDraft = c.glassSkeuoDraft;
    final dividerColor = isDraft
        ? c.divider
        : (isDark ? const Color(0xFF1F2735) : const Color(0xFFE6ECF4));

    return Container(
      decoration: BoxDecoration(
        color: isDraft ? c.surface : (isDark ? const Color(0xFF141923) : Colors.white),
        gradient: isDraft
            ? LinearGradient(
                begin: Alignment.topCenter,
                end: Alignment.bottomCenter,
                colors: isDark
                    ? const [Color(0xFF232934), Color(0xFF171B23)]
                    : const [Color(0xFFFFFFFF), Color(0xFFF0F3F8)],
              )
            : null,
        borderRadius: BorderRadius.circular(16),
        border: Border.all(
          color: isDraft
              ? c.divider
              : (isDark ? const Color(0xFF232C3B) : const Color(0xFFD5DDE8)),
        ),
      ),
      clipBehavior: Clip.antiAlias,
      child: Column(
        children: [
          for (int i = 0; i < rows.length; i++) ...[
            if (i > 0)
              Divider(
                height: 1,
                indent: 46,
                color: dividerColor,
              ),
            InkWell(
              onTap: rows[i].onTap,
              child: Padding(
                padding:
                    const EdgeInsets.symmetric(horizontal: 14, vertical: 13),
                child: Row(
                  children: [
                    Icon(rows[i].icon, size: 19, color: c.textSecondary),
                    const SizedBox(width: 13),
                    Expanded(
                      child: Text(
                        rows[i].title,
                        style: TextStyle(
                          fontSize: 14.5,
                          fontWeight: FontWeight.w500,
                          color: c.textPrimary,
                        ),
                      ),
                    ),
                    if (rows[i].trailingValue != null &&
                        rows[i].trailingValue!.isNotEmpty) ...[
                      const SizedBox(width: 8),
                      ConstrainedBox(
                        constraints: const BoxConstraints(maxWidth: 120),
                        child: Text(
                          rows[i].trailingValue!,
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: TextStyle(
                            fontSize: 13,
                            color: c.textMuted,
                          ),
                        ),
                      ),
                    ],
                    const SizedBox(width: 6),
                    Icon(
                      CupertinoIcons.chevron_right,
                      size: 14,
                      color: c.textMuted,
                    ),
                  ],
                ),
              ),
            ),
          ],
        ],
      ),
    );
  }
}
