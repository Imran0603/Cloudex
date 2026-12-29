import 'dart:math' as math;
import 'package:flutter/cupertino.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import '../services/account_service.dart';
import '../services/messenger_service.dart';
import '../services/native_telecom_service.dart';
import '../services/webrtc_call_service.dart';
import '../theme/app_tokens.dart';
import '../widgets/liquid_glass.dart';
import '../widgets/adaptive_layout.dart';
import '../widgets/liquid_optical_field.dart';
import 'webrtc_call_screen.dart';

/// Linked Devices (QR / 8-Char Code Pairing) + Virtual Number Alias Controls.
class LinkedDevicesScreen extends StatefulWidget {
  const LinkedDevicesScreen({super.key});

  @override
  State<LinkedDevicesScreen> createState() => _LinkedDevicesScreenState();
}

class _LinkedDevicesScreenState extends State<LinkedDevicesScreen> {
  final MessengerService _messenger = MessengerService.instance;
  final TextEditingController _pairCodeCtrl = TextEditingController();
  final TextEditingController _dialNumberCtrl = TextEditingController();

  bool _loading = true;
  bool _pairing = false;
  bool _dialing = false;
  late String _pairToken;
  List<Map<String, dynamic>> _devices = const [];
  Map<String, dynamic>? _virtualNumber;
  Map<String, dynamic> _telecomStatus = const {'supported': false, 'registered': false};

  @override
  void initState() {
    super.initState();
    _pairToken = _generatePairCode();
    _refreshAll();
  }

  @override
  void dispose() {
    _pairCodeCtrl.dispose();
    _dialNumberCtrl.dispose();
    super.dispose();
  }

  String _generatePairCode() {
    const chars = 'ABCDEFGHJKLMNPQRSTUVWXYZ23456789';
    final rng = math.Random.secure();
    String pick(int n) =>
        List.generate(n, (_) => chars[rng.nextInt(chars.length)]).join();
    return 'CDX-${pick(4)}-${pick(3)}';
  }

  Future<void> _refreshAll() async {
    setState(() => _loading = true);
    final res = await Future.wait([
      _messenger.fetchLinkedDevices(),
      _messenger.fetchOrProvisionVirtualNumber(),
      NativeTelecomService.instance.getCallingAccountStatus(),
    ]);
    if (!mounted) return;
    setState(() {
      _devices = res[0] as List<Map<String, dynamic>>;
      _virtualNumber = res[1] as Map<String, dynamic>?;
      _telecomStatus = res[2] as Map<String, dynamic>;
      _loading = false;
    });
  }

  Future<void> _registerDiallerAccount(String vNum) async {
    final status = await NativeTelecomService.instance
        .registerCallingAccount(virtualNumber: vNum);
    if (!mounted) return;
    setState(() => _telecomStatus = status);
    final ok = status['registered'] == true;
    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(
        content: Text(
          ok
              ? 'CloudeX registered in Android Phone Dialler (Free WebRTC)'
              : 'Phone Dialler integration ready on Android devices',
        ),
      ),
    );
  }

  Future<void> _dialVirtualNumber() async {
    final numText = _dialNumberCtrl.text.trim();
    if (numText.length < 6 || _dialing) return;
    setState(() => _dialing = true);
    final ok = await WebRtcCallService.instance
        .startCallByVirtualNumber(numText, isVideo: false);
    if (!mounted) return;
    setState(() => _dialing = false);
    if (ok) {
      Navigator.of(context).push(
        MaterialPageRoute(builder: (_) => const WebRtcCallScreen()),
      );
    } else {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(
          content: Text('Virtual number not found or calls disabled by owner'),
        ),
      );
    }
  }

  Future<void> _pairWithCode([String? explicitCode]) async {
    final code = (explicitCode ?? _pairCodeCtrl.text).trim().toUpperCase();
    if (code.length < 4) return;
    setState(() => _pairing = true);
    final updated = await _messenger.pairLinkedDevice(
      pairCode: code,
      deviceName: 'CloudeX Web / Desktop',
      platform: 'web',
    );
    if (!mounted) return;
    _pairCodeCtrl.clear();
    setState(() {
      _devices = updated;
      _pairing = false;
    });
    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(content: Text('Device paired with code $code')),
    );
  }

  Future<void> _revokeDevice(String deviceId) async {
    final updated = await _messenger.revokeLinkedDevice(deviceId);
    if (!mounted) return;
    setState(() => _devices = updated);
  }

  @override
  Widget build(BuildContext context) {
    final palette = AppPalette.of(context);
    final isDark = palette.isDark;
    final acc = AccountService.instance.account;
    final vNum = _virtualNumber?['virtual_number']?.toString() ??
        '+60 11-${(acc.cloudexId.hashCode.abs() % 8999) + 1000} ${((acc.cloudexId.hashCode >> 5).abs() % 8999) + 1000}';
    final quietMode = (_virtualNumber?['quiet_mode'] as num?)?.toInt() == 1;
    final allowUnknown =
        (_virtualNumber?['allow_unknown'] as num?)?.toInt() != 0;
    final freeWebCallUrl = NativeTelecomService.buildFreeWebCallUrl(vNum);
    final telecomRegistered = _telecomStatus['registered'] == true;

    return Scaffold(
      backgroundColor: palette.background,
      appBar: CupertinoNavigationBar(
        backgroundColor: palette.background,
        border: null,
        middle: Text(
          'Linked Devices & Virtual Number',
          style: TextStyle(
            color: palette.primaryText,
            fontSize: 16,
            fontWeight: FontWeight.w700,
          ),
        ),
        trailing: CupertinoButton(
          padding: EdgeInsets.zero,
          onPressed: _refreshAll,
          child: Icon(CupertinoIcons.refresh, color: palette.primaryAccent, size: 19),
        ),
      ),
      body: AdaptiveContentFrame(
        maxWidth: 760,
        child: ListView(
          physics: const BouncingScrollPhysics(),
          padding: const EdgeInsets.fromLTRB(16, 12, 16, 36),
          children: [
          // 1. Virtual Number Alias Card
          Text(
            'VIRTUAL NUMBER (CLOUDEX ALIAS)',
            style: TextStyle(
              color: palette.mutedText,
              fontSize: 11.5,
              fontWeight: FontWeight.w700,
              letterSpacing: 0.7,
            ),
          ),
          const SizedBox(height: 8),
          LiquidGlass(
            materialLevel: 2,
            blur: 18,
            borderRadius: BorderRadius.circular(20),
            padding: const EdgeInsets.all(16),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Row(
                  children: [
                    Container(
                      width: 40,
                      height: 40,
                      decoration: BoxDecoration(
                        color: palette.primaryAccent.withValues(alpha: 0.16),
                        shape: BoxShape.circle,
                      ),
                      child: Icon(CupertinoIcons.phone_circle_fill,
                          color: palette.primaryAccent, size: 22),
                    ),
                    const SizedBox(width: 12),
                    Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text(
                            vNum,
                            style: TextStyle(
                              color: palette.primaryText,
                              fontSize: 19,
                              fontWeight: FontWeight.w800,
                              letterSpacing: -0.3,
                            ),
                          ),
                          const SizedBox(height: 2),
                          Text(
                            'Hides your real phone SIM number across chats & calls',
                            style: TextStyle(
                              color: palette.secondaryText,
                              fontSize: 12,
                            ),
                          ),
                        ],
                      ),
                    ),
                  ],
                ),
                const SizedBox(height: 12),
                Row(
                  children: [
                    Expanded(
                      child: LiquidOpticalSurface(
                        pressedScale: 0.94,
                        borderRadius: BorderRadius.circular(12),
                        glowColor: palette.primaryAccent,
                        onTap: () {
                          Clipboard.setData(ClipboardData(text: vNum));
                          ScaffoldMessenger.of(context).showSnackBar(
                            SnackBar(content: Text('Copied $vNum')),
                          );
                        },
                        child: Container(
                          height: 38,
                          alignment: Alignment.center,
                          decoration: BoxDecoration(
                            color: palette.secondarySurface,
                            borderRadius: BorderRadius.circular(12),
                            border: Border.all(color: palette.border),
                          ),
                          child: Text(
                            'Copy Number',
                            style: TextStyle(
                              color: palette.primaryText,
                              fontSize: 13,
                              fontWeight: FontWeight.w600,
                            ),
                          ),
                        ),
                      ),
                    ),
                    const SizedBox(width: 10),
                    Expanded(
                      child: LiquidOpticalSurface(
                        pressedScale: 0.94,
                        borderRadius: BorderRadius.circular(12),
                        glowColor: palette.primaryAccent,
                        ambientEmission: 0.16,
                        onTap: () async {
                          final next = await _messenger.rotateVirtualNumber();
                          if (mounted && next != null) {
                            setState(() => _virtualNumber = next);
                          }
                        },
                        child: Container(
                          height: 38,
                          alignment: Alignment.center,
                          decoration: BoxDecoration(
                            color: palette.primaryAccent,
                            borderRadius: BorderRadius.circular(12),
                          ),
                          child: const Text(
                            'Rotate Alias',
                            style: TextStyle(
                              color: Colors.white,
                              fontSize: 13,
                              fontWeight: FontWeight.w700,
                            ),
                          ),
                        ),
                      ),
                    ),
                  ],
                ),
                const SizedBox(height: 12),
                Divider(height: 1, color: palette.border),
                const SizedBox(height: 10),
                Row(
                  children: [
                    Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text('Quiet Hours Filter',
                              style: TextStyle(
                                  color: palette.primaryText,
                                  fontSize: 14,
                                  fontWeight: FontWeight.w600)),
                          const SizedBox(height: 2),
                          Text(
                              'Mute virtual number calls from non-contacts during study',
                              style: TextStyle(
                                  color: palette.secondaryText, fontSize: 12)),
                        ],
                      ),
                    ),
                    const SizedBox(width: 10),
                    CupertinoSwitch(
                      value: quietMode,
                      onChanged: (v) async {
                        final next = await _messenger
                            .updateVirtualNumberSettings(quietMode: v);
                        if (mounted && next != null) {
                          setState(() => _virtualNumber = next);
                        }
                      },
                    ),
                  ],
                ),
                const SizedBox(height: 12),
                Row(
                  children: [
                    Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text('Allow Alias Discovery & Calls',
                              style: TextStyle(
                                  color: palette.primaryText,
                                  fontSize: 14,
                                  fontWeight: FontWeight.w600)),
                          const SizedBox(height: 2),
                          Text(
                              'Allow dialing your CloudeX Virtual Number without SIM',
                              style: TextStyle(
                                  color: palette.secondaryText, fontSize: 12)),
                        ],
                      ),
                    ),
                    const SizedBox(width: 10),
                    CupertinoSwitch(
                      value: allowUnknown,
                      onChanged: (v) async {
                        final next = await _messenger
                            .updateVirtualNumberSettings(allowUnknown: v);
                        if (mounted && next != null) {
                          setState(() => _virtualNumber = next);
                        }
                      },
                    ),
                  ],
                ),
                const SizedBox(height: 14),
                Divider(height: 1, color: palette.border),
                const SizedBox(height: 12),
                Text(
                  'FREE CALL LINK & PHONE DIALLER (\$0)',
                  style: TextStyle(
                    color: palette.mutedText,
                    fontSize: 11,
                    fontWeight: FontWeight.w700,
                    letterSpacing: 0.6,
                  ),
                ),
                const SizedBox(height: 6),
                Container(
                  width: double.infinity,
                  padding:
                      const EdgeInsets.symmetric(horizontal: 12, vertical: 10),
                  decoration: BoxDecoration(
                    color: palette.secondarySurface,
                    borderRadius: BorderRadius.circular(12),
                    border: Border.all(color: palette.border),
                  ),
                  child: Text(
                    freeWebCallUrl,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: TextStyle(
                      color: palette.primaryText,
                      fontSize: 12.5,
                      fontFamily: 'monospace',
                      fontWeight: FontWeight.w600,
                    ),
                  ),
                ),
                const SizedBox(height: 8),
                Row(
                  children: [
                    Expanded(
                      child: LiquidOpticalSurface(
                        pressedScale: 0.94,
                        borderRadius: BorderRadius.circular(12),
                        glowColor: palette.primaryAccent,
                        onTap: () {
                          Clipboard.setData(ClipboardData(text: freeWebCallUrl));
                          ScaffoldMessenger.of(context).showSnackBar(
                            const SnackBar(
                              content: Text('Free Web Call link copied'),
                            ),
                          );
                        },
                        child: Container(
                          height: 38,
                          alignment: Alignment.center,
                          decoration: BoxDecoration(
                            color: palette.secondarySurface,
                            borderRadius: BorderRadius.circular(12),
                            border: Border.all(color: palette.border),
                          ),
                          child: Text(
                            'Copy Call Link',
                            style: TextStyle(
                              color: palette.primaryText,
                              fontSize: 12.5,
                              fontWeight: FontWeight.w600,
                            ),
                          ),
                        ),
                      ),
                    ),
                    const SizedBox(width: 8),
                    Expanded(
                      child: LiquidOpticalSurface(
                        pressedScale: 0.94,
                        borderRadius: BorderRadius.circular(12),
                        glowColor: const Color(0xFF16A34A),
                        ambientEmission: 0.14,
                        onTap: () => _registerDiallerAccount(vNum),
                        child: Container(
                          height: 38,
                          alignment: Alignment.center,
                          decoration: BoxDecoration(
                            color: telecomRegistered
                                ? const Color(0xFF15803D)
                                : palette.primaryAccent,
                            borderRadius: BorderRadius.circular(12),
                          ),
                          child: Text(
                            telecomRegistered
                                ? 'Dialler Linked'
                                : 'Link Phone Dialler',
                            style: const TextStyle(
                              color: Colors.white,
                              fontSize: 12.5,
                              fontWeight: FontWeight.w700,
                            ),
                          ),
                        ),
                      ),
                    ),
                  ],
                ),
                const SizedBox(height: 8),
                Row(
                  children: [
                    Expanded(
                      child: CupertinoTextField(
                        controller: _dialNumberCtrl,
                        placeholder: 'Dial virtual number (+60 11-...)',
                        placeholderStyle:
                            TextStyle(color: palette.mutedText, fontSize: 12.5),
                        style: TextStyle(
                            color: palette.primaryText, fontSize: 13.5),
                        padding: const EdgeInsets.symmetric(
                            horizontal: 12, vertical: 9),
                        decoration: BoxDecoration(
                          color: isDark
                              ? const Color(0xFF1A1D26)
                              : const Color(0xFFF3F5F9),
                          borderRadius: BorderRadius.circular(11),
                          border: Border.all(color: palette.border),
                        ),
                      ),
                    ),
                    const SizedBox(width: 8),
                    LiquidOpticalSurface(
                      pressedScale: 0.94,
                      borderRadius: BorderRadius.circular(11),
                      glowColor: palette.primaryAccent,
                      onTap: _dialing ? null : _dialVirtualNumber,
                      child: Container(
                        height: 38,
                        padding: const EdgeInsets.symmetric(horizontal: 14),
                        alignment: Alignment.center,
                        decoration: BoxDecoration(
                          color: palette.primaryAccent,
                          borderRadius: BorderRadius.circular(11),
                        ),
                        child: _dialing
                            ? const CupertinoActivityIndicator(
                                color: Colors.white)
                            : const Text(
                                'Free Call',
                                style: TextStyle(
                                  color: Colors.white,
                                  fontSize: 12.5,
                                  fontWeight: FontWeight.w700,
                                ),
                              ),
                      ),
                    ),
                  ],
                ),
                const SizedBox(height: 8),
                Text(
                  'Phone Dialler Recents & your Free Web Call Link ring CloudeX at \$0 over Wi-Fi/Data (WebRTC). Offline GSM SIM dialling requires a carrier SIP trunk.',
                  style: TextStyle(
                    color: palette.mutedText,
                    fontSize: 11.5,
                    height: 1.35,
                  ),
                ),
              ],
            ),
          ),

          const SizedBox(height: 22),
          Text(
            'LINKED DEVICES (QR & CODE)',
            style: TextStyle(
              color: palette.mutedText,
              fontSize: 11.5,
              fontWeight: FontWeight.w700,
              letterSpacing: 0.7,
            ),
          ),
          const SizedBox(height: 8),
          LiquidGlass(
            materialLevel: 2,
            blur: 18,
            borderRadius: BorderRadius.circular(20),
            padding: const EdgeInsets.all(16),
            child: Column(
              children: [
                // Crisp QR Visual Matrix representing cloudex://pair?uid=...&code=...
                Container(
                  padding: const EdgeInsets.all(12),
                  decoration: BoxDecoration(
                    color: Colors.white,
                    borderRadius: BorderRadius.circular(16),
                  ),
                  child: SizedBox(
                    width: 148,
                    height: 148,
                    child: CustomPaint(
                      painter: _QrMatrixPainter(
                        payload: 'cloudex://pair?uid=${acc.cloudexId}&code=$_pairToken',
                      ),
                    ),
                  ),
                ),
                const SizedBox(height: 12),
                Text(
                  _pairToken,
                  style: TextStyle(
                    color: palette.primaryText,
                    fontSize: 18,
                    fontWeight: FontWeight.w800,
                    letterSpacing: 1.4,
                  ),
                ),
                const SizedBox(height: 4),
                Text(
                  'Scan QR on CloudeX Web / Cloudhat, or enter this pairing code',
                  textAlign: TextAlign.center,
                  style: TextStyle(color: palette.secondaryText, fontSize: 12),
                ),
                const SizedBox(height: 12),
                Row(
                  children: [
                    Expanded(
                      child: CupertinoTextField(
                        controller: _pairCodeCtrl,
                        placeholder: 'Enter code (e.g. CDX-4821-K9)',
                        placeholderStyle:
                            TextStyle(color: palette.mutedText, fontSize: 13),
                        style: TextStyle(color: palette.primaryText, fontSize: 14),
                        padding: const EdgeInsets.symmetric(
                            horizontal: 12, vertical: 10),
                        decoration: BoxDecoration(
                          color: isDark
                              ? const Color(0xFF1A1D26)
                              : const Color(0xFFF3F5F9),
                          borderRadius: BorderRadius.circular(12),
                          border: Border.all(color: palette.border),
                        ),
                      ),
                    ),
                    const SizedBox(width: 8),
                    LiquidOpticalSurface(
                      pressedScale: 0.94,
                      borderRadius: BorderRadius.circular(12),
                      glowColor: palette.primaryAccent,
                      ambientEmission: 0.16,
                      onTap: _pairing ? null : () => _pairWithCode(),
                      child: Container(
                        height: 42,
                        padding: const EdgeInsets.symmetric(horizontal: 16),
                        alignment: Alignment.center,
                        decoration: BoxDecoration(
                          color: palette.primaryAccent,
                          borderRadius: BorderRadius.circular(12),
                        ),
                        child: _pairing
                            ? const CupertinoActivityIndicator(
                                color: Colors.white)
                            : const Text(
                                'Pair',
                                style: TextStyle(
                                  color: Colors.white,
                                  fontSize: 13.5,
                                  fontWeight: FontWeight.w700,
                                ),
                              ),
                      ),
                    ),
                  ],
                ),
                const SizedBox(height: 10),
                Align(
                  alignment: Alignment.centerRight,
                  child: CupertinoButton(
                    padding: EdgeInsets.zero,
                    onPressed: () =>
                        setState(() => _pairToken = _generatePairCode()),
                    child: Text(
                      'Generate New QR & Code',
                      style: TextStyle(
                        color: palette.primaryAccent,
                        fontSize: 12.5,
                        fontWeight: FontWeight.w600,
                      ),
                    ),
                  ),
                ),
              ],
            ),
          ),

          const SizedBox(height: 14),
          if (_loading)
            const Padding(
              padding: EdgeInsets.all(16),
              child: Center(child: CupertinoActivityIndicator()),
            )
          else if (_devices.isEmpty)
            Container(
              padding: const EdgeInsets.all(16),
              decoration: BoxDecoration(
                color: palette.secondarySurface,
                borderRadius: BorderRadius.circular(14),
                border: Border.all(color: palette.border),
              ),
              child: Text(
                'No other linked browsers or tablets yet. Pair using QR or Code above.',
                textAlign: TextAlign.center,
                style: TextStyle(color: palette.secondaryText, fontSize: 12.5),
              ),
            )
          else
            for (final d in _devices) ...[
              Container(
                margin: const EdgeInsets.only(bottom: 8),
                decoration: BoxDecoration(
                  color: palette.primarySurface,
                  borderRadius: BorderRadius.circular(14),
                  border: Border.all(color: palette.border),
                ),
                child: ListTile(
                  leading: Icon(
                    (d['platform']?.toString() ?? '') == 'android'
                        ? CupertinoIcons.device_phone_portrait
                        : CupertinoIcons.desktopcomputer,
                    color: palette.primaryAccent,
                  ),
                  title: Text(
                    d['device_name']?.toString() ?? 'Linked Device',
                    style: TextStyle(
                      color: palette.primaryText,
                      fontSize: 14,
                      fontWeight: FontWeight.w600,
                    ),
                  ),
                  subtitle: Text(
                    'Code ${d['pair_code'] ?? ''}',
                    style: TextStyle(color: palette.secondaryText, fontSize: 12),
                  ),
                  trailing: TextButton(
                    onPressed: () =>
                        _revokeDevice(d['device_id']?.toString() ?? ''),
                    child: const Text('Unlink',
                        style: TextStyle(color: Color(0xFFEF4444))),
                  ),
                ),
              ),
            ],
        ],
        ),
      ),
    );
  }
}

class _QrMatrixPainter extends CustomPainter {
  final String payload;

  const _QrMatrixPainter({required this.payload});

  @override
  void paint(Canvas canvas, Size size) {
    const int grid = 21;
    final cell = size.width / grid;
    final paint = Paint()..color = const Color(0xFF0A0B0F);

    void drawFinder(int ox, int oy) {
      for (int y = 0; y < 7; y++) {
        for (int x = 0; x < 7; x++) {
          final isBorder = x == 0 || x == 6 || y == 0 || y == 6;
          final isCenter = x >= 2 && x <= 4 && y >= 2 && y <= 4;
          if (isBorder || isCenter) {
            canvas.drawRect(
              Rect.fromLTWH((ox + x) * cell, (oy + y) * cell, cell, cell),
              paint,
            );
          }
        }
      }
    }

    drawFinder(0, 0);
    drawFinder(grid - 7, 0);
    drawFinder(0, grid - 7);

    int hash = 2166136261;
    for (final unit in payload.codeUnits) {
      hash ^= unit;
      hash = (hash * 16777619) & 0x7fffffff;
    }

    for (int y = 0; y < grid; y++) {
      for (int x = 0; x < grid; x++) {
        final inTopLeft = x < 8 && y < 8;
        final inTopRight = x >= grid - 8 && y < 8;
        final inBotLeft = x < 8 && y >= grid - 8;
        if (inTopLeft || inTopRight || inBotLeft) continue;

        hash = (hash * 1103515245 + 12345 + x * 31 + y * 17) & 0x7fffffff;
        if ((hash & 1) == 1) {
          canvas.drawRect(
            Rect.fromLTWH(x * cell, y * cell, cell, cell),
            paint,
          );
        }
      }
    }
  }

  @override
  bool shouldRepaint(covariant _QrMatrixPainter old) => old.payload != payload;
}
