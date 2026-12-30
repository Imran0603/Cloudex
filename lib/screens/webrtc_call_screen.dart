import 'package:flutter/cupertino.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_webrtc/flutter_webrtc.dart';
import '../services/friends_sharing_service.dart';
import '../services/messenger_service.dart';
import '../services/webrtc_call_service.dart';
import '../widgets/liquid_glass.dart';

class WebRtcCallScreen extends StatefulWidget {
  const WebRtcCallScreen({super.key});

  @override
  State<WebRtcCallScreen> createState() => _WebRtcCallScreenState();
}

class _WebRtcCallScreenState extends State<WebRtcCallScreen>
    with SingleTickerProviderStateMixin {
  final WebRtcCallService _callService = WebRtcCallService.instance;
  bool _didObserveActive = false;
  bool _popping = false;
  Offset _pipOffset = const Offset(16, 76);
  late final AnimationController _pulseCtrl;

  @override
  void initState() {
    super.initState();
    _pulseCtrl = AnimationController(
      vsync: this,
      duration: const Duration(milliseconds: 1500),
    )..repeat(reverse: true);
    _didObserveActive = _callService.state != WebRtcCallState.idle;
    _callService.addListener(_onCallChanged);
  }

  void _onCallChanged() {
    if (!mounted) return;
    if (_callService.state != WebRtcCallState.idle) {
      _didObserveActive = true;
    } else if (_didObserveActive && !_popping) {
      _popping = true;
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (mounted) {
          Navigator.of(context).maybePop();
        }
      });
    }
  }

  @override
  void dispose() {
    _callService.removeListener(_onCallChanged);
    _pulseCtrl.dispose();
    super.dispose();
  }

  void _openAddParticipantSheet() {
    final friends = FriendsSharingService.instance.acceptedFriends;
    final currentIds =
        _callService.groupParticipants.map((p) => p.cloudexId).toSet();
    final available = friends
        .where((f) => !currentIds.contains(f.cloudexId))
        .toList();

    showModalBottomSheet<void>(
      context: context,
      backgroundColor: const Color(0xFF151821),
      shape: const RoundedRectangleBorder(
        borderRadius: BorderRadius.vertical(top: Radius.circular(20)),
      ),
      builder: (ctx) => SafeArea(
        child: Padding(
          padding: const EdgeInsets.fromLTRB(16, 12, 16, 20),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              const Text(
                'Add to Group Call',
                style: TextStyle(
                  color: Colors.white,
                  fontSize: 17,
                  fontWeight: FontWeight.w700,
                ),
              ),
              const SizedBox(height: 10),
              if (available.isEmpty)
                const Padding(
                  padding: EdgeInsets.symmetric(vertical: 16),
                  child: Text(
                    'All accepted friends are already in this call.',
                    style: TextStyle(color: Color(0xFF9EA2AB), fontSize: 13),
                  ),
                )
              else
                ConstrainedBox(
                  constraints: const BoxConstraints(maxHeight: 260),
                  child: ListView.builder(
                    shrinkWrap: true,
                    itemCount: available.length,
                    itemBuilder: (_, i) {
                      final f = available[i];
                      return ListTile(
                        leading: CircleAvatar(
                          backgroundColor: const Color(0xFF0A6CFF),
                          child: Text(
                            f.displayName.characters.first.toUpperCase(),
                            style: const TextStyle(color: Colors.white),
                          ),
                        ),
                        title: Text(
                          f.displayName,
                          style: const TextStyle(color: Colors.white),
                        ),
                        subtitle: Text(
                          '@${f.username}',
                          style: const TextStyle(
                              color: Color(0xFF9EA2AB), fontSize: 12),
                        ),
                        trailing: const Icon(CupertinoIcons.phone_badge_plus,
                            color: Color(0xFF4ADE80)),
                        onTap: () {
                          Navigator.pop(ctx);
                          _callService.inviteParticipantToCall(
                            MessengerService.peerFromContact(f),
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
    );
  }

  String _formatDuration(int totalSec) {
    final mins = (totalSec ~/ 60).toString().padLeft(2, '0');
    final secs = (totalSec % 60).toString().padLeft(2, '0');
    return '$mins:$secs';
  }

  String _subtitle(WebRtcCallService s, int sec) {
    switch (s.state) {
      case WebRtcCallState.outgoing:
        return 'Ringing...';
      case WebRtcCallState.incoming:
        return 'Incoming call...';
      case WebRtcCallState.connecting:
        return 'Connecting...';
      case WebRtcCallState.connected:
        return _formatDuration(sec);
      case WebRtcCallState.ended:
        return s.statusLabel.isNotEmpty ? s.statusLabel : 'Call ended';
      case WebRtcCallState.idle:
        return 'Call ended';
    }
  }

  @override
  Widget build(BuildContext context) {
    final screenSize = MediaQuery.of(context).size;

    return AnimatedBuilder(
      animation: _callService,
      builder: (context, _) {
        final peer = _callService.peer;
        final displayName = peer?.displayName ?? 'CloudeX Call';
        final handle = peer != null ? '@${peer.username}' : '';
        final isVideo = _callService.isVideo;
        final hasRemoteVideo =
            isVideo && _callService.remoteRenderer.srcObject != null;
        final hasLocalVideo = isVideo &&
            !_callService.isCameraOff &&
            _callService.localRenderer.srcObject != null;

        return Scaffold(
          backgroundColor: const Color(0xFF090B10),
          body: Stack(
            children: [
              // 1. Remote Video (isolated in RepaintBoundary so timer ticks never stutter it)
              if (hasRemoteVideo)
                Positioned.fill(
                  child: RepaintBoundary(
                    child: RTCVideoView(
                      _callService.remoteRenderer,
                      key: const ValueKey('remote_video_view'),
                      objectFit:
                          RTCVideoViewObjectFit.RTCVideoViewObjectFitCover,
                    ),
                  ),
                )
              else
                Positioned.fill(
                  child: Container(
                    decoration: const BoxDecoration(
                      gradient: RadialGradient(
                        center: Alignment(0, -0.15),
                        radius: 1.05,
                        colors: [
                          Color(0xFF1A1F2B),
                          Color(0xFF0B0D13),
                          Color(0xFF06070A),
                        ],
                      ),
                    ),
                    child: Center(
                      child: Padding(
                        padding: const EdgeInsets.only(bottom: 72),
                        child: Column(
                          mainAxisSize: MainAxisSize.min,
                          children: [
                            AnimatedBuilder(
                              animation: _pulseCtrl,
                              builder: (_, child) {
                                final isWaiting = _callService.state !=
                                    WebRtcCallState.connected;
                                final scale = isWaiting
                                    ? 1.0 + (_pulseCtrl.value * 0.05)
                                    : 1.0;
                                return Stack(
                                  alignment: Alignment.center,
                                  children: [
                                    if (isWaiting)
                                      Container(
                                        width: 126 + (_pulseCtrl.value * 18),
                                        height: 126 + (_pulseCtrl.value * 18),
                                        decoration: BoxDecoration(
                                          shape: BoxShape.circle,
                                          border: Border.all(
                                            color: Colors.white.withValues(
                                              alpha: 0.14 *
                                                  (1.0 - _pulseCtrl.value),
                                            ),
                                            width: 1.5,
                                          ),
                                        ),
                                      ),
                                    Transform.scale(scale: scale, child: child),
                                  ],
                                );
                              },
                              child: Container(
                                width: 112,
                                height: 112,
                                decoration: BoxDecoration(
                                  color: const Color(0xFF232732),
                                  shape: BoxShape.circle,
                                  border: Border.all(
                                    color: Colors.white.withValues(alpha: 0.16),
                                    width: 1.5,
                                  ),
                                ),
                                alignment: Alignment.center,
                                child: Text(
                                  displayName.isNotEmpty
                                      ? displayName.characters.first
                                          .toUpperCase()
                                      : 'C',
                                  style: const TextStyle(
                                    color: Colors.white,
                                    fontSize: 42,
                                    fontWeight: FontWeight.w600,
                                  ),
                                ),
                              ),
                            ),
                            const SizedBox(height: 20),
                            Text(
                              displayName,
                              style: const TextStyle(
                                color: Colors.white,
                                fontSize: 25,
                                fontWeight: FontWeight.w700,
                                letterSpacing: -0.4,
                              ),
                            ),
                            if (handle.isNotEmpty) ...[
                              const SizedBox(height: 4),
                              Text(
                                handle,
                                style: const TextStyle(
                                  color: Color(0xFF98A0B0),
                                  fontSize: 13.5,
                                  fontWeight: FontWeight.w500,
                                ),
                              ),
                            ],
                            const SizedBox(height: 14),
                            ValueListenableBuilder<int>(
                              valueListenable: _callService.durationNotifier,
                              builder: (_, sec, __) => LiquidGlass(
                                materialLevel: 1,
                                blur: 16,
                                refractStrength: 6.0,
                                chromaticStrength: 0.35,
                                enableJellyFeedback: false,
                                customShadows: const [],
                                borderRadius: BorderRadius.circular(999),
                                tintColor: Colors.white.withValues(alpha: 0.08),
                                padding: const EdgeInsets.symmetric(
                                  horizontal: 14,
                                  vertical: 6,
                                ),
                                child: Text(
                                  _subtitle(_callService, sec),
                                  style: TextStyle(
                                    color: _callService.state ==
                                            WebRtcCallState.connected
                                        ? const Color(0xFF4ADE80)
                                        : Colors.white.withValues(alpha: 0.90),
                                    fontSize: 13.5,
                                    fontWeight: FontWeight.w600,
                                    fontFeatures: const [
                                      FontFeature.tabularFigures(),
                                    ],
                                  ),
                                ),
                              ),
                            ),
                          ],
                        ),
                      ),
                    ),
                  ),
                ),

              // 2. Clean Centered Top Pill (only shown during active remote video; NO WebRTC P2P badge)
              if (hasRemoteVideo)
                Positioned(
                  top: 0,
                  left: 0,
                  right: 0,
                  child: SafeArea(
                    bottom: false,
                    child: Padding(
                      padding: const EdgeInsets.only(top: 12),
                      child: Center(
                        child: ValueListenableBuilder<int>(
                          valueListenable: _callService.durationNotifier,
                          builder: (_, sec, __) => LiquidGlass(
                            materialLevel: 2,
                            blur: 20,
                            refractStrength: 8.0,
                            chromaticStrength: 0.4,
                            enableJellyFeedback: false,
                            borderRadius: BorderRadius.circular(999),
                            tintColor: Colors.black.withValues(alpha: 0.45),
                            padding: const EdgeInsets.symmetric(
                              horizontal: 16,
                              vertical: 7,
                            ),
                            child: Text(
                              '$displayName · ${_subtitle(_callService, sec)}',
                              style: const TextStyle(
                                color: Colors.white,
                                fontSize: 13,
                                fontWeight: FontWeight.w600,
                                fontFeatures: [FontFeature.tabularFigures()],
                              ),
                            ),
                          ),
                        ),
                      ),
                    ),
                  ),
                ),

              // 2b. Group Call Participant Strip (shown when 2+ peers are in call)
              if (_callService.isGroupCall)
                Positioned(
                  top: hasRemoteVideo ? 64 : 18,
                  left: 16,
                  right: 16,
                  child: SafeArea(
                    bottom: false,
                    child: SizedBox(
                      height: 44,
                      child: ListView.separated(
                        scrollDirection: Axis.horizontal,
                        itemCount: _callService.groupParticipants.length,
                        separatorBuilder: (_, __) => const SizedBox(width: 8),
                        itemBuilder: (_, idx) {
                          final gp = _callService.groupParticipants[idx];
                          return Container(
                            padding: const EdgeInsets.symmetric(
                                horizontal: 10, vertical: 6),
                            decoration: BoxDecoration(
                              color: Colors.black.withValues(alpha: 0.56),
                              borderRadius: BorderRadius.circular(99),
                              border: Border.all(
                                color: Colors.white.withValues(alpha: 0.16),
                              ),
                            ),
                            child: Row(
                              mainAxisSize: MainAxisSize.min,
                              children: [
                                CircleAvatar(
                                  radius: 11,
                                  backgroundColor: const Color(0xFF0D66FF),
                                  child: Text(
                                    gp.displayName.characters.first
                                        .toUpperCase(),
                                    style: const TextStyle(
                                        color: Colors.white, fontSize: 10),
                                  ),
                                ),
                                const SizedBox(width: 6),
                                Text(
                                  gp.displayName,
                                  style: const TextStyle(
                                    color: Colors.white,
                                    fontSize: 12,
                                    fontWeight: FontWeight.w600,
                                  ),
                                ),
                              ],
                            ),
                          );
                        },
                      ),
                    ),
                  ),
                ),

              // 2b-right. Compact Add Participant button (top-right, keeps bottom dock uncluttered)
              Positioned(
                top: 0,
                right: 16,
                child: SafeArea(
                  bottom: false,
                  child: Padding(
                    padding: const EdgeInsets.only(top: 10),
                    child: _callActionBtn(
                      icon: CupertinoIcons.person_badge_plus_fill,
                      active: _callService.isGroupCall,
                      tooltip: 'Add Participant',
                      size: 42,
                      iconSize: 19,
                      onTap: _openAddParticipantSheet,
                    ),
                  ),
                ),
              ),

              // 2c. Active Screen Share Banner
              if (_callService.isScreenSharing)
                Positioned(
                  bottom: 176,
                  left: 20,
                  right: 20,
                  child: Center(
                    child: Container(
                      padding: const EdgeInsets.symmetric(
                          horizontal: 14, vertical: 7),
                      decoration: BoxDecoration(
                        color: const Color(0xFF0D66FF),
                        borderRadius: BorderRadius.circular(99),
                      ),
                      child: const Row(
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          Icon(CupertinoIcons.rectangle_on_rectangle_angled,
                              color: Colors.white, size: 14),
                          SizedBox(width: 6),
                          Text(
                            'Sharing Your Screen Live',
                            style: TextStyle(
                              color: Colors.white,
                              fontSize: 12,
                              fontWeight: FontWeight.w700,
                            ),
                          ),
                        ],
                      ),
                    ),
                  ),
                ),

              // 3. Draggable Local PiP Video Preview
              if (hasLocalVideo)
                Positioned(
                  right: _pipOffset.dx.clamp(12, screenSize.width - 122),
                  top: _pipOffset.dy.clamp(64, screenSize.height - 280),
                  child: GestureDetector(
                    onPanUpdate: (details) {
                      setState(() {
                        _pipOffset = Offset(
                          (_pipOffset.dx - details.delta.dx)
                              .clamp(12, screenSize.width - 122),
                          (_pipOffset.dy + details.delta.dy)
                              .clamp(64, screenSize.height - 280),
                        );
                      });
                    },
                    child: Container(
                      width: 108,
                      height: 152,
                      decoration: BoxDecoration(
                        borderRadius: BorderRadius.circular(18),
                        border: Border.all(
                          color: Colors.white.withValues(alpha: 0.28),
                          width: 1.2,
                        ),
                        boxShadow: [
                          BoxShadow(
                            color: Colors.black.withValues(alpha: 0.45),
                            blurRadius: 18,
                            offset: const Offset(0, 6),
                          ),
                        ],
                      ),
                      clipBehavior: Clip.antiAlias,
                      child: RepaintBoundary(
                        child: RTCVideoView(
                          _callService.localRenderer,
                          key: const ValueKey('local_video_view'),
                          mirror: _callService.isFrontCamera &&
                              !_callService.isScreenSharing,
                          objectFit: _callService.isScreenSharing
                              ? RTCVideoViewObjectFit
                                  .RTCVideoViewObjectFitContain
                              : RTCVideoViewObjectFit
                                  .RTCVideoViewObjectFitCover,
                        ),
                      ),
                    ),
                  ),
                ),

              // 4. Two-Row Non-Scrolling Floating Liquid Glass Control Dock
              // Row 1: Evenly spaced call controls (max 5 buttons, fits 360px cleanly)
              // Row 2: Dedicated centered End Call pill (always visible, never overflows)
              Positioned(
                left: 16,
                right: 16,
                bottom: 0,
                child: SafeArea(
                  top: false,
                  child: Padding(
                    padding: const EdgeInsets.only(bottom: 18),
                    child: Center(
                      child: ConstrainedBox(
                        constraints: const BoxConstraints(maxWidth: 380),
                        child: LiquidGlass(
                          materialLevel: 3,
                          blur: 24,
                          refractStrength: 10.0,
                          chromaticStrength: 0.5,
                          enableJellyFeedback: false,
                          borderRadius: BorderRadius.circular(28),
                          tintColor:
                              const Color(0xFF161922).withValues(alpha: 0.78),
                          padding: const EdgeInsets.fromLTRB(12, 12, 12, 12),
                          child: Column(
                            mainAxisSize: MainAxisSize.min,
                            children: [
                              Row(
                                mainAxisAlignment:
                                    MainAxisAlignment.spaceEvenly,
                                children: [
                                  _callActionBtn(
                                    icon: _callService.isMuted
                                        ? CupertinoIcons.mic_slash_fill
                                        : CupertinoIcons.mic_fill,
                                    active: _callService.isMuted,
                                    tooltip: _callService.isMuted
                                        ? 'Unmute'
                                        : 'Mute',
                                    onTap: _callService.toggleMute,
                                  ),
                                  _callActionBtn(
                                    icon: _callService.isSpeakerOn
                                        ? CupertinoIcons.speaker_3_fill
                                        : CupertinoIcons.speaker_1_fill,
                                    active: _callService.isSpeakerOn,
                                    tooltip: 'Speaker',
                                    onTap: _callService.toggleSpeaker,
                                  ),
                                  if (isVideo) ...[
                                    _callActionBtn(
                                      icon: _callService.isCameraOff
                                          ? CupertinoIcons.video_camera
                                          : CupertinoIcons.videocam_fill,
                                      active: _callService.isCameraOff,
                                      tooltip: 'Camera',
                                      onTap: _callService.toggleCamera,
                                    ),
                                    _callActionBtn(
                                      icon: CupertinoIcons.switch_camera,
                                      active: false,
                                      tooltip: 'Flip Camera',
                                      onTap: _callService.switchCamera,
                                    ),
                                  ],
                                  _callActionBtn(
                                    icon: CupertinoIcons
                                        .rectangle_on_rectangle_angled,
                                    active: _callService.isScreenSharing,
                                    tooltip: _callService.isScreenSharing
                                        ? 'Stop Share'
                                        : 'Share Screen',
                                    onTap: _callService.toggleScreenShare,
                                  ),
                                ],
                              ),
                              const SizedBox(height: 12),
                              _endCallBtn(
                                onTap: () => _callService.endCall(),
                              ),
                            ],
                          ),
                        ),
                      ),
                    ),
                  ),
                ),
              ),
            ],
          ),
        );
      },
    );
  }

  Widget _callActionBtn({
    required IconData icon,
    required bool active,
    required String tooltip,
    required VoidCallback onTap,
    double size = 46,
    double iconSize = 20,
  }) {
    return Tooltip(
      message: tooltip,
      child: GestureDetector(
        onTap: () {
          HapticFeedback.selectionClick();
          onTap();
        },
        child: Container(
          width: size,
          height: size,
          decoration: BoxDecoration(
            color: active
                ? Colors.white
                : Colors.white.withValues(alpha: 0.14),
            shape: BoxShape.circle,
          ),
          child: Icon(
            icon,
            color: active ? const Color(0xFF111318) : Colors.white,
            size: iconSize,
          ),
        ),
      ),
    );
  }

  Widget _endCallBtn({required VoidCallback onTap}) {
    return Tooltip(
      message: 'End Call',
      child: GestureDetector(
        onTap: () {
          HapticFeedback.mediumImpact();
          onTap();
        },
        child: Container(
          width: 156,
          height: 48,
          decoration: BoxDecoration(
            color: const Color(0xFFDC2626),
            borderRadius: BorderRadius.circular(999),
            border: Border.all(
              color: Colors.white.withValues(alpha: 0.18),
              width: 0.8,
            ),
          ),
          child: const Row(
            mainAxisAlignment: MainAxisAlignment.center,
            children: [
              Icon(
                CupertinoIcons.phone_down_fill,
                color: Colors.white,
                size: 20,
              ),
              SizedBox(width: 8),
              Text(
                'End Call',
                style: TextStyle(
                  color: Colors.white,
                  fontSize: 14,
                  fontWeight: FontWeight.w700,
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}
