import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'package:flutter/cupertino.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:audioplayers/audioplayers.dart';
import 'package:file_picker/file_picker.dart';
import 'package:provider/provider.dart';
import '../models/cloud_file.dart';
import '../models/lyric_model.dart';
import '../services/ai_enhanced_lrc_service.dart';
import '../services/cloud_state.dart';
import '../services/lyrics_service.dart';
import '../services/bytex_audio_playback_service.dart';
import '../services/lyrics_style_service.dart';
import '../services/lyric_fx_service.dart';
import '../services/music_catalog_sync_service.dart';
import '../services/song_profile_service.dart';
import '../theme/app_theme.dart';
import 'liquid_glass.dart';
import 'lyric_fx_studio_dialog.dart';

/// Modal dialog for song lyrics management, automatic synchronization, file import, and manual timing adjustment
class LyricsSettingsDialog extends StatefulWidget {
  final CloudFile file;
  final Duration songDuration;
  final AudioPlayer? audioPlayer;
  final VoidCallback? onLyricsChanged;

  const LyricsSettingsDialog({
    super.key,
    required this.file,
    this.songDuration = Duration.zero,
    this.audioPlayer,
    this.onLyricsChanged,
  });

  static Future<void> show(
    BuildContext context, {
    required CloudFile file,
    Duration songDuration = Duration.zero,
    AudioPlayer? audioPlayer,
    VoidCallback? onLyricsChanged,
  }) {
    return Navigator.of(context).push(
      CupertinoPageRoute(
        builder: (_) => Scaffold(
          backgroundColor: Colors.black,
          body: LyricsSettingsDialog(
            file: file,
            songDuration: songDuration,
            audioPlayer: audioPlayer,
            onLyricsChanged: onLyricsChanged,
          ),
        ),
      ),
    );
  }

  @override
  State<LyricsSettingsDialog> createState() => _LyricsSettingsDialogState();
}

class _LyricsSettingsDialogState extends State<LyricsSettingsDialog> {
  final TextEditingController _standardLrcCtrl = TextEditingController();
  final TextEditingController _enhancedLrcCtrl = TextEditingController();
  TextEditingController get _textCtrl => _standardLrcCtrl;

  final LyricsService _lyricsService = LyricsService();

  int _selectedTab = 0; // 0: Editor / Paste, 1: Manual Timeline Synchronizer
  int _syncMode = 0; // 0: Line Sync, 1: Word-by-Word Sync
  bool _isLoading = true;
  bool _isSyncingAuto = false;
  bool _isGeneratingAiLrc = false;
  String _aiLanguage = 'auto';
  bool _useVocalEq = false;
  bool _useOnlineLyricsMatch = true;
  bool _alignPastedLyrics = true;
  double _aiProgress = 0.0;
  String _syncStatusMessage = '';
  SongLyrics? _loadedLyrics;

  // File import state
  String? _importedFileName;

  // Manual editor state
  List<LyricLine> _manualLines = [];
  Duration _currentAudioPosition = Duration.zero;
  bool _isPlaying = false;

  // Word-level sync state
  int _wordLineIndex = 0;
  int _selectedWordIndex = 0;

  StreamSubscription? _servicePosSub;
  StreamSubscription? _serviceStateSub;
  StreamSubscription? _serviceTrackSub;
  StreamSubscription? _audioPlayerPosSub;
  StreamSubscription? _audioPlayerStateSub;

  @override
  void initState() {
    super.initState();
    _loadExistingLyrics();

    // Listen to background playback service position & state
    if (widget.file.id == BytexAudioPlaybackService.instance.currentTrack?.id) {
      _currentAudioPosition = BytexAudioPlaybackService.instance.position;
      _isPlaying = BytexAudioPlaybackService.instance.isPlaying;
    }

    _servicePosSub =
        BytexAudioPlaybackService.instance.onPositionChanged.listen((pos) {
      if (mounted &&
          widget.file.id ==
              BytexAudioPlaybackService.instance.currentTrack?.id) {
        setState(() => _currentAudioPosition = pos);
      }
    });

    _serviceStateSub = BytexAudioPlaybackService.instance.onPlayerStateChanged
        .listen((playing) {
      if (mounted) {
        setState(() => _isPlaying = playing);
      }
    });

    _serviceTrackSub =
        BytexAudioPlaybackService.instance.onTrackChanged.listen((track) {
      if (mounted && track != null && track.id == widget.file.id) {
        setState(() {
          _isPlaying = BytexAudioPlaybackService.instance.isPlaying;
          _currentAudioPosition = BytexAudioPlaybackService.instance.position;
        });
      }
    });

    // Also listen to audio player position if explicitly provided
    _audioPlayerPosSub = widget.audioPlayer?.onPositionChanged.listen((pos) {
      if (mounted) {
        setState(() => _currentAudioPosition = pos);
      }
    });

    _audioPlayerStateSub =
        widget.audioPlayer?.onPlayerStateChanged.listen((state) {
      if (mounted) {
        setState(() => _isPlaying = state == PlayerState.playing);
      }
    });
  }

  @override
  void dispose() {
    _servicePosSub?.cancel();
    _serviceStateSub?.cancel();
    _serviceTrackSub?.cancel();
    _audioPlayerPosSub?.cancel();
    _audioPlayerStateSub?.cancel();
    _standardLrcCtrl.dispose();
    _enhancedLrcCtrl.dispose();
    super.dispose();
  }

  Future<void> _loadExistingLyrics() async {
    setState(() => _isLoading = true);
    final lyrics = await _lyricsService.getLyrics(widget.file);
    if (mounted) {
      setState(() {
        _loadedLyrics = lyrics;
        if (lyrics != null) {
          _standardLrcCtrl.text = lyrics.standardLrc;
          _enhancedLrcCtrl.text = lyrics.enhancedLrc ?? '';
          _manualLines = List.from(lyrics.lines);
          if (lyrics.hasWordLevelLyrics) {
            _syncStatusMessage =
                'Standard LRC with enhanced word timings is active.';
          } else if (lyrics.isSynced) {
            _syncStatusMessage =
                'Standard LRC active (${lyrics.lines.length} synced lines).';
          } else {
            _syncStatusMessage = 'Plain text lyrics are ready to sync.';
          }
        }
        _isLoading = false;
      });
    }
  }

  bool get _hasLrcFormat {
    final text = _textCtrl.text;
    return RegExp(r'\[\d{1,2}:\d{2}').hasMatch(text);
  }

  Future<void> _handlePaste() async {
    final data = await Clipboard.getData(Clipboard.kTextPlain);
    if (data?.text != null && data!.text!.isNotEmpty) {
      setState(() {
        _textCtrl.text = data.text!;
      });
      _onTextChanged();
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(
            backgroundColor: Color(0xFFA855F7),
            content: Text('Lyrics pasted from clipboard.'),
            duration: Duration(seconds: 2),
          ),
        );
      }
    }
  }

  Future<void> _handleImportFile() async {
    try {
      final result = await FilePicker.platform.pickFiles(
        type: FileType.custom,
        allowedExtensions: ['lrc', 'txt', 'srt', 'vtt', 'ass', 'yaml', 'yml'],
      );

      if (result == null || result.files.isEmpty) {
        return; // User cancelled import gracefully
      }

      final picked = result.files.single;
      final filename = picked.name;
      final ext = (picked.extension ?? filename.split('.').last).toLowerCase();

      String content = '';
      if (picked.bytes != null) {
        content = utf8.decode(picked.bytes!, allowMalformed: true);
      } else if (picked.path != null) {
        final rawBytes = await File(picked.path!).readAsBytes();
        content = utf8.decode(rawBytes, allowMalformed: true);
      }

      if (content.trim().isEmpty) {
        if (mounted) {
          ScaffoldMessenger.of(context).showSnackBar(
            const SnackBar(
              backgroundColor: Color(0xFFEF4444),
              content: Text(
                  'The selected lyrics file is empty. Choose a file that contains lyrics.'),
            ),
          );
        }
        return;
      }

      SongLyrics parsed;
      String statusMessage = '';

      if (ext == 'lrc') {
        parsed = SongLyrics.parse(content, fileId: widget.file.id);
        if (parsed.hasWordLevelLyrics) {
          statusMessage =
              'Enhanced LRC: ${parsed.lines.length} lines with word timings';
        } else if (parsed.isSynced) {
          statusMessage =
              'Standard LRC: ${parsed.lines.length} synced lines';
        } else {
          statusMessage = 'LRC timestamps are invalid or incomplete';
        }
      } else if (ext == 'ass') {
        parsed = SongLyrics.parseAss(content, fileId: widget.file.id);
        statusMessage =
            'ASS Karaoke/Subtitles: processed ${parsed.lines.length} timed lines';
      } else if (ext == 'yaml' || ext == 'yml') {
        final doc = await LyricFxService().importFromYaml(widget.file, content);
        parsed = SongLyrics.parse(doc.standardLrc,
            fileId: widget.file.id, enhancedContent: doc.enhancedLrc);
        statusMessage =
            'Unified FX & Lyrics YAML: ${parsed.lines.length} lines and ${doc.keyframes.length} keyframes';
      } else if (ext == 'srt') {
        parsed = SongLyrics.parseSrt(content, fileId: widget.file.id);
        statusMessage =
            'SRT subtitles: processed ${parsed.lines.length} timed lines';
      } else if (ext == 'vtt') {
        parsed = SongLyrics.parseVtt(content, fileId: widget.file.id);
        statusMessage =
            'VTT subtitles: processed ${parsed.lines.length} timed lines';
      } else if (ext == 'txt') {
        final rawLines = content
            .trim()
            .split(RegExp(r'\r?\n'))
            .map((l) => l.trim())
            .where((l) => l.isNotEmpty)
            .map(
                (l) => LyricLine(timestamp: Duration.zero, text: l, rawLine: l))
            .toList();

        parsed = SongLyrics(
          fileId: widget.file.id,
          rawContent: content.trim(),
          isSynced: false,
          lines: rawLines,
        );
        statusMessage =
            'Plain text: ${rawLines.length} lines (ready for auto-sync or manual timing)';
      } else {
        if (mounted) {
          ScaffoldMessenger.of(context).showSnackBar(
            SnackBar(
              backgroundColor: const Color(0xFFEF4444),
              content: Text(
                  'File format .$ext is not supported. Choose an .lrc, .txt, .srt, .vtt, .ass, or .yaml file.'),
            ),
          );
        }
        return;
      }

      if (mounted) {
        await _showImportPreviewDialog(
          filename: filename,
          format: ext,
          status: statusMessage,
          parsed: parsed,
          rawContent: content,
        );
      }
    } catch (e) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(
            backgroundColor: const Color(0xFFEF4444),
            content: Text('Error reading file: $e'),
          ),
        );
      }
    }
  }

  Future<void> _showImportPreviewDialog({
    required String filename,
    required String format,
    required String status,
    required SongLyrics parsed,
    required String rawContent,
  }) async {
    final bool hasExisting = _textCtrl.text.trim().isNotEmpty;
    final confirmed = await showCupertinoDialog<bool>(
      context: context,
      builder: (ctx) => CupertinoAlertDialog(
        title: Text(
            hasExisting ? 'Replace existing lyrics?' : 'Import lyrics file'),
        content: Column(
          children: [
            const SizedBox(height: 8),
            Text(
              hasExisting
                  ? '"$filename" (.${format.toUpperCase()}) will replace the lyrics currently in the editor.'
                  : 'Confirm to import the file "$filename" (.${format.toUpperCase()}).',
              style: const TextStyle(fontSize: 13),
            ),
            const SizedBox(height: 10),
            Container(
              padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 4),
              decoration: BoxDecoration(
                color: const Color(0xFF0A6CFF).withValues(alpha: 0.16),
                borderRadius: BorderRadius.circular(6),
              ),
              child: Text(
                status,
                textAlign: TextAlign.center,
                style: const TextStyle(
                    color: Color(0xFF60A5FA),
                    fontSize: 11,
                    fontWeight: FontWeight.w600),
              ),
            ),
            const SizedBox(height: 12),
            Container(
              height: 120,
              padding: const EdgeInsets.all(8),
              decoration: BoxDecoration(
                color: Colors.black.withValues(alpha: 0.25),
                borderRadius: BorderRadius.circular(8),
              ),
              child: SingleChildScrollView(
                child: Text(
                  parsed.lines.isNotEmpty
                      ? parsed.lines.take(8).map((l) => l.text).join('\n') +
                          (parsed.lines.length > 8 ? '\n...' : '')
                      : rawContent.split('\n').take(8).join('\n'),
                  style: const TextStyle(fontSize: 11, color: Colors.white70),
                ),
              ),
            ),
          ],
        ),
        actions: [
          CupertinoDialogAction(
            isDestructiveAction: true,
            onPressed: () => Navigator.pop(ctx, false),
            child: const Text('Cancel'),
          ),
          CupertinoDialogAction(
            isDefaultAction: true,
            onPressed: () => Navigator.pop(ctx, true),
            child: Text(hasExisting ? 'Replace' : 'Use'),
          ),
        ],
      ),
    );

    if (confirmed == true && mounted) {
      setState(() {
        _importedFileName = filename;
        _syncStatusMessage = status;
        _textCtrl.text =
            parsed.isSynced ? parsed.standardLrc : rawContent.trim();
        _manualLines = List.from(parsed.lines);
        _loadedLyrics = parsed;
      });

      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          backgroundColor: const Color(0xFF005CE6),
          content: Text('Loaded "$filename" into the editor.'),
          duration: const Duration(seconds: 2),
        ),
      );
    }
  }

  void _onTextChanged() {
    final text = _textCtrl.text.trim();
    if (text.isNotEmpty) {
      final parsed = SongLyrics.parse(text, fileId: widget.file.id);
      setState(() {
        _manualLines = List.from(parsed.lines);
        _syncStatusMessage = parsed.hasWordLevelLyrics
            ? 'Enhanced LRC detected (${parsed.lines.length} lines with word timings)'
            : parsed.isSynced
                ? 'LRC format detected (${parsed.lines.length} timed lines)'
                : 'Plain text detected (ready for auto-sync)';
      });
    }
  }

  Future<void> _handleSave() async {
    final stdText = _standardLrcCtrl.text.trim();
    final enhText = _enhancedLrcCtrl.text.trim();

    if (stdText.isEmpty && enhText.isEmpty && _manualLines.isEmpty) {
      await _handleRemove();
      return;
    }

    final hasWords = _manualLines.any((l) => l.hasWordTimestamps);

    String standardContent;
    String? enhancedContent;

    if (_selectedTab == 1) {
      // In Manual Editor (Tab 1), _manualLines is authoritative
      standardContent = SongLyrics.serializeLinesToStandardLrc(_manualLines);
      enhancedContent = hasWords
          ? SongLyrics.serializeLinesToLrc(_manualLines)
          : (enhText.isNotEmpty ? enhText : _loadedLyrics?.enhancedLrc);
    } else {
      // In Text Editor (Tab 0), text fields are authoritative
      standardContent = stdText.isNotEmpty
          ? stdText
          : SongLyrics.serializeLinesToStandardLrc(_manualLines);
      enhancedContent = enhText.isNotEmpty
          ? enhText
          : (hasWords
              ? SongLyrics.serializeLinesToLrc(_manualLines)
              : _loadedLyrics?.enhancedLrc);
    }

    final lyricsToSave = SongLyrics.parse(
      standardContent,
      fileId: widget.file.id,
      enhancedContent: enhancedContent,
    );

    await _lyricsService.saveLyrics(widget.file, lyricsToSave);
    BytexAudioPlaybackService.instance.refreshLyrics();

    setState(() {
      _loadedLyrics = lyricsToSave;
      _standardLrcCtrl.text = lyricsToSave.standardLrc;
      _enhancedLrcCtrl.text = lyricsToSave.enhancedLrc ?? '';
      _manualLines = List.from(lyricsToSave.lines);
    });

    widget.onLyricsChanged?.call();

    if (mounted) {
      try {
        final state = Provider.of<CloudState>(context, listen: false);
        if (state.isConnected &&
            state.hfToken.isNotEmpty &&
            state.repoId.isNotEmpty) {
          MusicCatalogSyncService()
              .syncUp(repoId: state.repoId, token: state.hfToken);
          if (widget.file.isBtxmPackage) {
            final prof = await SongProfileService()
                .getProfile(widget.file.id, fallbackFile: widget.file);
            // Re-pack .btxm in background so updated lyrics live inside the 1 file
            BtxmPackageService.instance.packAndUploadTrack(
              sourceFile: widget.file,
              profile: prof,
              lyrics: lyricsToSave,
              cloudState: state,
            );
          }
        }
      } catch (_) {}

      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(
          backgroundColor: Color(0xFF10B981),
          content: Text('Lyrics and word timings saved and synced.'),
          duration: Duration(seconds: 2),
        ),
      );
      Navigator.pop(context);
    }
  }

  Future<void> _handleRemove() async {
    await _lyricsService.removeLyrics(widget.file);
    BytexAudioPlaybackService.instance.refreshLyrics();
    setState(() {
      _textCtrl.clear();
      _loadedLyrics = null;
      _manualLines.clear();
      _syncStatusMessage = '';
      _importedFileName = null;
    });

    widget.onLyricsChanged?.call();

    if (mounted) {
      try {
        final state = Provider.of<CloudState>(context, listen: false);
        if (state.isConnected &&
            state.hfToken.isNotEmpty &&
            state.repoId.isNotEmpty) {
          MusicCatalogSyncService()
              .syncUp(repoId: state.repoId, token: state.hfToken);
          if (widget.file.isBtxmPackage) {
            final prof = await SongProfileService()
                .getProfile(widget.file.id, fallbackFile: widget.file);
            // Re-pack .btxm in background so updated lyrics live inside the 1 file
            BtxmPackageService.instance.packAndUploadTrack(
              sourceFile: widget.file,
              profile: prof,
              lyrics: null,
              cloudState: state,
            );
          }
        }
      } catch (_) {}

      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(
          backgroundColor: Color(0xFFEF4444),
          content: Text('Lyrics deleted.'),
          duration: Duration(seconds: 2),
        ),
      );
      Navigator.pop(context);
    }
  }

  Future<void> _handleGenerateAiEnhancedLrc() async {
    setState(() {
      _isGeneratingAiLrc = true;
      _aiProgress = 0.04;
      _syncStatusMessage = _useOnlineLyricsMatch
          ? 'Mencari lirik & menganalisis audio...'
          : 'Analyzing audio with Cloudflare Workers AI...';
    });

    final cloudState = Provider.of<CloudState>(context, listen: false);
    final rawText = _textCtrl.text.trim();
    final hasPlainLyrics = rawText.isNotEmpty &&
        !RegExp(r'\[\d{1,2}:\d{2}(?:\.\d{1,3})?\]').hasMatch(rawText);
    final res = await AiEnhancedLrcService.instance.generateAndSave(
      file: widget.file,
      languageHint: _aiLanguage,
      useVocalEq: _useVocalEq,
      useOnlineLookup: _useOnlineLyricsMatch,
      alignReferenceLyrics: hasPlainLyrics && _alignPastedLyrics,
      promptHint: hasPlainLyrics ? rawText : null,
      hfToken: cloudState.hfToken,
      onProgress: (status, progress) {
        if (!mounted) return;
        setState(() {
          _syncStatusMessage = status;
          _aiProgress = progress;
        });
      },
    );

    if (!mounted) return;
    if (res.success && res.savedLyrics != null) {
      BytexAudioPlaybackService.instance.refreshLyrics();
      if (cloudState.isConnected &&
          cloudState.repoId.isNotEmpty &&
          cloudState.hfToken.isNotEmpty) {
        MusicCatalogSyncService().syncUp(
          repoId: cloudState.repoId,
          token: cloudState.hfToken,
        );
        if (widget.file.isBtxmPackage) {
          try {
            final prof = await SongProfileService()
                .getProfile(widget.file.id, fallbackFile: widget.file);
            BtxmPackageService.instance.packAndUploadTrack(
              sourceFile: widget.file,
              profile: prof,
              lyrics: res.savedLyrics,
              cloudState: cloudState,
            );
          } catch (_) {}
        }
      }
      if (!mounted) return;
      setState(() {
        _isGeneratingAiLrc = false;
        _aiProgress = 1.0;
        _standardLrcCtrl.text = res.standardLrc ?? res.savedLyrics!.standardLrc;
        _enhancedLrcCtrl.text = res.enhancedLrc ?? (res.savedLyrics!.enhancedLrc ?? '');
        _loadedLyrics = res.savedLyrics;
        _manualLines = List.from(res.savedLyrics!.lines);
        _syncStatusMessage =
            'AI Enhanced LRC siap: ${res.lineCount} baris, ${res.wordCount} kata (${res.language ?? _aiLanguage}).';
      });
      widget.onLyricsChanged?.call();
      HapticFeedback.mediumImpact();
    } else {
      setState(() {
        _isGeneratingAiLrc = false;
        _aiProgress = 0.0;
        _syncStatusMessage = res.error ?? 'Failed to generate AI Enhanced LRC.';
      });
    }
  }

  Future<void> _handleAutoSync() async {
    final text = _textCtrl.text.trim();
    if (text.isEmpty) return;

    setState(() {
      _isSyncingAuto = true;
      _syncStatusMessage =
          'Syncing lyrics… analyzing tempo and line structure';
    });

    await Future.delayed(const Duration(milliseconds: 650));

    final aligned = await _lyricsService.autoAlignPlainLyrics(
      file: widget.file,
      plainText: text,
      songDuration: widget.songDuration,
    );

    if (mounted) {
      setState(() {
        _isSyncingAuto = false;
        _textCtrl.text = aligned.standardLrc;
        _loadedLyrics = aligned;
        _manualLines = List.from(aligned.lines);
        _syncStatusMessage =
            'Lyrics synchronized. Use Manual mode to fine-tune word timings if needed.';
        _selectedTab = 1; // Open manual review
      });

      widget.onLyricsChanged?.call();

      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(
          backgroundColor: Color(0xFF005CE6),
          content: Text('Lyrics synced automatically.'),
        ),
      );
    }
  }

  // --- LINE LEVEL TIMELINE METHODS ---
  void _stampCurrentTimeToLine(int index) {
    if (index >= 0 && index < _manualLines.length) {
      setState(() {
        _manualLines[index] =
            _manualLines[index].copyWith(timestamp: _currentAudioPosition);
        _standardLrcCtrl.text =
            SongLyrics.serializeLinesToStandardLrc(_manualLines);
      });
    }
  }

  void _shiftAllTimestamps(Duration offset) {
    setState(() {
      _manualLines = _manualLines.map((l) {
        final newMs = (l.timestamp.inMilliseconds + offset.inMilliseconds)
            .clamp(0, 3600000);
        return l.copyWith(timestamp: Duration(milliseconds: newMs));
      }).toList();
      _textCtrl.text = SongLyrics.serializeLinesToStandardLrc(_manualLines);
    });
  }

  // --- WORD LEVEL TIMELINE METHODS ---
  void _ensureWordsForLine(int lineIndex) {
    if (lineIndex < 0 || lineIndex >= _manualLines.length) return;
    final line = _manualLines[lineIndex];
    if (line.words.isEmpty && line.text.trim().isNotEmpty) {
      final rawTokens = line.text
          .trim()
          .split(RegExp(r'\s+'))
          .where((t) => t.isNotEmpty)
          .toList();
      final words = List.generate(rawTokens.length, (i) {
        return LyricWord(
          text: rawTokens[i],
          timestamp: line.timestamp,
          wordIndex: i,
          isRecorded: false,
        );
      });
      _manualLines[lineIndex] = line.copyWith(words: words);
    }
  }

  void _stampSelectedWord() {
    if (_wordLineIndex < 0 || _wordLineIndex >= _manualLines.length) return;
    _ensureWordsForLine(_wordLineIndex);
    final line = _manualLines[_wordLineIndex];
    if (line.words.isEmpty) return;

    final wordIdx = _selectedWordIndex.clamp(0, line.words.length - 1);
    final updatedWords = List<LyricWord>.from(line.words);
    updatedWords[wordIdx] = updatedWords[wordIdx].copyWith(
      timestamp: _currentAudioPosition,
      isRecorded: true,
    );

    HapticFeedback.lightImpact();

    setState(() {
      _manualLines[_wordLineIndex] = line.copyWith(words: updatedWords);
      // Advance to next word
      if (wordIdx + 1 < updatedWords.length) {
        _selectedWordIndex = wordIdx + 1;
      } else {
        // End of line reached: move to next line if available
        if (_wordLineIndex + 1 < _manualLines.length) {
          _wordLineIndex++;
          _selectedWordIndex = 0;
          _ensureWordsForLine(_wordLineIndex);
        }
      }
      _textCtrl.text = SongLyrics.serializeLinesToStandardLrc(_manualLines);
    });
  }

  void _adjustWordTimestamp(Duration offset) {
    if (_wordLineIndex < 0 || _wordLineIndex >= _manualLines.length) return;
    _ensureWordsForLine(_wordLineIndex);
    final line = _manualLines[_wordLineIndex];
    if (line.words.isEmpty) return;

    final wordIdx = _selectedWordIndex.clamp(0, line.words.length - 1);
    final w = line.words[wordIdx];
    final currentMs = w.isRecorded
        ? w.timestamp.inMilliseconds
        : _currentAudioPosition.inMilliseconds;
    final newMs = (currentMs + offset.inMilliseconds).clamp(0, 3600000);

    final updatedWords = List<LyricWord>.from(line.words);
    updatedWords[wordIdx] = w.copyWith(
      timestamp: Duration(milliseconds: newMs),
      isRecorded: true,
    );

    setState(() {
      _manualLines[_wordLineIndex] = line.copyWith(words: updatedWords);
      _textCtrl.text = SongLyrics.serializeLinesToStandardLrc(_manualLines);
    });
  }

  void _clearWordTimestamp() {
    if (_wordLineIndex < 0 || _wordLineIndex >= _manualLines.length) return;
    _ensureWordsForLine(_wordLineIndex);
    final line = _manualLines[_wordLineIndex];
    if (line.words.isEmpty) return;

    final wordIdx = _selectedWordIndex.clamp(0, line.words.length - 1);
    final updatedWords = List<LyricWord>.from(line.words);
    updatedWords[wordIdx] = updatedWords[wordIdx].copyWith(
      isRecorded: false,
    );

    setState(() {
      _manualLines[_wordLineIndex] = line.copyWith(words: updatedWords);
      _textCtrl.text = SongLyrics.serializeLinesToStandardLrc(_manualLines);
    });
  }

  void _clearAllWordsInLine() {
    if (_wordLineIndex < 0 || _wordLineIndex >= _manualLines.length) return;
    final line = _manualLines[_wordLineIndex];
    final updatedWords =
        line.words.map((w) => w.copyWith(isRecorded: false)).toList();
    setState(() {
      _manualLines[_wordLineIndex] = line.copyWith(words: updatedWords);
      _selectedWordIndex = 0;
      _textCtrl.text = SongLyrics.serializeLinesToStandardLrc(_manualLines);
    });
  }

  Future<void> _playCurrentLine() async {
    if (_wordLineIndex < 0 || _wordLineIndex >= _manualLines.length) return;
    final line = _manualLines[_wordLineIndex];

    if (BytexAudioPlaybackService.instance.currentTrack?.id != widget.file.id) {
      await BytexAudioPlaybackService.instance.playTrack(
        track: widget.file,
        playlist: [widget.file],
      );
    }

    await BytexAudioPlaybackService.instance.seek(line.timestamp);
    widget.audioPlayer?.seek(line.timestamp);
    if (!BytexAudioPlaybackService.instance.isPlaying) {
      await BytexAudioPlaybackService.instance.resume();
      widget.audioPlayer?.resume();
    }
    if (mounted) setState(() => _isPlaying = true);
  }

  Future<void> _togglePlayback() async {
    if (BytexAudioPlaybackService.instance.currentTrack?.id != widget.file.id) {
      await BytexAudioPlaybackService.instance.playTrack(
        track: widget.file,
        playlist: [widget.file],
      );
      if (mounted) setState(() => _isPlaying = true);
      return;
    }

    if (BytexAudioPlaybackService.instance.isPlaying) {
      await BytexAudioPlaybackService.instance.pause();
      widget.audioPlayer?.pause();
      if (mounted) setState(() => _isPlaying = false);
    } else {
      await BytexAudioPlaybackService.instance.resume();
      widget.audioPlayer?.resume();
      if (mounted) setState(() => _isPlaying = true);
    }
  }

  String _formatDuration(Duration d) {
    final m = d.inMinutes.remainder(60).toString().padLeft(2, '0');
    final s = d.inSeconds.remainder(60).toString().padLeft(2, '0');
    final cs = ((d.inMilliseconds % 1000) ~/ 10).toString().padLeft(2, '0');
    return '$m:$s.$cs';
  }

  Future<void> _handleImportEnhancedFile() async {
    try {
      final result = await FilePicker.platform.pickFiles(
        type: FileType.custom,
        allowedExtensions: ['lrc', 'txt', 'srt', 'vtt', 'ass'],
      );
      if (result == null || result.files.isEmpty) return;
      final picked = result.files.single;
      String content = '';
      if (picked.bytes != null) {
        content = utf8.decode(picked.bytes!, allowMalformed: true);
      } else if (picked.path != null) {
        final rawBytes = await File(picked.path!).readAsBytes();
        content = utf8.decode(rawBytes, allowMalformed: true);
      }
      if (content.trim().isEmpty || !mounted) return;
      setState(() {
        _enhancedLrcCtrl.text = content.trim();
      });
      _onTextChanged();
    } catch (_) {}
  }

  @override
  Widget build(BuildContext context) {
    return Container(
      height: MediaQuery.of(context).size.height,
      color: Colors.black,
      child: SafeArea(
        child: Column(
          children: [
            // Standard kToolbarHeight (56px) Header Bar aligned with CloudeX AppBars
            SizedBox(
              height: kToolbarHeight,
              child: Padding(
                padding: const EdgeInsets.fromLTRB(6, 0, 16, 0),
                child: Row(
                  children: [
                    CupertinoButton(
                      padding: EdgeInsets.zero,
                      minimumSize: const Size(44, 44),
                      onPressed: () => Navigator.pop(context),
                      child: const Icon(
                        CupertinoIcons.chevron_back,
                        color: Colors.white,
                        size: 24,
                      ),
                    ),
                    const SizedBox(width: 4),
                    Expanded(
                      child: Column(
                        mainAxisAlignment: MainAxisAlignment.center,
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          const Text(
                            'Lyrics',
                            style: TextStyle(
                              color: Colors.white,
                              fontWeight: FontWeight.w600,
                              fontSize: 17,
                              letterSpacing: -0.3,
                            ),
                          ),
                          Text(
                            widget.file.filename,
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: const TextStyle(
                              color: Color(0xFF71717A),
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

            // Clean White Active Pill Tabs
            Padding(
              padding: const EdgeInsets.fromLTRB(20, 2, 20, 12),
              child: Row(
                children: [
                  _buildCleanTabPill(0, 'Text & LRC'),
                  const SizedBox(width: 8),
                  _buildCleanTabPill(1, 'Timeline'),
                  const SizedBox(width: 8),
                  _buildCleanTabPill(2, 'Style'),
                ],
              ),
            ),
            Divider(color: Colors.white.withValues(alpha: 0.08), height: 1),

            if (_isLoading)
              const Expanded(
                child: Center(
                  child: CupertinoActivityIndicator(
                      color: Colors.white, radius: 14),
                ),
              )
            else
              Expanded(
                child: _selectedTab == 0
                    ? _buildTextEditorTab()
                    : (_selectedTab == 1
                        ? _buildManualTimelineTab()
                        : _buildStyleSettingsTab()),
              ),
          ],
        ),
      ),
    );
  }

  Widget _buildCleanTabPill(int index, String label) {
    final active = _selectedTab == index;
    return GestureDetector(
      onTap: () {
        setState(() {
          _selectedTab = index;
          if (index == 1 && _manualLines.isNotEmpty) {
            _ensureWordsForLine(_wordLineIndex);
          }
        });
      },
      child: AnimatedContainer(
        duration: const Duration(milliseconds: 160),
        padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 7.5),
        decoration: BoxDecoration(
          color: active ? Colors.white : const Color(0xFF161618),
          borderRadius: BorderRadius.circular(20),
        ),
        child: Text(
          label,
          style: TextStyle(
            color: active ? Colors.black : const Color(0xFFA1A1AA),
            fontSize: 13,
            fontWeight: active ? FontWeight.w600 : FontWeight.w500,
          ),
        ),
      ),
    );
  }

  // ================= TAB 1: TEXT / LRC INPUT & AUTO SYNC =================
  Widget _buildTextEditorTab() {
    final formatLabel = _manualLines.any((l) => l.hasWordTimestamps)
        ? 'Enhanced LRC'
        : (_hasLrcFormat ? 'Synced LRC' : 'Plain Text');

    return SingleChildScrollView(
      physics: const BouncingScrollPhysics(),
      padding: const EdgeInsets.fromLTRB(20, 16, 20, 28),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              const Expanded(
                child: Text(
                  'Standard LRC',
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: TextStyle(
                    color: Colors.white,
                    fontWeight: FontWeight.w600,
                    fontSize: 15,
                  ),
                ),
              ),
              Container(
                padding:
                    const EdgeInsets.symmetric(horizontal: 9, vertical: 3.5),
                decoration: BoxDecoration(
                  color: const Color(0xFF1C1C20),
                  borderRadius: BorderRadius.circular(10),
                ),
                child: Text(
                  formatLabel,
                  style: const TextStyle(
                    color: Color(0xFFA1A1AA),
                    fontSize: 11,
                    fontWeight: FontWeight.w600,
                  ),
                ),
              ),
            ],
          ),
          const SizedBox(height: 4),
          const Text(
            'Supports .lrc, .txt, .srt, and .vtt timestamps.',
            style: TextStyle(color: Color(0xFF71717A), fontSize: 12),
          ),
          const SizedBox(height: 10),

          if (_importedFileName != null)
            Container(
              padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 10),
              margin: const EdgeInsets.only(bottom: 10),
              decoration: BoxDecoration(
                color: const Color(0xFF141416),
                borderRadius: BorderRadius.circular(12),
              ),
              child: Row(
                children: [
                  const Icon(CupertinoIcons.doc_text_fill,
                      color: Colors.white70, size: 18),
                  const SizedBox(width: 10),
                  Expanded(
                    child: Text(
                      _importedFileName!,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: const TextStyle(
                        color: Colors.white,
                        fontSize: 13,
                        fontWeight: FontWeight.w500,
                      ),
                    ),
                  ),
                  CupertinoButton(
                    padding: EdgeInsets.zero,
                    minimumSize: const Size(28, 28),
                    onPressed: () => setState(() {
                      _importedFileName = null;
                    }),
                    child: const Icon(CupertinoIcons.xmark,
                        color: Color(0xFF71717A), size: 15),
                  ),
                ],
              ),
            ),

          Container(
            height: 150,
            decoration: BoxDecoration(
              color: const Color(0xFF141416),
              borderRadius: BorderRadius.circular(14),
            ),
            child: TextField(
              controller: _standardLrcCtrl,
              maxLines: null,
              expands: true,
              style: const TextStyle(
                color: Colors.white,
                fontSize: 13,
                height: 1.45,
              ),
              decoration: const InputDecoration(
                hintText:
                    'Paste LRC or plain lyrics here...\n[00:12.50] First line...\n[00:16.80] Second line...',
                hintStyle: TextStyle(color: Color(0xFF52525B), fontSize: 12),
                contentPadding: EdgeInsets.all(14),
                border: InputBorder.none,
              ),
              onChanged: (_) => _onTextChanged(),
            ),
          ),
          const SizedBox(height: 10),
          Row(
            children: [
              Expanded(
                child: CupertinoButton(
                  padding: const EdgeInsets.symmetric(vertical: 10),
                  minimumSize: const Size(0, 38),
                  color: const Color(0xFF18181B),
                  borderRadius: BorderRadius.circular(12),
                  onPressed: _handlePaste,
                  child: const Text(
                    'Paste',
                    style: TextStyle(
                      color: Colors.white,
                      fontSize: 13,
                      fontWeight: FontWeight.w500,
                    ),
                  ),
                ),
              ),
              const SizedBox(width: 8),
              Expanded(
                child: CupertinoButton(
                  padding: const EdgeInsets.symmetric(vertical: 10),
                  minimumSize: const Size(0, 38),
                  color: const Color(0xFF18181B),
                  borderRadius: BorderRadius.circular(12),
                  onPressed: _handleImportFile,
                  child: const Text(
                    'Import File',
                    style: TextStyle(
                      color: Colors.white,
                      fontSize: 13,
                      fontWeight: FontWeight.w500,
                    ),
                  ),
                ),
              ),
            ],
          ),
          const SizedBox(height: 20),

          // Section 2: Enhanced LRC (Optional word-by-word)
          Row(
            children: [
              const Expanded(
                child: Text(
                  'Enhanced LRC (Optional)',
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: TextStyle(
                    color: Colors.white,
                    fontWeight: FontWeight.w600,
                    fontSize: 15,
                  ),
                ),
              ),
              if (_enhancedLrcCtrl.text.isNotEmpty)
                CupertinoButton(
                  padding: EdgeInsets.zero,
                  minimumSize: const Size(0, 28),
                  onPressed: () {
                    setState(() => _enhancedLrcCtrl.clear());
                    _onTextChanged();
                  },
                  child: const Text(
                    'Clear',
                    style: TextStyle(color: Color(0xFF71717A), fontSize: 12.5),
                  ),
                ),
            ],
          ),
          const SizedBox(height: 4),
          const Text(
            'Optional word-by-word timestamps (<mm:ss.xx>word).',
            style: TextStyle(color: Color(0xFF71717A), fontSize: 12),
          ),
          const SizedBox(height: 10),
          Container(
            height: 110,
            decoration: BoxDecoration(
              color: const Color(0xFF141416),
              borderRadius: BorderRadius.circular(14),
            ),
            child: TextField(
              controller: _enhancedLrcCtrl,
              maxLines: null,
              expands: true,
              style: const TextStyle(
                color: Colors.white,
                fontSize: 12.5,
                height: 1.45,
                fontFamily: 'monospace',
              ),
              decoration: const InputDecoration(
                hintText: '[00:12.50]<00:12.50>Word <00:13.20>by <00:14.00>word...',
                hintStyle: TextStyle(color: Color(0xFF52525B), fontSize: 11.5),
                contentPadding: EdgeInsets.all(14),
                border: InputBorder.none,
              ),
              onChanged: (_) => _onTextChanged(),
            ),
          ),
          const SizedBox(height: 10),
          Row(
            children: [
              Expanded(
                child: CupertinoButton(
                  padding: const EdgeInsets.symmetric(vertical: 10),
                  minimumSize: const Size(0, 38),
                  color: const Color(0xFF18181B),
                  borderRadius: BorderRadius.circular(12),
                  onPressed: () async {
                    final data = await Clipboard.getData(Clipboard.kTextPlain);
                    if (data?.text != null && data!.text!.isNotEmpty) {
                      setState(() => _enhancedLrcCtrl.text = data.text!);
                      _onTextChanged();
                    }
                  },
                  child: const Text(
                    'Paste',
                    style: TextStyle(
                      color: Colors.white,
                      fontSize: 13,
                      fontWeight: FontWeight.w500,
                    ),
                  ),
                ),
              ),
              const SizedBox(width: 8),
              Expanded(
                child: CupertinoButton(
                  padding: const EdgeInsets.symmetric(vertical: 10),
                  minimumSize: const Size(0, 38),
                  color: const Color(0xFF18181B),
                  borderRadius: BorderRadius.circular(12),
                  onPressed: _handleImportEnhancedFile,
                  child: const Text(
                    'Import File',
                    style: TextStyle(
                      color: Colors.white,
                      fontSize: 13,
                      fontWeight: FontWeight.w500,
                    ),
                  ),
                ),
              ),
            ],
          ),
          const SizedBox(height: 16),

          if (_syncStatusMessage.isNotEmpty)
            Padding(
              padding: const EdgeInsets.only(bottom: 12),
              child: Text(
                _syncStatusMessage,
                style: const TextStyle(color: Color(0xFFA1A1AA), fontSize: 12),
              ),
            ),

          if (!_hasLrcFormat && _textCtrl.text.trim().isNotEmpty) ...[
            SizedBox(
              width: double.infinity,
              child: CupertinoButton(
                padding: const EdgeInsets.symmetric(vertical: 12),
                color: const Color(0xFF1C1C20),
                borderRadius: BorderRadius.circular(14),
                onPressed: _isSyncingAuto ? null : _handleAutoSync,
                child: Text(
                  _isSyncingAuto ? 'Syncing...' : 'Auto-Sync Lyrics',
                  style: const TextStyle(
                    color: Colors.white,
                    fontSize: 14,
                    fontWeight: FontWeight.w600,
                  ),
                ),
              ),
            ),
            const SizedBox(height: 10),
          ],

          // AI Vocal EQ Isolation + Language Engine (Fluid Liquid Glass)
          Builder(
            builder: (ctx) {
              final palette = AppPalette.of(ctx);
              return LiquidGlass(
                blur: 22,
                refractStrength: 12.0,
                borderRadius: BorderRadius.circular(18),
                padding: const EdgeInsets.fromLTRB(14, 12, 14, 12),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Row(
                      children: [
                        const Icon(CupertinoIcons.globe,
                            color: Color(0xFF60A5FA), size: 17),
                        const SizedBox(width: 8),
                        Expanded(
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              Text(
                                'Smart Multilingual Lyrics Match',
                                style: TextStyle(
                                  color: palette.primaryText,
                                  fontSize: 13.5,
                                  fontWeight: FontWeight.w600,
                                ),
                              ),
                              const SizedBox(height: 1),
                              Text(
                                'Padanan lirik berbilang bahasa (LRCLIB) + word-sync audio',
                                style: TextStyle(
                                  color: palette.secondaryText,
                                  fontSize: 11,
                                ),
                              ),
                            ],
                          ),
                        ),
                        CupertinoSwitch(
                          value: _useOnlineLyricsMatch,
                          activeTrackColor: const Color(0xFF0A6CFF),
                          onChanged: _isGeneratingAiLrc
                              ? null
                              : (val) =>
                                  setState(() => _useOnlineLyricsMatch = val),
                        ),
                      ],
                    ),
                    const SizedBox(height: 8),
                    Row(
                      children: [
                        const Icon(CupertinoIcons.waveform_path_ecg,
                            color: Color(0xFF2DD4BF), size: 17),
                        const SizedBox(width: 8),
                        Expanded(
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              Text(
                                'Prioritize Vocal Presence EQ',
                                style: TextStyle(
                                  color: palette.primaryText,
                                  fontSize: 13.5,
                                  fontWeight: FontWeight.w600,
                                ),
                              ),
                              const SizedBox(height: 1),
                              Text(
                                'Guna penapis vokal dahulu (jika vokal tenggelam dalam muzik)',
                                style: TextStyle(
                                  color: palette.secondaryText,
                                  fontSize: 11,
                                ),
                              ),
                            ],
                          ),
                        ),
                        CupertinoSwitch(
                          value: _useVocalEq,
                          activeTrackColor: const Color(0xFF0E8A96),
                          onChanged: _isGeneratingAiLrc
                              ? null
                              : (val) => setState(() => _useVocalEq = val),
                        ),
                      ],
                    ),
                    if (_textCtrl.text.trim().isNotEmpty && !_hasLrcFormat) ...[
                      const SizedBox(height: 8),
                      Row(
                        children: [
                          const Icon(CupertinoIcons.text_alignleft,
                              color: Color(0xFF60A5FA), size: 16),
                          const SizedBox(width: 8),
                          Expanded(
                            child: Column(
                              crossAxisAlignment: CrossAxisAlignment.start,
                              children: [
                                Text(
                                  'Align Pasted Lyrics to Audio',
                                  style: TextStyle(
                                    color: palette.primaryText,
                                    fontSize: 13,
                                    fontWeight: FontWeight.w600,
                                  ),
                                ),
                                Text(
                                  'Keep your exact lyrics & lock timing to audio',
                                  style: TextStyle(
                                    color: palette.secondaryText,
                                    fontSize: 11,
                                  ),
                                ),
                              ],
                            ),
                          ),
                          CupertinoSwitch(
                            value: _alignPastedLyrics,
                            activeTrackColor: const Color(0xFF0A6CFF),
                            onChanged: _isGeneratingAiLrc
                                ? null
                                : (val) =>
                                    setState(() => _alignPastedLyrics = val),
                          ),
                        ],
                      ),
                    ],
                    const SizedBox(height: 10),
                    SingleChildScrollView(
                      scrollDirection: Axis.horizontal,
                      physics: const BouncingScrollPhysics(),
                      child: Row(
                        children: [
                          const {'code': 'auto', 'label': 'Multilingual (Auto)'},
                          const {'code': 'ms', 'label': 'Melayu'},
                          const {'code': 'id', 'label': 'Indonesia'},
                          const {'code': 'en', 'label': 'English'},
                          const {'code': 'ja', 'label': 'Japanese'},
                          const {'code': 'ko', 'label': 'Korean'},
                          const {'code': 'zh', 'label': 'Chinese'},
                          const {'code': 'ar', 'label': 'Arabic'},
                        ].map((lang) {
                          final code = lang['code']!;
                          return Padding(
                            padding: const EdgeInsets.only(right: 6),
                            child: LiquidGlassPill(
                              label: lang['label']!,
                              selected: _aiLanguage == code,
                              padding: const EdgeInsets.symmetric(
                                  horizontal: 12, vertical: 6.5),
                              onTap: () {
                                if (!_isGeneratingAiLrc) {
                                  setState(() => _aiLanguage = code);
                                }
                              },
                            ),
                          );
                        }).toList(),
                      ),
                    ),
                    if (_isGeneratingAiLrc) ...[
                      const SizedBox(height: 10),
                      ClipRRect(
                        borderRadius: BorderRadius.circular(4),
                        child: LinearProgressIndicator(
                          value: _aiProgress > 0.0 ? _aiProgress : null,
                          minHeight: 4,
                          backgroundColor: palette.primaryText.withValues(alpha: 0.14),
                          valueColor: const AlwaysStoppedAnimation<Color>(
                              Color(0xFF2DD4BF)),
                        ),
                      ),
                    ],
                  ],
                ),
              );
            },
          ),
          const SizedBox(height: 10),

          // AI Enhanced LRC (Cloudflare Workers AI Whisper)
          SizedBox(
            width: double.infinity,
            child: LiquidGlass(
              onTap: _isGeneratingAiLrc ? null : _handleGenerateAiEnhancedLrc,
              blur: 20,
              refractStrength: 12.0,
              borderRadius: BorderRadius.circular(16),
              tintColor: const Color(0xFF0E8A96).withValues(alpha: 0.78),
              padding: const EdgeInsets.symmetric(vertical: 13),
              child: Row(
                mainAxisAlignment: MainAxisAlignment.center,
                children: [
                  if (_isGeneratingAiLrc) ...[
                    const CupertinoActivityIndicator(color: Colors.white),
                    const SizedBox(width: 10),
                  ] else ...[
                    const Icon(CupertinoIcons.sparkles,
                        color: Colors.white, size: 17),
                    const SizedBox(width: 8),
                  ],
                  Text(
                    _isGeneratingAiLrc
                        ? 'Generating AI Enhanced LRC...'
                        : 'Generate AI Enhanced LRC',
                    style: const TextStyle(
                      color: Colors.white,
                      fontSize: 14,
                      fontWeight: FontWeight.w600,
                    ),
                  ),
                ],
              ),
            ),
          ),
          const SizedBox(height: 10),

          // Save & Remove Buttons
          Row(
            children: [
              Expanded(
                flex: 2,
                child: CupertinoButton(
                  padding: const EdgeInsets.symmetric(vertical: 13),
                  color: Colors.white,
                  borderRadius: BorderRadius.circular(14),
                  onPressed: _handleSave,
                  child: const Text(
                    'Save Lyrics',
                    style: TextStyle(
                      color: Colors.black,
                      fontSize: 14.5,
                      fontWeight: FontWeight.w600,
                    ),
                  ),
                ),
              ),
              if (_loadedLyrics != null || _manualLines.isNotEmpty) ...[
                const SizedBox(width: 10),
                Expanded(
                  child: CupertinoButton(
                    padding: const EdgeInsets.symmetric(vertical: 13),
                    color: const Color(0xFF1C1C20),
                    borderRadius: BorderRadius.circular(14),
                    onPressed: _handleRemove,
                    child: const Text(
                      'Remove',
                      style: TextStyle(
                        color: Color(0xFFEF4444),
                        fontSize: 14,
                        fontWeight: FontWeight.w600,
                      ),
                    ),
                  ),
                ),
              ],
            ],
          ),
        ],
      ),
    );
  }

  // ================= TAB 2: MANUAL TIMELINE SYNCHRONIZER =================
  Widget _buildManualTimelineTab() {
    if (_manualLines.isEmpty) {
      return Center(
        child: Padding(
          padding: const EdgeInsets.symmetric(horizontal: 32),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              Icon(
                CupertinoIcons.clock,
                color: Colors.white.withValues(alpha: 0.3),
                size: 36,
              ),
              const SizedBox(height: 12),
              const Text(
                'No lyrics to sync yet',
                style: TextStyle(
                  color: Colors.white,
                  fontWeight: FontWeight.w500,
                  fontSize: 15,
                ),
              ),
              const SizedBox(height: 4),
              const Text(
                'Paste or import lyrics in Text & LRC first.',
                textAlign: TextAlign.center,
                style: TextStyle(color: Color(0xFF71717A), fontSize: 12.5),
              ),
              const SizedBox(height: 16),
              CupertinoButton(
                color: const Color(0xFF1C1C20),
                borderRadius: BorderRadius.circular(20),
                padding:
                    const EdgeInsets.symmetric(horizontal: 18, vertical: 9),
                minimumSize: const Size(0, 38),
                onPressed: () => setState(() => _selectedTab = 0),
                child: const Text(
                  'Go to Text & LRC',
                  style: TextStyle(
                    color: Colors.white,
                    fontSize: 13,
                    fontWeight: FontWeight.w600,
                  ),
                ),
              ),
            ],
          ),
        ),
      );
    }

    return Column(
      children: [
        // Clean Pill Switcher: Line Sync vs Word Sync
        Padding(
          padding: const EdgeInsets.fromLTRB(20, 12, 20, 8),
          child: Row(
            children: [
              _buildSyncModePill(0, 'Line Sync'),
              const SizedBox(width: 8),
              _buildSyncModePill(1, 'Word Sync'),
            ],
          ),
        ),

        // Clean Live Audio Bar
        Container(
          margin: const EdgeInsets.fromLTRB(20, 4, 20, 8),
          padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
          decoration: BoxDecoration(
            color: const Color(0xFF141416),
            borderRadius: BorderRadius.circular(14),
          ),
          child: Row(
            children: [
              CupertinoButton(
                padding: EdgeInsets.zero,
                minimumSize: const Size(34, 34),
                onPressed: _togglePlayback,
                child: Icon(
                  _isPlaying
                      ? CupertinoIcons.pause_fill
                      : CupertinoIcons.play_fill,
                  color: Colors.white,
                  size: 20,
                ),
              ),
              const SizedBox(width: 6),
              Text(
                _formatDuration(_currentAudioPosition),
                style: const TextStyle(
                  color: Colors.white,
                  fontWeight: FontWeight.w600,
                  fontSize: 13,
                  fontFamily: 'monospace',
                ),
              ),
              const Spacer(),
              if (_syncMode == 0) ...[
                CupertinoButton(
                  padding:
                      const EdgeInsets.symmetric(horizontal: 10, vertical: 5),
                  minimumSize: const Size(0, 28),
                  color: const Color(0xFF1E1E22),
                  borderRadius: BorderRadius.circular(10),
                  onPressed: () =>
                      _shiftAllTimestamps(const Duration(milliseconds: -500)),
                  child: const Text('-0.5s',
                      style: TextStyle(color: Colors.white70, fontSize: 11.5)),
                ),
                const SizedBox(width: 6),
                CupertinoButton(
                  padding:
                      const EdgeInsets.symmetric(horizontal: 10, vertical: 5),
                  minimumSize: const Size(0, 28),
                  color: const Color(0xFF1E1E22),
                  borderRadius: BorderRadius.circular(10),
                  onPressed: () =>
                      _shiftAllTimestamps(const Duration(milliseconds: 500)),
                  child: const Text('+0.5s',
                      style: TextStyle(color: Colors.white70, fontSize: 11.5)),
                ),
              ] else ...[
                CupertinoButton(
                  padding:
                      const EdgeInsets.symmetric(horizontal: 10, vertical: 5),
                  minimumSize: const Size(0, 28),
                  color: const Color(0xFF1E1E22),
                  borderRadius: BorderRadius.circular(10),
                  onPressed: _playCurrentLine,
                  child: const Text('Play Line',
                      style: TextStyle(
                          color: Colors.white,
                          fontSize: 11.5,
                          fontWeight: FontWeight.w500)),
                ),
              ],
            ],
          ),
        ),

        Expanded(
          child: _syncMode == 0
              ? _buildLineSyncListView()
              : _buildWordSyncInteractiveView(),
        ),

        Padding(
          padding: const EdgeInsets.fromLTRB(20, 8, 20, 14),
          child: SizedBox(
            width: double.infinity,
            child: CupertinoButton(
              padding: const EdgeInsets.symmetric(vertical: 13),
              color: Colors.white,
              borderRadius: BorderRadius.circular(14),
              onPressed: _handleSave,
              child: Text(
                _syncMode == 1 ? 'Save Word Timings' : 'Save Timing',
                style: const TextStyle(
                  color: Colors.black,
                  fontSize: 14.5,
                  fontWeight: FontWeight.w600,
                ),
              ),
            ),
          ),
        ),
      ],
    );
  }

  Widget _buildSyncModePill(int mode, String label) {
    final active = _syncMode == mode;
    return GestureDetector(
      onTap: () {
        setState(() {
          _syncMode = mode;
          if (mode == 1) _ensureWordsForLine(_wordLineIndex);
        });
      },
      child: AnimatedContainer(
        duration: const Duration(milliseconds: 160),
        padding: const EdgeInsets.symmetric(horizontal: 13, vertical: 7),
        decoration: BoxDecoration(
          color: active ? Colors.white : const Color(0xFF161618),
          borderRadius: BorderRadius.circular(18),
        ),
        child: Text(
          label,
          style: TextStyle(
            color: active ? Colors.black : const Color(0xFFA1A1AA),
            fontSize: 12.5,
            fontWeight: FontWeight.w600,
          ),
        ),
      ),
    );
  }

  // --- SUBVIEW 1: LINE-BY-LINE SYNC LIST ---
  Widget _buildLineSyncListView() {
    final activeLineIdx = SongLyrics(
      fileId: widget.file.id,
      rawContent: '',
      isSynced: true,
      lines: _manualLines,
    ).getActiveLineIndex(_currentAudioPosition);

    return ListView.separated(
      padding: const EdgeInsets.all(12),
      itemCount: _manualLines.length,
      separatorBuilder: (_, __) =>
          Divider(color: Colors.white.withValues(alpha: 0.05), height: 1),
      itemBuilder: (context, index) {
        final line = _manualLines[index];
        final isCurrent = index == activeLineIdx;

        return Container(
          padding: const EdgeInsets.symmetric(vertical: 8, horizontal: 8),
          decoration: BoxDecoration(
            color: isCurrent
                ? const Color(0xFFA855F7).withValues(alpha: 0.15)
                : Colors.transparent,
            borderRadius: BorderRadius.circular(10),
          ),
          child: Row(
            children: [
              GestureDetector(
                onTap: () {
                  BytexAudioPlaybackService.instance.seek(line.timestamp);
                  widget.audioPlayer?.seek(line.timestamp);
                },
                child: Container(
                  padding:
                      const EdgeInsets.symmetric(horizontal: 8, vertical: 4),
                  decoration: BoxDecoration(
                    color: isCurrent
                        ? const Color(0xFFA855F7)
                        : Colors.white.withValues(alpha: 0.1),
                    borderRadius: BorderRadius.circular(8),
                  ),
                  child: Text(
                    line.formattedTimestamp,
                    style: TextStyle(
                      color: isCurrent ? Colors.white : Colors.white70,
                      fontFamily: 'monospace',
                      fontSize: 11,
                      fontWeight: FontWeight.bold,
                    ),
                  ),
                ),
              ),
              const SizedBox(width: 10),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      line.text,
                      style: TextStyle(
                        color: isCurrent ? Colors.white : Colors.white70,
                        fontWeight:
                            isCurrent ? FontWeight.bold : FontWeight.normal,
                        fontSize: 12,
                      ),
                    ),
                    if (line.hasWordTimestamps)
                      Padding(
                        padding: const EdgeInsets.only(top: 2),
                        child: Text(
                          '${line.words.where((w) => w.isRecorded).length} words synced',
                          style: const TextStyle(
                              color: Color(0xFFC084FC), fontSize: 10),
                        ),
                      ),
                  ],
                ),
              ),
              const SizedBox(width: 8),
              // Button to stamp current time to this line
              CupertinoButton(
                padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 4),
                color: const Color(0xFFA855F7).withValues(alpha: 0.25),
                borderRadius: BorderRadius.circular(8),
                minimumSize: Size.zero,
                onPressed: () => _stampCurrentTimeToLine(index),
                child: const Row(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    Icon(CupertinoIcons.clock_fill,
                        size: 12, color: Color(0xFFE9D5FF)),
                    SizedBox(width: 4),
                    Text('Set Line',
                        style: TextStyle(
                            color: Color(0xFFE9D5FF),
                            fontSize: 11,
                            fontWeight: FontWeight.bold)),
                  ],
                ),
              ),
              const SizedBox(width: 4),
              // Button to switch directly into Word Sync mode for this line
              CupertinoButton(
                padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 4),
                color: Colors.white.withValues(alpha: 0.08),
                borderRadius: BorderRadius.circular(8),
                minimumSize: Size.zero,
                onPressed: () {
                  setState(() {
                    _wordLineIndex = index;
                    _syncMode = 1;
                    _ensureWordsForLine(index);
                    _selectedWordIndex = 0;
                  });
                },
                child: const Icon(CupertinoIcons.textbox,
                    size: 14, color: Colors.white70),
              ),
            ],
          ),
        );
      },
    );
  }

  // --- SUBVIEW 2: INTERACTIVE WORD-BY-WORD SYNC VIEW ---
  Widget _buildWordSyncInteractiveView() {
    if (_wordLineIndex >= _manualLines.length) {
      _wordLineIndex =
          (_manualLines.length - 1).clamp(0, _manualLines.length - 1);
    }
    _ensureWordsForLine(_wordLineIndex);
    final currentLine = _manualLines[_wordLineIndex];
    final words = currentLine.words;
    final activeWordInAudio =
        currentLine.getActiveWordIndex(_currentAudioPosition);
    final targetWordIndex =
        _selectedWordIndex.clamp(0, words.isEmpty ? 0 : words.length - 1);
    final targetWord = words.isNotEmpty ? words[targetWordIndex] : null;

    return SingleChildScrollView(
      padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 12),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          // Line Stepper & Navigation Header
          Container(
            padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
            decoration: BoxDecoration(
              color: Colors.white.withValues(alpha: 0.04),
              borderRadius: BorderRadius.circular(12),
              border: Border.all(color: Colors.white.withValues(alpha: 0.08)),
            ),
            child: Row(
              children: [
                IconButton(
                  icon: const Icon(CupertinoIcons.chevron_left,
                      color: Colors.white70, size: 20),
                  padding: EdgeInsets.zero,
                  constraints:
                      const BoxConstraints(minWidth: 32, minHeight: 32),
                  onPressed: _wordLineIndex > 0
                      ? () {
                          setState(() {
                            _wordLineIndex--;
                            _selectedWordIndex = 0;
                            _ensureWordsForLine(_wordLineIndex);
                          });
                        }
                      : null,
                ),
                Expanded(
                  child: Column(
                    children: [
                      Text(
                        'Line ${_wordLineIndex + 1} of ${_manualLines.length}',
                        style: const TextStyle(
                            color: Colors.white,
                            fontWeight: FontWeight.bold,
                            fontSize: 13),
                      ),
                      const SizedBox(height: 2),
                      Text(
                        'Line Timestamp: [${currentLine.formattedTimestamp}]',
                        style: const TextStyle(
                            color: Colors.white54,
                            fontSize: 11,
                            fontFamily: 'monospace'),
                      ),
                    ],
                  ),
                ),
                IconButton(
                  icon: const Icon(CupertinoIcons.chevron_right,
                      color: Colors.white70, size: 20),
                  padding: EdgeInsets.zero,
                  constraints:
                      const BoxConstraints(minWidth: 32, minHeight: 32),
                  onPressed: _wordLineIndex < _manualLines.length - 1
                      ? () {
                          setState(() {
                            _wordLineIndex++;
                            _selectedWordIndex = 0;
                            _ensureWordsForLine(_wordLineIndex);
                          });
                        }
                      : null,
                ),
              ],
            ),
          ),
          const SizedBox(height: 12),

          // Live Real-Time Highlight Preview Card for this Line
          Container(
            padding: const EdgeInsets.all(14),
            decoration: BoxDecoration(
              color: const Color(0xFF181820),
              borderRadius: BorderRadius.circular(14),
              border: Border.all(
                  color: const Color(0xFFA855F7).withValues(alpha: 0.3)),
            ),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                const Row(
                  children: [
                    Icon(CupertinoIcons.eye_fill,
                        size: 14, color: Color(0xFFA855F7)),
                    SizedBox(width: 6),
                    Text('Live Singing Preview for This Line:',
                        style: TextStyle(
                            color: Colors.white70,
                            fontSize: 11,
                            fontWeight: FontWeight.bold)),
                  ],
                ),
                const SizedBox(height: 8),
                RichText(
                  text: TextSpan(
                    children: words.map((w) {
                      final isCurrentSinging = activeWordInAudio == w.wordIndex;
                      final isTarget = targetWordIndex == w.wordIndex;

                      return TextSpan(
                        text: '${w.text} ',
                        style: TextStyle(
                          fontSize: 16,
                          fontWeight: isCurrentSinging
                              ? FontWeight.w900
                              : FontWeight.w500,
                          color: isCurrentSinging
                              ? Colors.white
                              : isTarget
                                  ? const Color(0xFFC084FC)
                                  : Colors.white54,
                          shadows: isCurrentSinging
                              ? [
                                  Shadow(
                                    color: const Color(0xFFA855F7)
                                        .withValues(alpha: 0.8),
                                    blurRadius: 10,
                                  ),
                                ]
                              : null,
                        ),
                      );
                    }).toList(),
                  ),
                ),
              ],
            ),
          ),
          const SizedBox(height: 14),

          // Interactive Word Chips Flow Grid
          const Text(
            'Tap any word to select or adjust its timestamp:',
            style: TextStyle(color: Colors.white54, fontSize: 11),
          ),
          const SizedBox(height: 8),
          Wrap(
            spacing: 8,
            runSpacing: 8,
            children: List.generate(words.length, (wIdx) {
              final w = words[wIdx];
              final isTarget = targetWordIndex == wIdx;
              final isRecorded = w.isRecorded;
              final isSingingNow = activeWordInAudio == wIdx;

              return InkWell(
                borderRadius: BorderRadius.circular(10),
                onTap: () {
                  setState(() => _selectedWordIndex = wIdx);
                  if (w.isRecorded) {
                    BytexAudioPlaybackService.instance.seek(w.timestamp);
                    widget.audioPlayer?.seek(w.timestamp);
                  }
                },
                child: Container(
                  padding:
                      const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
                  decoration: BoxDecoration(
                    color: isTarget
                        ? const Color(0xFFA855F7).withValues(alpha: 0.28)
                        : isSingingNow
                            ? const Color(0xFF3B82F6).withValues(alpha: 0.25)
                            : isRecorded
                                ? Colors.white.withValues(alpha: 0.08)
                                : Colors.white.withValues(alpha: 0.03),
                    borderRadius: BorderRadius.circular(10),
                    border: Border.all(
                      color: isTarget
                          ? const Color(0xFFA855F7)
                          : isSingingNow
                              ? const Color(0xFF60A5FA)
                              : isRecorded
                                  ? const Color(0xFF10B981)
                                      .withValues(alpha: 0.4)
                                  : Colors.white.withValues(alpha: 0.12),
                      width: isTarget ? 1.8 : 1.0,
                    ),
                  ),
                  child: Column(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      Text(
                        w.text,
                        style: TextStyle(
                          color: isTarget
                              ? Colors.white
                              : isSingingNow
                                  ? const Color(0xFF93C5FD)
                                  : Colors.white70,
                          fontWeight: isTarget || isSingingNow
                              ? FontWeight.w900
                              : FontWeight.w600,
                          fontSize: 13,
                        ),
                      ),
                      const SizedBox(height: 2),
                      Text(
                        isRecorded ? w.formattedTimestamp : '--:--.--',
                        style: TextStyle(
                          color: isRecorded
                              ? const Color(0xFF34D399)
                              : Colors.white24,
                          fontSize: 9,
                          fontFamily: 'monospace',
                          fontWeight: FontWeight.bold,
                        ),
                      ),
                    ],
                  ),
                ),
              );
            }),
          ),
          const SizedBox(height: 16),

          // Big Mobile-Friendly Tactile Stamp Button
          if (targetWord != null)
            GestureDetector(
              onTap: _stampSelectedWord,
              child: Container(
                width: double.infinity,
                padding:
                    const EdgeInsets.symmetric(vertical: 14, horizontal: 16),
                decoration: BoxDecoration(
                  gradient: const LinearGradient(
                    colors: [Color(0xFFA855F7), Color(0xFF7C3AED)],
                  ),
                  borderRadius: BorderRadius.circular(14),
                  boxShadow: [
                    BoxShadow(
                      color: const Color(0xFFA855F7).withValues(alpha: 0.35),
                      blurRadius: 10,
                      offset: const Offset(0, 4),
                    ),
                  ],
                ),
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    Row(
                      mainAxisAlignment: MainAxisAlignment.center,
                      children: [
                        const Icon(CupertinoIcons.hand_point_right_fill,
                            color: Colors.white, size: 18),
                        const SizedBox(width: 8),
                        Flexible(
                          child: Text(
                            'Tap to time word: "${targetWord.text}"',
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: const TextStyle(
                                color: Colors.white,
                                fontWeight: FontWeight.w900,
                                fontSize: 15),
                          ),
                        ),
                      ],
                    ),
                    const SizedBox(height: 3),
                    Text(
                      'Tap when the word is sung (${_formatDuration(_currentAudioPosition)})',
                      style:
                          const TextStyle(color: Colors.white70, fontSize: 11),
                    ),
                  ],
                ),
              ),
            ),
          const SizedBox(height: 10),

          // Micro Fine-Tuning Controls for Selected Word
          if (targetWord != null) ...[
            Row(
              children: [
                Expanded(
                  child: OutlinedButton(
                    style: OutlinedButton.styleFrom(
                      padding: const EdgeInsets.symmetric(vertical: 8),
                      side: BorderSide(
                          color: Colors.white.withValues(alpha: 0.2)),
                    ),
                    onPressed: () => _adjustWordTimestamp(
                        const Duration(milliseconds: -100)),
                    child: const Text('-100ms',
                        style: TextStyle(color: Colors.white70, fontSize: 11)),
                  ),
                ),
                const SizedBox(width: 6),
                Expanded(
                  child: OutlinedButton(
                    style: OutlinedButton.styleFrom(
                      padding: const EdgeInsets.symmetric(vertical: 8),
                      side: BorderSide(
                          color: Colors.white.withValues(alpha: 0.2)),
                    ),
                    onPressed: () =>
                        _adjustWordTimestamp(const Duration(milliseconds: 100)),
                    child: const Text('+100ms',
                        style: TextStyle(color: Colors.white70, fontSize: 11)),
                  ),
                ),
                const SizedBox(width: 6),
                Expanded(
                  child: OutlinedButton(
                    style: OutlinedButton.styleFrom(
                      padding: const EdgeInsets.symmetric(vertical: 8),
                      side: BorderSide(
                          color: Colors.white.withValues(alpha: 0.2)),
                    ),
                    onPressed: _clearWordTimestamp,
                    child: const Text('Reset Word',
                        style: TextStyle(color: Colors.white70, fontSize: 11)),
                  ),
                ),
                const SizedBox(width: 6),
                IconButton(
                  icon: const Icon(CupertinoIcons.arrow_counterclockwise,
                      color: Colors.white54, size: 18),
                  tooltip: 'Reset all words on this line',
                  onPressed: _clearAllWordsInLine,
                ),
              ],
            ),
          ],
        ],
      ),
    );
  }

  // ================= TAB 3: DISPLAY, STYLE & ANIMATIONS =================
  Widget _buildStyleSettingsTab() {
    final style = LyricsStyleService();

    return AnimatedBuilder(
      animation: style,
      builder: (context, _) {
        final currentFontSize = style.fontSize;
        final currentColor = style.highlightColor;
        final currentBlur = style.backdropBlur;
        final currentAnim = style.animationStyle;
        final autoBacking = style.autoSmallerBackingVocals;
        final showDots = style.showInstrumentalDots;

        const colorPalette = [
          Color(0xFFA855F7), // Apple Purple
          Color(0xFFFFFFFF), // Pure White
          Color(0xFF38BDF8), // Sky Blue Neon
          Color(0xFFFBBF24), // Gold Glow
          Color(0xFFF43F5E), // Rose Pink
          Color(0xFF10B981), // Emerald
        ];

        return ListView(
          physics: const BouncingScrollPhysics(),
          padding: const EdgeInsets.fromLTRB(20, 16, 20, 32),
          children: [
            // Clean Matte FX Studio Row
            Container(
              margin: const EdgeInsets.only(bottom: 16),
              decoration: BoxDecoration(
                color: const Color(0xFF141416),
                borderRadius: BorderRadius.circular(16),
              ),
              child: InkWell(
                borderRadius: BorderRadius.circular(16),
                onTap: () {
                  LyricFxStudioDialog.show(context, file: widget.file);
                },
                child: const Padding(
                  padding: EdgeInsets.symmetric(horizontal: 16, vertical: 14),
                  child: Row(
                    children: [
                      Icon(CupertinoIcons.sparkles,
                          color: Colors.white70, size: 20),
                      SizedBox(width: 12),
                      Expanded(
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Text(
                              'FX Studio & Character Animation',
                              style: TextStyle(
                                color: Colors.white,
                                fontSize: 14,
                                fontWeight: FontWeight.w500,
                              ),
                            ),
                            SizedBox(height: 2),
                            Text(
                              'Custom YAML position, fade, and scale effects',
                              style: TextStyle(
                                color: Color(0xFF71717A),
                                fontSize: 12,
                              ),
                            ),
                          ],
                        ),
                      ),
                      Icon(CupertinoIcons.chevron_forward,
                          color: Color(0xFF52525B), size: 16),
                    ],
                  ),
                ),
              ),
            ),

            // Live Preview Card
            Container(
              padding: const EdgeInsets.all(18),
              decoration: BoxDecoration(
                color: const Color(0xFF141416),
                borderRadius: BorderRadius.circular(16),
              ),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  const Text(
                    'PREVIEW',
                    style: TextStyle(
                      color: Color(0xFF71717A),
                      fontSize: 11,
                      fontWeight: FontWeight.w600,
                      letterSpacing: 0.7,
                    ),
                  ),
                  const SizedBox(height: 10),
                  Text(
                    'Active lyric line preview',
                    style: TextStyle(
                      color: Colors.white,
                      fontSize: currentFontSize,
                      fontWeight: FontWeight.w700,
                      height: 1.3,
                    ),
                  ),
                  const SizedBox(height: 6),
                  Text(
                    autoBacking
                        ? '(backing vocals smaller & softer)'
                        : '(backing vocals normal size)',
                    style: TextStyle(
                      color: const Color(0xFF71717A),
                      fontSize: autoBacking
                          ? currentFontSize * 0.72
                          : currentFontSize,
                      fontWeight: FontWeight.w500,
                    ),
                  ),
                  if (showDots) ...[
                    const SizedBox(height: 12),
                    Row(
                      children: List.generate(
                        3,
                        (_) => Container(
                          margin: const EdgeInsets.only(right: 6),
                          width: 6,
                          height: 6,
                          decoration: const BoxDecoration(
                            color: Colors.white54,
                            shape: BoxShape.circle,
                          ),
                        ),
                      ),
                    ),
                  ],
                ],
              ),
            ),

            const SizedBox(height: 22),

            // 1. Font Size
            Row(
              mainAxisAlignment: MainAxisAlignment.spaceBetween,
              children: [
                const Text(
                  'Text Size',
                  style: TextStyle(
                    color: Colors.white,
                    fontSize: 14,
                    fontWeight: FontWeight.w500,
                  ),
                ),
                Text(
                  '${currentFontSize.round()} px',
                  style: const TextStyle(
                    color: Color(0xFFA1A1AA),
                    fontFamily: 'monospace',
                    fontSize: 13,
                  ),
                ),
              ],
            ),
            SliderTheme(
              data: SliderTheme.of(context).copyWith(
                trackHeight: 3,
                activeTrackColor: Colors.white,
                thumbColor: Colors.white,
                inactiveTrackColor: Colors.white.withValues(alpha: 0.16),
              ),
              child: Slider(
                value: currentFontSize,
                min: 16.0,
                max: 34.0,
                divisions: 18,
                onChanged: (val) => style.setFontSize(val),
              ),
            ),

            const SizedBox(height: 14),

            // 2. Highlight Color
            const Text(
              'Highlight Color',
              style: TextStyle(
                color: Colors.white,
                fontSize: 14,
                fontWeight: FontWeight.w500,
              ),
            ),
            const SizedBox(height: 10),
            Row(
              mainAxisAlignment: MainAxisAlignment.spaceBetween,
              children: colorPalette.map((col) {
                final isSelected = currentColor.toARGB32() == col.toARGB32();
                return GestureDetector(
                  onTap: () => style.setHighlightColor(col),
                  child: Container(
                    width: 38,
                    height: 38,
                    decoration: BoxDecoration(
                      color: col,
                      shape: BoxShape.circle,
                      border: Border.all(
                        color: isSelected ? Colors.white : Colors.transparent,
                        width: 2.5,
                      ),
                    ),
                    child: isSelected
                        ? Icon(
                            CupertinoIcons.checkmark,
                            color: col == Colors.white
                                ? Colors.black
                                : Colors.white,
                            size: 16,
                          )
                        : null,
                  ),
                );
              }).toList(),
            ),

            const SizedBox(height: 22),

            // 3. Backdrop Blur
            Row(
              mainAxisAlignment: MainAxisAlignment.spaceBetween,
              children: [
                const Text(
                  'Backdrop Blur',
                  style: TextStyle(
                    color: Colors.white,
                    fontSize: 14,
                    fontWeight: FontWeight.w500,
                  ),
                ),
                Text(
                  currentBlur == 0 ? 'Off' : '${currentBlur.round()} px',
                  style: const TextStyle(
                    color: Color(0xFFA1A1AA),
                    fontFamily: 'monospace',
                    fontSize: 13,
                  ),
                ),
              ],
            ),
            SliderTheme(
              data: SliderTheme.of(context).copyWith(
                trackHeight: 3,
                activeTrackColor: Colors.white,
                thumbColor: Colors.white,
                inactiveTrackColor: Colors.white.withValues(alpha: 0.16),
              ),
              child: Slider(
                value: currentBlur,
                min: 0.0,
                max: 40.0,
                divisions: 8,
                onChanged: (val) => style.setBackdropBlur(val),
              ),
            ),

            const SizedBox(height: 12),

            // 4. Animation Style (White Active Pills)
            const Text(
              'Animation Style',
              style: TextStyle(
                color: Colors.white,
                fontSize: 14,
                fontWeight: FontWeight.w500,
              ),
            ),
            const SizedBox(height: 10),
            Row(
              children: [
                {'id': 'fluid', 'label': 'Fluid'},
                {'id': 'karaoke', 'label': 'Karaoke'},
                {'id': 'minimal', 'label': 'Minimal'},
              ].map((item) {
                final isSelected = currentAnim == item['id'];
                return Expanded(
                  child: Padding(
                    padding: const EdgeInsets.only(right: 8),
                    child: GestureDetector(
                      onTap: () => style.setAnimationStyle(item['id']!),
                      child: AnimatedContainer(
                        duration: const Duration(milliseconds: 160),
                        padding: const EdgeInsets.symmetric(vertical: 9),
                        decoration: BoxDecoration(
                          color: isSelected
                              ? Colors.white
                              : const Color(0xFF161618),
                          borderRadius: BorderRadius.circular(18),
                        ),
                        child: Center(
                          child: Text(
                            item['label']!,
                            style: TextStyle(
                              color: isSelected
                                  ? Colors.black
                                  : const Color(0xFFA1A1AA),
                              fontSize: 12.5,
                              fontWeight: FontWeight.w600,
                            ),
                          ),
                        ),
                      ),
                    ),
                  ),
                );
              }).toList(),
            ),
            const SizedBox(height: 20),

            // 5. Clean Grouped Toggles
            Container(
              decoration: BoxDecoration(
                color: const Color(0xFF141416),
                borderRadius: BorderRadius.circular(16),
              ),
              child: Column(
                children: [
                  Padding(
                    padding: const EdgeInsets.symmetric(
                        horizontal: 16, vertical: 12),
                    child: Row(
                      children: [
                        const Expanded(
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              Text(
                                'Smaller Backing Vocals',
                                style: TextStyle(
                                  color: Colors.white,
                                  fontSize: 14,
                                  fontWeight: FontWeight.w500,
                                ),
                              ),
                              SizedBox(height: 2),
                              Text(
                                'Display bracketed vocals smaller and softer.',
                                style: TextStyle(
                                  color: Color(0xFF71717A),
                                  fontSize: 12,
                                ),
                              ),
                            ],
                          ),
                        ),
                        CupertinoSwitch(
                          value: autoBacking,
                          activeTrackColor: const Color(0xFF3B82F6),
                          onChanged: (val) =>
                              style.setAutoSmallerBackingVocals(val),
                        ),
                      ],
                    ),
                  ),
                  Divider(
                    color: Colors.white.withValues(alpha: 0.06),
                    height: 1,
                    indent: 16,
                    endIndent: 16,
                  ),
                  Padding(
                    padding: const EdgeInsets.symmetric(
                        horizontal: 16, vertical: 12),
                    child: Row(
                      children: [
                        const Expanded(
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              Text(
                                'Instrumental Interlude Dots',
                                style: TextStyle(
                                  color: Colors.white,
                                  fontSize: 14,
                                  fontWeight: FontWeight.w500,
                                ),
                              ),
                              SizedBox(height: 2),
                              Text(
                                'Show animated dots during instrumental breaks.',
                                style: TextStyle(
                                  color: Color(0xFF71717A),
                                  fontSize: 12,
                                ),
                              ),
                            ],
                          ),
                        ),
                        CupertinoSwitch(
                          value: showDots,
                          activeTrackColor: const Color(0xFF3B82F6),
                          onChanged: (val) =>
                              style.setShowInstrumentalDots(val),
                        ),
                      ],
                    ),
                  ),
                ],
              ),
            ),
            const SizedBox(height: 24),
          ],
        );
      },
    );
  }
}
