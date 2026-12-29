import 'dart:io';
import 'dart:math' as math;
import 'package:flutter/cupertino.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:shared_preferences/shared_preferences.dart';
import '../models/cloud_file.dart';
import '../services/cloud_state.dart';
import '../services/cloudex_office_engine.dart';
import '../services/system_notice_service.dart';
import '../widgets/liquid_glass.dart';

/// Built-in 100% offline CloudeX Office Suite (Word, Spreadsheet, Slides, PDF, Text/Code).
/// Supports viewing, inline editing, live spreadsheet formulas, and saving back to CloudeX Cloud.
class CloudeXOfficeScreen extends StatefulWidget {
  final File localFile;
  final String displayName;
  final String extension;
  final CloudFile? cloudFile;
  final CloudState? cloudState;
  final Future<void> Function()? onOpenExternal;

  const CloudeXOfficeScreen({
    super.key,
    required this.localFile,
    required this.displayName,
    required this.extension,
    this.cloudFile,
    this.cloudState,
    this.onOpenExternal,
  });

  @override
  State<CloudeXOfficeScreen> createState() => _CloudeXOfficeScreenState();
}

class _CloudeXOfficeScreenState extends State<CloudeXOfficeScreen> {
  static const MethodChannel _nativeChannel =
      MethodChannel('com.bytex.cloudex/audio_player');

  late final OfficeFileKind _kind;
  bool _loading = true;
  String? _error;
  bool _isEditing = false;
  bool _hasUnsavedChanges = false;
  bool _saving = false;
  bool _showSearch = false;
  final TextEditingController _searchCtrl = TextEditingController();
  String _searchQuery = '';

  // Word state
  OfficeDocument? _wordDoc;

  // Spreadsheet state
  OfficeWorkbook? _workbook;
  int _activeSheetIdx = 0;
  int _selectedRow = 0;
  int _selectedCol = 0;
  final TextEditingController _formulaCtrl = TextEditingController();

  // Presentation state
  OfficePresentation? _presentation;
  int _activeSlideIdx = 0;
  bool _presentFullscreen = false;
  final PageController _slidePageCtrl = PageController();

  // PDF state (Global PDF Reader with Liquid Glass & Zoom)
  int _pdfPageCount = 0;
  int _pdfCurrentPage = 0;
  double _pdfZoom = 1.0;
  int _pdfPointerCount = 0;
  bool _pdfIsPinching = false;
  Offset _pdfLastDoubleTapLocalPos = Offset.zero;
  int _pdfQuarterTurns = 0;
  bool get _pdfScrollLocked =>
      _pdfZoom > 1.02 || _pdfPointerCount >= 2 || _pdfIsPinching;
  bool _pdfDarkReading = false;
  bool _pdfSinglePageMode = false;
  bool _pdfShowHud = true;
  final Set<int> _pdfBookmarks = <int>{};
  final Map<int, Uint8List> _pdfPageCache = <int, Uint8List>{};
  final Set<int> _pdfPagesLoading = <int>{};
  final PageController _pdfPageCtrl = PageController();
  final ScrollController _pdfScrollCtrl = ScrollController();
  final TransformationController _pdfTransformCtrl = TransformationController();

  // Text / Code state
  final TextEditingController _textCtrl = TextEditingController();
  bool _monospaceText = false;

  bool get _canEdit {
    final ext = widget.extension.toLowerCase();
    return ext == 'docx' ||
        ext == 'xlsx' ||
        ext == 'csv' ||
        ext == 'tsv' ||
        ext == 'pptx' ||
        (_kind == OfficeFileKind.text && ext != 'rtf');
  }

  @override
  void initState() {
    super.initState();
    _kind = CloudeXOfficeEngine.classifyExtension(widget.extension);
    final ext = widget.extension.toLowerCase();
    _monospaceText = ext != 'txt' && ext != 'md' && ext != 'markdown' && ext != 'rtf';
    _loadDocument();
  }

  @override
  void dispose() {
    _searchCtrl.dispose();
    _formulaCtrl.dispose();
    _slidePageCtrl.dispose();
    _textCtrl.dispose();
    _pdfPageCtrl.dispose();
    _pdfScrollCtrl.dispose();
    _pdfTransformCtrl.dispose();
    super.dispose();
  }

  Future<void> _loadDocument() async {
    setState(() {
      _loading = true;
      _error = null;
    });
    try {
      switch (_kind) {
        case OfficeFileKind.word:
          _wordDoc = await CloudeXOfficeEngine.parseWordFile(widget.localFile);
          break;
        case OfficeFileKind.spreadsheet:
          _workbook =
              await CloudeXOfficeEngine.parseSpreadsheetFile(widget.localFile);
          _activeSheetIdx = 0;
          _selectCell(0, 0);
          break;
        case OfficeFileKind.presentation:
          _presentation =
              await CloudeXOfficeEngine.parsePresentationFile(widget.localFile);
          _activeSlideIdx = 0;
          break;
        case OfficeFileKind.pdf:
          final count = await _nativeChannel.invokeMethod<int>(
                'pdfGetPageCount',
                {'filePath': widget.localFile.path},
              ) ??
              0;
          _pdfPageCount = count;
          await _loadPdfBookmarks();
          if (_pdfPageCount > 0) {
            _requestPdfPage(0);
            if (_pdfPageCount > 1) _requestPdfPage(1);
          }
          break;
        case OfficeFileKind.text:
          _textCtrl.text =
              await CloudeXOfficeEngine.readTextFile(widget.localFile);
          break;
        case OfficeFileKind.unsupported:
          _error = 'Format .${widget.extension} is not supported natively.';
          break;
      }
    } catch (e) {
      _error = 'Failed to open document: $e';
    }
    if (mounted) {
      setState(() => _loading = false);
    }
  }

  Future<void> _requestPdfPage(int index) async {
    if (_pdfPageCache.containsKey(index) || _pdfPagesLoading.contains(index)) {
      return;
    }
    _pdfPagesLoading.add(index);
    try {
      final bytes = await _nativeChannel.invokeMethod<Uint8List>(
        'pdfRenderPage',
        {
          'filePath': widget.localFile.path,
          'pageIndex': index,
          'width': 1600,
        },
      );
      if (bytes != null && mounted) {
        // Keep cache bounded to 16 pages for crisp smooth browsing
        if (_pdfPageCache.length >= 16) {
          _pdfPageCache.remove(_pdfPageCache.keys.first);
        }
        setState(() => _pdfPageCache[index] = bytes);
      }
    } catch (_) {
    } finally {
      _pdfPagesLoading.remove(index);
    }
  }

  void _selectCell(int r, int c) {
    final wb = _workbook;
    if (wb == null || wb.sheets.isEmpty) return;
    final sheet = wb.sheets[_activeSheetIdx];
    _selectedRow = r;
    _selectedCol = c;
    _formulaCtrl.text = sheet.cellAt(r, c);
  }

  Future<void> _saveDocument() async {
    if (_saving || !_canEdit) return;
    setState(() => _saving = true);
    try {
      final ext = widget.extension.toLowerCase();
      if (_kind == OfficeFileKind.word && _wordDoc != null) {
        await CloudeXOfficeEngine.writeDocx(_wordDoc!, widget.localFile);
      } else if (_kind == OfficeFileKind.spreadsheet && _workbook != null) {
        if (ext == 'csv' || ext == 'tsv') {
          await CloudeXOfficeEngine.writeCsv(
            _workbook!.sheets[_activeSheetIdx],
            widget.localFile,
            sep: ext == 'tsv' ? '\t' : ',',
          );
        } else {
          await CloudeXOfficeEngine.writeXlsx(_workbook!, widget.localFile);
        }
      } else if (_kind == OfficeFileKind.presentation &&
          _presentation != null) {
        await CloudeXOfficeEngine.writePptx(_presentation!, widget.localFile);
      } else if (_kind == OfficeFileKind.text) {
        await widget.localFile.writeAsString(_textCtrl.text, flush: true);
      }

      // Sync saved file back to CloudeX Cloud if opened from Cloud
      if (widget.cloudState != null && widget.cloudFile != null) {
        await widget.cloudState!.uploadFile(
          file: widget.localFile,
          filename: widget.cloudFile!.filename,
          isVault: widget.cloudFile!.isVault,
        );
      }

      if (mounted) {
        setState(() => _hasUnsavedChanges = false);
        SystemNoticeService.instance.show(
          widget.cloudState != null
              ? '"${widget.displayName}" disimpan & disegerakkan ke CloudeX Cloud.'
              : '"${widget.displayName}" saved successfully.',
          type: SystemNoticeType.success,
        );
      }
    } catch (e) {
      if (mounted) {
        SystemNoticeService.instance.show(
          'Failed to save "${widget.displayName}": $e',
          type: SystemNoticeType.error,
        );
      }
    } finally {
      if (mounted) setState(() => _saving = false);
    }
  }

  Color _accentForKind() {
    switch (_kind) {
      case OfficeFileKind.word:
        return const Color(0xFF2563EB);
      case OfficeFileKind.spreadsheet:
        return const Color(0xFF16A34A);
      case OfficeFileKind.presentation:
        return const Color(0xFFEA580C);
      case OfficeFileKind.pdf:
        return const Color(0xFFDC2626);
      case OfficeFileKind.text:
      case OfficeFileKind.unsupported:
        return const Color(0xFF475569);
    }
  }

  String _badgeLabel() {
    switch (_kind) {
      case OfficeFileKind.word:
        return 'WORD';
      case OfficeFileKind.spreadsheet:
        return 'SHEET';
      case OfficeFileKind.presentation:
        return 'SLIDES';
      case OfficeFileKind.pdf:
        return 'PDF';
      case OfficeFileKind.text:
        return widget.extension.toUpperCase();
      case OfficeFileKind.unsupported:
        return 'FILE';
    }
  }

  String _subtitleText() {
    if (_hasUnsavedChanges) return 'Belum disimpan';
    switch (_kind) {
      case OfficeFileKind.word:
        final words = _wordDoc?.wordCount ?? 0;
        return _isEditing ? 'Mod Sunting · $words patah kata' : '$words patah kata';
      case OfficeFileKind.spreadsheet:
        final s = _workbook?.sheets.isNotEmpty == true
            ? _workbook!.sheets[_activeSheetIdx]
            : null;
        return s == null ? '' : '${s.rowCount} baris · ${s.colCount} lajur';
      case OfficeFileKind.presentation:
        final total = _presentation?.slides.length ?? 0;
        return total > 0 ? 'Slaid ${_activeSlideIdx + 1} / $total' : '';
      case OfficeFileKind.pdf:
        return '$_pdfPageCount pages';
      case OfficeFileKind.text:
        final chars = _textCtrl.text.length;
        return '$chars aksara';
      case OfficeFileKind.unsupported:
        return '';
    }
  }

  @override
  Widget build(BuildContext context) {
    final isDark = Theme.of(context).brightness == Brightness.dark;
    final bg = isDark ? const Color(0xFF0E0F12) : const Color(0xFFF3F4F6);
    final barBg = isDark ? const Color(0xFF16181D) : const Color(0xFFFFFFFF);
    final border = isDark ? const Color(0xFF272A33) : const Color(0xFFE5E7EB);
    final primaryText =
        isDark ? const Color(0xFFF4F4F6) : const Color(0xFF111827);
    final mutedText =
        isDark ? const Color(0xFF9CA3AF) : const Color(0xFF6B7280);
    final accent = _accentForKind();

    if (_presentFullscreen &&
        _kind == OfficeFileKind.presentation &&
        _presentation != null) {
      return _buildFullscreenPresentation();
    }

    return Scaffold(
      backgroundColor: bg,
      appBar: AppBar(
        backgroundColor: barBg,
        elevation: 0,
        scrolledUnderElevation: 0,
        surfaceTintColor: Colors.transparent,
        bottom: PreferredSize(
          preferredSize: Size.fromHeight(_showSearch ? 52 : 1),
          child: Column(
            children: [
              if (_showSearch)
                Padding(
                  padding: const EdgeInsets.fromLTRB(12, 0, 12, 8),
                  child: SizedBox(
                    height: 38,
                    child: TextField(
                      controller: _searchCtrl,
                      autofocus: true,
                      style: TextStyle(color: primaryText, fontSize: 13.5),
                      decoration: InputDecoration(
                        hintText: 'Search in document...',
                        hintStyle: TextStyle(color: mutedText, fontSize: 13),
                        prefixIcon:
                            Icon(CupertinoIcons.search, size: 17, color: mutedText),
                        suffixIcon: _searchQuery.isNotEmpty
                            ? IconButton(
                                icon: Icon(CupertinoIcons.xmark_circle_fill,
                                    size: 17, color: mutedText),
                                onPressed: () {
                                  _searchCtrl.clear();
                                  setState(() => _searchQuery = '');
                                },
                              )
                            : null,
                        filled: true,
                        fillColor: isDark
                            ? const Color(0xFF1F222A)
                            : const Color(0xFFF3F4F6),
                        contentPadding: const EdgeInsets.symmetric(vertical: 0),
                        border: OutlineInputBorder(
                          borderRadius: BorderRadius.circular(10),
                          borderSide: BorderSide.none,
                        ),
                      ),
                      onChanged: (v) => setState(() => _searchQuery = v.trim()),
                    ),
                  ),
                ),
              Divider(height: 1, thickness: 1, color: border),
            ],
          ),
        ),
        leading: IconButton(
          icon: Icon(CupertinoIcons.back, color: primaryText),
          onPressed: () => Navigator.of(context).pop(),
        ),
        titleSpacing: 0,
        title: Row(
          children: [
            Container(
              padding: const EdgeInsets.symmetric(horizontal: 7, vertical: 3),
              decoration: BoxDecoration(
                color: accent.withValues(alpha: isDark ? 0.22 : 0.12),
                borderRadius: BorderRadius.circular(6),
                border: Border.all(
                  color: accent.withValues(alpha: 0.35),
                  width: 0.8,
                ),
              ),
              child: Text(
                _badgeLabel(),
                style: TextStyle(
                  color: isDark ? accent.withValues(alpha: 0.95) : accent,
                  fontSize: 10,
                  fontWeight: FontWeight.w800,
                  letterSpacing: 0.4,
                ),
              ),
            ),
            const SizedBox(width: 9),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    widget.displayName,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: TextStyle(
                      color: primaryText,
                      fontSize: 14.5,
                      fontWeight: FontWeight.w600,
                    ),
                  ),
                  if (_subtitleText().isNotEmpty)
                    Text(
                      _subtitleText(),
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: TextStyle(
                        color: _hasUnsavedChanges ? accent : mutedText,
                        fontSize: 11.5,
                        fontWeight: _hasUnsavedChanges
                            ? FontWeight.w600
                            : FontWeight.w400,
                      ),
                    ),
                ],
              ),
            ),
          ],
        ),
        actions: [
          if (_kind == OfficeFileKind.word ||
              _kind == OfficeFileKind.spreadsheet ||
              _kind == OfficeFileKind.text)
            IconButton(
              tooltip: 'Search',
              icon: Icon(
                _showSearch ? CupertinoIcons.xmark : CupertinoIcons.search,
                size: 20,
                color: primaryText,
              ),
              onPressed: () {
                setState(() {
                  _showSearch = !_showSearch;
                  if (!_showSearch) {
                    _searchCtrl.clear();
                    _searchQuery = '';
                  }
                });
              },
            ),
          if (_canEdit && !_loading && _error == null)
            IconButton(
              tooltip: _isEditing ? 'Mod Baca' : 'Sunting',
              icon: Icon(
                _isEditing
                    ? CupertinoIcons.eye
                    : CupertinoIcons.pencil_outline,
                size: 20,
                color: _isEditing ? accent : primaryText,
              ),
              onPressed: () => setState(() => _isEditing = !_isEditing),
            ),
          if (_hasUnsavedChanges && _canEdit)
            IconButton(
              tooltip: 'Save',
              icon: _saving
                  ? SizedBox(
                      width: 18,
                      height: 18,
                      child: CircularProgressIndicator(
                        strokeWidth: 2,
                        color: accent,
                      ),
                    )
                  : Icon(CupertinoIcons.floppy_disk, size: 21, color: accent),
              onPressed: _saving ? null : _saveDocument,
            ),
          if (widget.onOpenExternal != null)
            IconButton(
              tooltip: 'Buka dalam app luar',
              icon: Icon(
                CupertinoIcons.arrow_up_right_square,
                size: 20,
                color: mutedText,
              ),
              onPressed: widget.onOpenExternal,
            ),
        ],
      ),
      body: _buildBody(isDark, primaryText, mutedText, border, accent),
    );
  }

  Widget _buildBody(
    bool isDark,
    Color primaryText,
    Color mutedText,
    Color border,
    Color accent,
  ) {
    if (_loading) {
      return Center(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            CircularProgressIndicator(color: accent, strokeWidth: 2.5),
            const SizedBox(height: 14),
            Text(
              'Membuka ${widget.displayName}...',
              style: TextStyle(color: mutedText, fontSize: 13.5),
            ),
          ],
        ),
      );
    }

    if (_error != null) {
      return Center(
        child: Padding(
          padding: const EdgeInsets.all(24),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              Icon(CupertinoIcons.doc_text, size: 44, color: mutedText),
              const SizedBox(height: 12),
              Text(
                _error!,
                textAlign: TextAlign.center,
                style: TextStyle(color: primaryText, fontSize: 14),
              ),
              if (widget.onOpenExternal != null) ...[
                const SizedBox(height: 16),
                FilledButton.icon(
                  onPressed: widget.onOpenExternal,
                  icon: const Icon(CupertinoIcons.arrow_up_right_square, size: 18),
                  label: const Text('Open in External App'),
                ),
              ],
            ],
          ),
        ),
      );
    }

    switch (_kind) {
      case OfficeFileKind.word:
        return _buildWordView(isDark, primaryText, mutedText, border, accent);
      case OfficeFileKind.spreadsheet:
        return _buildSpreadsheetView(isDark, primaryText, mutedText, border, accent);
      case OfficeFileKind.presentation:
        return _buildPresentationView(isDark, primaryText, mutedText, border, accent);
      case OfficeFileKind.pdf:
        return _buildPdfView(isDark, mutedText, border);
      case OfficeFileKind.text:
        return _buildTextView(isDark, primaryText, mutedText, border, accent);
      case OfficeFileKind.unsupported:
        return const SizedBox.shrink();
    }
  }

  // ---------------------------------------------------------------------------
  // WORD VIEW / EDITOR
  // ---------------------------------------------------------------------------

  Widget _buildWordView(
    bool isDark,
    Color primaryText,
    Color mutedText,
    Color border,
    Color accent,
  ) {
    final doc = _wordDoc;
    if (doc == null) return const SizedBox.shrink();

    final paperBg = isDark ? const Color(0xFF181A20) : const Color(0xFFFFFFFF);
    final queryLower = _searchQuery.toLowerCase();

    return Column(
      children: [
        if (_isEditing)
          Container(
            padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
            decoration: BoxDecoration(
              color: isDark ? const Color(0xFF16181D) : Colors.white,
              border: Border(bottom: BorderSide(color: border)),
            ),
            child: SingleChildScrollView(
              scrollDirection: Axis.horizontal,
              child: Row(
                children: [
                  _toolbarChip(
                    icon: CupertinoIcons.add,
                    label: 'Perenggan',
                    color: accent,
                    onTap: () {
                      setState(() {
                        doc.blocks.add(OfficeParagraphBlock(
                          runs: [OfficeTextRun(text: 'Perenggan baharu')],
                        ));
                        _hasUnsavedChanges = true;
                      });
                    },
                  ),
                  const SizedBox(width: 8),
                  _toolbarChip(
                    icon: CupertinoIcons.textformat_size,
                    label: 'Tajuk',
                    color: accent,
                    onTap: () {
                      setState(() {
                        doc.blocks.add(OfficeParagraphBlock(
                          headingLevel: 2,
                          runs: [OfficeTextRun(text: 'Tajuk Baharu', bold: true)],
                        ));
                        _hasUnsavedChanges = true;
                      });
                    },
                  ),
                  const SizedBox(width: 8),
                  _toolbarChip(
                    icon: CupertinoIcons.list_bullet,
                    label: 'Senarai',
                    color: accent,
                    onTap: () {
                      setState(() {
                        doc.blocks.add(OfficeParagraphBlock(
                          isListItem: true,
                          runs: [OfficeTextRun(text: 'Item senarai')],
                        ));
                        _hasUnsavedChanges = true;
                      });
                    },
                  ),
                ],
              ),
            ),
          ),
        Expanded(
          child: InteractiveViewer(
            minScale: 0.8,
            maxScale: 2.5,
            child: SingleChildScrollView(
              padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 18),
              child: Center(
                child: ConstrainedBox(
                  constraints: const BoxConstraints(maxWidth: 740),
                  child: Container(
                    width: double.infinity,
                    padding: const EdgeInsets.symmetric(
                      horizontal: 22,
                      vertical: 26,
                    ),
                    decoration: BoxDecoration(
                      color: paperBg,
                      borderRadius: BorderRadius.circular(14),
                      border: Border.all(color: border),
                    ),
                    child: doc.blocks.isEmpty
                        ? Text(
                            'Empty document. Tap the pencil icon to start writing.',
                            style: TextStyle(color: mutedText, fontSize: 14),
                          )
                        : Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              for (int i = 0; i < doc.blocks.length; i++)
                                _buildWordBlock(
                                  doc.blocks[i],
                                  i,
                                  isDark,
                                  primaryText,
                                  mutedText,
                                  border,
                                  accent,
                                  queryLower,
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
    );
  }

  Widget _buildWordBlock(
    OfficeBlock block,
    int index,
    bool isDark,
    Color primaryText,
    Color mutedText,
    Color border,
    Color accent,
    String queryLower,
  ) {
    if (block is OfficeImageBlock) {
      return Padding(
        padding: const EdgeInsets.symmetric(vertical: 10),
        child: ClipRRect(
          borderRadius: BorderRadius.circular(8),
          child: Image.memory(
            block.bytes,
            fit: BoxFit.contain,
            errorBuilder: (_, __, ___) => Text(
              '[Imej: ${block.name}]',
              style: TextStyle(color: mutedText, fontSize: 12),
            ),
          ),
        ),
      );
    }

    if (block is OfficeTableBlock) {
      return Padding(
        padding: const EdgeInsets.symmetric(vertical: 10),
        child: SingleChildScrollView(
          scrollDirection: Axis.horizontal,
          child: Table(
            defaultColumnWidth: const IntrinsicColumnWidth(),
            border: TableBorder.all(color: border, width: 1),
            children: [
              for (int r = 0; r < block.rows.length; r++)
                TableRow(
                  decoration: BoxDecoration(
                    color: r == 0
                        ? accent.withValues(alpha: isDark ? 0.16 : 0.08)
                        : Colors.transparent,
                  ),
                  children: [
                    for (final cell in block.rows[r])
                      Padding(
                        padding: const EdgeInsets.symmetric(
                          horizontal: 10,
                          vertical: 8,
                        ),
                        child: Text(
                          cell,
                          style: TextStyle(
                            color: primaryText,
                            fontSize: 13.5,
                            fontWeight:
                                r == 0 ? FontWeight.w700 : FontWeight.w400,
                          ),
                        ),
                      ),
                  ],
                ),
            ],
          ),
        ),
      );
    }

    final para = block as OfficeParagraphBlock;
    final double fontSize = para.headingLevel == 1
        ? 22
        : (para.headingLevel == 2 ? 18 : (para.headingLevel == 3 ? 16 : 15));
    final align = para.alignment == 'center'
        ? TextAlign.center
        : (para.alignment == 'right' ? TextAlign.right : TextAlign.left);

    if (_isEditing) {
      return Padding(
        padding: const EdgeInsets.only(bottom: 10),
        child: Row(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            if (para.isListItem)
              Padding(
                padding: const EdgeInsets.only(top: 10, right: 6),
                child: Text('•', style: TextStyle(color: accent, fontSize: 16)),
              ),
            Expanded(
              child: TextFormField(
                key: ValueKey('para_$index'),
                initialValue: para.plainText,
                maxLines: null,
                style: TextStyle(
                  color: primaryText,
                  fontSize: fontSize,
                  fontWeight:
                      para.headingLevel > 0 ? FontWeight.w700 : FontWeight.w400,
                  height: 1.45,
                ),
                decoration: InputDecoration(
                  isDense: true,
                  contentPadding:
                      const EdgeInsets.symmetric(horizontal: 10, vertical: 8),
                  filled: true,
                  fillColor: isDark
                      ? const Color(0xFF22252E)
                      : const Color(0xFFF9FAFB),
                  border: OutlineInputBorder(
                    borderRadius: BorderRadius.circular(8),
                    borderSide: BorderSide(color: border),
                  ),
                ),
                onChanged: (val) {
                  final wasBold =
                      para.runs.isNotEmpty && para.runs.first.bold;
                  para.runs = [OfficeTextRun(text: val, bold: wasBold)];
                  if (!_hasUnsavedChanges) {
                    setState(() => _hasUnsavedChanges = true);
                  }
                },
              ),
            ),
            IconButton(
              icon: Icon(CupertinoIcons.trash, size: 17, color: mutedText),
              onPressed: () {
                setState(() {
                  _wordDoc?.blocks.removeAt(index);
                  _hasUnsavedChanges = true;
                });
              },
            ),
          ],
        ),
      );
    }

    final matchesSearch = queryLower.isNotEmpty &&
        para.plainText.toLowerCase().contains(queryLower);

    return Container(
      width: double.infinity,
      margin: EdgeInsets.only(bottom: para.headingLevel > 0 ? 10 : 8),
      padding: matchesSearch
          ? const EdgeInsets.symmetric(horizontal: 6, vertical: 4)
          : EdgeInsets.zero,
      decoration: matchesSearch
          ? BoxDecoration(
              color: const Color(0xFFFACC15).withValues(alpha: 0.25),
              borderRadius: BorderRadius.circular(6),
            )
          : null,
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          if (para.isListItem)
            Padding(
              padding: const EdgeInsets.only(right: 8, top: 2),
              child: Text('•',
                  style: TextStyle(
                      color: accent,
                      fontSize: fontSize,
                      fontWeight: FontWeight.w700)),
            ),
          Expanded(
            child: RichText(
              textAlign: align,
              text: TextSpan(
                style: TextStyle(
                  color: primaryText,
                  fontSize: fontSize,
                  height: 1.5,
                  fontWeight:
                      para.headingLevel > 0 ? FontWeight.w700 : FontWeight.w400,
                ),
                children: [
                  for (final r in para.runs)
                    TextSpan(
                      text: r.text,
                      style: TextStyle(
                        fontWeight: (r.bold || para.headingLevel > 0)
                            ? FontWeight.w700
                            : FontWeight.w400,
                        fontStyle:
                            r.italic ? FontStyle.italic : FontStyle.normal,
                        decoration: r.underline
                            ? TextDecoration.underline
                            : TextDecoration.none,
                      ),
                    ),
                ],
              ),
            ),
          ),
        ],
      ),
    );
  }

  // ---------------------------------------------------------------------------
  // SPREADSHEET VIEW / EDITOR (WITH LIVE FORMULA BAR)
  // ---------------------------------------------------------------------------

  Widget _buildSpreadsheetView(
    bool isDark,
    Color primaryText,
    Color mutedText,
    Color border,
    Color accent,
  ) {
    final wb = _workbook;
    if (wb == null || wb.sheets.isEmpty) return const SizedBox.shrink();
    final sheet = wb.sheets[_activeSheetIdx];
    final rowCount = sheet.rowCount < 12 ? 12 : sheet.rowCount;
    final colCount = sheet.colCount < 6 ? 6 : sheet.colCount;
    final headerBg = isDark ? const Color(0xFF1B1E26) : const Color(0xFFF3F4F6);
    final cellBg = isDark ? const Color(0xFF13151B) : const Color(0xFFFFFFFF);
    final queryLower = _searchQuery.toLowerCase();

    final cellRef =
        '${OfficeSheet.columnLabel(_selectedCol)}${_selectedRow + 1}';

    return Column(
      children: [
        // Formula Bar (fx)
        Container(
          padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 7),
          decoration: BoxDecoration(
            color: isDark ? const Color(0xFF16181D) : Colors.white,
            border: Border(bottom: BorderSide(color: border)),
          ),
          child: Row(
            children: [
              Container(
                padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 5),
                decoration: BoxDecoration(
                  color: accent.withValues(alpha: isDark ? 0.20 : 0.12),
                  borderRadius: BorderRadius.circular(6),
                ),
                child: Text(
                  cellRef,
                  style: TextStyle(
                    color: accent,
                    fontSize: 12,
                    fontWeight: FontWeight.w700,
                    fontFamily: 'monospace',
                  ),
                ),
              ),
              const SizedBox(width: 8),
              Text(
                'fx',
                style: TextStyle(
                  color: mutedText,
                  fontSize: 13,
                  fontStyle: FontStyle.italic,
                  fontWeight: FontWeight.w700,
                ),
              ),
              const SizedBox(width: 8),
              Expanded(
                child: TextField(
                  controller: _formulaCtrl,
                  readOnly: !_isEditing,
                  style: TextStyle(
                    color: primaryText,
                    fontSize: 13.5,
                    fontFamily: 'monospace',
                  ),
                  decoration: InputDecoration(
                    isDense: true,
                    hintText: _isEditing
                        ? 'Value or formula (e.g. =SUM(A1:A5))'
                        : 'Tap the pencil icon to edit cell',
                    hintStyle: TextStyle(color: mutedText, fontSize: 12.5),
                    border: InputBorder.none,
                  ),
                  onSubmitted: (v) {
                    if (!_isEditing) return;
                    setState(() {
                      sheet.setCell(_selectedRow, _selectedCol, v);
                      _hasUnsavedChanges = true;
                    });
                  },
                  onChanged: (v) {
                    if (!_isEditing) return;
                    setState(() {
                      sheet.setCell(_selectedRow, _selectedCol, v);
                      _hasUnsavedChanges = true;
                    });
                  },
                ),
              ),
              if (_isEditing) ...[
                _toolbarChip(
                  icon: CupertinoIcons.add,
                  label: 'Baris',
                  color: accent,
                  onTap: () {
                    setState(() {
                      sheet.rows.add(List.filled(colCount, ''));
                      _hasUnsavedChanges = true;
                    });
                  },
                ),
              ],
            ],
          ),
        ),
        // Two-way scrollable data grid
        Expanded(
          child: SingleChildScrollView(
            scrollDirection: Axis.horizontal,
            child: SizedBox(
              width: 44 + colCount * 116.0,
              child: ListView.builder(
                itemCount: rowCount + 1,
                itemBuilder: (context, rIdx) {
                  if (rIdx == 0) {
                    return Row(
                      children: [
                        Container(
                          width: 44,
                          height: 32,
                          alignment: Alignment.center,
                          decoration: BoxDecoration(
                            color: headerBg,
                            border: Border.all(color: border, width: 0.5),
                          ),
                          child: Text('#',
                              style: TextStyle(
                                  color: mutedText,
                                  fontSize: 11,
                                  fontWeight: FontWeight.w700)),
                        ),
                        for (int c = 0; c < colCount; c++)
                          Container(
                            width: 116,
                            height: 32,
                            alignment: Alignment.center,
                            decoration: BoxDecoration(
                              color: c == _selectedCol
                                  ? accent.withValues(alpha: 0.14)
                                  : headerBg,
                              border: Border.all(color: border, width: 0.5),
                            ),
                            child: Text(
                              OfficeSheet.columnLabel(c),
                              style: TextStyle(
                                color: c == _selectedCol ? accent : mutedText,
                                fontSize: 12,
                                fontWeight: FontWeight.w700,
                              ),
                            ),
                          ),
                      ],
                    );
                  }
                  final row = rIdx - 1;
                  return Row(
                    children: [
                      Container(
                        width: 44,
                        height: 36,
                        alignment: Alignment.center,
                        decoration: BoxDecoration(
                          color: row == _selectedRow
                              ? accent.withValues(alpha: 0.14)
                              : headerBg,
                          border: Border.all(color: border, width: 0.5),
                        ),
                        child: Text(
                          '${row + 1}',
                          style: TextStyle(
                            color: row == _selectedRow ? accent : mutedText,
                            fontSize: 11.5,
                            fontWeight: FontWeight.w600,
                          ),
                        ),
                      ),
                      for (int c = 0; c < colCount; c++)
                        _buildSpreadsheetCell(
                          sheet,
                          row,
                          c,
                          cellBg,
                          primaryText,
                          border,
                          accent,
                          queryLower,
                        ),
                    ],
                  );
                },
              ),
            ),
          ),
        ),
        // Bottom Sheet Tabs
        Container(
          height: 44,
          padding: const EdgeInsets.symmetric(horizontal: 10),
          decoration: BoxDecoration(
            color: isDark ? const Color(0xFF16181D) : Colors.white,
            border: Border(top: BorderSide(color: border)),
          ),
          child: ListView.separated(
            scrollDirection: Axis.horizontal,
            itemCount: wb.sheets.length,
            separatorBuilder: (_, __) => const SizedBox(width: 6),
            itemBuilder: (_, idx) {
              final active = idx == _activeSheetIdx;
              return Center(
                child: InkWell(
                  borderRadius: BorderRadius.circular(8),
                  onTap: () => setState(() {
                    _activeSheetIdx = idx;
                    _selectCell(0, 0);
                  }),
                  child: Container(
                    padding:
                        const EdgeInsets.symmetric(horizontal: 12, vertical: 6),
                    decoration: BoxDecoration(
                      color: active
                          ? accent.withValues(alpha: isDark ? 0.22 : 0.12)
                          : Colors.transparent,
                      borderRadius: BorderRadius.circular(8),
                      border: Border.all(
                        color: active ? accent.withValues(alpha: 0.5) : border,
                      ),
                    ),
                    child: Text(
                      wb.sheets[idx].name,
                      style: TextStyle(
                        color: active ? accent : mutedText,
                        fontSize: 12.5,
                        fontWeight: active ? FontWeight.w700 : FontWeight.w500,
                      ),
                    ),
                  ),
                ),
              );
            },
          ),
        ),
      ],
    );
  }

  Widget _buildSpreadsheetCell(
    OfficeSheet sheet,
    int row,
    int col,
    Color cellBg,
    Color primaryText,
    Color border,
    Color accent,
    String queryLower,
  ) {
    final selected = row == _selectedRow && col == _selectedCol;
    final display = sheet.evaluateCell(row, col);
    final isNumeric = double.tryParse(display) != null;
    final matches =
        queryLower.isNotEmpty && display.toLowerCase().contains(queryLower);

    return GestureDetector(
      onTap: () => setState(() => _selectCell(row, col)),
      child: Container(
        width: 116,
        height: 36,
        padding: const EdgeInsets.symmetric(horizontal: 8),
        alignment: isNumeric ? Alignment.centerRight : Alignment.centerLeft,
        decoration: BoxDecoration(
          color: matches
              ? const Color(0xFFFACC15).withValues(alpha: 0.28)
              : (selected ? accent.withValues(alpha: 0.10) : cellBg),
          border: Border.all(
            color: selected ? accent : border,
            width: selected ? 1.5 : 0.5,
          ),
        ),
        child: Text(
          display,
          maxLines: 1,
          overflow: TextOverflow.ellipsis,
          style: TextStyle(
            color: primaryText,
            fontSize: 13,
            fontWeight: row == 0 ? FontWeight.w600 : FontWeight.w400,
          ),
        ),
      ),
    );
  }

  // ---------------------------------------------------------------------------
  // PRESENTATION VIEW / EDITOR
  // ---------------------------------------------------------------------------

  Widget _buildPresentationView(
    bool isDark,
    Color primaryText,
    Color mutedText,
    Color border,
    Color accent,
  ) {
    final pres = _presentation;
    if (pres == null || pres.slides.isEmpty) return const SizedBox.shrink();

    return Column(
      children: [
        Padding(
          padding: const EdgeInsets.fromLTRB(14, 10, 14, 4),
          child: Row(
            children: [
              Text(
                'Slaid ${_activeSlideIdx + 1} daripada ${pres.slides.length}',
                style: TextStyle(
                    color: mutedText,
                    fontSize: 12.5,
                    fontWeight: FontWeight.w600),
              ),
              const Spacer(),
              if (_isEditing)
                _toolbarChip(
                  icon: CupertinoIcons.add,
                  label: 'Slaid',
                  color: accent,
                  onTap: () {
                    setState(() {
                      pres.slides.add(OfficeSlide(
                        title: 'Slaid ${pres.slides.length + 1}',
                        bodyLines: ['Isi penting pertama'],
                      ));
                      _activeSlideIdx = pres.slides.length - 1;
                      _hasUnsavedChanges = true;
                    });
                    _slidePageCtrl.jumpToPage(_activeSlideIdx);
                  },
                ),
              const SizedBox(width: 8),
              _toolbarChip(
                icon: CupertinoIcons.play_fill,
                label: 'Bentang',
                color: accent,
                onTap: () => setState(() => _presentFullscreen = true),
              ),
            ],
          ),
        ),
        Expanded(
          child: PageView.builder(
            controller: _slidePageCtrl,
            itemCount: pres.slides.length,
            onPageChanged: (i) => setState(() => _activeSlideIdx = i),
            itemBuilder: (_, idx) {
              final slide = pres.slides[idx];
              return Center(
                child: Padding(
                  padding: const EdgeInsets.all(14),
                  child: AspectRatio(
                    aspectRatio: 16 / 9,
                    child: _buildSlideCard(
                      slide,
                      idx,
                      isDark,
                      primaryText,
                      mutedText,
                      border,
                      accent,
                    ),
                  ),
                ),
              );
            },
          ),
        ),
        // Bottom slide thumbnail strip
        SizedBox(
          height: 76,
          child: ListView.separated(
            scrollDirection: Axis.horizontal,
            padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 10),
            itemCount: pres.slides.length,
            separatorBuilder: (_, __) => const SizedBox(width: 8),
            itemBuilder: (_, idx) {
              final active = idx == _activeSlideIdx;
              return GestureDetector(
                onTap: () {
                  setState(() => _activeSlideIdx = idx);
                  _slidePageCtrl.animateToPage(
                    idx,
                    duration: const Duration(milliseconds: 220),
                    curve: Curves.easeOutCubic,
                  );
                },
                child: Container(
                  width: 96,
                  padding: const EdgeInsets.all(6),
                  decoration: BoxDecoration(
                    color: isDark ? const Color(0xFF1B1E26) : Colors.white,
                    borderRadius: BorderRadius.circular(8),
                    border: Border.all(
                      color: active ? accent : border,
                      width: active ? 2 : 1,
                    ),
                  ),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        '${idx + 1}',
                        style: TextStyle(
                          color: active ? accent : mutedText,
                          fontSize: 10,
                          fontWeight: FontWeight.w700,
                        ),
                      ),
                      const SizedBox(height: 2),
                      Expanded(
                        child: Text(
                          pres.slides[idx].title,
                          maxLines: 2,
                          overflow: TextOverflow.ellipsis,
                          style: TextStyle(color: primaryText, fontSize: 10),
                        ),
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
  }

  Widget _buildSlideCard(
    OfficeSlide slide,
    int idx,
    bool isDark,
    Color primaryText,
    Color mutedText,
    Color border,
    Color accent,
  ) {
    final cardBg = isDark ? const Color(0xFF181A22) : const Color(0xFFFFFFFF);
    return Container(
      padding: const EdgeInsets.all(20),
      decoration: BoxDecoration(
        color: cardBg,
        borderRadius: BorderRadius.circular(14),
        border: Border.all(color: border),
      ),
      child: SingleChildScrollView(
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            if (_isEditing)
              TextFormField(
                key: ValueKey('slide_title_$idx'),
                initialValue: slide.title,
                style: TextStyle(
                  color: primaryText,
                  fontSize: 20,
                  fontWeight: FontWeight.w800,
                ),
                decoration: const InputDecoration(
                  isDense: true,
                  border: UnderlineInputBorder(),
                  hintText: 'Tajuk Slaid',
                ),
                onChanged: (v) {
                  slide.title = v;
                  if (!_hasUnsavedChanges) {
                    setState(() => _hasUnsavedChanges = true);
                  }
                },
              )
            else
              Text(
                slide.title,
                style: TextStyle(
                  color: primaryText,
                  fontSize: 20,
                  fontWeight: FontWeight.w800,
                  letterSpacing: -0.3,
                ),
              ),
            const SizedBox(height: 12),
            if (_isEditing)
              TextFormField(
                key: ValueKey('slide_body_$idx'),
                initialValue: slide.bodyLines.join('\n'),
                maxLines: null,
                style: TextStyle(color: primaryText, fontSize: 14, height: 1.5),
                decoration: InputDecoration(
                  hintText: 'One line per bullet point...',
                  hintStyle: TextStyle(color: mutedText),
                  border: OutlineInputBorder(
                    borderRadius: BorderRadius.circular(8),
                  ),
                ),
                onChanged: (v) {
                  slide.bodyLines = v
                      .split('\n')
                      .where((l) => l.trim().isNotEmpty)
                      .toList();
                  if (!_hasUnsavedChanges) {
                    setState(() => _hasUnsavedChanges = true);
                  }
                },
              )
            else
              for (final line in slide.bodyLines)
                Padding(
                  padding: const EdgeInsets.only(bottom: 7),
                  child: Row(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text('• ',
                          style: TextStyle(
                              color: accent,
                              fontSize: 14.5,
                              fontWeight: FontWeight.w700)),
                      Expanded(
                        child: Text(
                          line,
                          style: TextStyle(
                            color: primaryText,
                            fontSize: 14.5,
                            height: 1.4,
                          ),
                        ),
                      ),
                    ],
                  ),
                ),
            if (slide.images.isNotEmpty) ...[
              const SizedBox(height: 10),
              ClipRRect(
                borderRadius: BorderRadius.circular(8),
                child: Image.memory(
                  slide.images.first,
                  height: 140,
                  fit: BoxFit.contain,
                ),
              ),
            ],
          ],
        ),
      ),
    );
  }

  Widget _buildFullscreenPresentation() {
    final pres = _presentation!;
    return Scaffold(
      backgroundColor: Colors.black,
      body: SafeArea(
        child: Stack(
          children: [
            PageView.builder(
              controller: PageController(initialPage: _activeSlideIdx),
              itemCount: pres.slides.length,
              onPageChanged: (i) => setState(() => _activeSlideIdx = i),
              itemBuilder: (_, idx) => Center(
                child: Padding(
                  padding: const EdgeInsets.all(20),
                  child: AspectRatio(
                    aspectRatio: 16 / 9,
                    child: _buildSlideCard(
                      pres.slides[idx],
                      idx,
                      true,
                      Colors.white,
                      Colors.white60,
                      Colors.white24,
                      const Color(0xFFEA580C),
                    ),
                  ),
                ),
              ),
            ),
            Positioned(
              top: 12,
              right: 12,
              child: IconButton(
                style: IconButton.styleFrom(backgroundColor: Colors.white12),
                icon: const Icon(CupertinoIcons.xmark, color: Colors.white),
                onPressed: () => setState(() => _presentFullscreen = false),
              ),
            ),
            Positioned(
              bottom: 16,
              left: 0,
              right: 0,
              child: Center(
                child: Container(
                  padding:
                      const EdgeInsets.symmetric(horizontal: 12, vertical: 5),
                  decoration: BoxDecoration(
                    color: Colors.white12,
                    borderRadius: BorderRadius.circular(20),
                  ),
                  child: Text(
                    '${_activeSlideIdx + 1} / ${pres.slides.length}',
                    style: const TextStyle(
                      color: Colors.white,
                      fontSize: 12.5,
                      fontWeight: FontWeight.w600,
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

  // ---------------------------------------------------------------------------
  // PDF VIEWER (GLOBAL PRO PDF READER WITH LIQUID GLASS & ZOOM)
  // ---------------------------------------------------------------------------

  String get _pdfBookmarkPrefKey =>
      'cdx_pdf_bm_${widget.displayName.toLowerCase().hashCode}';

  Future<void> _loadPdfBookmarks() async {
    try {
      final prefs = await SharedPreferences.getInstance();
      final saved = prefs.getStringList(_pdfBookmarkPrefKey) ?? const [];
      _pdfBookmarks
        ..clear()
        ..addAll(saved.map((e) => int.tryParse(e) ?? -1).where((i) => i >= 0));
    } catch (_) {}
  }

  Future<void> _togglePdfBookmark(int pageIndex) async {
    HapticFeedback.selectionClick();
    setState(() {
      if (_pdfBookmarks.contains(pageIndex)) {
        _pdfBookmarks.remove(pageIndex);
      } else {
        _pdfBookmarks.add(pageIndex);
      }
    });
    try {
      final prefs = await SharedPreferences.getInstance();
      await prefs.setStringList(
        _pdfBookmarkPrefKey,
        _pdfBookmarks.map((e) => e.toString()).toList(),
      );
    } catch (_) {}
  }

  void _setPdfZoom(double nextScale) {
    final clamped = nextScale.clamp(0.4, 5.0);
    setState(() {
      _pdfZoom = clamped;
      if ((clamped - 1.0).abs() <= 0.02) {
        _pdfZoom = 1.0;
        _pdfTransformCtrl.value = Matrix4.identity();
      } else {
        final size = MediaQuery.sizeOf(context);
        final cx = size.width * 0.5;
        final cy = size.height * 0.42;
        final dx = cx * (1.0 - clamped);
        final dy = cy * (1.0 - clamped);
        _pdfTransformCtrl.value =
            Matrix4.diagonal3Values(clamped, clamped, 1.0)
              ..setTranslationRaw(dx, dy, 0.0);
      }
    });
  }

  void _jumpToPdfPage(int targetIndex) {
    if (_pdfPageCount <= 0) return;
    final idx = targetIndex.clamp(0, _pdfPageCount - 1);
    setState(() => _pdfCurrentPage = idx);
    _requestPdfPage(idx);
    if (idx + 1 < _pdfPageCount) _requestPdfPage(idx + 1);
    if (_pdfSinglePageMode) {
      if (_pdfPageCtrl.hasClients) {
        _pdfPageCtrl.animateToPage(
          idx,
          duration: const Duration(milliseconds: 240),
          curve: Curves.easeOutCubic,
        );
      }
    } else if (_pdfScrollCtrl.hasClients) {
      final maxExt = _pdfScrollCtrl.position.maxScrollExtent;
      final frac = _pdfPageCount > 1 ? idx / (_pdfPageCount - 1) : 0.0;
      _pdfScrollCtrl.animateTo(
        (maxExt * frac).clamp(0.0, maxExt),
        duration: const Duration(milliseconds: 280),
        curve: Curves.easeOutCubic,
      );
    }
  }

  void _showPdfJumpDialog(bool isDark) {
    final ctrl = TextEditingController(text: '${_pdfCurrentPage + 1}');
    showDialog<void>(
      context: context,
      builder: (ctx) => AlertDialog(
        backgroundColor: isDark ? const Color(0xFF16181F) : Colors.white,
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(20)),
        title: Text(
          'Jump to Page (1–$_pdfPageCount)',
          style: TextStyle(
            fontSize: 16,
            fontWeight: FontWeight.w700,
            color: isDark ? Colors.white : const Color(0xFF111827),
          ),
        ),
        content: TextField(
          controller: ctrl,
          autofocus: true,
          keyboardType: TextInputType.number,
          style: TextStyle(color: isDark ? Colors.white : Colors.black),
          decoration: InputDecoration(
            hintText: 'Page number',
            border: OutlineInputBorder(borderRadius: BorderRadius.circular(12)),
          ),
          onSubmitted: (v) {
            final n = int.tryParse(v.trim());
            Navigator.pop(ctx);
            if (n != null) _jumpToPdfPage(n - 1);
          },
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(ctx),
            child: const Text('Cancel'),
          ),
          FilledButton(
            onPressed: () {
              final n = int.tryParse(ctrl.text.trim());
              Navigator.pop(ctx);
              if (n != null) _jumpToPdfPage(n - 1);
            },
            child: const Text('Go'),
          ),
        ],
      ),
    );
  }

  void _showPdfPagesAndBookmarksSheet(bool isDark) {
    showModalBottomSheet<void>(
      context: context,
      isScrollControlled: true,
      backgroundColor: Colors.transparent,
      builder: (ctx) {
        final sortedBookmarks = _pdfBookmarks.toList()..sort();
        return DraggableScrollableSheet(
          initialChildSize: 0.68,
          minChildSize: 0.4,
          maxChildSize: 0.9,
          builder: (_, sc) => LiquidGlass(
            materialLevel: 3,
            blur: 24,
            borderRadius: const BorderRadius.vertical(top: Radius.circular(26)),
            padding: const EdgeInsets.fromLTRB(16, 12, 16, 16),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Center(
                  child: Container(
                    width: 38,
                    height: 4,
                    decoration: BoxDecoration(
                      color: isDark ? Colors.white24 : Colors.black26,
                      borderRadius: BorderRadius.circular(99),
                    ),
                  ),
                ),
                const SizedBox(height: 12),
                Row(
                  children: [
                    Text(
                      'Pages & Bookmarks',
                      style: TextStyle(
                        fontSize: 17,
                        fontWeight: FontWeight.w700,
                        color: isDark ? Colors.white : const Color(0xFF111827),
                      ),
                    ),
                    const Spacer(),
                    Text(
                      '$_pdfPageCount pages',
                      style: TextStyle(
                        fontSize: 12,
                        color: isDark ? Colors.white60 : Colors.black54,
                      ),
                    ),
                  ],
                ),
                if (sortedBookmarks.isNotEmpty) ...[
                  const SizedBox(height: 10),
                  SizedBox(
                    height: 34,
                    child: ListView.separated(
                      scrollDirection: Axis.horizontal,
                      itemCount: sortedBookmarks.length,
                      separatorBuilder: (_, __) => const SizedBox(width: 8),
                      itemBuilder: (_, i) {
                        final p = sortedBookmarks[i];
                        return ActionChip(
                          avatar: const Icon(CupertinoIcons.bookmark_fill,
                              size: 14, color: Color(0xFFF59E0B)),
                          label: Text('Page ${p + 1}'),
                          onPressed: () {
                            Navigator.pop(ctx);
                            _jumpToPdfPage(p);
                          },
                        );
                      },
                    ),
                  ),
                ],
                const SizedBox(height: 12),
                Expanded(
                  child: GridView.builder(
                    controller: sc,
                    gridDelegate:
                        const SliverGridDelegateWithFixedCrossAxisCount(
                      crossAxisCount: 3,
                      mainAxisSpacing: 10,
                      crossAxisSpacing: 10,
                      childAspectRatio: 0.72,
                    ),
                    itemCount: _pdfPageCount,
                    itemBuilder: (_, idx) {
                      final png = _pdfPageCache[idx];
                      if (png == null) _requestPdfPage(idx);
                      final isCur = idx == _pdfCurrentPage;
                      final isBm = _pdfBookmarks.contains(idx);
                      return GestureDetector(
                        onTap: () {
                          Navigator.pop(ctx);
                          _jumpToPdfPage(idx);
                        },
                        child: Container(
                          decoration: BoxDecoration(
                            color: Colors.white,
                            borderRadius: BorderRadius.circular(12),
                            border: Border.all(
                              color: isCur
                                  ? const Color(0xFF0A84FF)
                                  : (isDark
                                      ? Colors.white12
                                      : Colors.black12),
                              width: isCur ? 2.2 : 1,
                            ),
                          ),
                          clipBehavior: Clip.antiAlias,
                          child: Stack(
                            fit: StackFit.expand,
                            children: [
                              if (png != null)
                                Image.memory(png, fit: BoxFit.cover)
                              else
                                const Center(
                                  child: CupertinoActivityIndicator(radius: 9),
                                ),
                              if (isBm)
                                const Positioned(
                                  top: 5,
                                  right: 5,
                                  child: Icon(
                                    CupertinoIcons.bookmark_fill,
                                    color: Color(0xFFF59E0B),
                                    size: 16,
                                  ),
                                ),
                              Positioned(
                                left: 0,
                                right: 0,
                                bottom: 0,
                                child: Container(
                                  color: Colors.black.withValues(alpha: 0.62),
                                  padding:
                                      const EdgeInsets.symmetric(vertical: 3),
                                  alignment: Alignment.center,
                                  child: Text(
                                    '${idx + 1}',
                                    style: const TextStyle(
                                      color: Colors.white,
                                      fontSize: 11,
                                      fontWeight: FontWeight.w700,
                                    ),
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
              ],
            ),
          ),
        );
      },
    );
  }

  static const ColorFilter _pdfNightFilter = ColorFilter.matrix(<double>[
    -0.88, 0, 0, 0, 235,
    0, -0.88, 0, 0, 235,
    0, 0, -0.88, 0, 240,
    0, 0, 0, 1, 0,
  ]);

  Widget _buildPdfPageCard(int idx, bool isDark, Color mutedText, Color border) {
    final png = _pdfPageCache[idx];
    if (png == null) {
      _requestPdfPage(idx);
    }
    if (idx + 1 < _pdfPageCount && !_pdfPageCache.containsKey(idx + 1)) {
      _requestPdfPage(idx + 1);
    }

    Widget pageImg = png != null
        ? RotatedBox(
            quarterTurns: _pdfQuarterTurns,
            child: Image.memory(
              png,
              fit: BoxFit.contain,
              gaplessPlayback: true,
            ),
          )
        : SizedBox(
            height: 420,
            child: Center(
              child: CupertinoActivityIndicator(
                radius: 13,
                color: mutedText,
              ),
            ),
          );

    if (_pdfDarkReading && png != null) {
      pageImg = ColorFiltered(colorFilter: _pdfNightFilter, child: pageImg);
    }

    return Container(
      margin: const EdgeInsets.only(bottom: 14),
      decoration: BoxDecoration(
        color: _pdfDarkReading ? const Color(0xFF14161B) : Colors.white,
        borderRadius: BorderRadius.circular(14),
        border: Border.all(
          color: isDark
              ? Colors.white.withValues(alpha: 0.10)
              : Colors.black.withValues(alpha: 0.08),
        ),
        boxShadow: [
          BoxShadow(
            color: Colors.black.withValues(alpha: isDark ? 0.35 : 0.08),
            blurRadius: 16,
            offset: const Offset(0, 6),
          ),
        ],
      ),
      clipBehavior: Clip.antiAlias,
      child: pageImg,
    );
  }

  Widget _buildPdfView(bool isDark, Color mutedText, Color border) {
    if (_pdfPageCount <= 0) {
      return Center(
        child: Text(
          'This PDF has no pages to display.',
          style: TextStyle(color: mutedText),
        ),
      );
    }

    final isBookmarked = _pdfBookmarks.contains(_pdfCurrentPage);
    final iconColor = isDark ? Colors.white : const Color(0xFF111827);

    Widget readerContent;
    if (_pdfSinglePageMode) {
      readerContent = PageView.builder(
        controller: _pdfPageCtrl,
        physics: _pdfScrollLocked
            ? const NeverScrollableScrollPhysics()
            : const BouncingScrollPhysics(),
        itemCount: _pdfPageCount,
        onPageChanged: (idx) {
          setState(() {
            _pdfCurrentPage = idx;
            _pdfZoom = 1.0;
            _pdfIsPinching = false;
            _pdfTransformCtrl.value = Matrix4.identity();
          });
        },
        itemBuilder: (_, idx) => Center(
          child: SingleChildScrollView(
            physics: _pdfScrollLocked
                ? const NeverScrollableScrollPhysics()
                : const BouncingScrollPhysics(),
            padding: const EdgeInsets.fromLTRB(12, 16, 12, 108),
            child: _buildPdfPageCard(idx, isDark, mutedText, border),
          ),
        ),
      );
    } else {
      readerContent = NotificationListener<ScrollNotification>(
        onNotification: (n) {
          if (_pdfScrollLocked) return false;
          if (n is ScrollUpdateNotification &&
              _pdfScrollCtrl.hasClients &&
              _pdfPageCount > 1) {
            final maxExt = _pdfScrollCtrl.position.maxScrollExtent;
            if (maxExt > 0) {
              final est = ((_pdfScrollCtrl.offset / maxExt) *
                      (_pdfPageCount - 1))
                  .round()
                  .clamp(0, _pdfPageCount - 1);
              if (est != _pdfCurrentPage) {
                setState(() => _pdfCurrentPage = est);
              }
            }
          }
          return false;
        },
        child: ListView.builder(
          controller: _pdfScrollCtrl,
          physics: _pdfScrollLocked
              ? const NeverScrollableScrollPhysics()
              : const BouncingScrollPhysics(),
          padding: const EdgeInsets.fromLTRB(12, 16, 12, 112),
          itemCount: _pdfPageCount,
          itemBuilder: (_, idx) =>
              _buildPdfPageCard(idx, isDark, mutedText, border),
        ),
      );
    }

    return Stack(
      children: [
        // Main Zoomable PDF Canvas (Pinch 1x-5x + Focal Double-Tap Zoom + Scroll Lock)
        Listener(
          onPointerDown: (_) {
            _pdfPointerCount++;
            if (_pdfPointerCount >= 2 && !_pdfIsPinching) {
              setState(() => _pdfIsPinching = true);
            }
          },
          onPointerUp: (_) {
            _pdfPointerCount = math.max(0, _pdfPointerCount - 1);
            if (_pdfPointerCount < 2 && _pdfIsPinching) {
              setState(() => _pdfIsPinching = false);
            }
          },
          onPointerCancel: (_) {
            _pdfPointerCount = math.max(0, _pdfPointerCount - 1);
            if (_pdfPointerCount < 2 && _pdfIsPinching) {
              setState(() => _pdfIsPinching = false);
            }
          },
          child: GestureDetector(
            behavior: HitTestBehavior.translucent,
            onTap: () => setState(() => _pdfShowHud = !_pdfShowHud),
            onDoubleTapDown: (d) => _pdfLastDoubleTapLocalPos = d.localPosition,
            onDoubleTap: () {
              HapticFeedback.lightImpact();
              if (_pdfZoom > 1.25) {
                _setPdfZoom(1.0);
              } else {
                const targetScale = 2.4;
                final dx = -_pdfLastDoubleTapLocalPos.dx * (targetScale - 1.0);
                final dy = -_pdfLastDoubleTapLocalPos.dy * (targetScale - 1.0);
                setState(() {
                  _pdfZoom = targetScale;
                  _pdfTransformCtrl.value =
                      Matrix4.diagonal3Values(targetScale, targetScale, 1.0)
                        ..setTranslationRaw(dx, dy, 0.0);
                });
              }
            },
            child: InteractiveViewer(
              transformationController: _pdfTransformCtrl,
              minScale: 0.4,
              maxScale: 5.0,
              boundaryMargin: const EdgeInsets.all(120),
              panEnabled: _pdfZoom > 1.02 || _pdfZoom < 0.98 || _pdfPointerCount >= 2,
              scaleEnabled: true,
              onInteractionStart: (details) {
                if (details.pointerCount >= 2 && !_pdfIsPinching) {
                  setState(() => _pdfIsPinching = true);
                }
              },
              onInteractionUpdate: (_) {
                final s =
                    _pdfTransformCtrl.value.getMaxScaleOnAxis().clamp(0.4, 5.0);
                final crossedThreshold =
                    (s > 1.02) != (_pdfZoom > 1.02);
                if (crossedThreshold || (s - _pdfZoom).abs() > 0.02) {
                  setState(() => _pdfZoom = s);
                }
              },
              onInteractionEnd: (_) {
                final s =
                    _pdfTransformCtrl.value.getMaxScaleOnAxis().clamp(0.4, 5.0);
                setState(() {
                  _pdfIsPinching = false;
                  if ((s - 1.0).abs() <= 0.03) {
                    _pdfZoom = 1.0;
                    _pdfTransformCtrl.value = Matrix4.identity();
                  } else {
                    _pdfZoom = s;
                  }
                });
              },
              child: readerContent,
            ),
          ),
        ),

        // Top Floating Liquid Glass Page & Zoom Pill
        AnimatedPositioned(
          duration: const Duration(milliseconds: 220),
          curve: Curves.easeOutCubic,
          top: _pdfShowHud ? 10 : -64,
          left: 16,
          right: 16,
          child: Row(
            mainAxisAlignment: MainAxisAlignment.spaceBetween,
            children: [
              GestureDetector(
                onTap: () => _showPdfJumpDialog(isDark),
                child: LiquidGlass(
                  materialLevel: 2,
                  blur: 18,
                  borderRadius: BorderRadius.circular(999),
                  padding:
                      const EdgeInsets.symmetric(horizontal: 12, vertical: 7),
                  child: Row(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      Icon(CupertinoIcons.doc_text,
                          size: 13, color: iconColor.withValues(alpha: 0.78)),
                      const SizedBox(width: 6),
                      Text(
                        'Page ${_pdfCurrentPage + 1} / $_pdfPageCount',
                        style: TextStyle(
                          color: iconColor,
                          fontSize: 12,
                          fontWeight: FontWeight.w700,
                        ),
                      ),
                    ],
                  ),
                ),
              ),
              GestureDetector(
                onTap: () => _setPdfZoom(1.0),
                child: LiquidGlass(
                  materialLevel: 2,
                  blur: 18,
                  borderRadius: BorderRadius.circular(999),
                  padding:
                      const EdgeInsets.symmetric(horizontal: 11, vertical: 7),
                  child: Text(
                    '${(_pdfZoom * 100).round()}%',
                    style: TextStyle(
                      color: _pdfZoom > 1.05
                          ? const Color(0xFF0A84FF)
                          : iconColor,
                      fontSize: 12,
                      fontWeight: FontWeight.w700,
                    ),
                  ),
                ),
              ),
            ],
          ),
        ),

        // Bottom Floating Liquid Glass Global PDF Toolbar
        AnimatedPositioned(
          duration: const Duration(milliseconds: 240),
          curve: Curves.easeOutCubic,
          left: 14,
          right: 14,
          bottom: _pdfShowHud ? 14 : -110,
          child: SafeArea(
            top: false,
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                if (_pdfPageCount > 1)
                  Padding(
                    padding: const EdgeInsets.only(bottom: 8),
                    child: LiquidGlass(
                      materialLevel: 2,
                      blur: 20,
                      borderRadius: BorderRadius.circular(999),
                      padding: const EdgeInsets.symmetric(
                          horizontal: 12, vertical: 2),
                      child: SliderTheme(
                        data: SliderTheme.of(context).copyWith(
                          trackHeight: 3,
                          thumbShape: const RoundSliderThumbShape(
                              enabledThumbRadius: 6),
                        ),
                        child: Slider(
                          value: _pdfCurrentPage.toDouble(),
                          min: 0,
                          max: (_pdfPageCount - 1).toDouble(),
                          divisions: _pdfPageCount - 1,
                          activeColor: const Color(0xFF0A84FF),
                          onChanged: (v) => _jumpToPdfPage(v.round()),
                        ),
                      ),
                    ),
                  ),
                LiquidGlass(
                  materialLevel: 2,
                  blur: 22,
                  borderRadius: BorderRadius.circular(999),
                  padding:
                      const EdgeInsets.symmetric(horizontal: 8, vertical: 4),
                  child: SingleChildScrollView(
                    scrollDirection: Axis.horizontal,
                    child: Row(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        IconButton(
                          tooltip: 'Pages & Bookmarks',
                          icon: Icon(CupertinoIcons.square_grid_2x2,
                              size: 19, color: iconColor),
                          onPressed: () =>
                              _showPdfPagesAndBookmarksSheet(isDark),
                        ),
                        IconButton(
                          tooltip: 'Zoom Out',
                          icon: Icon(CupertinoIcons.zoom_out,
                              size: 19, color: iconColor),
                          onPressed: () => _setPdfZoom(_pdfZoom - 0.25),
                        ),
                        IconButton(
                          tooltip: 'Zoom In',
                          icon: Icon(CupertinoIcons.zoom_in,
                              size: 19, color: iconColor),
                          onPressed: () => _setPdfZoom(_pdfZoom + 0.25),
                        ),
                        IconButton(
                          tooltip: isBookmarked
                              ? 'Remove Bookmark'
                              : 'Bookmark Page',
                          icon: Icon(
                            isBookmarked
                                ? CupertinoIcons.bookmark_fill
                                : CupertinoIcons.bookmark,
                            size: 19,
                            color: isBookmarked
                                ? const Color(0xFFF59E0B)
                                : iconColor,
                          ),
                          onPressed: () => _togglePdfBookmark(_pdfCurrentPage),
                        ),
                        IconButton(
                          tooltip: 'Rotate 90°',
                          icon: Icon(CupertinoIcons.rotate_right,
                              size: 19, color: iconColor),
                          onPressed: () {
                            HapticFeedback.selectionClick();
                            setState(() =>
                                _pdfQuarterTurns = (_pdfQuarterTurns + 1) % 4);
                          },
                        ),
                        IconButton(
                          tooltip: _pdfSinglePageMode
                              ? 'Continuous Scroll'
                              : 'Single Page Mode',
                          icon: Icon(
                            _pdfSinglePageMode
                                ? CupertinoIcons.rectangle_stack
                                : CupertinoIcons.book,
                            size: 19,
                            color: _pdfSinglePageMode
                                ? const Color(0xFF0A84FF)
                                : iconColor,
                          ),
                          onPressed: () {
                            HapticFeedback.selectionClick();
                            setState(() {
                              _pdfSinglePageMode = !_pdfSinglePageMode;
                              _pdfZoom = 1.0;
                              _pdfTransformCtrl.value = Matrix4.identity();
                            });
                          },
                        ),
                        IconButton(
                          tooltip: 'Night Reading Mode',
                          icon: Icon(
                            _pdfDarkReading
                                ? CupertinoIcons.moon_fill
                                : CupertinoIcons.moon,
                            size: 19,
                            color: _pdfDarkReading
                                ? const Color(0xFF38BDF8)
                                : iconColor,
                          ),
                          onPressed: () {
                            HapticFeedback.selectionClick();
                            setState(() => _pdfDarkReading = !_pdfDarkReading);
                          },
                        ),
                      ],
                    ),
                  ),
                ),
              ],
            ),
          ),
        ),
      ],
    );
  }

  // ---------------------------------------------------------------------------
  // TEXT / CODE / MARKDOWN VIEW & EDITOR
  // ---------------------------------------------------------------------------

  Widget _buildTextView(
    bool isDark,
    Color primaryText,
    Color mutedText,
    Color border,
    Color accent,
  ) {
    final surface = isDark ? const Color(0xFF14161B) : Colors.white;
    return Padding(
      padding: const EdgeInsets.all(12),
      child: Container(
        decoration: BoxDecoration(
          color: surface,
          borderRadius: BorderRadius.circular(12),
          border: Border.all(color: border),
        ),
        child: TextField(
          controller: _textCtrl,
          readOnly: !_isEditing,
          maxLines: null,
          expands: true,
          textAlignVertical: TextAlignVertical.top,
          style: TextStyle(
            color: primaryText,
            fontSize: _monospaceText ? 13 : 15,
            fontFamily: _monospaceText ? 'monospace' : null,
            height: 1.5,
          ),
          decoration: const InputDecoration(
            border: InputBorder.none,
            contentPadding: EdgeInsets.all(16),
          ),
          onChanged: (_) {
            if (!_hasUnsavedChanges) {
              setState(() => _hasUnsavedChanges = true);
            }
          },
        ),
      ),
    );
  }

  Widget _toolbarChip({
    required IconData icon,
    required String label,
    required Color color,
    required VoidCallback onTap,
  }) {
    return InkWell(
      borderRadius: BorderRadius.circular(8),
      onTap: onTap,
      child: Container(
        padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 6),
        decoration: BoxDecoration(
          color: color.withValues(alpha: 0.12),
          borderRadius: BorderRadius.circular(8),
          border: Border.all(color: color.withValues(alpha: 0.32)),
        ),
        child: Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            Icon(icon, size: 14, color: color),
            const SizedBox(width: 5),
            Text(
              label,
              style: TextStyle(
                color: color,
                fontSize: 12,
                fontWeight: FontWeight.w700,
              ),
            ),
          ],
        ),
      ),
    );
  }
}
