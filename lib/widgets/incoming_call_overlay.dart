import 'package:flutter/cupertino.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import '../screens/webrtc_call_screen.dart';
import '../services/messenger_service.dart';
import '../services/webrtc_call_service.dart';
import 'liquid_glass.dart';

class IncomingCallOverlay extends StatelessWidget {
  final GlobalKey<NavigatorState> navigatorKey;
  final Widget child;

  const IncomingCallOverlay({
    super.key,
    required this.navigatorKey,
    required this.child,
  });

  @override
  Widget build(BuildContext context) {
    final messenger = MessengerService.instance;
    final callService = WebRtcCallService.instance;

    return Stack(
      children: [
        child,
        AnimatedBuilder(
          animation: Listenable.merge([messenger, callService]),
          builder: (context, _) {
            final incoming = messenger.incomingCall;
            if (incoming == null || callService.state != WebRtcCallState.idle) {
              return const SizedBox.shrink();
            }

            return Positioned(
              top: 0,
              left: 16,
              right: 16,
              child: SafeArea(
                bottom: false,
                child: Padding(
                  padding: const EdgeInsets.only(top: 10),
                  child: Center(
                    child: ConstrainedBox(
                      constraints: const BoxConstraints(maxWidth: 380),
                      child: Material(
                        color: Colors.transparent,
                        child: LiquidGlass(
                          materialLevel: 3,
                          blur: 24,
                          refractStrength: 10.0,
                          chromaticStrength: 0.5,
                          enableJellyFeedback: false,
                          borderRadius: BorderRadius.circular(999),
                          tintColor:
                              const Color(0xFF161820).withValues(alpha: 0.86),
                          padding: const EdgeInsets.fromLTRB(10, 8, 10, 8),
                          child: Row(
                            children: [
                              CircleAvatar(
                                radius: 21,
                                backgroundColor: const Color(0xFF2C2F3A),
                                child: Text(
                                  incoming.callerName.isNotEmpty
                                      ? incoming.callerName.characters.first
                                          .toUpperCase()
                                      : 'C',
                                  style: const TextStyle(
                                    color: Colors.white,
                                    fontSize: 16,
                                    fontWeight: FontWeight.w700,
                                  ),
                                ),
                              ),
                              const SizedBox(width: 11),
                              Expanded(
                                child: Column(
                                  crossAxisAlignment: CrossAxisAlignment.start,
                                  mainAxisSize: MainAxisSize.min,
                                  children: [
                                    Text(
                                      incoming.callerName,
                                      maxLines: 1,
                                      overflow: TextOverflow.ellipsis,
                                      style: const TextStyle(
                                        color: Colors.white,
                                        fontSize: 14.5,
                                        fontWeight: FontWeight.w700,
                                      ),
                                    ),
                                    const SizedBox(height: 2),
                                    Row(
                                      children: [
                                        Icon(
                                          incoming.isVideo
                                              ? CupertinoIcons.videocam_fill
                                              : CupertinoIcons.phone_fill,
                                          color: const Color(0xFF4ADE80),
                                          size: 12,
                                        ),
                                        const SizedBox(width: 5),
                                        Text(
                                          incoming.isVideo
                                              ? 'Video Call'
                                              : 'Voice Call',
                                          style: const TextStyle(
                                            color: Color(0xFFA0A8B8),
                                            fontSize: 12,
                                            fontWeight: FontWeight.w500,
                                          ),
                                        ),
                                      ],
                                    ),
                                  ],
                                ),
                              ),
                              const SizedBox(width: 8),
                              GestureDetector(
                                onTap: () {
                                  HapticFeedback.mediumImpact();
                                  callService.declineIncomingCall(incoming);
                                },
                                child: Container(
                                  width: 40,
                                  height: 40,
                                  decoration: BoxDecoration(
                                    color: const Color(0xFF991B1B),
                                    shape: BoxShape.circle,
                                    border: Border.all(
                                      color: Colors.white.withValues(alpha: 0.16),
                                      width: 0.8,
                                    ),
                                  ),
                                  child: const Icon(
                                    CupertinoIcons.phone_down_fill,
                                    color: Colors.white,
                                    size: 18,
                                  ),
                                ),
                              ),
                              const SizedBox(width: 8),
                              GestureDetector(
                                onTap: () async {
                                  HapticFeedback.mediumImpact();
                                  final accepted = await callService
                                      .acceptIncomingCall(incoming);
                                  if (accepted) {
                                    navigatorKey.currentState?.push(
                                      CupertinoPageRoute(
                                        builder: (_) =>
                                            const WebRtcCallScreen(),
                                      ),
                                    );
                                  }
                                },
                                child: Container(
                                  width: 40,
                                  height: 40,
                                  decoration: BoxDecoration(
                                    color: const Color(0xFF166534),
                                    shape: BoxShape.circle,
                                    border: Border.all(
                                      color: Colors.white.withValues(alpha: 0.16),
                                      width: 0.8,
                                    ),
                                  ),
                                  child: Icon(
                                    incoming.isVideo
                                        ? CupertinoIcons.videocam_fill
                                        : CupertinoIcons.phone_fill,
                                    color: Colors.white,
                                    size: 18,
                                  ),
                                ),
                              ),
                            ],
                          ),
                        ),
                      ),
                    ),
                  ),
                ),
              ),
            );
          },
        ),
      ],
    );
  }
}
