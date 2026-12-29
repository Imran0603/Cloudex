import 'dart:io';
import 'package:file_picker/file_picker.dart';
import 'package:flutter/cupertino.dart';
import 'package:flutter/foundation.dart' show kIsWeb;
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import '../models/messenger_models.dart';
import '../services/account_service.dart';
import '../services/friends_sharing_service.dart';
import '../services/messenger_service.dart';
import '../widgets/liquid_glass.dart';
import 'linked_devices_screen.dart';

class MessagesSettingsScreen extends StatefulWidget {
  const MessagesSettingsScreen({super.key});

  @override
  State<MessagesSettingsScreen> createState() => _MessagesSettingsScreenState();
}

class _MessagesSettingsScreenState extends State<MessagesSettingsScreen> {
  final MessengerService _messenger = MessengerService.instance;
  final FriendsSharingService _friendsService = FriendsSharingService.instance;
  late final TextEditingController _nameCtrl;
  late final TextEditingController _userCtrl;
  bool _savingProfile = false;

  @override
  void initState() {
    super.initState();
    final acc = AccountService.instance.account;
    _nameCtrl = TextEditingController(text: acc.displayName);
    _userCtrl = TextEditingController(text: acc.username);
  }

  @override
  void dispose() {
    _nameCtrl.dispose();
    _userCtrl.dispose();
    super.dispose();
  }

  Future<void> _pickOption({
    required BuildContext context,
    required String title,
    required String currentValue,
    required List<(String, String)> options,
    required ValueChanged<String> onSelected,
  }) async {
    final isDark = Theme.of(context).brightness == Brightness.dark;
    final primaryText =
        isDark ? const Color(0xFFF5F5F7) : const Color(0xFF111318);
    final secondaryText =
        isDark ? const Color(0xFF9EA2AB) : const Color(0xFF6B7280);
    final bgTint = isDark ? const Color(0xFF1B1C22) : const Color(0xFFFFFFFF);

    await showGeneralDialog<void>(
      context: context,
      barrierDismissible: true,
      barrierLabel: 'Close',
      barrierColor: Colors.black.withValues(alpha: 0.42),
      transitionDuration: const Duration(milliseconds: 170),
      pageBuilder: (dialogCtx, _, __) => SafeArea(
        child: Center(
          child: Padding(
            padding: const EdgeInsets.symmetric(horizontal: 28),
            child: Material(
              color: Colors.transparent,
              child: LiquidGlass(
                materialLevel: 3,
                blur: 24,
                refractStrength: 10,
                chromaticStrength: 0.45,
                enableJellyFeedback: false,
                borderRadius: BorderRadius.circular(22),
                tintColor: bgTint.withValues(alpha: isDark ? 0.90 : 0.94),
                border: Border.all(
                  color: isDark
                      ? Colors.white.withValues(alpha: 0.16)
                      : Colors.black.withValues(alpha: 0.08),
                ),
                padding: const EdgeInsets.symmetric(vertical: 14),
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    Padding(
                      padding: const EdgeInsets.fromLTRB(18, 2, 18, 10),
                      child: Text(
                        title,
                        style: TextStyle(
                          color: secondaryText,
                          fontSize: 12,
                          fontWeight: FontWeight.w700,
                          letterSpacing: 0.5,
                        ),
                      ),
                    ),
                    Divider(
                      height: 1,
                      color: isDark
                          ? Colors.white.withValues(alpha: 0.10)
                          : Colors.black.withValues(alpha: 0.08),
                    ),
                    for (int i = 0; i < options.length; i++) ...[
                      if (i > 0)
                        Divider(
                          height: 1,
                          indent: 18,
                          endIndent: 18,
                          color: isDark
                              ? Colors.white.withValues(alpha: 0.08)
                              : Colors.black.withValues(alpha: 0.06),
                        ),
                      InkWell(
                        onTap: () {
                          HapticFeedback.selectionClick();
                          Navigator.pop(dialogCtx);
                          onSelected(options[i].$1);
                        },
                        child: Padding(
                          padding: const EdgeInsets.symmetric(
                            horizontal: 18,
                            vertical: 13,
                          ),
                          child: Row(
                            children: [
                              Expanded(
                                child: Text(
                                  options[i].$2,
                                  style: TextStyle(
                                    color: primaryText,
                                    fontSize: 15,
                                    fontWeight: options[i].$1 == currentValue
                                        ? FontWeight.w700
                                        : FontWeight.w500,
                                  ),
                                ),
                              ),
                              if (options[i].$1 == currentValue)
                                Icon(
                                  CupertinoIcons.checkmark_alt,
                                  color: primaryText,
                                  size: 18,
                                ),
                            ],
                          ),
                        ),
                      ),
                    ],
                  ],
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final isDark = Theme.of(context).brightness == Brightness.dark;
    final canvasBg = isDark ? const Color(0xFF000000) : const Color(0xFFF2F3F7);
    final surfaceTint =
        isDark ? const Color(0xFF17181D) : const Color(0xFFFFFFFF);
    final fieldTint =
        isDark ? const Color(0xFF23252D) : const Color(0xFFF0F1F5);
    final primaryText =
        isDark ? const Color(0xFFF5F5F7) : const Color(0xFF111318);
    final secondaryText =
        isDark ? const Color(0xFF9EA2AB) : const Color(0xFF6B7280);
    final dividerColor = isDark
        ? Colors.white.withValues(alpha: 0.09)
        : Colors.black.withValues(alpha: 0.07);
    final glassBorder = Border.all(
      color: isDark
          ? Colors.white.withValues(alpha: 0.14)
          : Colors.black.withValues(alpha: 0.08),
    );

    const audience3 = <(String, String)>[
      ('everyone', 'Everyone'),
      ('friends', 'My Friends'),
      ('nobody', 'Nobody'),
    ];

    Widget sectionHeader(String title) => Padding(
          padding: const EdgeInsets.fromLTRB(6, 18, 6, 8),
          child: Text(
            title,
            style: TextStyle(
              color: secondaryText,
              fontSize: 11.5,
              fontWeight: FontWeight.w700,
              letterSpacing: 0.7,
            ),
          ),
        );

    Widget glassCard(List<Widget> children) => LiquidGlass(
          materialLevel: 2,
          blur: 18,
          refractStrength: 8,
          chromaticStrength: 0.35,
          enableJellyFeedback: false,
          borderRadius: BorderRadius.circular(18),
          tintColor: surfaceTint.withValues(alpha: isDark ? 0.72 : 0.88),
          border: glassBorder,
          padding: EdgeInsets.zero,
          child: Column(
            children: [
              for (int i = 0; i < children.length; i++) ...[
                if (i > 0) Divider(height: 1, indent: 16, color: dividerColor),
                children[i],
              ],
            ],
          ),
        );

    Widget selectorRow({
      required String label,
      required String value,
      required List<(String, String)> options,
      required ValueChanged<String> onChanged,
    }) {
      final matched = options.where((o) => o.$1 == value).firstOrNull;
      final currentLabel = matched?.$2 ?? options.first.$2;
      return InkWell(
        onTap: () => _pickOption(
          context: context,
          title: label.toUpperCase(),
          currentValue: matched?.$1 ?? options.first.$1,
          options: options,
          onSelected: onChanged,
        ),
        child: Padding(
          padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 13),
          child: Row(
            children: [
              Expanded(
                child: Text(
                  label,
                  style: TextStyle(
                    color: primaryText,
                    fontSize: 14.5,
                    fontWeight: FontWeight.w500,
                  ),
                ),
              ),
              const SizedBox(width: 10),
              Text(
                currentLabel,
                style: TextStyle(
                  color: secondaryText,
                  fontSize: 13.5,
                  fontWeight: FontWeight.w500,
                ),
              ),
              const SizedBox(width: 5),
              Icon(
                CupertinoIcons.chevron_up_chevron_down,
                size: 13,
                color: secondaryText,
              ),
            ],
          ),
        ),
      );
    }

    Widget toggleRow({
      required String title,
      String? subtitle,
      required bool value,
      required ValueChanged<bool> onChanged,
    }) {
      return Padding(
        padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 11),
        child: Row(
          children: [
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    title,
                    style: TextStyle(
                      color: primaryText,
                      fontSize: 14.5,
                      fontWeight: FontWeight.w500,
                    ),
                  ),
                  if (subtitle != null && subtitle.isNotEmpty) ...[
                    const SizedBox(height: 2),
                    Text(
                      subtitle,
                      style: TextStyle(
                        color: secondaryText,
                        fontSize: 12,
                      ),
                    ),
                  ],
                ],
              ),
            ),
            const SizedBox(width: 10),
            CupertinoSwitch(
              value: value,
              activeTrackColor: isDark
                  ? const Color(0xFF4ADE80).withValues(alpha: 0.78)
                  : const Color(0xFF18181B),
              onChanged: (v) {
                HapticFeedback.selectionClick();
                onChanged(v);
              },
            ),
          ],
        ),
      );
    }

    return Scaffold(
      backgroundColor: canvasBg,
      body: SafeArea(
        child: AnimatedBuilder(
          animation: Listenable.merge([_messenger, _friendsService]),
          builder: (context, _) {
            final acc = AccountService.instance.account;
            final p = _messenger.preferences;
            final blocked = _friendsService.blockedUsers;
            final hasPhoto = !kIsWeb &&
                p.customAvatarPath.isNotEmpty &&
                File(p.customAvatarPath).existsSync();

            return Column(
              children: [
                Padding(
                  padding: const EdgeInsets.fromLTRB(14, 10, 14, 8),
                  child: Row(
                    children: [
                      GestureDetector(
                        onTap: () => Navigator.of(context).pop(),
                        child: LiquidGlass(
                          materialLevel: 2,
                          blur: 18,
                          refractStrength: 8,
                          chromaticStrength: 0.4,
                          enableJellyFeedback: false,
                          borderRadius: BorderRadius.circular(999),
                          tintColor: surfaceTint.withValues(
                              alpha: isDark ? 0.74 : 0.90),
                          border: glassBorder,
                          padding: const EdgeInsets.all(10),
                          child: Icon(
                            CupertinoIcons.chevron_back,
                            color: primaryText,
                            size: 19,
                          ),
                        ),
                      ),
                      const SizedBox(width: 12),
                      Expanded(
                        child: Text(
                          'Messages Settings & Privacy',
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: TextStyle(
                            color: primaryText,
                            fontSize: 18.5,
                            fontWeight: FontWeight.w700,
                            letterSpacing: -0.3,
                          ),
                        ),
                      ),
                    ],
                  ),
                ),
                Expanded(
                  child: ListView(
                    padding: const EdgeInsets.fromLTRB(16, 4, 16, 28),
                    children: [
                      sectionHeader('MESSENGER PROFILE'),
                      LiquidGlass(
                        materialLevel: 2,
                        blur: 18,
                        refractStrength: 8,
                        chromaticStrength: 0.35,
                        enableJellyFeedback: false,
                        borderRadius: BorderRadius.circular(20),
                        tintColor:
                            surfaceTint.withValues(alpha: isDark ? 0.74 : 0.90),
                        border: glassBorder,
                        padding: const EdgeInsets.all(16),
                        child: Column(
                          children: [
                            Row(
                              children: [
                                GestureDetector(
                                  onTap: () async {
                                    final picked =
                                        await FilePicker.platform.pickFiles(
                                      type: FileType.image,
                                    );
                                    final path =
                                        picked?.files.firstOrNull?.path;
                                    if (path != null && path.isNotEmpty) {
                                      await _messenger.updatePreferences(
                                        p.copyWith(customAvatarPath: path),
                                      );
                                    }
                                  },
                                  child: Stack(
                                    clipBehavior: Clip.none,
                                    children: [
                                      CircleAvatar(
                                        radius: 30,
                                        backgroundColor: isDark
                                            ? const Color(0xFF2D313D)
                                            : const Color(0xFFD6DAE4),
                                        backgroundImage: hasPhoto
                                            ? FileImage(
                                                File(p.customAvatarPath))
                                            : null,
                                        child: hasPhoto
                                            ? null
                                            : Text(
                                                (_nameCtrl.text.trim().isNotEmpty
                                                        ? _nameCtrl.text.trim()
                                                        : 'C')
                                                    .characters
                                                    .first
                                                    .toUpperCase(),
                                                style: TextStyle(
                                                  color: primaryText,
                                                  fontSize: 22,
                                                  fontWeight: FontWeight.w700,
                                                ),
                                              ),
                                      ),
                                      Positioned(
                                        right: -2,
                                        bottom: -2,
                                        child: Container(
                                          padding: const EdgeInsets.all(5),
                                          decoration: BoxDecoration(
                                            color: isDark
                                                ? const Color(0xFF23252D)
                                                : Colors.white,
                                            shape: BoxShape.circle,
                                            border: glassBorder,
                                          ),
                                          child: Icon(
                                            CupertinoIcons.camera_fill,
                                            size: 12,
                                            color: primaryText,
                                          ),
                                        ),
                                      ),
                                    ],
                                  ),
                                ),
                                const SizedBox(width: 14),
                                Expanded(
                                  child: Column(
                                    crossAxisAlignment:
                                        CrossAxisAlignment.start,
                                    children: [
                                      Text(
                                        'Tap photo to change picture',
                                        style: TextStyle(
                                          color: primaryText,
                                          fontSize: 14,
                                          fontWeight: FontWeight.w600,
                                        ),
                                      ),
                                      const SizedBox(height: 3),
                                      Text(
                                        'ID · ${acc.cloudexId}',
                                        style: TextStyle(
                                          color: secondaryText,
                                          fontSize: 12.5,
                                        ),
                                      ),
                                    ],
                                  ),
                                ),
                              ],
                            ),
                            const SizedBox(height: 14),
                            Container(
                              padding: const EdgeInsets.symmetric(
                                horizontal: 14,
                                vertical: 10,
                              ),
                              decoration: BoxDecoration(
                                color: fieldTint,
                                borderRadius: BorderRadius.circular(13),
                                border: glassBorder,
                              ),
                              child: CupertinoTextField(
                                controller: _nameCtrl,
                                placeholder: 'Display Name',
                                prefix: Padding(
                                  padding: const EdgeInsets.only(right: 10),
                                  child: Text(
                                    'Name',
                                    style: TextStyle(
                                      color: secondaryText,
                                      fontSize: 13,
                                      fontWeight: FontWeight.w600,
                                    ),
                                  ),
                                ),
                                style: TextStyle(
                                  color: primaryText,
                                  fontSize: 14.5,
                                ),
                                decoration: null,
                                padding: EdgeInsets.zero,
                              ),
                            ),
                            const SizedBox(height: 10),
                            Container(
                              padding: const EdgeInsets.symmetric(
                                horizontal: 14,
                                vertical: 10,
                              ),
                              decoration: BoxDecoration(
                                color: fieldTint,
                                borderRadius: BorderRadius.circular(13),
                                border: glassBorder,
                              ),
                              child: CupertinoTextField(
                                controller: _userCtrl,
                                placeholder: 'username',
                                prefix: Padding(
                                  padding: const EdgeInsets.only(right: 4),
                                  child: Text(
                                    '@',
                                    style: TextStyle(
                                      color: secondaryText,
                                      fontSize: 14.5,
                                      fontWeight: FontWeight.w600,
                                    ),
                                  ),
                                ),
                                style: TextStyle(
                                  color: primaryText,
                                  fontSize: 14.5,
                                ),
                                decoration: null,
                                padding: EdgeInsets.zero,
                              ),
                            ),
                            const SizedBox(height: 12),
                            SizedBox(
                              width: double.infinity,
                              child: GestureDetector(
                                onTap: _savingProfile
                                    ? null
                                    : () async {
                                        final newName = _nameCtrl.text.trim();
                                        final newUser = _userCtrl.text
                                            .trim()
                                            .replaceAll('@', '');
                                        if (newName.isEmpty) return;
                                        final snackMessenger =
                                            ScaffoldMessenger.of(context);
                                        setState(() => _savingProfile = true);
                                        await AccountService.instance
                                            .updateProfile(
                                          displayName: newName,
                                          username: newUser.isNotEmpty
                                              ? newUser
                                              : null,
                                        );
                                        if (mounted) {
                                          setState(() => _savingProfile = false);
                                          snackMessenger.showSnackBar(
                                            const SnackBar(
                                              content: Text(
                                                  'Messenger profile saved.'),
                                            ),
                                          );
                                        }
                                      },
                                child: LiquidGlass(
                                  materialLevel: 3,
                                  blur: 18,
                                  refractStrength: 8,
                                  chromaticStrength: 0.4,
                                  enableJellyFeedback: false,
                                  borderRadius: BorderRadius.circular(13),
                                  tintColor: isDark
                                      ? const Color(0xFFF4F4F6)
                                          .withValues(alpha: 0.94)
                                      : const Color(0xFF18181B)
                                          .withValues(alpha: 0.92),
                                  padding:
                                      const EdgeInsets.symmetric(vertical: 12),
                                  child: Center(
                                    child: Text(
                                      _savingProfile
                                          ? 'Saving...'
                                          : 'Save Profile',
                                      style: TextStyle(
                                        color: isDark
                                            ? const Color(0xFF111318)
                                            : Colors.white,
                                        fontSize: 14,
                                        fontWeight: FontWeight.w700,
                                      ),
                                    ),
                                  ),
                                ),
                              ),
                            ),
                          ],
                        ),
                      ),
                      sectionHeader('LINKED DEVICES & VIRTUAL NUMBER'),
                      glassCard([
                        InkWell(
                          onTap: () => Navigator.of(context).push(
                            CupertinoPageRoute(
                              builder: (_) => const LinkedDevicesScreen(),
                            ),
                          ),
                          child: Padding(
                            padding: const EdgeInsets.symmetric(
                                horizontal: 16, vertical: 13),
                            child: Row(
                              children: [
                                Icon(
                                  CupertinoIcons.qrcode_viewfinder,
                                  color: primaryText,
                                  size: 20,
                                ),
                                const SizedBox(width: 12),
                                Expanded(
                                  child: Column(
                                    crossAxisAlignment:
                                        CrossAxisAlignment.start,
                                    children: [
                                      Text(
                                        'Linked Devices & Virtual Number',
                                        style: TextStyle(
                                          color: primaryText,
                                          fontSize: 14.5,
                                          fontWeight: FontWeight.w600,
                                        ),
                                      ),
                                      const SizedBox(height: 2),
                                      Text(
                                        'QR/Code pairing & CloudeX privacy alias',
                                        style: TextStyle(
                                          color: secondaryText,
                                          fontSize: 12,
                                        ),
                                      ),
                                    ],
                                  ),
                                ),
                                Icon(
                                  CupertinoIcons.chevron_forward,
                                  color: secondaryText,
                                  size: 16,
                                ),
                              ],
                            ),
                          ),
                        ),
                      ]),
                      sectionHeader('WHO CAN SEE & CONTACT ME'),
                      glassCard([
                        selectorRow(
                          label: 'Profile Photo',
                          value: p.profilePhotoVisibility,
                          options: audience3,
                          onChanged: (v) => _messenger.updatePreferences(
                            p.copyWith(profilePhotoVisibility: v),
                          ),
                        ),
                        selectorRow(
                          label: 'Find Me in Search',
                          value: p.searchVisibility,
                          options: const [
                            ('everyone', 'Everyone'),
                            ('id_only', 'By ID Only'),
                            ('nobody', 'Nobody'),
                          ],
                          onChanged: (v) => _messenger.updatePreferences(
                            p.copyWith(searchVisibility: v),
                          ),
                        ),
                        selectorRow(
                          label: 'Last Seen & Online',
                          value: p.lastSeenVisibility,
                          options: audience3,
                          onChanged: (v) => _messenger.updatePreferences(
                            p.copyWith(
                              lastSeenVisibility: v,
                              showOnline: v != 'nobody',
                            ),
                          ),
                        ),
                        selectorRow(
                          label: 'Who Can Add to Groups',
                          value: p.groupAddPermission,
                          options: audience3,
                          onChanged: (v) => _messenger.updatePreferences(
                            p.copyWith(groupAddPermission: v),
                          ),
                        ),
                        selectorRow(
                          label: 'Calls Privacy',
                          value: p.callsPermission,
                          options: const [
                            ('everyone', 'Everyone'),
                            ('friends', 'My Friends'),
                            ('silence_unknown', 'Silence Unknown'),
                            ('nobody', 'Nobody'),
                          ],
                          onChanged: (v) => _messenger.updatePreferences(
                            p.copyWith(callsPermission: v),
                          ),
                        ),
                        selectorRow(
                          label: 'Default Message Timer',
                          value: p.defaultVanishSeconds.toString(),
                          options: VanishModeOption.values
                              .map((o) => (o.seconds.toString(), o.label))
                              .toList(),
                          onChanged: (v) {
                            final secs = int.tryParse(v);
                            if (secs != null) {
                              _messenger.updatePreferences(
                                p.copyWith(defaultVanishSeconds: secs),
                              );
                            }
                          },
                        ),
                        toggleRow(
                          title: 'Read Receipts',
                          subtitle: 'Show double-check when you read messages',
                          value: p.readReceipts,
                          onChanged: (v) => _messenger.updatePreferences(
                            p.copyWith(readReceipts: v),
                          ),
                        ),
                      ]),
                      sectionHeader('ADVANCED PRIVACY & SECURITY'),
                      glassCard([
                        toggleRow(
                          title: 'Show Typing Indicator',
                          subtitle: 'Let others see when you are typing',
                          value: p.showTypingIndicator,
                          onChanged: (v) => _messenger.updatePreferences(
                            p.copyWith(showTypingIndicator: v),
                          ),
                        ),
                        toggleRow(
                          title: 'Biometric Lock for Messages',
                          subtitle: 'Require Face ID or Fingerprint to unlock',
                          value: p.biometricAppLock,
                          onChanged: (v) => _messenger.updatePreferences(
                            p.copyWith(biometricAppLock: v),
                          ),
                        ),
                        toggleRow(
                          title: 'Link Previews in Chat',
                          subtitle: 'Disable to stop auto-fetching URLs',
                          value: p.linkPreviews,
                          onChanged: (v) => _messenger.updatePreferences(
                            p.copyWith(linkPreviews: v),
                          ),
                        ),
                        toggleRow(
                          title: 'Screenshot Protection',
                          subtitle: 'Block screenshots inside private chats',
                          value: p.screenshotProtection,
                          onChanged: (v) => _messenger.updatePreferences(
                            p.copyWith(screenshotProtection: v),
                          ),
                        ),
                        selectorRow(
                          label: 'Forwarded Message Link',
                          value: p.forwardAttribution,
                          options: audience3,
                          onChanged: (v) => _messenger.updatePreferences(
                            p.copyWith(forwardAttribution: v),
                          ),
                        ),
                        selectorRow(
                          label: 'Auto-Download Media',
                          value: p.mediaAutoDownload,
                          options: const [
                            ('wifi', 'Wi-Fi Only'),
                            ('always', 'Always'),
                            ('never', 'Never'),
                          ],
                          onChanged: (v) => _messenger.updatePreferences(
                            p.copyWith(mediaAutoDownload: v),
                          ),
                        ),
                      ]),
                      sectionHeader('BLOCKED FRIENDS (${blocked.length})'),
                      if (blocked.isEmpty)
                        LiquidGlass(
                          materialLevel: 1,
                          blur: 14,
                          refractStrength: 6,
                          chromaticStrength: 0.3,
                          enableJellyFeedback: false,
                          borderRadius: BorderRadius.circular(16),
                          tintColor: surfaceTint.withValues(
                              alpha: isDark ? 0.65 : 0.85),
                          border: glassBorder,
                          padding: const EdgeInsets.symmetric(
                              horizontal: 16, vertical: 14),
                          child: Text(
                            'No blocked friends.',
                            style: TextStyle(
                              color: secondaryText,
                              fontSize: 13.5,
                            ),
                          ),
                        )
                      else
                        glassCard([
                          for (final b in blocked)
                            Padding(
                              padding: const EdgeInsets.symmetric(
                                horizontal: 16,
                                vertical: 10,
                              ),
                              child: Row(
                                children: [
                                  Expanded(
                                    child: Column(
                                      crossAxisAlignment:
                                          CrossAxisAlignment.start,
                                      children: [
                                        Text(
                                          b.displayName,
                                          style: TextStyle(
                                            color: primaryText,
                                            fontSize: 14.5,
                                            fontWeight: FontWeight.w600,
                                          ),
                                        ),
                                        Text(
                                          '@${b.username}',
                                          style: TextStyle(
                                            color: secondaryText,
                                            fontSize: 12,
                                          ),
                                        ),
                                      ],
                                    ),
                                  ),
                                  GestureDetector(
                                    onTap: () =>
                                        _friendsService.unblockUser(b.cloudexId),
                                    child: LiquidGlass(
                                      materialLevel: 2,
                                      blur: 14,
                                      enableJellyFeedback: false,
                                      borderRadius: BorderRadius.circular(999),
                                      tintColor: fieldTint.withValues(
                                          alpha: isDark ? 0.85 : 0.90),
                                      padding: const EdgeInsets.symmetric(
                                        horizontal: 12,
                                        vertical: 6,
                                      ),
                                      child: Text(
                                        'Unblock',
                                        style: TextStyle(
                                          color: primaryText,
                                          fontSize: 12.5,
                                          fontWeight: FontWeight.w600,
                                        ),
                                      ),
                                    ),
                                  ),
                                ],
                              ),
                            ),
                        ]),
                      sectionHeader('DISPLAY & SYNC'),
                      glassCard([
                        selectorRow(
                          label: 'Message Text Size',
                          value: p.textScale,
                          options: const [
                            ('compact', 'Compact'),
                            ('standard', 'Standard'),
                            ('large', 'Large'),
                          ],
                          onChanged: (v) => _messenger.updatePreferences(
                            p.copyWith(textScale: v),
                          ),
                        ),
                        toggleRow(
                          title: 'Reduced Motion',
                          subtitle: 'Minimize animations in Messages',
                          value: p.reducedMotion,
                          onChanged: (v) => _messenger.updatePreferences(
                            p.copyWith(reducedMotion: v),
                          ),
                        ),
                      ]),
                      sectionHeader('CLOSED-APP PUSH DIAGNOSTICS'),
                      glassCard([
                        InkWell(
                          onTap: () async {
                            HapticFeedback.mediumImpact();
                            final snack = ScaffoldMessenger.of(context);
                            final res = await _messenger
                                .sendTestClosedAppPush(delaySeconds: 5);
                            if (!mounted) return;
                            if (res['ok'] == true) {
                              snack.showSnackBar(
                                const SnackBar(
                                  content: Text(
                                    'Push queued (5s). Close or swipe CloudeX away now to verify closed-app notification.',
                                  ),
                                ),
                              );
                            } else {
                              snack.showSnackBar(
                                SnackBar(
                                  content: Text(
                                    res['error']?.toString() ??
                                        'Could not send test push.',
                                  ),
                                ),
                              );
                            }
                          },
                          child: Padding(
                            padding: const EdgeInsets.symmetric(
                                horizontal: 16, vertical: 13),
                            child: Row(
                              children: [
                                Icon(
                                  CupertinoIcons.bell_circle_fill,
                                  color: primaryText,
                                  size: 21,
                                ),
                                const SizedBox(width: 12),
                                Expanded(
                                  child: Column(
                                    crossAxisAlignment:
                                        CrossAxisAlignment.start,
                                    children: [
                                      Text(
                                        'Test Closed-App Notification (5s)',
                                        style: TextStyle(
                                          color: primaryText,
                                          fontSize: 14.5,
                                          fontWeight: FontWeight.w600,
                                        ),
                                      ),
                                      const SizedBox(height: 2),
                                      Text(
                                        'Tap, close app immediately, and verify FCM wake-up',
                                        style: TextStyle(
                                          color: secondaryText,
                                          fontSize: 12,
                                        ),
                                      ),
                                    ],
                                  ),
                                ),
                                Icon(
                                  CupertinoIcons.paperplane_fill,
                                  color: secondaryText,
                                  size: 16,
                                ),
                              ],
                            ),
                          ),
                        ),
                      ]),
                      const SizedBox(height: 14),
                      GestureDetector(
                        onTap: () async {
                          HapticFeedback.selectionClick();
                          await _messenger.syncAccountNow();
                          if (context.mounted) {
                            ScaffoldMessenger.of(context).showSnackBar(
                              const SnackBar(
                                content: Text('Account messages synced.'),
                              ),
                            );
                          }
                        },
                        child: LiquidGlass(
                          materialLevel: 2,
                          blur: 18,
                          refractStrength: 8,
                          chromaticStrength: 0.35,
                          enableJellyFeedback: false,
                          borderRadius: BorderRadius.circular(16),
                          tintColor: surfaceTint.withValues(
                              alpha: isDark ? 0.78 : 0.92),
                          border: glassBorder,
                          padding: const EdgeInsets.symmetric(vertical: 14),
                          child: Center(
                            child: Text(
                              'Sync Account Now',
                              style: TextStyle(
                                color: primaryText,
                                fontSize: 14.5,
                                fontWeight: FontWeight.w600,
                              ),
                            ),
                          ),
                        ),
                      ),
                    ],
                  ),
                ),
              ],
            );
          },
        ),
      ),
    );
  }
}
