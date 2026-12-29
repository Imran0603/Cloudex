import 'package:flutter/cupertino.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:intl/intl.dart';
import '../models/messenger_models.dart';
import '../services/account_service.dart';
import '../services/friends_sharing_service.dart';
import '../services/messenger_service.dart';

class ChatPollBubbleCard extends StatelessWidget {
  final ChatMessage msg;
  final ChatPollData poll;
  final bool isMe;
  final String myId;
  final VoidCallback? onVoted;

  const ChatPollBubbleCard({
    super.key,
    required this.msg,
    required this.poll,
    required this.isMe,
    required this.myId,
    this.onVoted,
  });

  @override
  Widget build(BuildContext context) {
    final isDark = Theme.of(context).brightness == Brightness.dark;
    final titleColor = isMe
        ? Colors.white
        : (isDark ? const Color(0xFFF5F5F7) : const Color(0xFF111318));
    final subColor = isMe
        ? Colors.white.withValues(alpha: 0.84)
        : (isDark ? const Color(0xFFA1A1AA) : const Color(0xFF52525B));
    final trackBg = isMe
        ? Colors.black.withValues(alpha: 0.18)
        : (isDark
            ? Colors.white.withValues(alpha: 0.08)
            : Colors.black.withValues(alpha: 0.06));
    final fillBar = isMe
        ? Colors.white.withValues(alpha: 0.28)
        : (isDark
            ? const Color(0xFF4DA3FF).withValues(alpha: 0.28)
            : const Color(0xFF005CE6).withValues(alpha: 0.16));
    final selectedBorder = isMe
        ? Colors.white.withValues(alpha: 0.72)
        : (isDark ? const Color(0xFF4DA3FF) : const Color(0xFF005CE6));

    final totalVotes = poll.totalVotes;
    final uniqueVoters = poll.uniqueVoterCount;
    final mySelectedIds = poll.options
        .where((o) => o.voterIds.contains(myId))
        .map((o) => o.id)
        .toSet();

    final metaParts = <String>[
      poll.anonymous ? 'Anonymous poll' : 'Public poll',
      if (poll.allowMultiple) 'Multiple answers',
      if (poll.closed) 'Closed',
    ];

    return ConstrainedBox(
      constraints: const BoxConstraints(minWidth: 220, maxWidth: 280),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        mainAxisSize: MainAxisSize.min,
        children: [
          Text(
            poll.question,
            style: TextStyle(
              color: titleColor,
              fontSize: 15,
              fontWeight: FontWeight.w700,
              height: 1.28,
            ),
          ),
          const SizedBox(height: 3),
          Text(
            metaParts.join(' · '),
            style: TextStyle(
              color: subColor,
              fontSize: 11.5,
              fontWeight: FontWeight.w500,
            ),
          ),
          const SizedBox(height: 10),
          for (int i = 0; i < poll.options.length; i++) ...[
            if (i > 0) const SizedBox(height: 7),
            () {
              final opt = poll.options[i];
              final selected = mySelectedIds.contains(opt.id);
              final count = opt.voterIds.length;
              final pct = totalVotes > 0 ? (count / totalVotes) : 0.0;
              final pctLabel = '${(pct * 100).round()}%';

              return Semantics(
                button: true,
                selected: selected,
                label: '${opt.text}, $pctLabel, $count votes',
                child: InkWell(
                  borderRadius: BorderRadius.circular(11),
                  onTap: poll.closed
                      ? null
                      : () {
                          HapticFeedback.selectionClick();
                          final next = <String>{...mySelectedIds};
                          if (poll.allowMultiple) {
                            if (selected) {
                              next.remove(opt.id);
                            } else {
                              next.add(opt.id);
                            }
                          } else {
                            next.clear();
                            if (!selected) next.add(opt.id);
                          }
                          MessengerService.instance.votePoll(
                            threadId: msg.threadId,
                            messageId: msg.id,
                            optionIds: next.toList(),
                          );
                          onVoted?.call();
                        },
                  child: Container(
                    constraints: const BoxConstraints(minHeight: 44),
                    decoration: BoxDecoration(
                      color: trackBg,
                      borderRadius: BorderRadius.circular(11),
                      border: Border.all(
                        color: selected
                            ? selectedBorder
                            : Colors.transparent,
                        width: 1.2,
                      ),
                    ),
                    clipBehavior: Clip.antiAlias,
                    child: Stack(
                      alignment: Alignment.centerLeft,
                      children: [
                        if (pct > 0)
                          Positioned.fill(
                            child: FractionallySizedBox(
                              alignment: Alignment.centerLeft,
                              widthFactor: pct.clamp(0.0, 1.0),
                              child: Container(color: fillBar),
                            ),
                          ),
                        Padding(
                          padding: const EdgeInsets.symmetric(
                            horizontal: 11,
                            vertical: 10,
                          ),
                          child: Row(
                            children: [
                              Icon(
                                selected
                                    ? CupertinoIcons.checkmark_circle_fill
                                    : CupertinoIcons.circle,
                                size: 17,
                                color: selected ? titleColor : subColor,
                              ),
                              const SizedBox(width: 8),
                              Expanded(
                                child: Text(
                                  opt.text,
                                  style: TextStyle(
                                    color: titleColor,
                                    fontSize: 13.5,
                                    fontWeight: selected
                                        ? FontWeight.w700
                                        : FontWeight.w500,
                                  ),
                                ),
                              ),
                              const SizedBox(width: 8),
                              Text(
                                pctLabel,
                                style: TextStyle(
                                  color: titleColor,
                                  fontSize: 12.5,
                                  fontWeight: FontWeight.w700,
                                  fontFeatures: const [
                                    FontFeature.tabularFigures(),
                                  ],
                                ),
                              ),
                            ],
                          ),
                        ),
                      ],
                    ),
                  ),
                ),
              );
            }(),
          ],
          const SizedBox(height: 8),
          Text(
            uniqueVoters == 1 ? '1 voter' : '$uniqueVoters voters',
            style: TextStyle(
              color: subColor,
              fontSize: 11.5,
              fontWeight: FontWeight.w600,
            ),
          ),
        ],
      ),
    );
  }
}

class ChatChecklistBubbleCard extends StatelessWidget {
  final ChatMessage msg;
  final ChatChecklistData checklist;
  final bool isMe;

  const ChatChecklistBubbleCard({
    super.key,
    required this.msg,
    required this.checklist,
    required this.isMe,
  });

  @override
  Widget build(BuildContext context) {
    final isDark = Theme.of(context).brightness == Brightness.dark;
    final titleColor = isMe
        ? Colors.white
        : (isDark ? const Color(0xFFF5F5F7) : const Color(0xFF111318));
    final subColor = isMe
        ? Colors.white.withValues(alpha: 0.84)
        : (isDark ? const Color(0xFFA1A1AA) : const Color(0xFF52525B));
    final rowBg = isMe
        ? Colors.black.withValues(alpha: 0.16)
        : (isDark
            ? Colors.white.withValues(alpha: 0.07)
            : Colors.black.withValues(alpha: 0.05));

    final doneCount = checklist.completedCount;
    final total = checklist.items.length;

    return ConstrainedBox(
      constraints: const BoxConstraints(minWidth: 220, maxWidth: 280),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        mainAxisSize: MainAxisSize.min,
        children: [
          Row(
            children: [
              Icon(
                CupertinoIcons.checkmark_square_fill,
                size: 16,
                color: titleColor,
              ),
              const SizedBox(width: 7),
              Expanded(
                child: Text(
                  checklist.title,
                  style: TextStyle(
                    color: titleColor,
                    fontSize: 14.5,
                    fontWeight: FontWeight.w700,
                  ),
                ),
              ),
              Text(
                '$doneCount/$total',
                style: TextStyle(
                  color: subColor,
                  fontSize: 12,
                  fontWeight: FontWeight.w700,
                  fontFeatures: const [FontFeature.tabularFigures()],
                ),
              ),
            ],
          ),
          const SizedBox(height: 8),
          for (int i = 0; i < checklist.items.length; i++) ...[
            if (i > 0) const SizedBox(height: 6),
            () {
              final item = checklist.items[i];
              return Semantics(
                button: true,
                checked: item.done,
                label: item.text,
                child: InkWell(
                  borderRadius: BorderRadius.circular(10),
                  onTap: () {
                    HapticFeedback.selectionClick();
                    MessengerService.instance.toggleChecklistItem(
                      threadId: msg.threadId,
                      messageId: msg.id,
                      itemId: item.id,
                    );
                  },
                  child: Container(
                    constraints: const BoxConstraints(minHeight: 44),
                    padding: const EdgeInsets.symmetric(
                      horizontal: 10,
                      vertical: 8,
                    ),
                    decoration: BoxDecoration(
                      color: rowBg,
                      borderRadius: BorderRadius.circular(10),
                    ),
                    child: Row(
                      children: [
                        Icon(
                          item.done
                              ? CupertinoIcons.checkmark_square_fill
                              : CupertinoIcons.square,
                          size: 18,
                          color: item.done ? titleColor : subColor,
                        ),
                        const SizedBox(width: 9),
                        Expanded(
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            mainAxisSize: MainAxisSize.min,
                            children: [
                              Text(
                                item.text,
                                style: TextStyle(
                                  color: item.done ? subColor : titleColor,
                                  fontSize: 13.5,
                                  fontWeight: FontWeight.w500,
                                  decoration: item.done
                                      ? TextDecoration.lineThrough
                                      : null,
                                ),
                              ),
                              if (item.done && item.checkedBy.isNotEmpty)
                                Text(
                                  'Done by ${item.checkedBy}',
                                  style: TextStyle(
                                    color: subColor,
                                    fontSize: 11,
                                  ),
                                ),
                            ],
                          ),
                        ),
                      ],
                    ),
                  ),
                ),
              );
            }(),
          ],
        ],
      ),
    );
  }
}

class ChatContactBubbleCard extends StatelessWidget {
  final ChatContactCardData contact;
  final bool isMe;
  final ValueChanged<ChatPeer>? onMessageTap;

  const ChatContactBubbleCard({
    super.key,
    required this.contact,
    required this.isMe,
    this.onMessageTap,
  });

  @override
  Widget build(BuildContext context) {
    final isDark = Theme.of(context).brightness == Brightness.dark;
    final titleColor = isMe
        ? Colors.white
        : (isDark ? const Color(0xFFF5F5F7) : const Color(0xFF111318));
    final subColor = isMe
        ? Colors.white.withValues(alpha: 0.84)
        : (isDark ? const Color(0xFFA1A1AA) : const Color(0xFF52525B));
    final btnBg = isMe
        ? Colors.black.withValues(alpha: 0.22)
        : (isDark ? const Color(0xFF333640) : const Color(0xFFDDE3EE));

    final initial = contact.displayName.trim().isNotEmpty
        ? contact.displayName.trim().characters.first.toUpperCase()
        : 'C';

    return ConstrainedBox(
      constraints: const BoxConstraints(minWidth: 215, maxWidth: 265),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        mainAxisSize: MainAxisSize.min,
        children: [
          Row(
            children: [
              CircleAvatar(
                radius: 19,
                backgroundColor: isMe
                    ? Colors.white.withValues(alpha: 0.24)
                    : const Color(0xFF005CE6),
                child: Text(
                  initial,
                  style: const TextStyle(
                    color: Colors.white,
                    fontSize: 15,
                    fontWeight: FontWeight.w700,
                  ),
                ),
              ),
              const SizedBox(width: 10),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      contact.displayName,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: TextStyle(
                        color: titleColor,
                        fontSize: 14.5,
                        fontWeight: FontWeight.w700,
                      ),
                    ),
                    Text(
                      '@${contact.username} · ${contact.cloudexId}',
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: TextStyle(
                        color: subColor,
                        fontSize: 11.5,
                      ),
                    ),
                  ],
                ),
              ),
            ],
          ),
          const SizedBox(height: 10),
          Row(
            children: [
              Expanded(
                child: InkWell(
                  borderRadius: BorderRadius.circular(10),
                  onTap: () {
                    HapticFeedback.selectionClick();
                    if (onMessageTap != null) {
                      onMessageTap!(
                        ChatPeer(
                          cloudexId: contact.cloudexId,
                          username: contact.username,
                          displayName: contact.displayName,
                          statusNote: contact.statusNote,
                        ),
                      );
                    }
                  },
                  child: Container(
                    height: 44,
                    alignment: Alignment.center,
                    decoration: BoxDecoration(
                      color: btnBg,
                      borderRadius: BorderRadius.circular(10),
                    ),
                    child: Text(
                      'Message',
                      style: TextStyle(
                        color: titleColor,
                        fontSize: 13,
                        fontWeight: FontWeight.w700,
                      ),
                    ),
                  ),
                ),
              ),
              const SizedBox(width: 8),
              InkWell(
                borderRadius: BorderRadius.circular(10),
                onTap: () {
                  HapticFeedback.selectionClick();
                  Clipboard.setData(ClipboardData(text: contact.cloudexId));
                  ScaffoldMessenger.of(context).showSnackBar(
                    SnackBar(
                      content: Text('Copied ${contact.cloudexId}'),
                    ),
                  );
                },
                child: Container(
                  width: 44,
                  height: 44,
                  alignment: Alignment.center,
                  decoration: BoxDecoration(
                    color: btnBg,
                    borderRadius: BorderRadius.circular(10),
                  ),
                  child: Icon(
                    CupertinoIcons.doc_on_doc,
                    size: 16,
                    color: titleColor,
                  ),
                ),
              ),
            ],
          ),
        ],
      ),
    );
  }
}

Future<void> showCreatePollSheet({
  required BuildContext context,
  required ChatPeer peer,
  required String threadId,
}) async {
  final isDark = Theme.of(context).brightness == Brightness.dark;
  final sheetBg = isDark ? const Color(0xFF1C1C1E) : const Color(0xFFFFFFFF);
  final fieldBg = isDark ? const Color(0xFF282A30) : const Color(0xFFF2F3F7);
  final primary = isDark ? const Color(0xFFF5F5F7) : const Color(0xFF111318);
  final secondary = isDark ? const Color(0xFF9EA2AB) : const Color(0xFF52525B);
  final accent = isDark ? const Color(0xFF0A6CFF) : const Color(0xFF005CE6);

  final questionCtrl = TextEditingController();
  final optionCtrls = <TextEditingController>[
    TextEditingController(),
    TextEditingController(),
  ];
  bool allowMultiple = false;
  bool anonymous = false;

  await showModalBottomSheet<void>(
    context: context,
    isScrollControlled: true,
    backgroundColor: Colors.transparent,
    builder: (ctx) => StatefulBuilder(
      builder: (ctx, setModalState) {
        final bottomInset = MediaQuery.of(ctx).viewInsets.bottom;
        return Padding(
          padding: EdgeInsets.only(bottom: bottomInset),
          child: Material(
            color: sheetBg,
            borderRadius: const BorderRadius.vertical(top: Radius.circular(20)),
            child: SafeArea(
              top: false,
              child: SingleChildScrollView(
                padding: const EdgeInsets.fromLTRB(18, 12, 18, 22),
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Center(
                      child: Container(
                        width: 36,
                        height: 4,
                        decoration: BoxDecoration(
                          color: secondary.withValues(alpha: 0.35),
                          borderRadius: BorderRadius.circular(2),
                        ),
                      ),
                    ),
                    const SizedBox(height: 14),
                    Text(
                      'Create Poll',
                      style: TextStyle(
                        color: primary,
                        fontSize: 18,
                        fontWeight: FontWeight.w700,
                      ),
                    ),
                    const SizedBox(height: 12),
                    TextField(
                      controller: questionCtrl,
                      autofocus: true,
                      style: TextStyle(color: primary, fontSize: 15),
                      decoration: InputDecoration(
                        labelText: 'Question',
                        labelStyle: TextStyle(color: secondary),
                        hintText: 'Ask a question...',
                        hintStyle: TextStyle(color: secondary),
                        filled: true,
                        fillColor: fieldBg,
                        border: OutlineInputBorder(
                          borderRadius: BorderRadius.circular(12),
                          borderSide: BorderSide.none,
                        ),
                      ),
                    ),
                    const SizedBox(height: 14),
                    Text(
                      'OPTIONS',
                      style: TextStyle(
                        color: secondary,
                        fontSize: 11.5,
                        fontWeight: FontWeight.w700,
                        letterSpacing: 0.6,
                      ),
                    ),
                    const SizedBox(height: 8),
                    for (int i = 0; i < optionCtrls.length; i++) ...[
                      if (i > 0) const SizedBox(height: 8),
                      Row(
                        children: [
                          Expanded(
                            child: TextField(
                              controller: optionCtrls[i],
                              style: TextStyle(color: primary, fontSize: 14.5),
                              decoration: InputDecoration(
                                hintText: 'Option ${i + 1}',
                                hintStyle: TextStyle(color: secondary),
                                filled: true,
                                fillColor: fieldBg,
                                isDense: true,
                                contentPadding: const EdgeInsets.symmetric(
                                  horizontal: 14,
                                  vertical: 13,
                                ),
                                border: OutlineInputBorder(
                                  borderRadius: BorderRadius.circular(12),
                                  borderSide: BorderSide.none,
                                ),
                              ),
                            ),
                          ),
                          if (optionCtrls.length > 2) ...[
                            const SizedBox(width: 6),
                            IconButton(
                              tooltip: 'Remove option',
                              onPressed: () {
                                setModalState(() {
                                  optionCtrls.removeAt(i);
                                });
                              },
                              icon: Icon(
                                CupertinoIcons.minus_circle_fill,
                                color: secondary,
                              ),
                            ),
                          ],
                        ],
                      ),
                    ],
                    if (optionCtrls.length < 6) ...[
                      const SizedBox(height: 8),
                      TextButton.icon(
                        onPressed: () {
                          setModalState(() {
                            optionCtrls.add(TextEditingController());
                          });
                        },
                        icon: Icon(CupertinoIcons.add_circled, color: accent),
                        label: Text(
                          'Add Option',
                          style: TextStyle(
                            color: accent,
                            fontWeight: FontWeight.w600,
                          ),
                        ),
                      ),
                    ],
                    const SizedBox(height: 8),
                    SwitchListTile(
                      contentPadding: EdgeInsets.zero,
                      title: Text(
                        'Allow Multiple Answers',
                        style: TextStyle(color: primary, fontSize: 14.5),
                      ),
                      activeTrackColor: accent,
                      value: allowMultiple,
                      onChanged: (v) => setModalState(() => allowMultiple = v),
                    ),
                    SwitchListTile(
                      contentPadding: EdgeInsets.zero,
                      title: Text(
                        'Anonymous Voting',
                        style: TextStyle(color: primary, fontSize: 14.5),
                      ),
                      activeTrackColor: accent,
                      value: anonymous,
                      onChanged: (v) => setModalState(() => anonymous = v),
                    ),
                    const SizedBox(height: 12),
                    SizedBox(
                      width: double.infinity,
                      height: 48,
                      child: ElevatedButton(
                        style: ElevatedButton.styleFrom(
                          backgroundColor: accent,
                          foregroundColor: Colors.white,
                          elevation: 0,
                          shape: RoundedRectangleBorder(
                            borderRadius: BorderRadius.circular(12),
                          ),
                        ),
                        onPressed: () async {
                          final q = questionCtrl.text.trim();
                          final opts = optionCtrls
                              .map((c) => c.text.trim())
                              .where((s) => s.isNotEmpty)
                              .toList();
                          if (q.isEmpty || opts.length < 2) {
                            ScaffoldMessenger.of(ctx).showSnackBar(
                              const SnackBar(
                                content: Text(
                                  'Enter a question and at least 2 options.',
                                ),
                              ),
                            );
                            return;
                          }
                          Navigator.pop(ctx);
                          await MessengerService.instance.sendPollMessage(
                            peer: peer,
                            threadId: threadId,
                            question: q,
                            options: opts,
                            allowMultiple: allowMultiple,
                            anonymous: anonymous,
                          );
                        },
                        child: const Text(
                          'Send Poll',
                          style: TextStyle(
                            fontSize: 15,
                            fontWeight: FontWeight.w700,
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
      },
    ),
  );
}

Future<void> showCreateChecklistSheet({
  required BuildContext context,
  required ChatPeer peer,
  required String threadId,
}) async {
  final isDark = Theme.of(context).brightness == Brightness.dark;
  final sheetBg = isDark ? const Color(0xFF1C1C1E) : const Color(0xFFFFFFFF);
  final fieldBg = isDark ? const Color(0xFF282A30) : const Color(0xFFF2F3F7);
  final primary = isDark ? const Color(0xFFF5F5F7) : const Color(0xFF111318);
  final secondary = isDark ? const Color(0xFF9EA2AB) : const Color(0xFF52525B);
  final accent = isDark ? const Color(0xFF0A6CFF) : const Color(0xFF005CE6);

  final titleCtrl = TextEditingController();
  final itemCtrls = <TextEditingController>[
    TextEditingController(),
    TextEditingController(),
  ];

  await showModalBottomSheet<void>(
    context: context,
    isScrollControlled: true,
    backgroundColor: Colors.transparent,
    builder: (ctx) => StatefulBuilder(
      builder: (ctx, setModalState) {
        final bottomInset = MediaQuery.of(ctx).viewInsets.bottom;
        return Padding(
          padding: EdgeInsets.only(bottom: bottomInset),
          child: Material(
            color: sheetBg,
            borderRadius: const BorderRadius.vertical(top: Radius.circular(20)),
            child: SafeArea(
              top: false,
              child: SingleChildScrollView(
                padding: const EdgeInsets.fromLTRB(18, 12, 18, 22),
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Center(
                      child: Container(
                        width: 36,
                        height: 4,
                        decoration: BoxDecoration(
                          color: secondary.withValues(alpha: 0.35),
                          borderRadius: BorderRadius.circular(2),
                        ),
                      ),
                    ),
                    const SizedBox(height: 14),
                    Text(
                      'Shared Checklist',
                      style: TextStyle(
                        color: primary,
                        fontSize: 18,
                        fontWeight: FontWeight.w700,
                      ),
                    ),
                    const SizedBox(height: 12),
                    TextField(
                      controller: titleCtrl,
                      autofocus: true,
                      style: TextStyle(color: primary, fontSize: 15),
                      decoration: InputDecoration(
                        labelText: 'Checklist Title',
                        labelStyle: TextStyle(color: secondary),
                        hintText: 'Project tasks, groceries, study goals...',
                        hintStyle: TextStyle(color: secondary),
                        filled: true,
                        fillColor: fieldBg,
                        border: OutlineInputBorder(
                          borderRadius: BorderRadius.circular(12),
                          borderSide: BorderSide.none,
                        ),
                      ),
                    ),
                    const SizedBox(height: 14),
                    Text(
                      'TASKS',
                      style: TextStyle(
                        color: secondary,
                        fontSize: 11.5,
                        fontWeight: FontWeight.w700,
                        letterSpacing: 0.6,
                      ),
                    ),
                    const SizedBox(height: 8),
                    for (int i = 0; i < itemCtrls.length; i++) ...[
                      if (i > 0) const SizedBox(height: 8),
                      Row(
                        children: [
                          Expanded(
                            child: TextField(
                              controller: itemCtrls[i],
                              style: TextStyle(color: primary, fontSize: 14.5),
                              decoration: InputDecoration(
                                hintText: 'Task ${i + 1}',
                                hintStyle: TextStyle(color: secondary),
                                filled: true,
                                fillColor: fieldBg,
                                isDense: true,
                                contentPadding: const EdgeInsets.symmetric(
                                  horizontal: 14,
                                  vertical: 13,
                                ),
                                border: OutlineInputBorder(
                                  borderRadius: BorderRadius.circular(12),
                                  borderSide: BorderSide.none,
                                ),
                              ),
                            ),
                          ),
                          if (itemCtrls.length > 1) ...[
                            const SizedBox(width: 6),
                            IconButton(
                              tooltip: 'Remove task',
                              onPressed: () {
                                setModalState(() {
                                  itemCtrls.removeAt(i);
                                });
                              },
                              icon: Icon(
                                CupertinoIcons.minus_circle_fill,
                                color: secondary,
                              ),
                            ),
                          ],
                        ],
                      ),
                    ],
                    if (itemCtrls.length < 12) ...[
                      const SizedBox(height: 8),
                      TextButton.icon(
                        onPressed: () {
                          setModalState(() {
                            itemCtrls.add(TextEditingController());
                          });
                        },
                        icon: Icon(CupertinoIcons.add_circled, color: accent),
                        label: Text(
                          'Add Task',
                          style: TextStyle(
                            color: accent,
                            fontWeight: FontWeight.w600,
                          ),
                        ),
                      ),
                    ],
                    const SizedBox(height: 14),
                    SizedBox(
                      width: double.infinity,
                      height: 48,
                      child: ElevatedButton(
                        style: ElevatedButton.styleFrom(
                          backgroundColor: accent,
                          foregroundColor: Colors.white,
                          elevation: 0,
                          shape: RoundedRectangleBorder(
                            borderRadius: BorderRadius.circular(12),
                          ),
                        ),
                        onPressed: () async {
                          final items = itemCtrls
                              .map((c) => c.text.trim())
                              .where((s) => s.isNotEmpty)
                              .toList();
                          if (items.isEmpty) {
                            ScaffoldMessenger.of(ctx).showSnackBar(
                              const SnackBar(
                                content: Text('Add at least 1 task item.'),
                              ),
                            );
                            return;
                          }
                          final title = titleCtrl.text.trim().isEmpty
                              ? 'Shared Checklist'
                              : titleCtrl.text.trim();
                          Navigator.pop(ctx);
                          await MessengerService.instance.sendChecklistMessage(
                            peer: peer,
                            threadId: threadId,
                            title: title,
                            items: items,
                          );
                        },
                        child: const Text(
                          'Send Checklist',
                          style: TextStyle(
                            fontSize: 15,
                            fontWeight: FontWeight.w700,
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
      },
    ),
  );
}

Future<void> showShareContactSheet({
  required BuildContext context,
  required ChatPeer peer,
  required String threadId,
}) async {
  final isDark = Theme.of(context).brightness == Brightness.dark;
  final sheetBg = isDark ? const Color(0xFF1C1C1E) : const Color(0xFFFFFFFF);
  final primary = isDark ? const Color(0xFFF5F5F7) : const Color(0xFF111318);
  final secondary = isDark ? const Color(0xFF9EA2AB) : const Color(0xFF52525B);

  final me = AccountService.instance.account;
  final friends = FriendsSharingService.instance.acceptedFriends;
  final options = <ChatContactCardData>[
    if (me.cloudexId.isNotEmpty)
      ChatContactCardData(
        cloudexId: me.cloudexId,
        username: me.username,
        displayName: '${me.displayName} (My Card)',
        statusNote: MessengerService.instance.selfStatusNote,
      ),
    for (final f in friends)
      ChatContactCardData(
        cloudexId: f.cloudexId,
        username: f.username,
        displayName: f.displayName,
        statusNote: MessengerService.instance.statusNoteForUser(f.cloudexId),
      ),
  ];

  await showModalBottomSheet<void>(
    context: context,
    backgroundColor: Colors.transparent,
    builder: (ctx) => Material(
      color: sheetBg,
      borderRadius: const BorderRadius.vertical(top: Radius.circular(20)),
      child: SafeArea(
        top: false,
        child: Padding(
          padding: const EdgeInsets.fromLTRB(18, 12, 18, 20),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Center(
                child: Container(
                  width: 36,
                  height: 4,
                  decoration: BoxDecoration(
                    color: secondary.withValues(alpha: 0.35),
                    borderRadius: BorderRadius.circular(2),
                  ),
                ),
              ),
              const SizedBox(height: 14),
              Text(
                'Share CloudeX Contact',
                style: TextStyle(
                  color: primary,
                  fontSize: 18,
                  fontWeight: FontWeight.w700,
                ),
              ),
              const SizedBox(height: 10),
              if (options.isEmpty)
                Padding(
                  padding: const EdgeInsets.symmetric(vertical: 18),
                  child: Text(
                    'No contacts available to share yet.',
                    style: TextStyle(color: secondary, fontSize: 14),
                  ),
                )
              else
                ConstrainedBox(
                  constraints: const BoxConstraints(maxHeight: 340),
                  child: ListView.builder(
                    shrinkWrap: true,
                    itemCount: options.length,
                    itemBuilder: (_, i) {
                      final item = options[i];
                      final cleanName =
                          item.displayName.replaceAll(' (My Card)', '');
                      return ListTile(
                        contentPadding: EdgeInsets.zero,
                        leading: CircleAvatar(
                          backgroundColor: const Color(0xFF005CE6),
                          child: Text(
                            cleanName.isNotEmpty
                                ? cleanName.characters.first.toUpperCase()
                                : 'C',
                            style: const TextStyle(
                              color: Colors.white,
                              fontWeight: FontWeight.w700,
                            ),
                          ),
                        ),
                        title: Text(
                          item.displayName,
                          style: TextStyle(
                            color: primary,
                            fontWeight: FontWeight.w600,
                          ),
                        ),
                        subtitle: Text(
                          '@${item.username} · ${item.cloudexId}',
                          style: TextStyle(color: secondary, fontSize: 12.5),
                        ),
                        onTap: () async {
                          Navigator.pop(ctx);
                          await MessengerService.instance
                              .sendContactCardMessage(
                            peer: peer,
                            threadId: threadId,
                            contact: ChatContactCardData(
                              cloudexId: item.cloudexId,
                              username: item.username,
                              displayName: cleanName,
                              statusNote: item.statusNote,
                            ),
                          );
                        },
                      );
                    },
                  ),
                ),
            ],
          ),
        ),
      ),
    ),
  );
}

Future<void> showStatusNoteSheet(BuildContext context) async {
  final isDark = Theme.of(context).brightness == Brightness.dark;
  final sheetBg = isDark ? const Color(0xFF1C1C1E) : const Color(0xFFFFFFFF);
  final fieldBg = isDark ? const Color(0xFF282A30) : const Color(0xFFF2F3F7);
  final primary = isDark ? const Color(0xFFF5F5F7) : const Color(0xFF111318);
  final secondary = isDark ? const Color(0xFF9EA2AB) : const Color(0xFF52525B);
  final accent = isDark ? const Color(0xFF0A6CFF) : const Color(0xFF005CE6);

  final ctrl = TextEditingController(
    text: MessengerService.instance.selfStatusNote,
  );

  await showModalBottomSheet<void>(
    context: context,
    isScrollControlled: true,
    backgroundColor: Colors.transparent,
    builder: (ctx) => Padding(
      padding: EdgeInsets.only(bottom: MediaQuery.of(ctx).viewInsets.bottom),
      child: Material(
        color: sheetBg,
        borderRadius: const BorderRadius.vertical(top: Radius.circular(20)),
        child: SafeArea(
          top: false,
          child: Padding(
            padding: const EdgeInsets.fromLTRB(18, 12, 18, 22),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Center(
                  child: Container(
                    width: 36,
                    height: 4,
                    decoration: BoxDecoration(
                      color: secondary.withValues(alpha: 0.35),
                      borderRadius: BorderRadius.circular(2),
                    ),
                  ),
                ),
                const SizedBox(height: 14),
                Text(
                  '24-Hour Status Note',
                  style: TextStyle(
                    color: primary,
                    fontSize: 18,
                    fontWeight: FontWeight.w700,
                  ),
                ),
                const SizedBox(height: 4),
                Text(
                  'Visible to your accepted friends at the top of Messages for 24 hours.',
                  style: TextStyle(color: secondary, fontSize: 13),
                ),
                const SizedBox(height: 12),
                TextField(
                  controller: ctrl,
                  autofocus: true,
                  maxLength: 60,
                  style: TextStyle(color: primary, fontSize: 15),
                  decoration: InputDecoration(
                    hintText: 'Studying, in class, gaming, free to chat...',
                    hintStyle: TextStyle(color: secondary),
                    filled: true,
                    fillColor: fieldBg,
                    border: OutlineInputBorder(
                      borderRadius: BorderRadius.circular(12),
                      borderSide: BorderSide.none,
                    ),
                  ),
                ),
                const SizedBox(height: 10),
                Row(
                  children: [
                    if (MessengerService.instance.selfStatusNote.isNotEmpty)
                      Expanded(
                        child: Padding(
                          padding: const EdgeInsets.only(right: 10),
                          child: SizedBox(
                            height: 46,
                            child: OutlinedButton(
                              onPressed: () async {
                                Navigator.pop(ctx);
                                await MessengerService.instance
                                    .updateStatusNote('');
                              },
                              child: const Text('Clear'),
                            ),
                          ),
                        ),
                      ),
                    Expanded(
                      flex: 2,
                      child: SizedBox(
                        height: 46,
                        child: ElevatedButton(
                          style: ElevatedButton.styleFrom(
                            backgroundColor: accent,
                            foregroundColor: Colors.white,
                            elevation: 0,
                            shape: RoundedRectangleBorder(
                              borderRadius: BorderRadius.circular(12),
                            ),
                          ),
                          onPressed: () async {
                            final text = ctrl.text.trim();
                            Navigator.pop(ctx);
                            await MessengerService.instance
                                .updateStatusNote(text);
                          },
                          child: const Text(
                            'Share Note',
                            style: TextStyle(fontWeight: FontWeight.w700),
                          ),
                        ),
                      ),
                    ),
                  ],
                ),
              ],
            ),
          ),
        ),
      ),
    ),
  );
}

Future<void> showScheduleOrSilentSendSheet({
  required BuildContext context,
  required VoidCallback onSendSilently,
  required ValueChanged<DateTime> onScheduleAt,
  VoidCallback? onViewScheduledQueue,
}) async {
  final isDark = Theme.of(context).brightness == Brightness.dark;
  final sheetBg = isDark ? const Color(0xFF1C1C1E) : const Color(0xFFFFFFFF);
  final primary = isDark ? const Color(0xFFF5F5F7) : const Color(0xFF111318);
  final secondary = isDark ? const Color(0xFF9EA2AB) : const Color(0xFF52525B);

  final now = DateTime.now();
  final presets = <(String, DateTime)>[
    ('In 15 minutes', now.add(const Duration(minutes: 15))),
    ('In 1 hour', now.add(const Duration(hours: 1))),
    ('Tonight at 21:00', () {
      final t = DateTime(now.year, now.month, now.day, 21, 0);
      return t.isAfter(now.add(const Duration(minutes: 2)))
          ? t
          : t.add(const Duration(days: 1));
    }()),
    (
      'Tomorrow at 09:00',
      DateTime(now.year, now.month, now.day + 1, 9, 0),
    ),
  ];

  await showModalBottomSheet<void>(
    context: context,
    backgroundColor: Colors.transparent,
    builder: (ctx) => Material(
      color: sheetBg,
      borderRadius: const BorderRadius.vertical(top: Radius.circular(20)),
      child: SafeArea(
        top: false,
        child: Padding(
          padding: const EdgeInsets.fromLTRB(16, 12, 16, 18),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Center(
                child: Container(
                  width: 36,
                  height: 4,
                  decoration: BoxDecoration(
                    color: secondary.withValues(alpha: 0.35),
                    borderRadius: BorderRadius.circular(2),
                  ),
                ),
              ),
              const SizedBox(height: 12),
              ListTile(
                leading: Icon(CupertinoIcons.bell_slash_fill, color: primary),
                title: Text(
                  'Send Without Sound',
                  style: TextStyle(color: primary, fontWeight: FontWeight.w600),
                ),
                subtitle: Text(
                  'Delivers immediately without waking up recipient',
                  style: TextStyle(color: secondary, fontSize: 12.5),
                ),
                onTap: () {
                  Navigator.pop(ctx);
                  onSendSilently();
                },
              ),
              Divider(color: secondary.withValues(alpha: 0.2), height: 1),
              Padding(
                padding: const EdgeInsets.fromLTRB(16, 12, 16, 4),
                child: Text(
                  'SCHEDULE SEND (DELIVERED EVEN IF PHONE IS OFF)',
                  style: TextStyle(
                    color: secondary,
                    fontSize: 11,
                    fontWeight: FontWeight.w700,
                    letterSpacing: 0.5,
                  ),
                ),
              ),
              for (final preset in presets)
                ListTile(
                  leading: Icon(CupertinoIcons.clock, color: primary, size: 20),
                  title: Text(
                    preset.$1,
                    style: TextStyle(color: primary, fontSize: 14.5),
                  ),
                  trailing: Text(
                    DateFormat('EEE HH:mm').format(preset.$2),
                    style: TextStyle(color: secondary, fontSize: 12.5),
                  ),
                  onTap: () {
                    Navigator.pop(ctx);
                    onScheduleAt(preset.$2);
                  },
                ),
              ListTile(
                leading: Icon(CupertinoIcons.calendar, color: primary, size: 20),
                title: Text(
                  'Pick Custom Date & Time...',
                  style: TextStyle(color: primary, fontWeight: FontWeight.w600),
                ),
                onTap: () async {
                  Navigator.pop(ctx);
                  final date = await showDatePicker(
                    context: context,
                    initialDate: now.add(const Duration(minutes: 10)),
                    firstDate: now,
                    lastDate: now.add(const Duration(days: 365)),
                  );
                  if (date == null || !context.mounted) return;
                  final time = await showTimePicker(
                    context: context,
                    initialTime: TimeOfDay.fromDateTime(
                      now.add(const Duration(minutes: 15)),
                    ),
                  );
                  if (time == null) return;
                  final chosen = DateTime(
                    date.year,
                    date.month,
                    date.day,
                    time.hour,
                    time.minute,
                  );
                  if (chosen.isAfter(DateTime.now().add(const Duration(seconds: 10)))) {
                    onScheduleAt(chosen);
                  }
                },
              ),
              if (onViewScheduledQueue != null) ...[
                Divider(color: secondary.withValues(alpha: 0.2), height: 1),
                ListTile(
                  leading: Icon(CupertinoIcons.tray_full, color: primary, size: 20),
                  title: Text(
                    'View Scheduled Messages',
                    style: TextStyle(color: primary),
                  ),
                  onTap: () {
                    Navigator.pop(ctx);
                    onViewScheduledQueue();
                  },
                ),
              ],
            ],
          ),
        ),
      ),
    ),
  );
}

Future<void> showScheduledQueueSheet({
  required BuildContext context,
  required String threadId,
}) async {
  final isDark = Theme.of(context).brightness == Brightness.dark;
  final sheetBg = isDark ? const Color(0xFF1C1C1E) : const Color(0xFFFFFFFF);
  final primary = isDark ? const Color(0xFFF5F5F7) : const Color(0xFF111318);
  final secondary = isDark ? const Color(0xFF9EA2AB) : const Color(0xFF52525B);

  List<ScheduledChatMessage> items =
      await MessengerService.instance.listScheduledMessages(threadId: threadId);
  if (!context.mounted) return;

  await showModalBottomSheet<void>(
    context: context,
    backgroundColor: Colors.transparent,
    builder: (ctx) => StatefulBuilder(
      builder: (ctx, setModalState) => Material(
        color: sheetBg,
        borderRadius: const BorderRadius.vertical(top: Radius.circular(20)),
        child: SafeArea(
          top: false,
          child: Padding(
            padding: const EdgeInsets.fromLTRB(18, 12, 18, 22),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Center(
                  child: Container(
                    width: 36,
                    height: 4,
                    decoration: BoxDecoration(
                      color: secondary.withValues(alpha: 0.35),
                      borderRadius: BorderRadius.circular(2),
                    ),
                  ),
                ),
                const SizedBox(height: 14),
                Text(
                  'Scheduled Messages (${items.length})',
                  style: TextStyle(
                    color: primary,
                    fontSize: 18,
                    fontWeight: FontWeight.w700,
                  ),
                ),
                const SizedBox(height: 10),
                if (items.isEmpty)
                  Padding(
                    padding: const EdgeInsets.symmetric(vertical: 22),
                    child: Text(
                      'No scheduled messages in this conversation. Long-press the Send button after typing a message to schedule.',
                      style: TextStyle(color: secondary, fontSize: 13.5),
                    ),
                  )
                else
                  ConstrainedBox(
                    constraints: const BoxConstraints(maxHeight: 340),
                    child: ListView.separated(
                      shrinkWrap: true,
                      itemCount: items.length,
                      separatorBuilder: (_, __) => Divider(
                        color: secondary.withValues(alpha: 0.2),
                        height: 1,
                      ),
                      itemBuilder: (_, idx) {
                        final item = items[idx];
                        return ListTile(
                          contentPadding: EdgeInsets.zero,
                          title: Text(
                            item.body,
                            maxLines: 2,
                            overflow: TextOverflow.ellipsis,
                            style: TextStyle(color: primary, fontSize: 14.5),
                          ),
                          subtitle: Text(
                            'Delivers ${DateFormat('dd MMM · HH:mm').format(item.deliverAt.toLocal())}',
                            style: TextStyle(color: secondary, fontSize: 12),
                          ),
                          trailing: IconButton(
                            tooltip: 'Cancel scheduled message',
                            icon: const Icon(
                              CupertinoIcons.trash,
                              color: Color(0xFFEF4444),
                              size: 19,
                            ),
                            onPressed: () async {
                              final ok = await MessengerService.instance
                                  .cancelScheduledMessage(item.id);
                              if (ok) {
                                setModalState(() {
                                  items = items
                                      .where((x) => x.id != item.id)
                                      .toList();
                                });
                              }
                            },
                          ),
                        );
                      },
                    ),
                  ),
              ],
            ),
          ),
        ),
      ),
    ),
  );
}
