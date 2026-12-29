import 'dart:io';
import 'package:file_picker/file_picker.dart';
import 'package:flutter/cupertino.dart';
import 'package:flutter/foundation.dart' show kIsWeb;
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import '../models/messenger_models.dart';
import '../services/friends_sharing_service.dart';
import '../services/messenger_service.dart';
import '../widgets/liquid_glass.dart';

class NewChatAndGroupScreen extends StatefulWidget {
  final ValueChanged<FriendContact> onSelectFriend;
  final ValueChanged<ChatThreadSummary> onGroupCreated;
  final VoidCallback onAddFriendById;

  const NewChatAndGroupScreen({
    super.key,
    required this.onSelectFriend,
    required this.onGroupCreated,
    required this.onAddFriendById,
  });

  @override
  State<NewChatAndGroupScreen> createState() => _NewChatAndGroupScreenState();
}

class _NewChatAndGroupScreenState extends State<NewChatAndGroupScreen> {
  final TextEditingController _searchCtrl = TextEditingController();
  String _query = '';

  @override
  void dispose() {
    _searchCtrl.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final isDark = Theme.of(context).brightness == Brightness.dark;
    final canvasBg = isDark ? const Color(0xFF000000) : const Color(0xFFF2F3F7);
    final surfaceTint =
        isDark ? const Color(0xFF17181D) : const Color(0xFFFFFFFF);
    final primaryText =
        isDark ? const Color(0xFFF5F5F7) : const Color(0xFF111318);
    final secondaryText =
        isDark ? const Color(0xFF9EA2AB) : const Color(0xFF6B7280);
    final glassBorder = Border.all(
      color: isDark
          ? Colors.white.withValues(alpha: 0.14)
          : Colors.black.withValues(alpha: 0.08),
    );

    return Scaffold(
      backgroundColor: canvasBg,
      body: SafeArea(
        child: AnimatedBuilder(
          animation: FriendsSharingService.instance,
          builder: (context, _) {
            final allFriends = FriendsSharingService.instance.acceptedFriends;
            final q = _query.trim().toLowerCase();
            final friends = q.isEmpty
                ? allFriends
                : allFriends
                    .where((f) =>
                        f.displayName.toLowerCase().contains(q) ||
                        f.username.toLowerCase().contains(q) ||
                        f.cloudexId.toLowerCase().contains(q))
                    .toList();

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
                          'New Chat',
                          style: TextStyle(
                            color: primaryText,
                            fontSize: 19,
                            fontWeight: FontWeight.w700,
                            letterSpacing: -0.3,
                          ),
                        ),
                      ),
                      GestureDetector(
                        onTap: widget.onAddFriendById,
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
                          padding: const EdgeInsets.symmetric(
                              horizontal: 12, vertical: 8),
                          child: Row(
                            mainAxisSize: MainAxisSize.min,
                            children: [
                              Icon(CupertinoIcons.person_add,
                                  size: 15, color: primaryText),
                              const SizedBox(width: 6),
                              Text(
                                'Add Friend',
                                style: TextStyle(
                                  color: primaryText,
                                  fontSize: 12.5,
                                  fontWeight: FontWeight.w600,
                                ),
                              ),
                            ],
                          ),
                        ),
                      ),
                    ],
                  ),
                ),
                Padding(
                  padding: const EdgeInsets.fromLTRB(16, 4, 16, 12),
                  child: LiquidGlass(
                    materialLevel: 1,
                    blur: 16,
                    refractStrength: 6,
                    chromaticStrength: 0.3,
                    enableJellyFeedback: false,
                    borderRadius: BorderRadius.circular(999),
                    tintColor:
                        surfaceTint.withValues(alpha: isDark ? 0.64 : 0.86),
                    border: glassBorder,
                    padding: const EdgeInsets.symmetric(horizontal: 10),
                    child: CupertinoSearchTextField(
                      controller: _searchCtrl,
                      placeholder: 'Search friends...',
                      placeholderStyle:
                          TextStyle(color: secondaryText, fontSize: 14),
                      style: TextStyle(color: primaryText, fontSize: 14),
                      itemColor: secondaryText,
                      backgroundColor: Colors.transparent,
                      onChanged: (v) => setState(() => _query = v),
                      onSuffixTap: () {
                        _searchCtrl.clear();
                        setState(() => _query = '');
                      },
                    ),
                  ),
                ),
                Padding(
                  padding: const EdgeInsets.fromLTRB(16, 0, 16, 14),
                  child: GestureDetector(
                    onTap: () async {
                      HapticFeedback.selectionClick();
                      final createdThread =
                          await Navigator.of(context).push<ChatThreadSummary>(
                        CupertinoPageRoute(
                          builder: (_) => const CreateGroupScreen(),
                        ),
                      );
                      if (createdThread != null && context.mounted) {
                        Navigator.of(context).pop();
                        widget.onGroupCreated(createdThread);
                      }
                    },
                    child: LiquidGlass(
                      materialLevel: 2,
                      blur: 20,
                      refractStrength: 9,
                      chromaticStrength: 0.45,
                      enableJellyFeedback: false,
                      borderRadius: BorderRadius.circular(18),
                      tintColor:
                          surfaceTint.withValues(alpha: isDark ? 0.78 : 0.92),
                      border: glassBorder,
                      padding: const EdgeInsets.symmetric(
                          horizontal: 16, vertical: 14),
                      child: Row(
                        children: [
                          Container(
                            width: 42,
                            height: 42,
                            decoration: BoxDecoration(
                              color: isDark
                                  ? Colors.white.withValues(alpha: 0.12)
                                  : Colors.black.withValues(alpha: 0.08),
                              shape: BoxShape.circle,
                            ),
                            child: Icon(
                              CupertinoIcons.group_solid,
                              color: primaryText,
                              size: 21,
                            ),
                          ),
                          const SizedBox(width: 14),
                          Expanded(
                            child: Column(
                              crossAxisAlignment: CrossAxisAlignment.start,
                              children: [
                                Text(
                                  'Create Group',
                                  style: TextStyle(
                                    color: primaryText,
                                    fontSize: 15.5,
                                    fontWeight: FontWeight.w700,
                                  ),
                                ),
                                const SizedBox(height: 2),
                                Text(
                                  'Set group name, optional photo & add friends',
                                  style: TextStyle(
                                    color: secondaryText,
                                    fontSize: 12.5,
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
                ),
                Padding(
                  padding: const EdgeInsets.fromLTRB(20, 0, 20, 8),
                  child: Row(
                    children: [
                      Text(
                        'FRIENDS (${friends.length})',
                        style: TextStyle(
                          color: secondaryText,
                          fontSize: 11.5,
                          fontWeight: FontWeight.w700,
                          letterSpacing: 0.7,
                        ),
                      ),
                    ],
                  ),
                ),
                Expanded(
                  child: friends.isEmpty
                      ? Center(
                          child: Padding(
                            padding: const EdgeInsets.all(24),
                            child: Text(
                              q.isEmpty
                                  ? 'No friends yet. Tap "Add Friend" above to connect by username or ID.'
                                  : 'No friends match "$_query".',
                              textAlign: TextAlign.center,
                              style: TextStyle(
                                color: secondaryText,
                                fontSize: 14,
                              ),
                            ),
                          ),
                        )
                      : ListView.separated(
                          padding: const EdgeInsets.fromLTRB(16, 0, 16, 24),
                          itemCount: friends.length,
                          separatorBuilder: (_, __) =>
                              const SizedBox(height: 8),
                          itemBuilder: (_, idx) {
                            final f = friends[idx];
                            return GestureDetector(
                              onTap: () {
                                Navigator.of(context).pop();
                                widget.onSelectFriend(f);
                              },
                              child: LiquidGlass(
                                materialLevel: 1,
                                blur: 16,
                                refractStrength: 7,
                                chromaticStrength: 0.3,
                                enableJellyFeedback: false,
                                borderRadius: BorderRadius.circular(16),
                                tintColor: surfaceTint.withValues(
                                    alpha: isDark ? 0.68 : 0.88),
                                border: glassBorder,
                                padding: const EdgeInsets.symmetric(
                                  horizontal: 14,
                                  vertical: 11,
                                ),
                                child: Row(
                                  children: [
                                    Stack(
                                      clipBehavior: Clip.none,
                                      children: [
                                        CircleAvatar(
                                          radius: 21,
                                          backgroundColor: isDark
                                              ? const Color(0xFF2D313D)
                                              : const Color(0xFFD6DAE4),
                                          child: Text(
                                            (f.displayName.isNotEmpty
                                                    ? f.displayName
                                                    : 'C')
                                                .characters
                                                .first
                                                .toUpperCase(),
                                            style: TextStyle(
                                              color: primaryText,
                                              fontWeight: FontWeight.w700,
                                              fontSize: 15,
                                            ),
                                          ),
                                        ),
                                        if (f.isOnline)
                                          Positioned(
                                            right: -1,
                                            bottom: -1,
                                            child: Container(
                                              width: 11,
                                              height: 11,
                                              decoration: BoxDecoration(
                                                color:
                                                    const Color(0xFF22C55E),
                                                shape: BoxShape.circle,
                                                border: Border.all(
                                                  color: canvasBg,
                                                  width: 2,
                                                ),
                                              ),
                                            ),
                                          ),
                                      ],
                                    ),
                                    const SizedBox(width: 12),
                                    Expanded(
                                      child: Column(
                                        crossAxisAlignment:
                                            CrossAxisAlignment.start,
                                        children: [
                                          Text(
                                            f.displayName,
                                            maxLines: 1,
                                            overflow: TextOverflow.ellipsis,
                                            style: TextStyle(
                                              color: primaryText,
                                              fontSize: 15,
                                              fontWeight: FontWeight.w600,
                                            ),
                                          ),
                                          const SizedBox(height: 2),
                                          Text(
                                            '@${f.username} · ${f.cloudexId}',
                                            maxLines: 1,
                                            overflow: TextOverflow.ellipsis,
                                            style: TextStyle(
                                              color: secondaryText,
                                              fontSize: 12,
                                            ),
                                          ),
                                        ],
                                      ),
                                    ),
                                    Icon(
                                      CupertinoIcons.chat_bubble,
                                      color: secondaryText,
                                      size: 18,
                                    ),
                                  ],
                                ),
                              ),
                            );
                          },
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

class CreateGroupScreen extends StatefulWidget {
  const CreateGroupScreen({super.key});

  @override
  State<CreateGroupScreen> createState() => _CreateGroupScreenState();
}

class _CreateGroupScreenState extends State<CreateGroupScreen> {
  final TextEditingController _nameCtrl = TextEditingController();
  final Set<String> _selectedIds = {};
  String _groupPhotoPath = '';
  bool _creating = false;

  @override
  void dispose() {
    _nameCtrl.dispose();
    super.dispose();
  }

  Future<void> _pickPhoto() async {
    final picked = await FilePicker.platform.pickFiles(type: FileType.image);
    final path = picked?.files.firstOrNull?.path;
    if (path != null && path.isNotEmpty && mounted) {
      setState(() => _groupPhotoPath = path);
    }
  }

  Future<void> _createGroup() async {
    final name = _nameCtrl.text.trim();
    if (name.isEmpty || _creating) return;
    setState(() => _creating = true);
    final tid = await MessengerService.instance.createGroupChat(
      name: name,
      memberIds: _selectedIds.toList(),
      localAvatarPath: _groupPhotoPath.isNotEmpty ? _groupPhotoPath : null,
    );
    if (!mounted) return;
    setState(() => _creating = false);
    if (tid != null) {
      final thread = MessengerService.instance.threadById(tid);
      Navigator.of(context).pop(thread);
    }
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
    final glassBorder = Border.all(
      color: isDark
          ? Colors.white.withValues(alpha: 0.14)
          : Colors.black.withValues(alpha: 0.08),
    );
    final friends = FriendsSharingService.instance.acceptedFriends;
    final hasPhoto = !kIsWeb &&
        _groupPhotoPath.isNotEmpty &&
        File(_groupPhotoPath).existsSync();

    return Scaffold(
      backgroundColor: canvasBg,
      body: SafeArea(
        child: Column(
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
                      'New Group',
                      style: TextStyle(
                        color: primaryText,
                        fontSize: 19,
                        fontWeight: FontWeight.w700,
                        letterSpacing: -0.3,
                      ),
                    ),
                  ),
                ],
              ),
            ),
            Padding(
              padding: const EdgeInsets.fromLTRB(16, 6, 16, 14),
              child: LiquidGlass(
                materialLevel: 2,
                blur: 18,
                refractStrength: 8,
                chromaticStrength: 0.35,
                enableJellyFeedback: false,
                borderRadius: BorderRadius.circular(20),
                tintColor: surfaceTint.withValues(alpha: isDark ? 0.76 : 0.92),
                border: glassBorder,
                padding: const EdgeInsets.all(16),
                child: Row(
                  children: [
                    GestureDetector(
                      onTap: _pickPhoto,
                      child: Stack(
                        clipBehavior: Clip.none,
                        children: [
                          CircleAvatar(
                            radius: 30,
                            backgroundColor: isDark
                                ? Colors.white.withValues(alpha: 0.10)
                                : Colors.black.withValues(alpha: 0.08),
                            backgroundImage: hasPhoto
                                ? FileImage(File(_groupPhotoPath))
                                : null,
                            child: hasPhoto
                                ? null
                                : Icon(
                                    CupertinoIcons.camera_fill,
                                    color: primaryText,
                                    size: 22,
                                  ),
                          ),
                          if (hasPhoto)
                            Positioned(
                              right: -2,
                              bottom: -2,
                              child: GestureDetector(
                                onTap: () =>
                                    setState(() => _groupPhotoPath = ''),
                                child: Container(
                                  padding: const EdgeInsets.all(4),
                                  decoration: BoxDecoration(
                                    color: canvasBg,
                                    shape: BoxShape.circle,
                                    border: glassBorder,
                                  ),
                                  child: Icon(
                                    CupertinoIcons.xmark,
                                    size: 10,
                                    color: primaryText,
                                  ),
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
                          Container(
                            padding: const EdgeInsets.symmetric(
                              horizontal: 12,
                              vertical: 10,
                            ),
                            decoration: BoxDecoration(
                              color: fieldTint,
                              borderRadius: BorderRadius.circular(13),
                              border: glassBorder,
                            ),
                            child: CupertinoTextField(
                              controller: _nameCtrl,
                              placeholder: 'Group Name',
                              placeholderStyle: TextStyle(
                                color: secondaryText,
                                fontSize: 15,
                              ),
                              style: TextStyle(
                                color: primaryText,
                                fontSize: 15,
                                fontWeight: FontWeight.w600,
                              ),
                              decoration: null,
                              padding: EdgeInsets.zero,
                              onChanged: (_) => setState(() {}),
                            ),
                          ),
                          const SizedBox(height: 6),
                          Text(
                            hasPhoto
                                ? 'Group photo selected (tap to change)'
                                : 'Tap camera icon to add optional photo',
                            style: TextStyle(
                              color: secondaryText,
                              fontSize: 11.5,
                            ),
                          ),
                        ],
                      ),
                    ),
                  ],
                ),
              ),
            ),
            Padding(
              padding: const EdgeInsets.fromLTRB(20, 0, 20, 8),
              child: Row(
                children: [
                  Text(
                    'SELECT FRIENDS (${_selectedIds.length} SELECTED)',
                    style: TextStyle(
                      color: secondaryText,
                      fontSize: 11.5,
                      fontWeight: FontWeight.w700,
                      letterSpacing: 0.7,
                    ),
                  ),
                ],
              ),
            ),
            Expanded(
              child: friends.isEmpty
                  ? Center(
                      child: Text(
                        'Add accepted friends first to add them to this group.',
                        style: TextStyle(color: secondaryText, fontSize: 13.5),
                      ),
                    )
                  : ListView.separated(
                      padding: const EdgeInsets.fromLTRB(16, 0, 16, 16),
                      itemCount: friends.length,
                      separatorBuilder: (_, __) => const SizedBox(height: 8),
                      itemBuilder: (_, idx) {
                        final f = friends[idx];
                        final checked = _selectedIds.contains(f.cloudexId);
                        return GestureDetector(
                          onTap: () {
                            HapticFeedback.selectionClick();
                            setState(() {
                              if (checked) {
                                _selectedIds.remove(f.cloudexId);
                              } else {
                                _selectedIds.add(f.cloudexId);
                              }
                            });
                          },
                          child: LiquidGlass(
                            materialLevel: checked ? 2 : 1,
                            blur: 16,
                            refractStrength: 7,
                            chromaticStrength: 0.35,
                            enableJellyFeedback: false,
                            borderRadius: BorderRadius.circular(16),
                            tintColor: surfaceTint.withValues(
                                alpha: isDark
                                    ? (checked ? 0.84 : 0.66)
                                    : (checked ? 0.96 : 0.86)),
                            border: checked
                                ? Border.all(
                                    color: isDark
                                        ? Colors.white.withValues(alpha: 0.32)
                                        : Colors.black.withValues(alpha: 0.22),
                                    width: 1.2,
                                  )
                                : glassBorder,
                            padding: const EdgeInsets.symmetric(
                                horizontal: 14, vertical: 11),
                            child: Row(
                              children: [
                                CircleAvatar(
                                  radius: 20,
                                  backgroundColor: isDark
                                      ? const Color(0xFF2D313D)
                                      : const Color(0xFFD6DAE4),
                                  child: Text(
                                    (f.displayName.isNotEmpty
                                            ? f.displayName
                                            : 'C')
                                        .characters
                                        .first
                                        .toUpperCase(),
                                    style: TextStyle(
                                      color: primaryText,
                                      fontWeight: FontWeight.w700,
                                    ),
                                  ),
                                ),
                                const SizedBox(width: 12),
                                Expanded(
                                  child: Column(
                                    crossAxisAlignment:
                                        CrossAxisAlignment.start,
                                    children: [
                                      Text(
                                        f.displayName,
                                        style: TextStyle(
                                          color: primaryText,
                                          fontSize: 15,
                                          fontWeight: FontWeight.w600,
                                        ),
                                      ),
                                      Text(
                                        '@${f.username}',
                                        style: TextStyle(
                                          color: secondaryText,
                                          fontSize: 12,
                                        ),
                                      ),
                                    ],
                                  ),
                                ),
                                Icon(
                                  checked
                                      ? CupertinoIcons.checkmark_circle_fill
                                      : CupertinoIcons.circle,
                                  color: checked ? primaryText : secondaryText,
                                  size: 22,
                                ),
                              ],
                            ),
                          ),
                        );
                      },
                    ),
            ),
            Padding(
              padding: const EdgeInsets.fromLTRB(16, 8, 16, 16),
              child: GestureDetector(
                onTap:
                    (_nameCtrl.text.trim().isEmpty || _creating) ? null : _createGroup,
                child: LiquidGlass(
                  materialLevel: 3,
                  blur: 20,
                  refractStrength: 9,
                  chromaticStrength: 0.45,
                  enableJellyFeedback: false,
                  borderRadius: BorderRadius.circular(18),
                  tintColor: (_nameCtrl.text.trim().isEmpty
                          ? (isDark
                              ? const Color(0xFF2A2C34)
                              : const Color(0xFFD4D6DC))
                          : (isDark
                              ? const Color(0xFFF4F4F6)
                              : const Color(0xFF18181B)))
                      .withValues(alpha: 0.94),
                  padding: const EdgeInsets.symmetric(vertical: 15),
                  child: Center(
                    child: Text(
                      _creating
                          ? 'Creating Group...'
                          : _selectedIds.isEmpty
                              ? 'Create Group'
                              : 'Create Group (${_selectedIds.length})',
                      style: TextStyle(
                        color: _nameCtrl.text.trim().isEmpty
                            ? secondaryText
                            : (isDark ? const Color(0xFF111318) : Colors.white),
                        fontSize: 15.5,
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
    );
  }
}
