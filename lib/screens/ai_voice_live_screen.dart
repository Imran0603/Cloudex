import 'dart:async';
import 'dart:io';
import 'dart:math' as math;
import 'package:flutter/cupertino.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:speech_to_text/speech_to_text.dart';
import '../services/ai_voice_transcribe_service.dart';
import '../services/local_neural_tts_service.dart';
import '../services/messenger_service.dart';
import '../services/system_notice_service.dart';

enum _VoiceLivePhase { idle, listening, thinking, speaking }

/// Dedicated full-screen Live Voice Conversation page for CloudeX AI.
///
/// Uses native Android `MediaRecorder` + live amplitude VAD + Cloudflare Workers AI
/// Whisper (`@cf/openai/whisper-large-v3-turbo`) for 100% reliable 7-language +
/// Manglish speech recognition on all Android devices (including Xiaomi/HyperOS
/// where Google `SpeechRecognizer` fails), with `speech_to_text` fallback on non-Android.
class AiVoiceLiveScreen extends StatefulWidget {
  final Future<String?> Function(String spokenText) onSendVoiceTurn;
  final String activeModelLabel;

  const AiVoiceLiveScreen({
    super.key,
    required this.onSendVoiceTurn,
    required this.activeModelLabel,
  });

  @override
  State<AiVoiceLiveScreen> createState() => _AiVoiceLiveScreenState();
}

class _AiVoiceLiveScreenState extends State<AiVoiceLiveScreen>
    with SingleTickerProviderStateMixin {
  final SpeechToText _stt = SpeechToText();
  final LocalNeuralTtsService _tts = LocalNeuralTtsService.instance;

  late final AnimationController _pulseCtrl;
  _VoiceLivePhase _phase = _VoiceLivePhase.idle;
  bool _muted = false;
  bool _disposed = false;
  bool _recordingNative = false;
  bool _heardSpeechInTurn = false;
  DateTime? _lastSpeechAt;
  DateTime? _listenStartedAt;
  Timer? _ampTimer;

  String _langPref = 'auto'; // 'auto' | 'ms' | 'en' | 'zh' | 'ko' | 'ja' | 'th' | 'ar'
  double _soundLevel = 0.0;
  String _liveTranscript = '';
  String _aiSubtitle = '';
  String _errorHint = '';

  static const Map<String, ({String short, String label})> _voiceLanguages = {
    'auto': (short: 'Auto 7B', label: 'Auto (Kesan 7 Bahasa)'),
    'ms': (short: 'BM', label: 'Bahasa Melayu (MY)'),
    'en': (short: 'EN', label: 'English (US/UK)'),
    'zh': (short: '中文', label: '中文 (Mandarin)'),
    'ko': (short: '한국어', label: '한국어 (Korean)'),
    'ja': (short: '日本語', label: '日本語 (Japanese)'),
    'th': (short: 'ไทย', label: 'ภาษาไทย (Thai)'),
    'ar': (short: 'عربي', label: 'العربية (Arabic)'),
  };

  bool get _useNativeWhisper => !kIsWeb && Platform.isAndroid;

  @override
  void initState() {
    super.initState();
    _pulseCtrl = AnimationController(
      vsync: this,
      duration: const Duration(milliseconds: 1600),
    )..repeat(reverse: true);
    _startListening();
  }

  @override
  void dispose() {
    _disposed = true;
    _ampTimer?.cancel();
    _pulseCtrl.dispose();
    if (_recordingNative) {
      unawaited(MessengerService.instance.cancelVoiceRecording());
    }
    unawaited(_stt.stop());
    unawaited(_tts.stop());
    super.dispose();
  }

  Future<void> _startListening() async {
    if (_disposed || _muted) return;
    _ampTimer?.cancel();
    await _tts.stop();

    if (_useNativeWhisper) {
      await _startNativeWhisperListen();
      return;
    }

    // Non-Android fallback via speech_to_text
    try {
      final ok = await _stt.initialize();
      if (!ok) {
        if (mounted) {
          setState(() {
            _phase = _VoiceLivePhase.idle;
            _errorHint = 'Mikrofon tidak tersedia pada peranti ini.';
          });
        }
        return;
      }
      if (mounted) {
        setState(() {
          _phase = _VoiceLivePhase.listening;
          _liveTranscript = '';
          _errorHint = '';
        });
      }
      await _stt.listen(
        onResult: (res) {
          if (_disposed || !mounted) return;
          setState(() => _liveTranscript = res.recognizedWords.trim());
          if (res.finalResult && res.recognizedWords.trim().isNotEmpty) {
            _commitSpokenTurn(res.recognizedWords.trim());
          }
        },
      );
    } catch (_) {
      if (mounted) {
        setState(() {
          _phase = _VoiceLivePhase.idle;
          _errorHint = 'Gagal memulakan mikrofon.';
        });
      }
    }
  }

  Future<void> _startNativeWhisperListen() async {
    final started = await MessengerService.instance.startVoiceRecording();
    if (_disposed || !mounted) return;
    if (!started) {
      setState(() {
        _phase = _VoiceLivePhase.idle;
        _recordingNative = false;
        _errorHint =
            'Izin mikrofon diperlukan. Sila benarkan Mikrofon untuk CloudeX dalam Tetapan telefon.';
      });
      return;
    }

    _recordingNative = true;
    _heardSpeechInTurn = false;
    _listenStartedAt = DateTime.now();
    _lastSpeechAt = null;
    setState(() {
      _phase = _VoiceLivePhase.listening;
      _liveTranscript = '';
      _errorHint = '';
      _soundLevel = 0.0;
    });

    // Poll live microphone amplitude every 120ms for reactive orb + natural silence auto-send
    _ampTimer = Timer.periodic(const Duration(milliseconds: 120), (_) async {
      if (_disposed || !mounted || !_recordingNative || _phase != _VoiceLivePhase.listening) {
        _ampTimer?.cancel();
        return;
      }
      final amp = await MessengerService.instance.getVoiceAmplitude();
      if (_disposed || !mounted || !_recordingNative) return;
      final now = DateTime.now();
      setState(() => _soundLevel = amp.clamp(0.0, 1.0));

      if (amp >= 0.14) {
        _heardSpeechInTurn = true;
        _lastSpeechAt = now;
      }

      final elapsedMs = now.difference(_listenStartedAt!).inMilliseconds;
      // Auto-commit 1.9s after the user finishes speaking (or max 20s per turn)
      if ((_heardSpeechInTurn &&
              _lastSpeechAt != null &&
              now.difference(_lastSpeechAt!).inMilliseconds >= 1900 &&
              elapsedMs >= 1200) ||
          elapsedMs >= 20000) {
        _ampTimer?.cancel();
        await _finishNativeWhisperAndSend();
      }
    });
  }

  Future<void> _finishNativeWhisperAndSend() async {
    if (_disposed || !_recordingNative) return;
    _ampTimer?.cancel();
    _recordingNative = false;
    if (mounted) {
      setState(() {
        _phase = _VoiceLivePhase.thinking;
        _soundLevel = 0.0;
        _liveTranscript = 'Menyalin suara (Whisper 7 Bahasa)...';
        _errorHint = '';
      });
    }

    final rec = await MessengerService.instance.stopVoiceRecording();
    final path = (rec?['path'] ?? '').toString().trim();
    if (_disposed || !mounted) return;
    if (path.isEmpty) {
      setState(() {
        _phase = _VoiceLivePhase.idle;
        _liveTranscript = '';
        _errorHint = 'Rakaman suara terlalu pendek. Tekan bulatan dan bercakap semula.';
      });
      return;
    }

    final transcribed = await AiVoiceTranscribeService.instance.transcribeAudioFile(
      path,
      language: _langPref,
    );
    // Clean up temporary .m4a file
    try {
      final f = File(path);
      if (await f.exists()) await f.delete();
    } catch (_) {}

    if (_disposed || !mounted) return;
    if (transcribed == null || transcribed.text.trim().isEmpty) {
      setState(() {
        _phase = _VoiceLivePhase.idle;
        _liveTranscript = '';
        _errorHint =
            'Suara tidak jelas atau sambungan internet perlahan. Tekan bulatan untuk cuba semula.';
      });
      return;
    }

    setState(() => _liveTranscript = transcribed.text.trim());
    await _commitSpokenTurn(transcribed.text.trim());
  }

  Future<void> _commitSpokenTurn(String text) async {
    if (_disposed) return;
    if (mounted) {
      setState(() {
        _phase = _VoiceLivePhase.thinking;
        _soundLevel = 0.0;
        _errorHint = '';
      });
    }

    final reply = await widget.onSendVoiceTurn(text);
    if (_disposed || !mounted) return;
    if (reply == null || reply.trim().isEmpty) {
      setState(() {
        _phase = _VoiceLivePhase.idle;
        _errorHint = 'Tiada jawapan diterima.';
      });
      return;
    }

    setState(() {
      _aiSubtitle = reply.trim();
      _phase = _VoiceLivePhase.speaking;
    });

    await _tts.speak(
      reply.trim(),
      forceLangCode: _langPref == 'auto' ? null : _langPref,
      onComplete: () {
        if (_disposed || !mounted) return;
        setState(() => _phase = _VoiceLivePhase.idle);
        if (!_muted) {
          Future.delayed(const Duration(milliseconds: 500), () {
            if (!_disposed &&
                mounted &&
                !_muted &&
                _phase == _VoiceLivePhase.idle) {
              _startListening();
            }
          });
        }
      },
    );
  }

  Future<void> _onTapOrb() async {
    HapticFeedback.mediumImpact();
    if (_phase == _VoiceLivePhase.speaking) {
      await _tts.stop();
      if (!_muted) await _startListening();
      return;
    }
    if (_phase == _VoiceLivePhase.listening) {
      if (_useNativeWhisper && _recordingNative) {
        await _finishNativeWhisperAndSend();
      } else {
        await _stt.stop();
        if (mounted) setState(() => _phase = _VoiceLivePhase.idle);
      }
      return;
    }
    if (_phase == _VoiceLivePhase.idle) {
      if (_muted) setState(() => _muted = false);
      await _startListening();
    }
  }

  Future<void> _pickVoiceLanguage() async {
    final chosen = await showCupertinoModalPopup<String>(
      context: context,
      builder: (ctx) => CupertinoActionSheet(
        title: const Text('Bahasa Suara Live (7 Bahasa)'),
        message: const Text(
          'Pilih Auto untuk pengesanan 7 bahasa automatik (Whisper), atau kunci bahasa tertentu.',
        ),
        actions: [
          for (final entry in _voiceLanguages.entries)
            CupertinoActionSheetAction(
              isDefaultAction: entry.key == _langPref,
              onPressed: () => Navigator.pop(ctx, entry.key),
              child: Text(
                '${entry.value.label}${entry.key == _langPref ? ' ✓' : ''}',
              ),
            ),
        ],
        cancelButton: CupertinoActionSheetAction(
          onPressed: () => Navigator.pop(ctx),
          child: const Text('Batal'),
        ),
      ),
    );
    if (chosen == null || chosen == _langPref || !mounted) return;
    setState(() => _langPref = chosen);
    SystemNoticeService.instance.show(
      'Bahasa Suara: ${_voiceLanguages[_langPref]?.label ?? _langPref}',
    );
  }

  @override
  Widget build(BuildContext context) {
    final orbAccent = switch (_phase) {
      _VoiceLivePhase.listening => const Color(0xFF10B981), // Emerald
      _VoiceLivePhase.thinking => const Color(0xFFD97706), // Amber
      _VoiceLivePhase.speaking => const Color(0xFF3B82F6), // Cobalt
      _VoiceLivePhase.idle => const Color(0xFF9CA3AF), // Neutral slate
    };
    final statusLabel = switch (_phase) {
      _VoiceLivePhase.listening => _muted
          ? 'Mikrofon disenyapkan'
          : 'Mendengar... (tekan bulatan bila habis cakap)',
      _VoiceLivePhase.thinking => 'CloudeX AI sedang berfikir...',
      _VoiceLivePhase.speaking => 'CloudeX AI bercakap · Tekan untuk sampuk',
      _VoiceLivePhase.idle => 'Tekan bulatan untuk mula bercakap',
    };

    return Scaffold(
      backgroundColor: const Color(0xFF0B0C0F),
      body: SafeArea(
        child: Column(
          children: [
            Padding(
              padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 10),
              child: Row(
                children: [
                  Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      const Text(
                        'CloudeX Suara Live',
                        style: TextStyle(
                          color: Colors.white,
                          fontSize: 16,
                          fontWeight: FontWeight.w700,
                        ),
                      ),
                      Text(
                        '${widget.activeModelLabel} · Whisper 7B',
                        style: TextStyle(
                          color: Colors.white.withValues(alpha: 0.55),
                          fontSize: 12,
                        ),
                      ),
                    ],
                  ),
                  const Spacer(),
                  GestureDetector(
                    onTap: _pickVoiceLanguage,
                    child: Container(
                      padding: const EdgeInsets.symmetric(
                          horizontal: 11, vertical: 6),
                      decoration: BoxDecoration(
                        color: Colors.white.withValues(alpha: 0.08),
                        borderRadius: BorderRadius.circular(999),
                        border: Border.all(
                          color: Colors.white.withValues(alpha: 0.14),
                        ),
                      ),
                      child: Text(
                        _voiceLanguages[_langPref]?.short ?? 'Auto 7B',
                        style: const TextStyle(
                          color: Colors.white,
                          fontSize: 12,
                          fontWeight: FontWeight.w600,
                        ),
                      ),
                    ),
                  ),
                ],
              ),
            ),
            const Spacer(),
            GestureDetector(
              onTap: _onTapOrb,
              child: AnimatedBuilder(
                animation: _pulseCtrl,
                builder: (context, _) {
                  final pulse = _phase == _VoiceLivePhase.idle
                      ? 0.0
                      : (math.sin(_pulseCtrl.value * math.pi) * 14.0) +
                          (_soundLevel * 28.0);
                  final baseSize = 152.0 + pulse;
                  return SizedBox(
                    width: 240,
                    height: 240,
                    child: Center(
                      child: Stack(
                        alignment: Alignment.center,
                        children: [
                          Container(
                            width: baseSize + 36,
                            height: baseSize + 36,
                            decoration: BoxDecoration(
                              shape: BoxShape.circle,
                              color: orbAccent.withValues(
                                alpha: _phase == _VoiceLivePhase.idle ? 0.06 : 0.16,
                              ),
                              border: Border.all(
                                color: orbAccent.withValues(alpha: 0.35),
                                width: 1.5,
                              ),
                            ),
                          ),
                          Container(
                            width: baseSize,
                            height: baseSize,
                            decoration: BoxDecoration(
                              shape: BoxShape.circle,
                              gradient: RadialGradient(
                                colors: [
                                  orbAccent.withValues(alpha: 0.92),
                                  orbAccent.withValues(alpha: 0.35),
                                  const Color(0xFF14161D),
                                ],
                                stops: const [0.0, 0.55, 1.0],
                              ),
                              boxShadow: [
                                BoxShadow(
                                  color: orbAccent.withValues(alpha: 0.38),
                                  blurRadius: 38,
                                  spreadRadius: 4,
                                ),
                              ],
                            ),
                            child: Center(
                              child: Icon(
                                switch (_phase) {
                                  _VoiceLivePhase.listening =>
                                    CupertinoIcons.waveform,
                                  _VoiceLivePhase.thinking =>
                                    CupertinoIcons.sparkles,
                                  _VoiceLivePhase.speaking =>
                                    CupertinoIcons.speaker_2_fill,
                                  _VoiceLivePhase.idle => CupertinoIcons.mic_fill,
                                },
                                color: Colors.white,
                                size: 42,
                              ),
                            ),
                          ),
                        ],
                      ),
                    ),
                  );
                },
              ),
            ),
            const SizedBox(height: 24),
            Padding(
              padding: const EdgeInsets.symmetric(horizontal: 28),
              child: Column(
                children: [
                  Text(
                    statusLabel,
                    textAlign: TextAlign.center,
                    style: const TextStyle(
                      color: Colors.white,
                      fontSize: 15.5,
                      fontWeight: FontWeight.w600,
                    ),
                  ),
                  if (_errorHint.isNotEmpty) ...[
                    const SizedBox(height: 8),
                    Text(
                      _errorHint,
                      textAlign: TextAlign.center,
                      style: const TextStyle(
                        color: Color(0xFFF59E0B),
                        fontSize: 12.8,
                        height: 1.35,
                      ),
                    ),
                  ],
                  if (_liveTranscript.isNotEmpty) ...[
                    const SizedBox(height: 14),
                    Container(
                      padding: const EdgeInsets.symmetric(
                          horizontal: 14, vertical: 10),
                      decoration: BoxDecoration(
                        color: Colors.white.withValues(alpha: 0.06),
                        borderRadius: BorderRadius.circular(14),
                        border: Border.all(
                          color: Colors.white.withValues(alpha: 0.09),
                        ),
                      ),
                      child: Text(
                        _liveTranscript,
                        textAlign: TextAlign.center,
                        maxLines: 3,
                        overflow: TextOverflow.ellipsis,
                        style: const TextStyle(
                          color: Colors.white,
                          fontSize: 14,
                          height: 1.4,
                        ),
                      ),
                    ),
                  ],
                  if (_aiSubtitle.isNotEmpty && _phase != _VoiceLivePhase.listening) ...[
                    const SizedBox(height: 12),
                    Text(
                      _aiSubtitle,
                      textAlign: TextAlign.center,
                      maxLines: 4,
                      overflow: TextOverflow.ellipsis,
                      style: TextStyle(
                        color: Colors.white.withValues(alpha: 0.72),
                        fontSize: 13.5,
                        height: 1.45,
                      ),
                    ),
                  ],
                ],
              ),
            ),
            const Spacer(),
            Padding(
              padding: const EdgeInsets.fromLTRB(32, 8, 32, 24),
              child: Row(
                mainAxisAlignment: MainAxisAlignment.spaceEvenly,
                children: [
                  _circleControl(
                    icon: _muted
                        ? CupertinoIcons.mic_slash_fill
                        : CupertinoIcons.mic_fill,
                    label: _muted ? 'Buka Mic' : 'Senyap',
                    bg: _muted
                        ? const Color(0xFFF59E0B)
                        : Colors.white.withValues(alpha: 0.12),
                    onTap: () async {
                      HapticFeedback.lightImpact();
                      setState(() => _muted = !_muted);
                      if (_muted) {
                        _ampTimer?.cancel();
                        if (_recordingNative) {
                          _recordingNative = false;
                          await MessengerService.instance.cancelVoiceRecording();
                        }
                        await _stt.stop();
                        await _tts.stop();
                        if (mounted) {
                          setState(() => _phase = _VoiceLivePhase.idle);
                        }
                      } else {
                        await _startListening();
                      }
                    },
                  ),
                  _circleControl(
                    icon: CupertinoIcons.xmark,
                    label: 'Tamat',
                    bg: const Color(0xFFEF4444),
                    onTap: () async {
                      HapticFeedback.lightImpact();
                      _ampTimer?.cancel();
                      if (_recordingNative) {
                        _recordingNative = false;
                        await MessengerService.instance.cancelVoiceRecording();
                      }
                      await _stt.stop();
                      await _tts.stop();
                      if (context.mounted) Navigator.of(context).pop();
                    },
                  ),
                ],
              ),
            ),
          ],
        ),
      ),
    );
  }

  Widget _circleControl({
    required IconData icon,
    required String label,
    required Color bg,
    required VoidCallback onTap,
  }) {
    return Column(
      mainAxisSize: MainAxisSize.min,
      children: [
        GestureDetector(
          onTap: onTap,
          child: Container(
            width: 58,
            height: 58,
            decoration: BoxDecoration(
              color: bg,
              shape: BoxShape.circle,
            ),
            child: Icon(icon, color: Colors.white, size: 24),
          ),
        ),
        const SizedBox(height: 8),
        Text(
          label,
          style: TextStyle(
            color: Colors.white.withValues(alpha: 0.72),
            fontSize: 12,
            fontWeight: FontWeight.w500,
          ),
        ),
      ],
    );
  }
}
