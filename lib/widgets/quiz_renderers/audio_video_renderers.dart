import 'dart:math' as math;
import 'package:audioplayers/audioplayers.dart';
import 'package:flutter/material.dart';
import 'package:speech_to_text/speech_to_text.dart';
import 'package:video_player/video_player.dart';
import '../formatted_study_text.dart';
import 'quiz_renderer_base.dart';

/// Category G (47-51): Audio, Video & Speech Renderers.
/// Types: audio_listening, video_comprehension, speech_pronunciation,
/// transcription, video_timestamp_identification.
class AudioVideoQuestionRenderer extends StatelessWidget {
  final QuizRendererProps props;
  const AudioVideoQuestionRenderer({super.key, required this.props});

  @override
  Widget build(BuildContext context) {
    final typeId = props.question.effectiveCanonicalTypeId;
    switch (typeId) {
      case 'video_comprehension':
        return _VideoComprehensionRenderer(props: props);
      case 'speech_pronunciation':
        return _SpeechPronunciationRenderer(props: props);
      case 'transcription':
        return _TranscriptionRenderer(props: props);
      case 'audio_listening':
      default:
        return _AudioListeningRenderer(props: props);
    }
  }
}

class _AudioListeningRenderer extends StatefulWidget {
  final QuizRendererProps props;
  const _AudioListeningRenderer({required this.props});

  @override
  State<_AudioListeningRenderer> createState() =>
      _AudioListeningRendererState();
}

class _AudioListeningRendererState extends State<_AudioListeningRenderer> {
  final AudioPlayer _player = AudioPlayer();
  bool _isPlaying = false;
  int _playCount = 0;
  bool _showTranscript = false;
  double _playbackRate = 1.0;
  Duration _position = Duration.zero;
  Duration _duration = Duration.zero;
  String? _audioError;

  static const _waveBars = <double>[
    0.28, 0.52, 0.78, 0.42, 0.90, 0.64, 0.35, 0.84, 0.96, 0.56,
    0.40, 0.72, 0.88, 0.48, 0.62, 0.92, 0.54, 0.36, 0.76, 0.66,
    0.44, 0.82, 0.50, 0.30,
  ];

  @override
  void initState() {
    super.initState();
    _player.onPositionChanged.listen((pos) {
      if (mounted) setState(() => _position = pos);
    });
    _player.onDurationChanged.listen((dur) {
      if (mounted) setState(() => _duration = dur);
    });
    _player.onPlayerStateChanged.listen((state) {
      if (!mounted) return;
      setState(() => _isPlaying = state == PlayerState.playing);
    });
    _player.onPlayerComplete.listen((_) {
      if (mounted) {
        setState(() {
          _isPlaying = false;
          _position = Duration.zero;
        });
      }
    });
  }

  @override
  void dispose() {
    _player.dispose();
    super.dispose();
  }

  Future<void> _togglePlay() async {
    final url = widget.props.question.audioUrl?.trim() ?? '';
    if (url.isEmpty) {
      setState(() {
        _audioError = widget.props.tr(
          'No audio file attached to this question. Open the transcript below if available.',
          'Tiada fail audio dilampirkan pada soalan ini. Buka transkrip di bawah jika tersedia.',
        );
      });
      return;
    }
    try {
      setState(() => _audioError = null);
      if (_isPlaying) {
        await _player.pause();
      } else {
        if (_position == Duration.zero) {
          if (url.startsWith('http://') || url.startsWith('https://')) {
            await _player.play(UrlSource(url));
          } else if (url.startsWith('assets/')) {
            await _player.play(AssetSource(url.replaceFirst('assets/', '')));
          } else {
            await _player.play(DeviceFileSource(url));
          }
          await _player.setPlaybackRate(_playbackRate);
          _playCount++;
        } else {
          await _player.resume();
        }
      }
    } catch (e) {
      if (mounted) {
        setState(() {
          _isPlaying = false;
          _audioError = widget.props.tr(
            'Unable to play audio: $e',
            'Tidak dapat memainkan audio: $e',
          );
        });
      }
    }
  }

  String _fmtDur(Duration d) {
    final m = d.inMinutes.remainder(60).toString().padLeft(2, '0');
    final s = d.inSeconds.remainder(60).toString().padLeft(2, '0');
    return '$m:$s';
  }

  @override
  Widget build(BuildContext context) {
    final c = widget.props.colors;
    final isDark = c.isDark;
    final maxReplays = widget.props.question.maxAudioReplays;
    final canPlay = maxReplays == null || _playCount < maxReplays || _isPlaying;
    final opts = widget.props.question.localizedOptions(widget.props.lang);
    final selected = widget.props.response['selectedIndex'] as int?;
    final totalMs = _duration.inMilliseconds > 0 ? _duration.inMilliseconds : 1;
    final progress = (_position.inMilliseconds / totalMs).clamp(0.0, 1.0);
    final totalLabel =
        _duration.inMilliseconds > 0 ? _fmtDur(_duration) : '00:30';

    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Container(
          padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 10),
          decoration: BoxDecoration(
            color: isDark ? const Color(0xFF141923) : Colors.white,
            borderRadius: BorderRadius.circular(14),
            border: Border.all(
              color: isDark ? const Color(0xFF262F40) : const Color(0xFFCFD8E6),
            ),
          ),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Row(
                children: [
                  GestureDetector(
                    onTap: canPlay ? _togglePlay : null,
                    child: Container(
                      width: 40,
                      height: 40,
                      decoration: BoxDecoration(
                        color: canPlay
                            ? (isDark ? Colors.white : const Color(0xFF111827))
                            : const Color(0xFF334155),
                        shape: BoxShape.circle,
                      ),
                      child: Icon(
                        _isPlaying
                            ? Icons.pause_rounded
                            : Icons.play_arrow_rounded,
                        color: canPlay
                            ? (isDark ? const Color(0xFF0F172A) : Colors.white)
                            : Colors.white54,
                        size: 24,
                      ),
                    ),
                  ),
                  const SizedBox(width: 10),
                  Expanded(
                    child: Column(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        SliderTheme(
                          data: SliderTheme.of(context).copyWith(
                            trackHeight: 3.5,
                            thumbShape: const RoundSliderThumbShape(
                              enabledThumbRadius: 5.5,
                            ),
                            overlayShape: const RoundSliderOverlayShape(
                              overlayRadius: 11,
                            ),
                            activeTrackColor:
                                isDark ? Colors.white : const Color(0xFF111827),
                            inactiveTrackColor: isDark
                                ? const Color(0xFF2A3345)
                                : const Color(0xFFD5DDE8),
                            thumbColor:
                                isDark ? Colors.white : const Color(0xFF111827),
                          ),
                          child: Slider(
                            value: progress,
                            onChanged: _duration.inMilliseconds > 0
                                ? (v) async {
                                    final target = Duration(
                                      milliseconds:
                                          (v * _duration.inMilliseconds).round(),
                                    );
                                    await _player.seek(target);
                                  }
                                : null,
                          ),
                        ),
                        Padding(
                          padding: const EdgeInsets.symmetric(horizontal: 6),
                          child: Row(
                            mainAxisAlignment: MainAxisAlignment.spaceBetween,
                            children: [
                              Text(
                                _fmtDur(_position),
                                style: TextStyle(
                                  fontFamily: 'Roboto Mono',
                                  fontSize: 10.5,
                                  color: c.textMuted,
                                ),
                              ),
                              Text(
                                totalLabel,
                                style: TextStyle(
                                  fontFamily: 'Roboto Mono',
                                  fontSize: 10.5,
                                  color: c.textMuted,
                                ),
                              ),
                            ],
                          ),
                        ),
                      ],
                    ),
                  ),
                  const SizedBox(width: 8),
                  GestureDetector(
                    onTap: () async {
                      const speeds = [1.0, 1.25, 1.5, 0.75];
                      final next = speeds[(speeds.indexOf(_playbackRate) + 1) %
                          speeds.length];
                      setState(() => _playbackRate = next);
                      await _player.setPlaybackRate(next);
                    },
                    child: Container(
                      padding: const EdgeInsets.symmetric(
                          horizontal: 8, vertical: 5),
                      decoration: BoxDecoration(
                        color: isDark
                            ? const Color(0xFF1E2636)
                            : const Color(0xFFF1F5F9),
                        borderRadius: BorderRadius.circular(8),
                      ),
                      child: Text(
                        _playbackRate == 1.0 ? '1x' : '${_playbackRate}x',
                        style: TextStyle(
                          fontFamily: 'Roboto Mono',
                          fontSize: 11.5,
                          fontWeight: FontWeight.w700,
                          color: c.textPrimary,
                        ),
                      ),
                    ),
                  ),
                ],
              ),
              if (_audioError != null) ...[
                const SizedBox(height: 8),
                Text(
                  _audioError!,
                  style: TextStyle(fontSize: 12, color: c.warning),
                ),
              ],
            ],
          ),
        ),
        const SizedBox(height: 12),
        for (int i = 0; i < opts.length; i++)
          SelectableOptionTile(
            colors: c,
            badgeText: String.fromCharCode(65 + i),
            text: opts[i],
            selected: selected == i,
            isLocked: widget.props.isLocked,
            isCorrectHighlight: widget.props.isLocked
                ? (i == widget.props.question.correctOptionIndex)
                : null,
            onTap: () => widget.props.onResponseChanged({
              ...widget.props.response,
              'selectedIndex': i,
            }),
          ),
      ],
    );
  }
}

class _VideoComprehensionRenderer extends StatefulWidget {
  final QuizRendererProps props;
  const _VideoComprehensionRenderer({required this.props});

  @override
  State<_VideoComprehensionRenderer> createState() =>
      _VideoComprehensionRendererState();
}

class _VideoComprehensionRendererState
    extends State<_VideoComprehensionRenderer> {
  VideoPlayerController? _controller;
  bool _initialized = false;
  bool _muted = false;
  String? _videoError;

  @override
  void initState() {
    super.initState();
    _initVideo();
  }

  @override
  void didUpdateWidget(covariant _VideoComprehensionRenderer oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.props.question.videoUrl != widget.props.question.videoUrl) {
      _disposeController();
      _initVideo();
    }
  }

  Future<void> _initVideo() async {
    final url = widget.props.question.videoUrl?.trim() ?? '';
    if (url.isEmpty) return;

    VideoPlayerController? ctrl;
    if (url.startsWith('http://') || url.startsWith('https://')) {
      ctrl = VideoPlayerController.networkUrl(Uri.parse(url));
    } else if (url.startsWith('assets/')) {
      ctrl = VideoPlayerController.asset(url);
    } else {
      return;
    }

    _controller = ctrl;
    try {
      await ctrl.initialize();
      ctrl.addListener(_onVideoTick);
      if (mounted) {
        setState(() {
          _initialized = true;
          _videoError = null;
        });
      }
    } catch (e) {
      if (mounted) {
        setState(() {
          _initialized = false;
          _videoError = widget.props.tr(
            'Unable to load video.',
            'Tidak dapat memuatkan video.',
          );
        });
      }
    }
  }

  void _onVideoTick() {
    if (mounted) setState(() {});
  }

  void _disposeController() {
    _controller?.removeListener(_onVideoTick);
    _controller?.dispose();
    _controller = null;
    _initialized = false;
  }

  @override
  void dispose() {
    _disposeController();
    super.dispose();
  }

  void _togglePlay() {
    final ctrl = _controller;
    if (ctrl == null || !_initialized) return;
    if (ctrl.value.isPlaying) {
      ctrl.pause();
    } else {
      if (ctrl.value.position >= ctrl.value.duration &&
          ctrl.value.duration > Duration.zero) {
        ctrl.seekTo(Duration.zero);
      }
      ctrl.play();
    }
    setState(() {});
  }

  void _toggleMute() {
    final ctrl = _controller;
    if (ctrl == null || !_initialized) return;
    setState(() => _muted = !_muted);
    ctrl.setVolume(_muted ? 0.0 : 1.0);
  }

  String _fmtDur(Duration d) {
    final m = d.inMinutes.remainder(60);
    final s = d.inSeconds.remainder(60).toString().padLeft(2, '0');
    return '$m:$s';
  }

  @override
  Widget build(BuildContext context) {
    final c = widget.props.colors;
    final opts = widget.props.question.localizedOptions(widget.props.lang);
    final selected = widget.props.response['selectedIndex'] as int?;
    final ctrl = _controller;
    final isPlaying = ctrl?.value.isPlaying ?? false;
    final pos = ctrl?.value.position ?? Duration.zero;
    final dur = ctrl?.value.duration ?? Duration.zero;
    final totalMs = dur.inMilliseconds > 0 ? dur.inMilliseconds : 1;
    final progress = (pos.inMilliseconds / totalMs).clamp(0.0, 1.0);

    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Container(
          decoration: BoxDecoration(
            color: const Color(0xFF000000),
            borderRadius: BorderRadius.circular(12),
            border: Border.all(color: const Color(0xFF222936)),
          ),
          clipBehavior: Clip.antiAlias,
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              // Real 16:9 video viewport
              AspectRatio(
                aspectRatio: 16 / 9,
                child: GestureDetector(
                  behavior: HitTestBehavior.opaque,
                  onTap: _togglePlay,
                  child: Stack(
                    alignment: Alignment.center,
                    children: [
                      if (_initialized && ctrl != null)
                        FittedBox(
                          fit: BoxFit.cover,
                          clipBehavior: Clip.hardEdge,
                          child: SizedBox(
                            width: ctrl.value.size.width > 0
                                ? ctrl.value.size.width
                                : 640,
                            height: ctrl.value.size.height > 0
                                ? ctrl.value.size.height
                                : 360,
                            child: VideoPlayer(ctrl),
                          ),
                        )
                      else if (_videoError != null)
                        Padding(
                          padding: const EdgeInsets.all(16),
                          child: Text(
                            _videoError!,
                            textAlign: TextAlign.center,
                            style: const TextStyle(
                              fontSize: 12.5,
                              color: Color(0xFF94A3B8),
                            ),
                          ),
                        )
                      else if (ctrl != null)
                        const SizedBox(
                          width: 24,
                          height: 24,
                          child: CircularProgressIndicator(
                            strokeWidth: 2.2,
                            color: Colors.white70,
                          ),
                        )
                      else
                        const Icon(
                          Icons.videocam_off_outlined,
                          size: 28,
                          color: Color(0xFF64748B),
                        ),
                      // Center play button only shown when paused
                      if (_initialized && !isPlaying)
                        Container(
                          width: 48,
                          height: 48,
                          decoration: const BoxDecoration(
                            color: Color(0xCC111620),
                            shape: BoxShape.circle,
                          ),
                          child: const Icon(
                            Icons.play_arrow_rounded,
                            size: 30,
                            color: Colors.white,
                          ),
                        ),
                    ],
                  ),
                ),
              ),
              // Real slim YouTube-style control strip
              Container(
                padding: const EdgeInsets.fromLTRB(10, 4, 12, 8),
                color: const Color(0xFF0B0E14),
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    SliderTheme(
                      data: SliderTheme.of(context).copyWith(
                        trackHeight: 2.5,
                        thumbShape: const RoundSliderThumbShape(
                            enabledThumbRadius: 4.5),
                        overlayShape: const RoundSliderOverlayShape(
                            overlayRadius: 10),
                        activeTrackColor: Colors.white,
                        inactiveTrackColor: const Color(0xFF2E3543),
                        thumbColor: Colors.white,
                      ),
                      child: Slider(
                        value: progress,
                        onChanged: _initialized && dur.inMilliseconds > 0
                            ? (v) {
                                final target = Duration(
                                  milliseconds:
                                      (v * dur.inMilliseconds).round(),
                                );
                                ctrl?.seekTo(target);
                              }
                            : null,
                      ),
                    ),
                    Padding(
                      padding: const EdgeInsets.symmetric(horizontal: 6),
                      child: Row(
                        children: [
                          GestureDetector(
                            onTap: _togglePlay,
                            child: Icon(
                              isPlaying
                                  ? Icons.pause_rounded
                                  : Icons.play_arrow_rounded,
                              size: 19,
                              color: Colors.white,
                            ),
                          ),
                          const SizedBox(width: 8),
                          Text(
                            '${_fmtDur(pos)} / ${_fmtDur(dur)}',
                            style: const TextStyle(
                              fontFamily: 'Roboto Mono',
                              fontSize: 11,
                              color: Color(0xFFCCCCCC),
                            ),
                          ),
                          const Spacer(),
                          GestureDetector(
                            onTap: _toggleMute,
                            child: Icon(
                              _muted
                                  ? Icons.volume_off_rounded
                                  : Icons.volume_up_rounded,
                              size: 17,
                              color: const Color(0xFFCCCCCC),
                            ),
                          ),
                        ],
                      ),
                    ),
                  ],
                ),
              ),
            ],
          ),
        ),
        const SizedBox(height: 12),
        for (int i = 0; i < opts.length; i++)
          SelectableOptionTile(
            colors: c,
            badgeText: String.fromCharCode(65 + i),
            text: opts[i],
            selected: selected == i,
            isLocked: widget.props.isLocked,
            isCorrectHighlight: widget.props.isLocked
                ? (i == widget.props.question.correctOptionIndex)
                : null,
            onTap: () => widget.props.onResponseChanged({
              ...widget.props.response,
              'selectedIndex': i,
            }),
          ),
      ],
    );
  }
}

class _SpeechPronunciationRenderer extends StatefulWidget {
  final QuizRendererProps props;
  const _SpeechPronunciationRenderer({required this.props});

  @override
  State<_SpeechPronunciationRenderer> createState() =>
      _SpeechPronunciationRendererState();
}

class _SpeechPronunciationRendererState
    extends State<_SpeechPronunciationRenderer> {
  final SpeechToText _stt = SpeechToText();
  bool _sttInitialized = false;
  bool _listening = false;
  String _spokenText = '';
  double? _similarity;
  String? _sttError;

  @override
  void initState() {
    super.initState();
    _spokenText = widget.props.response['spokenText']?.toString() ?? '';
    final sim = widget.props.response['similarity'];
    if (sim is num) _similarity = sim.toDouble();
  }

  @override
  void dispose() {
    if (_listening) {
      _stt.stop();
    }
    super.dispose();
  }

  String get _targetPhrase {
    final raw =
        widget.props.question.interactionData?['targetPhrase']?.toString() ??
            widget.props.question.sampleAnswer;
    return raw.trim().isNotEmpty ? raw.trim() : 'Semiconductor';
  }

  static String _normSpeech(String s) => s
      .toLowerCase()
      .replaceAll(RegExp(r'[^\w\s]'), ' ')
      .replaceAll(RegExp(r'\s+'), ' ')
      .trim();

  static double _computeSimilarity(String spoken, String target) {
    final a = _normSpeech(spoken);
    final b = _normSpeech(target);
    if (a.isEmpty || b.isEmpty) return 0.0;
    if (a == b || a.contains(b)) return 1.0;

    var prev = List<int>.generate(b.length + 1, (j) => j);
    for (int i = 1; i <= a.length; i++) {
      final curr = List<int>.filled(b.length + 1, 0);
      curr[0] = i;
      for (int j = 1; j <= b.length; j++) {
        final cost = a[i - 1] == b[j - 1] ? 0 : 1;
        curr[j] = [
          curr[j - 1] + 1,
          prev[j] + 1,
          prev[j - 1] + cost,
        ].reduce(math.min);
      }
      prev = curr;
    }
    final maxLen = math.max(a.length, b.length);
    return (1.0 - (prev[b.length] / maxLen)).clamp(0.0, 1.0);
  }

  Future<void> _toggleListening() async {
    if (widget.props.isLocked) return;
    if (_listening) {
      await _stt.stop();
      if (mounted) setState(() => _listening = false);
      return;
    }

    setState(() => _sttError = null);

    if (!_sttInitialized) {
      try {
        _sttInitialized = await _stt.initialize(
          onStatus: (status) {
            if (!mounted) return;
            if (status == 'done' || status == 'notListening') {
              setState(() => _listening = false);
            }
          },
          onError: (err) {
            if (!mounted) return;
            setState(() {
              _listening = false;
              _sttError = widget.props.tr(
                'Speech error: ${err.errorMsg}',
                'Ralat pengecaman suara: ${err.errorMsg}',
              );
            });
          },
        );
      } catch (_) {
        _sttInitialized = false;
      }
    }

    if (!_sttInitialized) {
      if (mounted) {
        setState(() {
          _sttError = widget.props.tr(
            'Microphone or speech recognition is unavailable on this device/browser.',
            'Mikrofon atau pengecaman suara tidak tersedia pada peranti/pelayar ini.',
          );
        });
      }
      return;
    }

    final localeId = widget.props.question.interactionData?['locale']
            ?.toString() ??
        (widget.props.lang == 'ms' ? 'ms_MY' : 'en_US');

    setState(() => _listening = true);
    try {
      await _stt.listen(
        localeId: localeId,
        listenFor: const Duration(seconds: 12),
        pauseFor: const Duration(seconds: 3),
        listenOptions: SpeechListenOptions(partialResults: true),
        onResult: (res) {
          if (!mounted) return;
          final heard = res.recognizedWords.trim();
          final sim = _computeSimilarity(heard, _targetPhrase);
          setState(() {
            _spokenText = heard;
            _similarity = heard.isEmpty ? null : sim;
            if (res.finalResult) _listening = false;
          });
          if (heard.isNotEmpty) {
            widget.props.onResponseChanged({
              ...widget.props.response,
              'spokenText': heard,
              'similarity': sim,
              'practiced': true,
            });
          }
        },
      );
    } catch (e) {
      if (mounted) {
        setState(() {
          _listening = false;
          _sttError = widget.props.tr(
            'Could not start microphone: $e',
            'Tidak dapat mulakan mikrofon: $e',
          );
        });
      }
    }
  }

  @override
  Widget build(BuildContext context) {
    final c = widget.props.colors;
    final isDark = c.isDark;
    final targetPhrase = _targetPhrase;
    final phonetic =
        widget.props.question.interactionData?['phonetic']?.toString() ?? '';
    final passed = (_similarity ?? 0) >= 0.72;
    final pct = _similarity != null ? (_similarity! * 100).round() : null;

    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 18),
      decoration: BoxDecoration(
        color: isDark ? const Color(0xFF141923) : Colors.white,
        borderRadius: BorderRadius.circular(14),
        border: Border.all(
          color: _listening
              ? const Color(0xFFE24B3C)
              : (passed
                  ? const Color(0xFF27B86A)
                  : (isDark
                      ? const Color(0xFF262F40)
                      : const Color(0xFFCFD8E6))),
          width: _listening || passed ? 1.5 : 1.1,
        ),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.center,
        children: [
          FormattedStudyText(
            text: targetPhrase,
            colors: c,
            baseStyle: TextStyle(
              fontSize: 20,
              fontWeight: FontWeight.w700,
              height: 1.35,
              color: c.textPrimary,
            ),
          ),
          if (phonetic.isNotEmpty) ...[
            const SizedBox(height: 6),
            Text(
              phonetic,
              style: TextStyle(
                fontFamily: 'Roboto Mono',
                fontSize: 12.5,
                color: c.textMuted,
              ),
            ),
          ],
          const SizedBox(height: 18),
          GestureDetector(
            onTap: widget.props.isLocked ? null : _toggleListening,
            child: Container(
              width: 60,
              height: 60,
              decoration: BoxDecoration(
                color: _listening
                    ? const Color(0xFFE24B3C)
                    : (passed
                        ? const Color(0xFF1A9D58)
                        : const Color(0xFF2563EB)),
                shape: BoxShape.circle,
              ),
              child: Icon(
                _listening
                    ? Icons.stop_rounded
                    : (passed ? Icons.check_rounded : Icons.mic_rounded),
                color: Colors.white,
                size: 28,
              ),
            ),
          ),
          const SizedBox(height: 10),
          Text(
            _listening
                ? widget.props.tr(
                    'Listening... speak now',
                    'Mendengar... sebut sekarang',
                  )
                : (_spokenText.isNotEmpty
                    ? widget.props.tr(
                        'Tap microphone to try again',
                        'Ketik mikrofon untuk cuba lagi',
                      )
                    : widget.props.tr(
                        'Tap microphone to speak',
                        'Ketik mikrofon untuk menyebut',
                      )),
            style: TextStyle(
              fontSize: 12.5,
              fontWeight: FontWeight.w500,
              color: _listening ? const Color(0xFFE24B3C) : c.textMuted,
            ),
          ),
          if (_spokenText.isNotEmpty) ...[
            const SizedBox(height: 12),
            Container(
              width: double.infinity,
              padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 10),
              decoration: BoxDecoration(
                color: isDark
                    ? const Color(0xFF0E131B)
                    : const Color(0xFFF1F5F9),
                borderRadius: BorderRadius.circular(10),
              ),
              child: Row(
                children: [
                  Expanded(
                    child: Text(
                      '"$_spokenText"',
                      style: TextStyle(
                        fontSize: 13.5,
                        fontWeight: FontWeight.w600,
                        color: c.textPrimary,
                      ),
                    ),
                  ),
                  if (pct != null) ...[
                    const SizedBox(width: 8),
                    Text(
                      '$pct%',
                      style: TextStyle(
                        fontFamily: 'Roboto Mono',
                        fontSize: 12.5,
                        fontWeight: FontWeight.w700,
                        color: passed
                            ? const Color(0xFF27B86A)
                            : const Color(0xFFF59E0B),
                      ),
                    ),
                  ],
                ],
              ),
            ),
          ],
          if (_sttError != null) ...[
            const SizedBox(height: 10),
            Text(
              _sttError!,
              textAlign: TextAlign.center,
              style: TextStyle(fontSize: 12, color: c.warning),
            ),
          ],
        ],
      ),
    );
  }
}

class _TranscriptionRenderer extends StatelessWidget {
  final QuizRendererProps props;
  const _TranscriptionRenderer({required this.props});

  @override
  Widget build(BuildContext context) {
    final c = props.colors;
    final isDark = c.isDark;
    final text = props.response['text']?.toString() ?? '';

    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        _AudioListeningRenderer(props: props),
        const SizedBox(height: 12),
        Container(
          decoration: BoxDecoration(
            color: isDark ? const Color(0xFF141923) : Colors.white,
            borderRadius: BorderRadius.circular(12),
            border: Border.all(
              color: isDark ? const Color(0xFF262F40) : const Color(0xFFCFD8E6),
              width: 1.1,
            ),
          ),
          child: TextFormField(
            key: ValueKey('trans_${props.question.id}'),
            initialValue: text,
            enabled: !props.isLocked,
            minLines: 3,
            maxLines: 5,
            onChanged: (v) => props.onResponseChanged({
              ...props.response,
              'text': v,
            }),
            style: TextStyle(fontSize: 15, color: c.textPrimary, height: 1.45),
            decoration: InputDecoration(
              hintText: props.tr(
                'Type what you hear...',
                'Taip apa yang anda dengar...',
              ),
              hintStyle: TextStyle(fontSize: 14.5, color: c.textMuted),
              border: InputBorder.none,
              contentPadding: const EdgeInsets.symmetric(
                horizontal: 14,
                vertical: 13,
              ),
            ),
          ),
        ),
      ],
    );
  }
}

class _VideoTimestampRenderer extends StatefulWidget {
  final QuizRendererProps props;
  const _VideoTimestampRenderer({required this.props});

  @override
  State<_VideoTimestampRenderer> createState() =>
      _VideoTimestampRendererState();
}

class _VideoTimestampRendererState extends State<_VideoTimestampRenderer> {
  double _seconds = 15;

  String _fmtSec(double s) {
    final total = s.round().clamp(0, 3599);
    final m = (total ~/ 60).toString().padLeft(2, '0');
    final sec = (total % 60).toString().padLeft(2, '0');
    return '$m:$sec';
  }

  void _step(int delta) {
    setState(() {
      _seconds = (_seconds + delta).clamp(0, 59);
    });
  }

  @override
  Widget build(BuildContext context) {
    final c = widget.props.colors;
    final opts = widget.props.question.localizedOptions(widget.props.lang);
    final selected = widget.props.response['selectedIndex'] as int?;

    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Container(
          decoration: BoxDecoration(
            color: const Color(0xFF0A0E15),
            borderRadius: BorderRadius.circular(14),
            border: Border.all(color: const Color(0xFF242D3D)),
          ),
          clipBehavior: Clip.antiAlias,
          child: Column(
            children: [
              // Compact video stage showing live scrubbed timecode
              SizedBox(
                height: 92,
                child: Center(
                  child: Container(
                    padding:
                        const EdgeInsets.symmetric(horizontal: 14, vertical: 7),
                    decoration: BoxDecoration(
                      color: const Color(0xFF141B29),
                      borderRadius: BorderRadius.circular(10),
                      border: Border.all(color: const Color(0xFF2E3A52)),
                    ),
                    child: Row(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        const Icon(Icons.schedule_rounded,
                            size: 16, color: Color(0xFF3898EC)),
                        const SizedBox(width: 7),
                        Text(
                          _fmtSec(_seconds),
                          style: const TextStyle(
                            fontFamily: 'Roboto Mono',
                            fontSize: 18,
                            fontWeight: FontWeight.w700,
                            color: Colors.white,
                          ),
                        ),
                      ],
                    ),
                  ),
                ),
              ),
              // Scrubber bar + fine-tune controls
              Container(
                padding: const EdgeInsets.fromLTRB(12, 8, 12, 10),
                color: const Color(0xFF121824),
                child: Column(
                  children: [
                    SliderTheme(
                      data: SliderTheme.of(context).copyWith(
                        trackHeight: 4,
                        thumbShape: const RoundSliderThumbShape(
                            enabledThumbRadius: 6.5),
                        overlayShape:
                            const RoundSliderOverlayShape(overlayRadius: 13),
                        activeTrackColor: const Color(0xFF3898EC),
                        inactiveTrackColor: const Color(0xFF263042),
                        thumbColor: Colors.white,
                      ),
                      child: Slider(
                        value: _seconds,
                        min: 0,
                        max: 59,
                        onChanged: (v) => setState(() => _seconds = v),
                      ),
                    ),
                    const SizedBox(height: 2),
                    Row(
                      children: [
                        _MiniStepPill(label: '-5s', onTap: () => _step(-5)),
                        const SizedBox(width: 6),
                        _MiniStepPill(label: '+5s', onTap: () => _step(5)),
                        const Spacer(),
                        Text(
                          widget.props.tr(
                              'Scrub to locate moment', 'Seret untuk cari masa'),
                          style: const TextStyle(
                            fontSize: 11,
                            color: Color(0xFF94A3B8),
                          ),
                        ),
                      ],
                    ),
                  ],
                ),
              ),
            ],
          ),
        ),
        const SizedBox(height: 12),
        for (int i = 0; i < opts.length; i++)
          SelectableOptionTile(
            colors: c,
            badgeText: String.fromCharCode(65 + i),
            text: opts[i],
            selected: selected == i,
            isLocked: widget.props.isLocked,
            isCorrectHighlight: widget.props.isLocked
                ? (i == widget.props.question.correctOptionIndex)
                : null,
            onTap: () => widget.props.onResponseChanged({
              ...widget.props.response,
              'selectedIndex': i,
            }),
          ),
      ],
    );
  }
}

class _MiniStepPill extends StatelessWidget {
  final String label;
  final VoidCallback onTap;
  const _MiniStepPill({required this.label, required this.onTap});

  @override
  Widget build(BuildContext context) {
    return GestureDetector(
      onTap: onTap,
      child: Container(
        padding: const EdgeInsets.symmetric(horizontal: 9, vertical: 4),
        decoration: BoxDecoration(
          color: const Color(0xFF1D2636),
          borderRadius: BorderRadius.circular(6),
          border: Border.all(color: const Color(0xFF2E3A50)),
        ),
        child: Text(
          label,
          style: const TextStyle(
            fontFamily: 'Roboto Mono',
            fontSize: 11,
            fontWeight: FontWeight.w700,
            color: Color(0xFFCBD5E1),
          ),
        ),
      ),
    );
  }
}
