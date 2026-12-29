import 'package:flutter/cupertino.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:provider/provider.dart';
import 'package:share_plus/share_plus.dart';
import '../models/quiz_learning_model.dart';
import '../services/cloud_state.dart';
import '../services/course_join_service.dart';
import '../theme/learn_design_system.dart';

/// Shows the private Course Join Code & QR Sheet for any course creator.
Future<void> showCourseShareInviteSheet(
  BuildContext context, {
  required LearningTopic course,
}) async {
  await showModalBottomSheet<void>(
    context: context,
    isScrollControlled: true,
    backgroundColor: Colors.transparent,
    builder: (_) => _CourseShareInviteSheet(course: course),
  );
}

/// Shows the Join Private Course (Code / Invite Link) Sheet for any student.
Future<LearningTopic?> showJoinCourseSheet(BuildContext context) {
  return showModalBottomSheet<LearningTopic?>(
    context: context,
    isScrollControlled: true,
    backgroundColor: Colors.transparent,
    builder: (_) => const _JoinCourseSheet(),
  );
}

class _CourseShareInviteSheet extends StatefulWidget {
  final LearningTopic course;
  const _CourseShareInviteSheet({required this.course});

  @override
  State<_CourseShareInviteSheet> createState() =>
      _CourseShareInviteSheetState();
}

class _CourseShareInviteSheetState extends State<_CourseShareInviteSheet> {
  final TextEditingController _instCtrl = TextEditingController();
  CourseJoinInvite? _invite;
  bool _loading = true;
  bool _working = false;

  @override
  void initState() {
    super.initState();
    _loadExisting();
  }

  @override
  void dispose() {
    _instCtrl.dispose();
    super.dispose();
  }

  String _hfToken() {
    try {
      return Provider.of<CloudState>(context, listen: false).hfToken;
    } catch (_) {
      return '';
    }
  }

  Future<void> _loadExisting() async {
    final existing =
        await CourseJoinService.instance.getInviteForCourse(widget.course.id);
    if (!mounted) return;
    setState(() {
      _invite = existing;
      _instCtrl.text = existing?.institution ?? '';
      _loading = false;
    });
    if (existing == null) {
      await _generate(regenerate: false);
    }
  }

  Future<void> _generate({required bool regenerate}) async {
    if (_working) return;
    setState(() => _working = true);
    try {
      final inv = await CourseJoinService.instance.createOrRegenerateInvite(
        course: widget.course,
        hfToken: _hfToken(),
        institution: _instCtrl.text.trim(),
        regenerate: regenerate,
      );
      if (mounted) {
        setState(() {
          _invite = inv;
          _working = false;
        });
      }
    } catch (_) {
      if (mounted) setState(() => _working = false);
    }
  }

  Future<void> _revoke() async {
    if (_working) return;
    setState(() => _working = true);
    await CourseJoinService.instance.revokeInvite(
      courseId: widget.course.id,
      hfToken: _hfToken(),
    );
    if (!mounted) return;
    setState(() {
      _invite = null;
      _working = false;
    });
    ScaffoldMessenger.of(context).showSnackBar(
      const SnackBar(
        content: Text('Join code revoked. Course is now private again.'),
        behavior: SnackBarBehavior.floating,
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final c = LearnColors.of(context);
    final inv = _invite;
    return Container(
      decoration: BoxDecoration(
        color: c.surface,
        borderRadius: const BorderRadius.vertical(top: Radius.circular(24)),
      ),
      padding: EdgeInsets.fromLTRB(
        20,
        14,
        20,
        MediaQuery.viewInsetsOf(context).bottom + 24,
      ),
      child: SingleChildScrollView(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Center(
              child: Container(
                width: 38,
                height: 4,
                decoration: BoxDecoration(
                  color: c.border,
                  borderRadius: BorderRadius.circular(99),
                ),
              ),
            ),
            const SizedBox(height: 14),
            Text(
              'Course Join Code & QR',
              style: LearnTypography.title(c),
            ),
            const SizedBox(height: 3),
            Text(
              '${widget.course.title} · Private invite only (not listed globally)',
              style: LearnTypography.caption(c),
            ),
            const SizedBox(height: 14),
            CupertinoTextField(
              controller: _instCtrl,
              placeholder: 'University / Class label (optional, e.g. UTM Sem 1)',
              style: TextStyle(color: c.textPrimary, fontSize: 13.5),
              padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 10),
              decoration: BoxDecoration(
                color: c.surfaceSecondary,
                borderRadius: BorderRadius.circular(12),
              ),
            ),
            const SizedBox(height: 16),
            if (_loading || _working)
              const Padding(
                padding: EdgeInsets.symmetric(vertical: 42),
                child: Center(child: CupertinoActivityIndicator()),
              )
            else if (inv == null)
              CupertinoButton(
                color: c.accent,
                borderRadius: BorderRadius.circular(12),
                onPressed: () => _generate(regenerate: false),
                child: const Text(
                  'Create Join Code & QR',
                  style: TextStyle(
                      color: Colors.white, fontWeight: FontWeight.w600),
                ),
              )
            else ...[
              Center(
                child: Container(
                  width: 196,
                  height: 196,
                  padding: const EdgeInsets.all(10),
                  decoration: BoxDecoration(
                    color: Colors.white,
                    borderRadius: BorderRadius.circular(18),
                    border: Border.all(color: c.border),
                  ),
                  child: Image.network(
                    inv.qrImageUrl,
                    fit: BoxFit.contain,
                    errorBuilder: (_, __, ___) => Center(
                      child: Icon(
                        CupertinoIcons.qrcode,
                        size: 96,
                        color: Colors.black87,
                      ),
                    ),
                  ),
                ),
              ),
              const SizedBox(height: 14),
              Container(
                padding:
                    const EdgeInsets.symmetric(horizontal: 14, vertical: 12),
                decoration: BoxDecoration(
                  color: c.surfaceSecondary,
                  borderRadius: BorderRadius.circular(14),
                ),
                child: Column(
                  children: [
                    Text(
                      inv.code,
                      style: TextStyle(
                        color: c.textPrimary,
                        fontSize: 22,
                        fontWeight: FontWeight.w800,
                        letterSpacing: 1.6,
                      ),
                    ),
                    const SizedBox(height: 4),
                    Text(
                      inv.cloudPublished
                          ? 'Active · Any student with this code or QR can join'
                          : 'Local code · Connect Hugging Face in Settings to publish cloud invite',
                      textAlign: TextAlign.center,
                      style: LearnTypography.caption(c),
                    ),
                  ],
                ),
              ),
              const SizedBox(height: 14),
              Row(
                children: [
                  Expanded(
                    child: CupertinoButton(
                      padding: const EdgeInsets.symmetric(vertical: 10),
                      color: c.surfaceSecondary,
                      borderRadius: BorderRadius.circular(12),
                      onPressed: () {
                        Clipboard.setData(ClipboardData(text: inv.inviteLink));
                        HapticFeedback.lightImpact();
                        ScaffoldMessenger.of(context).showSnackBar(
                          const SnackBar(
                            content: Text('Join link & code copied'),
                            behavior: SnackBarBehavior.floating,
                          ),
                        );
                      },
                      child: Text(
                        'Copy Link',
                        style: TextStyle(
                          color: c.textPrimary,
                          fontSize: 13.5,
                          fontWeight: FontWeight.w600,
                        ),
                      ),
                    ),
                  ),
                  const SizedBox(width: 10),
                  Expanded(
                    child: CupertinoButton(
                      padding: const EdgeInsets.symmetric(vertical: 10),
                      color: c.accent,
                      borderRadius: BorderRadius.circular(12),
                      onPressed: () {
                        final msg =
                            'Join "${inv.courseTitle}" on CloudeX Learn!\n'
                            'Code: ${inv.code}\n'
                            'Link: ${inv.inviteLink}';
                        SharePlus.instance.share(ShareParams(text: msg));
                      },
                      child: const Text(
                        'Share Invite',
                        style: TextStyle(
                          color: Colors.white,
                          fontSize: 13.5,
                          fontWeight: FontWeight.w600,
                        ),
                      ),
                    ),
                  ),
                ],
              ),
              const SizedBox(height: 10),
              Row(
                children: [
                  Expanded(
                    child: CupertinoButton(
                      padding: const EdgeInsets.symmetric(vertical: 8),
                      onPressed: () => _generate(regenerate: true),
                      child: Text(
                        'New Code',
                        style: TextStyle(
                          color: c.accent,
                          fontSize: 13,
                          fontWeight: FontWeight.w600,
                        ),
                      ),
                    ),
                  ),
                  Expanded(
                    child: CupertinoButton(
                      padding: const EdgeInsets.symmetric(vertical: 8),
                      onPressed: _revoke,
                      child: const Text(
                        'Revoke Code',
                        style: TextStyle(
                          color: Colors.redAccent,
                          fontSize: 13,
                          fontWeight: FontWeight.w600,
                        ),
                      ),
                    ),
                  ),
                ],
              ),
            ],
          ],
        ),
      ),
    );
  }
}

class _JoinCourseSheet extends StatefulWidget {
  const _JoinCourseSheet();

  @override
  State<_JoinCourseSheet> createState() => _JoinCourseSheetState();
}

class _JoinCourseSheetState extends State<_JoinCourseSheet> {
  final TextEditingController _codeCtrl = TextEditingController();
  bool _joining = false;
  String? _error;

  @override
  void dispose() {
    _codeCtrl.dispose();
    super.dispose();
  }

  Future<void> _submit() async {
    final raw = _codeCtrl.text.trim();
    if (raw.isEmpty || _joining) return;
    setState(() {
      _joining = true;
      _error = null;
    });
    String token = '';
    try {
      token = Provider.of<CloudState>(context, listen: false).hfToken;
    } catch (_) {}
    final res = await CourseJoinService.instance.joinCourseByInput(
      rawInput: raw,
      hfToken: token,
    );
    if (!mounted) return;
    if (res.ok && res.course != null) {
      Navigator.of(context).pop(res.course);
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text(res.message),
          behavior: SnackBarBehavior.floating,
        ),
      );
    } else {
      setState(() {
        _joining = false;
        _error = res.message;
      });
    }
  }

  @override
  Widget build(BuildContext context) {
    final c = LearnColors.of(context);
    return Container(
      decoration: BoxDecoration(
        color: c.surface,
        borderRadius: const BorderRadius.vertical(top: Radius.circular(24)),
      ),
      padding: EdgeInsets.fromLTRB(
        20,
        14,
        20,
        MediaQuery.viewInsetsOf(context).bottom + 24,
      ),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Center(
            child: Container(
              width: 38,
              height: 4,
              decoration: BoxDecoration(
                color: c.border,
                borderRadius: BorderRadius.circular(99),
              ),
            ),
          ),
          const SizedBox(height: 14),
          Text('Join Course by Code / QR Link', style: LearnTypography.title(c)),
          const SizedBox(height: 4),
          Text(
            'Enter the private join code or paste the invite link shared by your lecturer or classmate.',
            style: LearnTypography.caption(c),
          ),
          const SizedBox(height: 14),
          CupertinoTextField(
            controller: _codeCtrl,
            autofocus: true,
            placeholder: 'CDX-XXXX-XXXX or cloudex://join-course?...',
            style: TextStyle(color: c.textPrimary, fontSize: 14),
            padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 12),
            decoration: BoxDecoration(
              color: c.surfaceSecondary,
              borderRadius: BorderRadius.circular(12),
            ),
            suffix: CupertinoButton(
              padding: const EdgeInsets.symmetric(horizontal: 10),
              onPressed: () async {
                final data = await Clipboard.getData(Clipboard.kTextPlain);
                final txt = data?.text?.trim() ?? '';
                if (txt.isNotEmpty) {
                  _codeCtrl.text = txt;
                }
              },
              child: Text(
                'Paste',
                style: TextStyle(
                  color: c.accent,
                  fontSize: 12.5,
                  fontWeight: FontWeight.w600,
                ),
              ),
            ),
            onSubmitted: (_) => _submit(),
          ),
          if (_error != null) ...[
            const SizedBox(height: 8),
            Text(
              _error!,
              style: const TextStyle(color: Colors.redAccent, fontSize: 12),
            ),
          ],
          const SizedBox(height: 14),
          CupertinoButton(
            color: c.accent,
            borderRadius: BorderRadius.circular(12),
            onPressed: _joining ? null : _submit,
            child: _joining
                ? const CupertinoActivityIndicator(color: Colors.white)
                : const Text(
                    'Join Course',
                    style: TextStyle(
                      color: Colors.white,
                      fontSize: 14.5,
                      fontWeight: FontWeight.w600,
                    ),
                  ),
          ),
        ],
      ),
    );
  }
}
