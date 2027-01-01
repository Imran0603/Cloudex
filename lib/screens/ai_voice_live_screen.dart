import 'dart:async';
import 'dart:math' as math;
import 'package:flutter/cupertino.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:speech_to_text/speech_to_text.dart';
import '../services/local_neural_tts_service.dart';
import '../services/messenger_service.dart';
import '../services/system_notice_service.dart';

enum _VoiceLivePhase { idle, listening, thinking, speaking }

/// Dedicated full-screen Live Voice Conversation page for CloudeX AI.
///
/// Opens when the user taps the Voice Live button in CloudeX AI Chat.
/// Runs a hands-free conversational loop:
///   Listen (STT with safe device locale matching) -> Send to AI -> Speak (Neural/System TTS) -> Listen again.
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
  bool _sttReady = false;
  bool _muted = false;
  bool _disposed = false;
  String _langPref = 'auto'; // 'auto' | 'ms' | 'en' | 'zh' | 'ko' | 'ja' | 'th' | 'ar'
  String? _resolvedLocaleId;
  double _soundLevel = 0.0;
  String _liveTranscript = '';
  String _aiSubtitle = '';
  String _errorHint = '';
  Timer? _silenceCommitTimer;

  static const Map<String, ({String short, String label, String primaryLocale})>
      _voiceLanguages = {
    'auto': (short: 'Auto 7B', label: 'Auto (Kesan 7 Bahasa)', primaryLocale: ''),
    'ms': (short: 'BM', label: 'Bahasa Melayu (MY)', primaryLocale: 'ms-my'),
    'en': (short: 'EN', label: 'English (US/UK)', primaryLocale: 'en-us'),
    'zh': (short: '中文', label: '中文 (Mandarin)', primaryLocale: 'zh-cn'),
    'ko': (short: '한국어', label: '한국어 (Korean)', primaryLocale: 'ko-kr'),
    'ja': (short: '日本語', label: '日本語 (Japanese)', primaryLocale: 'ja-jp'),
    'th': (short: 'ไทย', label: 'ภาษาไทย (Thai)', primaryLocale: 'th-th'),
    'ar': (short: 'عربي', label: 'العربية (Arabic)', primaryLocale: 'ar-sa'),
  };

  @override
  void initState() {
    super.initState();
    _pulseCtrl = AnimationController(
      vsync: this,
      duration: const Duration(milliseconds: 1600),
    )..repeat(reverse: true);
    _initAndStart();
  }

  @override
  void dispose() {
    _disposed = true;
    _silenceCommitTimer?.cancel();
    _pulseCtrl.dispose();
    unawaited(_stt.stop());
    unawaited(_tts.stop());
    super.dispose();
  }

  Future<void> _initAndStart() async {
    await _tts.stop();
    try {
      // Explicitly request Android runtime RECORD_AUDIO permission first!
      final micGranted =
          await MessengerService.instance.requestCallPermissions(video: false);
      if (!micGranted) {
        if (mounted) {
          setState(() {
            _phase = _VoiceLivePhase.idle;
            _errorHint =
                'Izin mikrofon ditolak. Sila benarkan Mikrofon untuk CloudeX dalam Tetapan telefon.';
          });
        }
        return;
      }

      final ok = await _stt.initialize(
        onStatus: _onSttStatus,
        onError: (err) {
          if (_disposed || !mounted) return;
          final msg = err.errorMsg.toLowerCase();
          setState(() {
            if (_phase == _VoiceLivePhase.listening) {
              _phase = _VoiceLivePhase.idle;
            }
            if (msg.contains('permission')) {
              _errorHint = 'Benarkan akses mikrofon dalam Tetapan peranti.';
            } else if (msg.contains('network') || msg.contains('recognizer')) {
              _errorHint =
                  'Enjin suara Google/sistem tidak aktif — pastikan Google Speech Services diaktifkan.';
            } else {
              _errorHint =
                  'Tiada suara dikesan — bercakap dekat mikrofon dan tekan bulatan untuk cuba semula.';
            }
          });
        },
      );
      _sttReady = ok;
      if (!ok) {
        if (mounted) {
          setState(() {
            _errorHint =
                'Enjin pengecaman suara peranti tidak tersedia. Pasang/aktifkan Google Speech Services.';
          });
        }
        return;
      }
      await _resolveLocale();
      if (!_disposed && mounted) {
        await _startListening();
      }
    } catch (_) {
      if (mounted) {
        setState(() {
          _errorHint = 'Gagal memulakan mikrofon. Tekan bulatan untuk cuba lagi.';
        });
      }
    }
  }

  Future<void> _resolveLocale() async {
    if (_langPref == 'auto') {
      _resolvedLocaleId = null;
      return;
    }
    try {
      final locales = await _stt.locales();
      final targetPrimary =
          _voiceLanguages[_langPref]?.primaryLocale ?? 'ms-my';
      final prefix = _langPref;
      String? picked;
      for (final loc in locales) {
        final norm = loc.localeId.toLowerCase().replaceAll('_', '-');
        if (norm == targetPrimary) {
          picked = loc.localeId;
          break;
        }
        if (picked == null && norm.startsWith(prefix)) {
          picked = loc.localeId;
        }
      }
      // Fall back to null (system default) if requested locale isn't installed
      _resolvedLocaleId = picked;
    } catch (_) {
      _resolvedLocaleId = null;
    }
  }

  void _onSttStatus(String status) {
    if (_disposed || !mounted) return;
    if (status == 'done' || status == 'notListening') {
      if (_phase == _VoiceLivePhase.listening) {
        final pending = _liveTranscript.trim();
        if (pending.isNotEmpty) {
          _commitSpokenTurn(pending);
        } else {
          setState(() {
            _phase = _VoiceLivePhase.idle;
            _soundLevel = 0.0;
          });
        }
      }
    }
  }

  Future<void> _startListening() async {
    if (_disposed || _muted) return;
    _silenceCommitTimer?.cancel();
    await _tts.stop();
    if (!_sttReady) {
      await _initAndStart();
      return;
    }
    if (mounted) {
      setState(() {
        _phase = _VoiceLivePhase.listening;
        _liveTranscript = '';
        _errorHint = '';
        _soundLevel = 0.0;
      });
    }
    try {
      await _stt.listen(
        localeId: _resolvedLocaleId,
        listenFor: const Duration(seconds: 35),
        pauseFor: const Duration(seconds: 3),
        listenOptions: SpeechListenOptions(
          listenMode: ListenMode.dictation,
          partialResults: true,
          cancelOnError: false,
        ),
        onSoundLevelChange: (level) {
          if (_disposed || !mounted) return;
          setState(() {
            _soundLevel = ((level + 2.0) / 12.0).clamp(0.0, 1.0);
          });
        },
        onResult: (res) {
          if (_disposed || !mounted) return;
          final words = res.recognizedWords.trim();
          setState(() => _liveTranscript = words);
          _silenceCommitTimer?.cancel();
          if (res.finalResult && words.isNotEmpty) {
            _commitSpokenTurn(words);
          } else if (words.isNotEmpty) {
            // Safety auto-commit if Android STT stalls before sending finalResult
            _silenceCommitTimer = Timer(const Duration(milliseconds: 2400), () {
              if (!_disposed &&
                  mounted &&
                  _phase == _VoiceLivePhase.listening &&
                  _liveTranscript.trim().isNotEmpty) {
                _commitSpokenTurn(_liveTranscript.trim());
              }
            });
          }
        },
      );
    } catch (_) {
      if (mounted) {
        setState(() {
          _phase = _VoiceLivePhase.idle;
          _errorHint = 'Gagal mendengar. Tekan bulatan untuk cuba semula.';
        });
      }
    }
  }

  Future<void> _commitSpokenTurn(String text) async {
    if (_disposed || _phase == _VoiceLivePhase.thinking) return;
    _silenceCommitTimer?.cancel();
    await _stt.stop();
    if (!mounted) return;
    setState(() {
      _phase = _VoiceLivePhase.thinking;
      _soundLevel = 0.0;
      _errorHint = '';
    });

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
          Future.delayed(const Duration(milliseconds: 450), () {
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
      // Interrupt AI speech and listen immediately
      await _tts.stop();
      if (!_muted) await _startListening();
      return;
    }
    if (_phase == _VoiceLivePhase.listening) {
      final text = _liveTranscript.trim();
      if (text.isNotEmpty) {
        await _commitSpokenTurn(text);
      } else {
        await _stt.stop();
        if (mounted) setState(() => _phase = _VoiceLivePhase.idle);
      }
      return;
    }
    if (_phase == _VoiceLivePhase.idle) {
      if (_muted) {
        setState(() => _muted = false);
      }
      await _startListening();
    }
  }

  Future<void> _pickVoiceLanguage() async {
    final chosen = await showCupertinoModalPopup<String>(
      context: context,
      builder: (ctx) => CupertinoActionSheet(
        title: const Text('Bahasa Suara Live (7 Bahasa)'),
        message: const Text(
          'Pilih Auto untuk pengesanan 7 bahasa automatik, atau kunci bahasa tertentu.',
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
    await _resolveLocale();
    SystemNoticeService.instance.show(
      'Bahasa Suara: ${_voiceLanguages[_langPref]?.label ?? _langPref}',
    );
    if (_phase == _VoiceLivePhase.listening) {
      await _stt.stop();
      await _startListening();
    }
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
      _VoiceLivePhase.listening =>
        _muted ? 'Mikrofon disenyapkan' : 'Mendengar...',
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
                        widget.activeModelLabel,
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
            // Reactive Voice Orb
            GestureDetector(
              onTap: _onTapOrb,
              child: AnimatedBuilder(
                animation: _pulseCtrl,
                builder: (_, __) {
                  final breath =
                      math.sin(_pulseCtrl.value * math.pi) * 0.08;
                  final activeScale = _phase == _VoiceLivePhase.listening
                      ? 1.0 + _soundLevel * 0.24 + breath * 0.5
                      : (_phase == _VoiceLivePhase.speaking ||
                              _phase == _VoiceLivePhase.thinking
                          ? 1.0 + breath * 1.4
                          : 1.0);
                  return SizedBox(
                    width: 220,
                    height: 220,
                    child: Stack(
                      alignment: Alignment.center,
                      children: [
                        Transform.scale(
                          scale: activeScale * 1.18,
                          child: Container(
                            width: 170,
                            height: 170,
                            decoration: BoxDecoration(
                              shape: BoxShape.circle,
                              border: Border.all(
                                color: orbAccent.withValues(alpha: 0.28),
                                width: 1.5,
                              ),
                            ),
                          ),
                        ),
                        Transform.scale(
                          scale: activeScale,
                          child: Container(
                            width: 136,
                            height: 136,
                            decoration: BoxDecoration(
                              shape: BoxShape.circle,
                              color: orbAccent.withValues(alpha: 0.16),
                              border: Border.all(
                                color: orbAccent,
                                width: 2.2,
                              ),
                            ),
                            child: Icon(
                              _phase == _VoiceLivePhase.speaking
                                  ? CupertinoIcons.waveform
                                  : (_phase == _VoiceLivePhase.thinking
                                      ? CupertinoIcons.ellipsis
                                      : (_muted
                                          ? CupertinoIcons.mic_slash_fill
                                          : CupertinoIcons.mic_fill)),
                              color: Colors.white,
                              size: 40,
                            ),
                          ),
                        ),
                      ],
                    ),
                  );
                },
              ),
            ),
            const SizedBox(height: 18),
            Text(
              statusLabel,
              style: TextStyle(
                color: Colors.white.withValues(alpha: 0.85),
                fontSize: 14.5,
                fontWeight: FontWeight.w600,
              ),
            ),
            if (_errorHint.isNotEmpty) ...[
              const SizedBox(height: 8),
              Padding(
                padding: const EdgeInsets.symmetric(horizontal: 28),
                child: Text(
                  _errorHint,
                  textAlign: TextAlign.center,
                  style: const TextStyle(
                    color: Color(0xFFF59E0B),
                    fontSize: 12.5,
                  ),
                ),
              ),
            ],
            const SizedBox(height: 20),
            // Live Transcript & AI Reply Subtitle
            Padding(
              padding: const EdgeInsets.symmetric(horizontal: 24),
              child: ConstrainedBox(
                constraints: const BoxConstraints(maxHeight: 150),
                child: SingleChildScrollView(
                  child: Column(
                    children: [
                      if (_liveTranscript.isNotEmpty)
                        Text(
                          '“$_liveTranscript”',
                          textAlign: TextAlign.center,
                          style: const TextStyle(
                            color: Colors.white,
                            fontSize: 16,
                            fontWeight: FontWeight.w500,
                            height: 1.4,
                          ),
                        ),
                      if (_aiSubtitle.isNotEmpty) ...[
                        if (_liveTranscript.isNotEmpty)
                          const SizedBox(height: 10),
                        Text(
                          _aiSubtitle,
                          textAlign: TextAlign.center,
                          style: TextStyle(
                            color: Colors.white.withValues(alpha: 0.72),
                            fontSize: 14,
                            height: 1.45,
                          ),
                        ),
                      ],
                    ],
                  ),
                ),
              ),
            ),
            const Spacer(),
            // Bottom Controls: Mute + End Call
            Padding(
              padding: const EdgeInsets.fromLTRB(32, 12, 32, 28),
              child: Row(
                mainAxisAlignment: MainAxisAlignment.spaceEvenly,
                children: [
                  _circleControl(
                    icon: _muted
                        ? CupertinoIcons.mic_slash_fill
                        : CupertinoIcons.mic_fill,
                    label: _muted ? 'Nyahsenyap' : 'Senyap',
                    bg: _muted
                        ? Colors.white
                        : Colors.white.withValues(alpha: 0.12),
                    fg: _muted ? Colors.black : Colors.white,
                    onTap: () async {
                      setState(() => _muted = !_muted);
                      if (_muted) {
                        await _stt.stop();
                        if (mounted && _phase == _VoiceLivePhase.listening) {
                          setState(() => _phase = _VoiceLivePhase.idle);
                        }
                      } else if (_phase == _VoiceLivePhase.idle) {
                        await _startListening();
                      }
                    },
                  ),
                  _circleControl(
                    icon: CupertinoIcons.xmark,
                    label: 'Tamat',
                    bg: const Color(0xFFDC2626),
                    fg: Colors.white,
                    onTap: () async {
                      await _stt.stop();
                      await _tts.stop();
                      if (context.mounted) Navigator.pop(context);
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
    required Color fg,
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
            decoration: BoxDecoration(color: bg, shape: BoxShape.circle),
            child: Icon(icon, color: fg, size: 24),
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
