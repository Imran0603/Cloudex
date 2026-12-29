import 'dart:io';
import 'package:flutter/cupertino.dart';
import 'package:flutter/material.dart';
import 'package:file_picker/file_picker.dart';
import 'package:intl/intl.dart';
import 'package:provider/provider.dart';
import 'package:shared_preferences/shared_preferences.dart';
import '../models/cloud_file.dart';
import '../services/btx_package_service.dart';
import '../services/external_file_opener.dart';
import '../services/system_notice_service.dart';
import '../services/cloud_state.dart';
import '../services/file_classification_service.dart';
import '../theme/app_tokens.dart';
import '../widgets/ai_ask_dialog.dart';
import '../widgets/ai_smart_name_dialog.dart';
import '../widgets/file_information_sheet.dart';
import '../widgets/liquid_glass.dart';
import 'friends_sharing_screen.dart';
import 'learning_hub_screen.dart';

enum FileSortOption { dateNewest, nameAsc, sizeLargest, typeAsc }

class DocsSpaceScreen extends StatefulWidget {
  final String initialCategory;

  const DocsSpaceScreen({super.key, this.initialCategory = 'all'});

  @override
  State<DocsSpaceScreen> createState() => _DocsSpaceScreenState();
}

class _DocsSpaceScreenState extends State<DocsSpaceScreen> {
  bool _isGridView = true;
  late String _activeCategoryFilter;
  final TextEditingController _searchCtrl = TextEditingController();
  bool _showSearchBar = false;
  FileSortOption _sortOption = FileSortOption.dateNewest;
  final Set<String> _collapsedGroups = {};

  // Folder & Multi-select state
  String _currentFolder = ''; // '' = Root
  List<String> _customFolders = [];
  final Map<String, String> _fileFolderOverrides = {};
  final Set<String> _selectedFilePaths = {};
  bool _selectionMode = false;

  static const String _kFoldersPrefKey = 'cloudex_custom_folders_v2';
  static const String _kFolderMapPrefKey = 'cloudex_file_folder_map_v1';

  @override
  void initState() {
    super.initState();
    _activeCategoryFilter = widget.initialCategory;
    _loadFolderMetadata();
  }

  Future<void> _loadFolderMetadata() async {
    final prefs = await SharedPreferences.getInstance();
    final folders = prefs.getStringList(_kFoldersPrefKey) ?? <String>[];
    final mapEntries = prefs.getStringList(_kFolderMapPrefKey) ?? [];
    final map = <String, String>{};
    for (final entry in mapEntries) {
      final idx = entry.indexOf('::');
      if (idx > 0) {
        map[entry.substring(0, idx)] = entry.substring(idx + 2);
      }
    }
    if (mounted) {
      setState(() {
        _customFolders = folders;
        _fileFolderOverrides
          ..clear()
          ..addAll(map);
      });
    }
  }

  Future<void> _saveFolderMetadata() async {
    final prefs = await SharedPreferences.getInstance();
    await prefs.setStringList(_kFoldersPrefKey, _customFolders);
    final serialized = _fileFolderOverrides.entries
        .map((e) => '${e.key}::${e.value}')
        .toList();
    await prefs.setStringList(_kFolderMapPrefKey, serialized);
  }

  @override
  void dispose() {
    _searchCtrl.dispose();
    super.dispose();
  }

  String _folderForFile(CloudFile file) {
    if (_fileFolderOverrides.containsKey(file.path)) {
      return _fileFolderOverrides[file.path]!;
    }
    final parts = file.path.split('/');
    if (parts.length > 2 && parts.first == 'docs') {
      return parts.sublist(1, parts.length - 1).join('/');
    }
    return '';
  }

  List<String> _subfoldersInCurrent() {
    final prefix = _currentFolder.isEmpty ? '' : '$_currentFolder/';
    final result = <String>{};
    for (final folder in _customFolders) {
      if (_currentFolder.isEmpty) {
        final top = folder.split('/').first;
        if (top.isNotEmpty) result.add(top);
      } else if (folder.startsWith(prefix)) {
        final rest = folder.substring(prefix.length);
        final nextSegment = rest.split('/').first;
        if (nextSegment.isNotEmpty) {
          result.add('$_currentFolder/$nextSegment');
        }
      }
    }
    final sorted = result.toList()..sort();
    return sorted;
  }

  Future<void> _createFolderDialog(BuildContext context) async {
    final palette = AppPalette.of(context);
    final ctrl = TextEditingController();
    final created = await showDialog<String>(
      context: context,
      builder: (ctx) => AlertDialog(
        backgroundColor: palette.elevatedSurface,
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(AppRadius.card),
          side: BorderSide(color: palette.border),
        ),
        title: Text('New Folder',
            style: TextStyle(
                color: palette.primaryText,
                fontSize: 17,
                fontWeight: FontWeight.w700)),
        content: TextField(
          controller: ctrl,
          autofocus: true,
          style: TextStyle(color: palette.primaryText, fontSize: 14),
          decoration: InputDecoration(
            hintText: 'Folder name (e.g. Semester 2)',
            hintStyle: TextStyle(color: palette.mutedText),
          ),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(ctx),
            child:
                Text('Cancel', style: TextStyle(color: palette.secondaryText)),
          ),
          FilledButton(
            onPressed: () => Navigator.pop(ctx, ctrl.text.trim()),
            style:
                FilledButton.styleFrom(backgroundColor: palette.primaryAccent),
            child: const Text('Create', style: TextStyle(color: Colors.white)),
          ),
        ],
      ),
    );

    if (created != null && created.isNotEmpty) {
      final sanitized = created.replaceAll('/', '-').trim();
      final fullPath =
          _currentFolder.isEmpty ? sanitized : '$_currentFolder/$sanitized';
      if (!_customFolders.contains(fullPath)) {
        setState(() => _customFolders.add(fullPath));
        await _saveFolderMetadata();
      }
    }
  }

  List<String> _allowedExtensionsForActiveCategory() {
    switch (_activeCategoryFilter) {
      case 'pdf':
        return const ['pdf'];
      case 'word':
        return const ['doc', 'docx', 'rtf', 'odt'];
      case 'excel':
        return const ['xls', 'xlsx', 'csv', 'tsv', 'ods'];
      case 'slides':
        return const ['ppt', 'pptx', 'odp', 'key'];
      case 'notes':
        return const ['txt', 'md', 'log', 'json'];
      case 'code':
        return const [
          'dart',
          'py',
          'js',
          'ts',
          'html',
          'css',
          'json',
          'xml',
          'yaml',
          'yml',
          'sql',
          'sh',
          'java',
          'kt',
          'swift',
          'c',
          'cpp',
          'go',
          'rs',
        ];
      case 'archives':
        return const ['zip', 'rar', '7z', 'tar', 'gz', 'btx'];
      case 'apk':
        return const ['apk', 'aab', 'xapk'];
      case 'ebooks':
        return const ['epub', 'mobi', 'azw3', 'pdf'];
      default:
        return const [
          'pdf',
          'doc',
          'docx',
          'odt',
          'rtf',
          'xls',
          'xlsx',
          'ods',
          'csv',
          'tsv',
          'ppt',
          'pptx',
          'odp',
          'txt',
          'md',
          'json',
          'xml',
          'yaml',
          'zip',
          'rar',
          '7z',
          'tar',
          'gz',
          'btx',
          'apk',
          'epub',
        ];
    }
  }

  Future<void> _pickAndUploadDoc(BuildContext context) async {
    final state = Provider.of<CloudState>(context, listen: false);
    try {
      final result = await FilePicker.platform.pickFiles(
        type: FileType.custom,
        allowedExtensions: _allowedExtensionsForActiveCategory(),
      );

      if (result != null && result.files.single.path != null) {
        final pickedFile = File(result.files.single.path!);
        final rawFilename = result.files.single.name;
        final rawClass = FileClassificationService.classify(
          rawFilename,
          customFolder: _currentFolder.isEmpty ? null : _currentFolder,
        );

        // Check if it is a .btx package
        if (rawClass.destination == ClassifiedDestination.cloudexLearnBtx &&
            context.mounted) {
          await _handleBtxFileImport(context, pickedFile, state);
          return;
        }

        if (!context.mounted) return;
        final names =
            await UploadRenameDialog.confirmFilenames(context, [rawFilename]);
        if (names == null || names.isEmpty) return;
        final filename = names.first;
        final classification = FileClassificationService.classify(
          filename,
          customFolder: _currentFolder.isEmpty ? null : _currentFolder,
        );

        if (context.mounted) {
          ScaffoldMessenger.of(context).showSnackBar(
            SnackBar(
              backgroundColor: AppSemanticColors.success,
              content: Row(
                children: [
                  const CupertinoActivityIndicator(color: Colors.white),
                  const SizedBox(width: 12),
                  Expanded(
                      child: Text(
                          'Uploading "$filename" (${classification.categoryLabel})…')),
                ],
              ),
            ),
          );
        }

        await state.uploadFile(file: pickedFile, filename: filename);
        if (_currentFolder.isNotEmpty) {
          _fileFolderOverrides[classification.targetRepositoryPath] =
              _currentFolder;
          await _saveFolderMetadata();
        }

        if (context.mounted) {
          ScaffoldMessenger.of(context).showSnackBar(
            SnackBar(
              backgroundColor: AppSemanticColors.success,
              content: Text(
                  'Uploaded "$filename" to ${classification.categoryLabel}'),
            ),
          );
        }
      }
    } catch (e) {
      if (context.mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(
              backgroundColor: AppSemanticColors.error,
              content: Text('Upload failed: $e')),
        );
      }
    }
  }

  Future<void> _handleBtxFileImport(
      BuildContext context, File btxFile, CloudState state) async {
    final palette = AppPalette.of(context);
    final bytes = await btxFile.readAsBytes();
    final inspection = BtxPackageService.inspectBtxBytes(bytes);

    if (!context.mounted) return;
    if (!inspection.isValid ||
        inspection.manifest == null ||
        inspection.course == null) {
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          backgroundColor: AppSemanticColors.error,
          content: Text(inspection.errorMessage ?? 'Invalid .btx package.'),
        ),
      );
      return;
    }

    final manifest = inspection.manifest!;
    final course = inspection.course!;
    final action = await showDialog<String>(
      context: context,
      builder: (ctx) => AlertDialog(
        backgroundColor: palette.elevatedSurface,
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(AppRadius.card),
          side: BorderSide(color: palette.border),
        ),
        title: Row(
          children: [
            Icon(CupertinoIcons.book_fill,
                color: palette.primaryAccent, size: 20),
            const SizedBox(width: 8),
            Expanded(
              child: Text(
                'BTX Learning Package',
                style: TextStyle(
                    color: palette.primaryText,
                    fontSize: 16,
                    fontWeight: FontWeight.w700),
              ),
            ),
          ],
        ),
        content: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(
              manifest.title,
              style: TextStyle(
                  color: palette.primaryText,
                  fontWeight: FontWeight.w700,
                  fontSize: 15),
            ),
            const SizedBox(height: 4),
            Text(
              'Subject: ${manifest.subject} • Author: ${manifest.author}',
              style: TextStyle(color: palette.secondaryText, fontSize: 12),
            ),
            const SizedBox(height: 8),
            Text(
              course.summary,
              style: TextStyle(color: palette.secondaryText, fontSize: 13),
            ),
            const SizedBox(height: 12),
            Container(
              padding: const EdgeInsets.all(10),
              decoration: BoxDecoration(
                color: palette.secondarySurface,
                borderRadius: BorderRadius.circular(12),
              ),
              child: Text(
                '${course.keyNotes.length} study note(s) • ${course.questions.length} quiz question(s)',
                style: TextStyle(
                    color: palette.primaryAccent,
                    fontSize: 12,
                    fontWeight: FontWeight.w600),
              ),
            ),
          ],
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(ctx, 'upload_only'),
            child: Text('Store File Only',
                style: TextStyle(color: palette.secondaryText)),
          ),
          FilledButton(
            onPressed: () => Navigator.pop(ctx, 'install_and_upload'),
            style:
                FilledButton.styleFrom(backgroundColor: palette.primaryAccent),
            child: const Text('Import to CloudeX Learn',
                style: TextStyle(color: Colors.white)),
          ),
        ],
      ),
    );

    if (action == null) return;
    final filename = btxFile.path.split(Platform.pathSeparator).last;
    await state.uploadFile(file: btxFile, filename: filename);

    if (action == 'install_and_upload') {
      await BtxPackageService.importBtxFile(btxFile);
      if (context.mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(
            backgroundColor: AppSemanticColors.success,
            content: Text('Imported "${manifest.title}" into CloudeX Learn!'),
            action: SnackBarAction(
              label: 'Open',
              textColor: Colors.white,
              onPressed: () {
                Navigator.of(context).push(
                  CupertinoPageRoute(builder: (_) => const LearningHubScreen()),
                );
              },
            ),
          ),
        );
      }
    }
  }

  @override
  Widget build(BuildContext context) {
    final state = Provider.of<CloudState>(context);
    final palette = AppPalette.of(context);

    const systemFiles = {
      'ui_config.json',
      'version.json',
      'versions_history.json',
      '.gitattributes',
      'readme.md',
    };

    final allDocs = state.rootUnfiledFiles
        .where((f) =>
            !systemFiles.contains(f.filename.toLowerCase()) &&
            (f.mimeType.startsWith('application/') ||
                f.mimeType.startsWith('text/') ||
                [
                  'pdf',
                  'doc',
                  'docx',
                  'rtf',
                  'odt',
                  'xlsx',
                  'xls',
                  'csv',
                  'ods',
                  'ppt',
                  'pptx',
                  'key',
                  'odp',
                  'zip',
                  'rar',
                  '7z',
                  'tar',
                  'gz',
                  'iso',
                  'ts',
                  'js',
                  'dart',
                  'py',
                  'c',
                  'cpp',
                  'java',
                  'kt',
                  'json',
                  'yaml',
                  'xml',
                  'html',
                  'css',
                  'sql',
                  'sh',
                  'apk',
                  'aab',
                  'xapk',
                  'epub',
                  'mobi',
                  'azw3',
                  'btx',
                  'md',
                  'txt',
                  'log'
                ].contains(f.extension)))
        .toList();

    List<CloudFile> filteredDocs = allDocs.where((f) {
      if (_searchCtrl.text.trim().isNotEmpty) return true;
      if (_activeCategoryFilter != 'all') return true;
      return _folderForFile(f) == _currentFolder;
    }).toList();

    if (_activeCategoryFilter == 'pdf') {
      filteredDocs = filteredDocs.where((f) => f.extension == 'pdf').toList();
    } else if (_activeCategoryFilter == 'word') {
      filteredDocs = filteredDocs
          .where((f) => ['doc', 'docx', 'rtf', 'odt'].contains(f.extension))
          .toList();
    } else if (_activeCategoryFilter == 'excel') {
      filteredDocs = filteredDocs
          .where((f) => ['xls', 'xlsx', 'csv', 'ods'].contains(f.extension))
          .toList();
    } else if (_activeCategoryFilter == 'slides') {
      filteredDocs = filteredDocs
          .where((f) => ['ppt', 'pptx', 'key', 'odp'].contains(f.extension))
          .toList();
    } else if (_activeCategoryFilter == 'notes') {
      filteredDocs = filteredDocs
          .where((f) => ['txt', 'md', 'log'].contains(f.extension))
          .toList();
    } else if (_activeCategoryFilter == 'code') {
      filteredDocs = filteredDocs
          .where((f) => [
                'dart',
                'ts',
                'js',
                'py',
                'c',
                'cpp',
                'java',
                'kt',
                'json',
                'yaml',
                'xml',
                'html',
                'css',
                'sql',
                'sh',
              ].contains(f.extension))
          .toList();
    } else if (_activeCategoryFilter == 'archives') {
      filteredDocs = filteredDocs
          .where((f) =>
              ['zip', 'rar', '7z', 'tar', 'gz', 'iso'].contains(f.extension))
          .toList();
    } else if (_activeCategoryFilter == 'apk') {
      filteredDocs = filteredDocs
          .where((f) => ['apk', 'aab', 'xapk'].contains(f.extension))
          .toList();
    } else if (_activeCategoryFilter == 'ebooks') {
      filteredDocs = filteredDocs
          .where((f) => ['epub', 'mobi', 'azw3'].contains(f.extension))
          .toList();
    } else if (_activeCategoryFilter == 'btx') {
      filteredDocs = filteredDocs.where((f) => f.extension == 'btx').toList();
    }

    if (_searchCtrl.text.trim().isNotEmpty) {
      final q = _searchCtrl.text.trim().toLowerCase();
      filteredDocs = filteredDocs
          .where((f) => f.filename.toLowerCase().contains(q))
          .toList();
    }

    // Apply sorting
    filteredDocs.sort((a, b) {
      switch (_sortOption) {
        case FileSortOption.dateNewest:
          return b.createdAt.compareTo(a.createdAt);
        case FileSortOption.nameAsc:
          return a.filename.toLowerCase().compareTo(b.filename.toLowerCase());
        case FileSortOption.sizeLargest:
          return b.size.compareTo(a.size);
        case FileSortOption.typeAsc:
          return a.extension.compareTo(b.extension);
      }
    });

    final pdfCount = allDocs.where((f) => f.extension == 'pdf').length;
    final officeCount = allDocs
        .where((f) => ['doc', 'docx', 'xls', 'xlsx', 'ppt', 'pptx', 'csv']
            .contains(f.extension))
        .length;
    final codeCount = allDocs
        .where((f) => [
              'dart',
              'ts',
              'js',
              'py',
              'json',
              'yaml',
              'xml',
              'html',
              'css',
              'sql',
              'sh',
              'md',
              'txt'
            ].contains(f.extension))
        .length;
    final archiveCount = allDocs
        .where((f) => ['zip', 'rar', '7z', 'tar', 'gz', 'apk', 'iso']
            .contains(f.extension))
        .length;
    final btxCount = allDocs.where((f) => f.extension == 'btx').length;
    final subfolders = _subfoldersInCurrent();
    final isDark = palette.isDark;
    final bgColor = isDark ? Colors.black : palette.background;
    final chipBg = isDark ? const Color(0xFF1C1C1E) : palette.secondarySurface;
    final dividerColor =
        isDark ? Colors.white.withValues(alpha: 0.08) : palette.border;
    final bottomPadding = MediaQuery.of(context).padding.bottom;
    final selectedCount = _selectedFilePaths.length;
    final headerTitle = _selectionMode
        ? '$selectedCount ${selectedCount == 1 ? 'item' : 'items'} selected'
        : (_currentFolder.isEmpty ? 'Docs' : _currentFolder.split('/').last);

    return PopScope(
      canPop: !_selectionMode,
      onPopInvokedWithResult: (didPop, _) {
        if (!didPop && _selectionMode) {
          setState(() {
            _selectedFilePaths.clear();
            _selectionMode = false;
          });
        }
      },
      child: Scaffold(
        backgroundColor: bgColor,
        body: SafeArea(
          bottom: false,
          child: Stack(
            children: [
              Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  // Minimal Top Bar (< or X on left; Filter + ⋮ or Checklist on right)
                  Padding(
                    padding: const EdgeInsets.fromLTRB(6, 4, 8, 2),
                    child: Row(
                      children: [
                        CupertinoButton(
                          padding: EdgeInsets.zero,
                          minimumSize: const Size(40, 40),
                          onPressed: () {
                            if (_selectionMode) {
                              setState(() {
                                _selectionMode = false;
                                _selectedFilePaths.clear();
                              });
                              return;
                            }
                            if (_showSearchBar) {
                              setState(() {
                                _showSearchBar = false;
                                _searchCtrl.clear();
                              });
                              return;
                            }
                            if (_currentFolder.isNotEmpty) {
                              final parts = _currentFolder.split('/');
                              setState(() {
                                _currentFolder = parts.length > 1
                                    ? parts
                                        .sublist(0, parts.length - 1)
                                        .join('/')
                                    : '';
                              });
                            } else if (Navigator.of(context).canPop()) {
                              Navigator.of(context).pop();
                            }
                          },
                          child: Icon(
                            _selectionMode
                                ? CupertinoIcons.xmark
                                : CupertinoIcons.chevron_back,
                            color: palette.primaryText,
                            size: _selectionMode ? 22 : 24,
                          ),
                        ),
                        if (_showSearchBar && !_selectionMode)
                          Expanded(
                            child: Padding(
                              padding:
                                  const EdgeInsets.symmetric(horizontal: 6),
                              child: CupertinoSearchTextField(
                                controller: _searchCtrl,
                                autofocus: true,
                                placeholder: 'Search docs',
                                style: TextStyle(
                                    color: palette.primaryText, fontSize: 14),
                                backgroundColor: chipBg,
                                onChanged: (_) => setState(() {}),
                              ),
                            ),
                          )
                        else
                          const Spacer(),
                        if (_selectionMode)
                          CupertinoButton(
                            padding: EdgeInsets.zero,
                            minimumSize: const Size(40, 40),
                            onPressed: () {
                              setState(() {
                                if (_selectedFilePaths.length ==
                                    filteredDocs.length) {
                                  _selectedFilePaths.clear();
                                  _selectionMode = false;
                                } else {
                                  _selectedFilePaths
                                    ..clear()
                                    ..addAll(filteredDocs.map((e) => e.path));
                                }
                              });
                            },
                            child: Icon(
                              Icons.checklist_rounded,
                              color: palette.primaryText,
                              size: 24,
                            ),
                          )
                        else if (_showSearchBar)
                          CupertinoButton(
                            padding: const EdgeInsets.symmetric(horizontal: 8),
                            onPressed: () => setState(() {
                              _showSearchBar = false;
                              _searchCtrl.clear();
                            }),
                            child: Text(
                              'Cancel',
                              style: TextStyle(
                                  color: palette.secondaryText, fontSize: 14),
                            ),
                          )
                        else ...[
                          LiquidGlassCircleButton(
                            icon: CupertinoIcons.slider_horizontal_3,
                            size: 38,
                            iconSize: 18,
                            onTap: () => _showSortMenu(context),
                          ),
                          const SizedBox(width: 8),
                          LiquidGlassPopupButton<String>(
                            useCircleGlass: true,
                            circleSize: 38,
                            icon: CupertinoIcons.ellipsis_vertical,
                            iconSize: 18,
                            maxWidth: 215,
                            onSelected: (val) {
                              if (val == 'search') {
                                setState(() => _showSearchBar = true);
                              } else if (val == 'upload') {
                                _pickAndUploadDoc(context);
                              } else if (val == 'folder') {
                                _createFolderDialog(context);
                              } else if (val == 'layout') {
                                setState(() => _isGridView = !_isGridView);
                              } else if (val == 'select') {
                                setState(() => _selectionMode = true);
                              }
                            },
                            itemBuilder: (_) => [
                              const LiquidGlassPopupItem<String>(
                                value: 'search',
                                icon: CupertinoIcons.search,
                                label: 'Search',
                              ),
                              const LiquidGlassPopupItem<String>(
                                value: 'upload',
                                icon: CupertinoIcons.cloud_upload,
                                label: 'Upload File',
                              ),
                              const LiquidGlassPopupItem<String>(
                                value: 'folder',
                                icon: CupertinoIcons.folder_badge_plus,
                                label: 'New Folder',
                              ),
                              LiquidGlassPopupItem<String>(
                                value: 'layout',
                                icon: _isGridView
                                    ? CupertinoIcons.list_bullet
                                    : CupertinoIcons.square_grid_2x2,
                                label: _isGridView ? 'List View' : 'Grid View',
                              ),
                              const LiquidGlassPopupItem<String>(
                                value: 'select',
                                icon: CupertinoIcons.check_mark_circled,
                                label: 'Select Items',
                              ),
                            ],
                          ),
                        ],
                      ],
                    ),
                  ),

                  // Large Clean Title ("Docs" or "1 item selected")
                  Padding(
                    padding: const EdgeInsets.fromLTRB(18, 4, 18, 14),
                    child: Text(
                      headerTitle,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: TextStyle(
                        color: palette.primaryText,
                        fontSize: _selectionMode ? 27 : 31,
                        fontWeight: FontWeight.w400,
                        letterSpacing: -0.5,
                      ),
                    ),
                  ),

                  // Category Pills (hidden during selection mode just like reference)
                  if (!_selectionMode)
                    Padding(
                      padding: const EdgeInsets.only(bottom: 14),
                      child: SingleChildScrollView(
                        scrollDirection: Axis.horizontal,
                        physics: const BouncingScrollPhysics(),
                        padding: const EdgeInsets.symmetric(horizontal: 16),
                        child: Row(
                          children: [
                            _cleanFilterChip('All', 'all', chipBg, palette),
                            const SizedBox(width: 8),
                            _cleanFilterChip('DOC', 'word', chipBg, palette),
                            const SizedBox(width: 8),
                            _cleanFilterChip('XLS', 'excel', chipBg, palette),
                            const SizedBox(width: 8),
                            _cleanFilterChip('PDF', 'pdf', chipBg, palette),
                            const SizedBox(width: 8),
                            _cleanFilterChip('PPT', 'slides', chipBg, palette),
                            const SizedBox(width: 8),
                            _cleanFilterChip('APK', 'apk', chipBg, palette),
                            const SizedBox(width: 8),
                            _cleanFilterChip('Code', 'code', chipBg, palette),
                            const SizedBox(width: 8),
                            _cleanFilterChip(
                                'Archives', 'archives', chipBg, palette),
                            const SizedBox(width: 8),
                            _cleanFilterChip('Notes', 'notes', chipBg, palette),
                            const SizedBox(width: 8),
                            _cleanFilterChip(
                                'Others', 'ebooks', chipBg, palette),
                            if (btxCount > 0) ...[
                              const SizedBox(width: 8),
                              _cleanFilterChip('BTX', 'btx', chipBg, palette),
                            ],
                          ],
                        ),
                      ),
                    ),

                  // Main Scrollable Content
                  Expanded(
                    child: ListView(
                      physics: const BouncingScrollPhysics(),
                      padding: EdgeInsets.fromLTRB(
                          16, 2, 16, _selectionMode ? 120 : 48),
                      children: [
                        if (_currentFolder.isNotEmpty) ...[
                          GestureDetector(
                            onTap: () => setState(() => _currentFolder = ''),
                            child: Row(
                              children: [
                                Text(
                                  'Docs',
                                  style: TextStyle(
                                    color: palette.mutedText,
                                    fontSize: 12.5,
                                    fontWeight: FontWeight.w500,
                                  ),
                                ),
                                Padding(
                                  padding:
                                      const EdgeInsets.symmetric(horizontal: 6),
                                  child: Icon(CupertinoIcons.chevron_right,
                                      size: 11, color: palette.mutedText),
                                ),
                                Text(
                                  _currentFolder.replaceAll('/', ' › '),
                                  style: TextStyle(
                                    color: palette.primaryText,
                                    fontSize: 12.5,
                                    fontWeight: FontWeight.w600,
                                  ),
                                ),
                              ],
                            ),
                          ),
                          const SizedBox(height: 12),
                        ],
                        if (subfolders.isNotEmpty &&
                            _activeCategoryFilter == 'all' &&
                            _searchCtrl.text.trim().isEmpty) ...[
                          for (int i = 0; i < subfolders.length; i++) ...[
                            Builder(
                              builder: (_) {
                                final folderPath = subfolders[i];
                                final folderName = folderPath.split('/').last;
                                final count = allDocs
                                    .where(
                                        (f) => _folderForFile(f) == folderPath)
                                    .length;
                                return InkWell(
                                  onTap: () => setState(
                                      () => _currentFolder = folderPath),
                                  onLongPress: () =>
                                      _confirmDeleteFolder(context, folderPath),
                                  borderRadius: BorderRadius.circular(10),
                                  child: Padding(
                                    padding: const EdgeInsets.symmetric(
                                        vertical: 10),
                                    child: Row(
                                      children: [
                                        Icon(
                                          CupertinoIcons.folder_fill,
                                          color: const Color(0xFFE59F10),
                                          size: 26,
                                        ),
                                        const SizedBox(width: 12),
                                        Expanded(
                                          child: Column(
                                            crossAxisAlignment:
                                                CrossAxisAlignment.start,
                                            children: [
                                              Text(
                                                folderName,
                                                maxLines: 1,
                                                overflow: TextOverflow.ellipsis,
                                                style: TextStyle(
                                                  color: palette.primaryText,
                                                  fontSize: 14.5,
                                                  fontWeight: FontWeight.w500,
                                                ),
                                              ),
                                              Text(
                                                '$count item${count == 1 ? '' : 's'}',
                                                style: TextStyle(
                                                  color: palette.mutedText,
                                                  fontSize: 12,
                                                ),
                                              ),
                                            ],
                                          ),
                                        ),
                                        Icon(
                                          CupertinoIcons.chevron_forward,
                                          color: palette.mutedText
                                              .withValues(alpha: 0.7),
                                          size: 14,
                                        ),
                                      ],
                                    ),
                                  ),
                                );
                              },
                            ),
                            Divider(
                                color: dividerColor, height: 0.5, indent: 38),
                          ],
                          const SizedBox(height: 14),
                        ],
                        if (state.isLoading)
                          Padding(
                            padding: const EdgeInsets.only(bottom: 10),
                            child: Align(
                              alignment: Alignment.centerRight,
                              child: CupertinoActivityIndicator(
                                  radius: 8, color: palette.secondaryText),
                            ),
                          ),
                        if (filteredDocs.isEmpty)
                          _buildEmptyState(context, allDocs.isEmpty)
                        else if (_isGridView)
                          _buildDateGroupedGrid(context, filteredDocs)
                        else
                          _buildListView(context, filteredDocs),
                      ],
                    ),
                  ),
                ],
              ),

              // Floating Frosted Glass Selection Dock (Send, Move, Delete, More)
              if (_selectionMode && _selectedFilePaths.isNotEmpty)
                Positioned(
                  left: 16,
                  right: 16,
                  bottom: bottomPadding + 14,
                  child: _buildFloatingSelectionDock(context, state, allDocs),
                ),
            ],
          ),
        ),
      ),
    );
  }

  Widget _cleanFilterChip(
    String label,
    String key,
    Color bg,
    AppPalette palette,
  ) {
    return LiquidGlassPill(
      label: label,
      selected: _activeCategoryFilter == key,
      onTap: () => setState(() => _activeCategoryFilter = key),
      padding: const EdgeInsets.symmetric(horizontal: 18, vertical: 9),
    );
  }

  Widget _buildBreadcrumbBar(AppPalette palette) {
    final segments =
        _currentFolder.isEmpty ? <String>[] : _currentFolder.split('/');
    return SingleChildScrollView(
      scrollDirection: Axis.horizontal,
      child: Row(
        children: [
          GestureDetector(
            onTap: () => setState(() => _currentFolder = ''),
            child: Container(
              padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 5),
              decoration: BoxDecoration(
                color: _currentFolder.isEmpty
                    ? palette.accentContainer
                    : palette.primarySurface,
                borderRadius: BorderRadius.circular(10),
                border: Border.all(color: palette.border),
              ),
              child: Row(
                children: [
                  Icon(CupertinoIcons.folder,
                      size: 14,
                      color: _currentFolder.isEmpty
                          ? palette.primaryAccent
                          : palette.secondaryText),
                  const SizedBox(width: 6),
                  Text(
                    'All Files',
                    style: TextStyle(
                      color: _currentFolder.isEmpty
                          ? palette.primaryAccent
                          : palette.secondaryText,
                      fontSize: 12,
                      fontWeight: FontWeight.w600,
                    ),
                  ),
                ],
              ),
            ),
          ),
          for (int i = 0; i < segments.length; i++) ...[
            Padding(
              padding: const EdgeInsets.symmetric(horizontal: 4),
              child: Icon(CupertinoIcons.chevron_right,
                  size: 12, color: palette.mutedText),
            ),
            GestureDetector(
              onTap: () {
                setState(() {
                  _currentFolder = segments.sublist(0, i + 1).join('/');
                });
              },
              child: Container(
                padding:
                    const EdgeInsets.symmetric(horizontal: 10, vertical: 5),
                decoration: BoxDecoration(
                  color: i == segments.length - 1
                      ? palette.accentContainer
                      : palette.primarySurface,
                  borderRadius: BorderRadius.circular(10),
                  border: Border.all(color: palette.border),
                ),
                child: Text(
                  segments[i],
                  style: TextStyle(
                    color: i == segments.length - 1
                        ? palette.primaryAccent
                        : palette.secondaryText,
                    fontSize: 12,
                    fontWeight: FontWeight.w600,
                  ),
                ),
              ),
            ),
          ],
        ],
      ),
    );
  }

  String _sortLabel(FileSortOption opt) {
    switch (opt) {
      case FileSortOption.dateNewest:
        return 'Date';
      case FileSortOption.nameAsc:
        return 'Name';
      case FileSortOption.sizeLargest:
        return 'Size';
      case FileSortOption.typeAsc:
        return 'Type';
    }
  }

  void _showSortMenu(BuildContext context) {
    CompactActionSheet.show(
      context,
      title: 'Sort Files By',
      actions: [
        CompactActionItem(
          icon: CupertinoIcons.clock_fill,
          label: 'Date (Newest First)',
          onTap: () => setState(() => _sortOption = FileSortOption.dateNewest),
        ),
        CompactActionItem(
          icon: CupertinoIcons.textformat_abc,
          label: 'Name (A-Z)',
          onTap: () => setState(() => _sortOption = FileSortOption.nameAsc),
        ),
        CompactActionItem(
          icon: CupertinoIcons.arrow_up_arrow_down,
          label: 'Size (Largest First)',
          onTap: () => setState(() => _sortOption = FileSortOption.sizeLargest),
        ),
        CompactActionItem(
          icon: CupertinoIcons.doc_fill,
          label: 'File Type',
          onTap: () => setState(() => _sortOption = FileSortOption.typeAsc),
        ),
      ],
    );
  }

  Future<void> _confirmDeleteFolder(
      BuildContext context, String folderPath) async {
    final palette = AppPalette.of(context);
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        backgroundColor: palette.elevatedSurface,
        title: Text('Remove Folder',
            style: TextStyle(color: palette.primaryText, fontSize: 16)),
        content: Text(
          'Remove folder "$folderPath"? Files inside will return to All Files.',
          style: TextStyle(color: palette.secondaryText, fontSize: 13),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(ctx, false),
            child:
                Text('Cancel', style: TextStyle(color: palette.secondaryText)),
          ),
          FilledButton(
            onPressed: () => Navigator.pop(ctx, true),
            style: FilledButton.styleFrom(
                backgroundColor: AppSemanticColors.error),
            child: const Text('Remove', style: TextStyle(color: Colors.white)),
          ),
        ],
      ),
    );
    if (confirmed == true) {
      setState(() {
        _customFolders.remove(folderPath);
        _fileFolderOverrides.removeWhere((_, v) => v == folderPath);
      });
      await _saveFolderMetadata();
    }
  }

  String _dateGroupLabel(CloudFile file) {
    if (!file.hasVerifiedDate) return 'Cloud documents';
    final now = DateTime.now();
    final today = DateTime(now.year, now.month, now.day);
    final fileDay =
        DateTime(file.createdAt.year, file.createdAt.month, file.createdAt.day);
    final diff = today.difference(fileDay).inDays;
    if (diff <= 0) return 'Today';
    if (diff == 1) return 'Yesterday';
    if (diff <= 6) return '$diff days ago';
    if (file.createdAt.year == now.year) {
      return DateFormat('MMMM').format(file.createdAt);
    }
    return DateFormat('MMMM yyyy').format(file.createdAt);
  }

  Widget _buildDateGroupedGrid(BuildContext context, List<CloudFile> docFiles) {
    final palette = AppPalette.of(context);
    final Map<String, List<CloudFile>> groups = {};
    for (final file in docFiles) {
      final key = _dateGroupLabel(file);
      groups.putIfAbsent(key, () => []).add(file);
    }

    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        for (final entry in groups.entries) ...[
          _buildDateGroupSection(context, entry.key, entry.value, palette),
          const SizedBox(height: 18),
        ],
      ],
    );
  }

  Widget _buildDateGroupSection(
    BuildContext context,
    String label,
    List<CloudFile> items,
    AppPalette palette,
  ) {
    final isCollapsed = _collapsedGroups.contains(label);
    final allInGroupSelected = items.isNotEmpty &&
        items.every((f) => _selectedFilePaths.contains(f.path));

    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        InkWell(
          onTap: _selectionMode
              ? null
              : () {
                  setState(() {
                    if (isCollapsed) {
                      _collapsedGroups.remove(label);
                    } else {
                      _collapsedGroups.add(label);
                    }
                  });
                },
          borderRadius: BorderRadius.circular(8),
          child: Padding(
            padding: const EdgeInsets.symmetric(vertical: 8),
            child: Row(
              children: [
                Text(
                  '$label  |  ${items.length} ${items.length == 1 ? 'item' : 'items'}',
                  style: TextStyle(
                    color: palette.secondaryText,
                    fontSize: 13.5,
                    fontWeight: FontWeight.w500,
                  ),
                ),
                const Spacer(),
                if (_selectionMode)
                  GestureDetector(
                    onTap: () {
                      setState(() {
                        if (allInGroupSelected) {
                          for (final f in items) {
                            _selectedFilePaths.remove(f.path);
                          }
                          if (_selectedFilePaths.isEmpty) {
                            _selectionMode = false;
                          }
                        } else {
                          for (final f in items) {
                            _selectedFilePaths.add(f.path);
                          }
                        }
                      });
                    },
                    child: Container(
                      padding: const EdgeInsets.symmetric(
                          horizontal: 12, vertical: 5),
                      decoration: BoxDecoration(
                        color: const Color(0xFF222226),
                        borderRadius: BorderRadius.circular(16),
                      ),
                      child: Text(
                        allInGroupSelected ? 'Deselect all' : 'Select all',
                        style: const TextStyle(
                          color: Colors.white,
                          fontSize: 11.5,
                          fontWeight: FontWeight.w500,
                        ),
                      ),
                    ),
                  )
                else
                  Icon(
                    isCollapsed
                        ? CupertinoIcons.chevron_down
                        : CupertinoIcons.chevron_up,
                    color: palette.secondaryText,
                    size: 16,
                  ),
              ],
            ),
          ),
        ),
        if (!isCollapsed) ...[
          const SizedBox(height: 10),
          GridView.builder(
            shrinkWrap: true,
            physics: const NeverScrollableScrollPhysics(),
            gridDelegate: const SliverGridDelegateWithFixedCrossAxisCount(
              crossAxisCount: 4,
              crossAxisSpacing: 12,
              mainAxisSpacing: 18,
              childAspectRatio: 0.55,
            ),
            itemCount: items.length,
            itemBuilder: (context, index) =>
                _buildDocGridTile(context, items[index], palette),
          ),
        ],
      ],
    );
  }

  Widget _buildDocGridTile(
    BuildContext context,
    CloudFile file,
    AppPalette palette,
  ) {
    final isSelected = _selectedFilePaths.contains(file.path);
    final ext = file.extension.toLowerCase();
    final isPortraitDoc =
        ['doc', 'docx', 'txt', 'md', 'rtf', 'epub'].contains(ext);
    final isApk = ['apk', 'aab', 'xapk'].contains(ext);

    return GestureDetector(
      onLongPress: () {
        setState(() {
          _selectionMode = true;
          _selectedFilePaths.add(file.path);
        });
      },
      onTap: () {
        if (_selectionMode) {
          setState(() {
            if (isSelected) {
              _selectedFilePaths.remove(file.path);
              if (_selectedFilePaths.isEmpty) _selectionMode = false;
            } else {
              _selectedFilePaths.add(file.path);
            }
          });
        } else {
          final state = Provider.of<CloudState>(context, listen: false);
          state.recordFileOpened(file);
          ExternalFileOpener.openCloudFile(file, state, context: context);
        }
      },
      child: Column(
        children: [
          SizedBox(
            height: 62,
            child: Stack(
              alignment: Alignment.center,
              children: [
                if (isApk)
                  _buildApkThumbnail(file)
                else
                  _buildDocumentPageThumbnail(file, isPortrait: isPortraitDoc),
                if (_selectionMode)
                  Positioned(
                    bottom: 4,
                    child: Container(
                      width: 22,
                      height: 22,
                      decoration: BoxDecoration(
                        shape: BoxShape.circle,
                        color: isSelected
                            ? const Color(0xFF3B82F6)
                            : Colors.grey.withValues(alpha: 0.6),
                        border: Border.all(color: Colors.white, width: 1.5),
                      ),
                      child: isSelected
                          ? const Icon(CupertinoIcons.checkmark,
                              color: Colors.white, size: 12)
                          : null,
                    ),
                  ),
              ],
            ),
          ),
          const SizedBox(height: 8),
          Text(
            file.filename,
            maxLines: 2,
            overflow: TextOverflow.ellipsis,
            textAlign: TextAlign.center,
            style: TextStyle(
              color: palette.primaryText,
              fontSize: 12,
              fontWeight: FontWeight.w500,
              height: 1.25,
            ),
          ),
          const SizedBox(height: 3),
          if (file.hasVerifiedDate)
            Text(
              DateFormat('MM/dd').format(file.createdAt),
              style: TextStyle(
                color: palette.mutedText,
                fontSize: 10.5,
              ),
            ),
          Text(
            file.formattedSize,
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
            style: TextStyle(
              color: palette.mutedText,
              fontSize: 10.5,
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildApkThumbnail(CloudFile file) {
    final isCloudeXApk = file.filename.toLowerCase().contains('cloudex');
    final Widget fallbackBadge = Container(
      decoration: BoxDecoration(
        color: isCloudeXApk ? const Color(0xFF1D4ED8) : const Color(0xFF22C55E),
        borderRadius: BorderRadius.circular(14),
      ),
      child: Center(
        child: Icon(
          isCloudeXApk ? CupertinoIcons.cloud_fill : Icons.android_rounded,
          color: Colors.white,
          size: 28,
        ),
      ),
    );
    return ClipRRect(
      borderRadius: BorderRadius.circular(14),
      child: SizedBox(
        width: 54,
        height: 54,
        child: isCloudeXApk
            ? Image.asset(
                'assets/icon/app_icon.png',
                fit: BoxFit.cover,
                errorBuilder: (_, __, ___) => fallbackBadge,
              )
            : (file.thumbnailUrl != null && file.thumbnailUrl!.isNotEmpty)
                ? Image.network(
                    file.thumbnailUrl!,
                    fit: BoxFit.cover,
                    errorBuilder: (_, __, ___) => fallbackBadge,
                  )
                : fallbackBadge,
      ),
    );
  }

  Widget _buildDocumentPageThumbnail(CloudFile file,
      {required bool isPortrait}) {
    final ext = file.extension.toUpperCase();
    final Color barColor;
    switch (file.extension.toLowerCase()) {
      case 'pdf':
        barColor = const Color(0xFFDC2626);
        break;
      case 'doc':
      case 'docx':
        barColor = const Color(0xFF2563EB);
        break;
      case 'xls':
      case 'xlsx':
      case 'csv':
        barColor = const Color(0xFF16A34A);
        break;
      case 'ppt':
      case 'pptx':
        barColor = const Color(0xFFEA580C);
        break;
      case 'zip':
      case 'rar':
      case '7z':
        barColor = const Color(0xFF7C3AED);
        break;
      default:
        barColor = const Color(0xFF475569);
    }

    return Container(
      width: isPortrait ? 46 : 68,
      height: isPortrait ? 60 : 46,
      padding: const EdgeInsets.all(5),
      decoration: BoxDecoration(
        color: Colors.white,
        borderRadius: BorderRadius.circular(6),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Container(
            height: 4,
            width: isPortrait ? 24 : 34,
            decoration: BoxDecoration(
              color: barColor,
              borderRadius: BorderRadius.circular(2),
            ),
          ),
          const SizedBox(height: 4),
          Container(
            height: 2.5,
            width: double.infinity,
            color: const Color(0xFFCBD5E1),
          ),
          const SizedBox(height: 3),
          Container(
            height: 2.5,
            width: isPortrait ? 28 : 42,
            color: const Color(0xFFE2E8F0),
          ),
          const Spacer(),
          Align(
            alignment: Alignment.bottomRight,
            child: Text(
              ext.isEmpty
                  ? 'FILE'
                  : (ext.length > 4 ? ext.substring(0, 4) : ext),
              style: TextStyle(
                color: barColor,
                fontSize: 8,
                fontWeight: FontWeight.w800,
                letterSpacing: 0.2,
              ),
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildFloatingSelectionDock(
    BuildContext context,
    CloudState state,
    List<CloudFile> allDocs,
  ) {
    final selectedFiles =
        allDocs.where((f) => _selectedFilePaths.contains(f.path)).toList();

    return CloudSelectionDock(
      actions: [
        CloudSelectionAction(
          icon: CupertinoIcons.share,
          label: 'Send',
          onTap: () {
            if (selectedFiles.isNotEmpty) {
              Navigator.of(context).push(
                CupertinoPageRoute(
                  builder: (_) => FriendsSharingScreen(
                      initialFileToShare: selectedFiles.first),
                ),
              );
            }
          },
        ),
        CloudSelectionAction(
          icon: CupertinoIcons.folder,
          label: 'Folder',
          onTap: () => _moveFilesDialog(context, selectedFiles),
        ),
        CloudSelectionAction(
          icon: CupertinoIcons.trash,
          label: 'Delete',
          isDestructive: true,
          onTap: () => _showDeleteConfirmCard(context, state, selectedFiles),
        ),
        CloudSelectionAction(
          icon: CupertinoIcons.ellipsis_circle,
          label: 'More',
          onTap: () => _showSelectionMorePopover(context, state, selectedFiles),
        ),
      ],
    );
  }

  Future<void> _showDeleteConfirmCard(
    BuildContext context,
    CloudState state,
    List<CloudFile> selectedFiles,
  ) async {
    final count = selectedFiles.length;
    final confirmed = await CloudFloatingDeleteDialog.confirm(
      context,
      count: count,
      message:
          'Delete $count selected ${count == 1 ? 'item' : 'items'}? You can go to "Trash" to recover or permanently delete them.',
    );
    if (!confirmed || !mounted) return;
    await state.deleteFiles(selectedFiles, permanent: false);
    if (!mounted) return;
    setState(() {
      _selectedFilePaths.clear();
      _selectionMode = false;
    });
    if (context.mounted) {
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content:
              Text('Moved $count ${count == 1 ? 'file' : 'files'} to Trash.'),
        ),
      );
    }
  }

  void _showSelectionMorePopover(
    BuildContext context,
    CloudState state,
    List<CloudFile> selectedFiles,
  ) {
    if (selectedFiles.isEmpty) return;
    final bottomPadding = MediaQuery.of(context).padding.bottom;
    final single = selectedFiles.length == 1 ? selectedFiles.first : null;

    Widget item(
      BuildContext ctx,
      AppPalette palette,
      String label,
      IconData icon,
      VoidCallback onTap,
    ) {
      return InkWell(
        borderRadius: BorderRadius.circular(14),
        onTap: () {
          Navigator.of(ctx).pop();
          onTap();
        },
        child: Padding(
          padding: const EdgeInsets.symmetric(horizontal: 18, vertical: 13),
          child: Row(
            children: [
              Icon(icon, size: 17, color: palette.primaryText),
              const SizedBox(width: 12),
              Expanded(
                child: Text(
                  label,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: TextStyle(
                    color: palette.primaryText,
                    fontSize: 14.5,
                    fontWeight: FontWeight.w500,
                  ),
                ),
              ),
            ],
          ),
        ),
      );
    }

    showGeneralDialog<void>(
      context: context,
      barrierDismissible: true,
      barrierLabel: 'More options',
      barrierColor: Colors.black.withValues(alpha: 0.24),
      transitionDuration: const Duration(milliseconds: 190),
      pageBuilder: (ctx, anim1, anim2) {
        final palette = AppPalette.of(ctx);
        return SafeArea(
          child: Stack(
            children: [
              Positioned(
                right: 16,
                bottom: bottomPadding + 78,
                child: Material(
                  color: Colors.transparent,
                  child: SizedBox(
                    width: 232,
                    child: LiquidGlass(
                      materialLevel: 3,
                      blur: 30,
                      refractStrength: 15.0,
                      chromaticStrength: 1.8,
                      borderRadius: BorderRadius.circular(24),
                      padding: const EdgeInsets.symmetric(vertical: 6),
                      child: Column(
                        mainAxisSize: MainAxisSize.min,
                        crossAxisAlignment: CrossAxisAlignment.stretch,
                        children: [
                          item(
                            ctx,
                            palette,
                            single != null && single.isVault
                                ? 'Remove from private'
                                : 'Make private',
                            single != null && single.isVault
                                ? CupertinoIcons.lock_open
                                : CupertinoIcons.lock_shield,
                            () async {
                              for (final f in selectedFiles) {
                                await state.toggleVault(f);
                              }
                              if (mounted) {
                                setState(() {
                                  _selectionMode = false;
                                  _selectedFilePaths.clear();
                                });
                              }
                            },
                          ),
                          item(
                            ctx,
                            palette,
                            'Add to favorites',
                            CupertinoIcons.heart,
                            () {
                              for (final f in selectedFiles) {
                                if (!f.isFavorite) state.toggleFavorite(f);
                              }
                              setState(() {
                                _selectionMode = false;
                                _selectedFilePaths.clear();
                              });
                            },
                          ),
                          if (single != null)
                            item(
                              ctx,
                              palette,
                              'Rename',
                              CupertinoIcons.pencil,
                              () => _showRenameDocDialog(context, single),
                            ),
                          item(
                            ctx,
                            palette,
                            'Download',
                            CupertinoIcons.cloud_download,
                            () async {
                              await state.downloadFilesToDevice(
                                  selectedFiles, context);
                            },
                          ),
                          if (single != null)
                            item(
                              ctx,
                              palette,
                              'Open in another app',
                              CupertinoIcons.arrow_up_right_square,
                              () {
                                ExternalFileOpener.openCloudFile(single, state);
                              },
                            ),
                          if (single != null)
                            item(
                              ctx,
                              palette,
                              'Details',
                              CupertinoIcons.info_circle,
                              () {
                                FileInformationSheet.show(
                                  context,
                                  file: single,
                                  state: state,
                                );
                              },
                            ),
                        ],
                      ),
                    ),
                  ),
                ),
              ),
            ],
          ),
        );
      },
      transitionBuilder: (ctx, anim, secondary, child) {
        final curved =
            CurvedAnimation(parent: anim, curve: Curves.easeOutCubic);
        return FadeTransition(
          opacity: curved,
          child: ScaleTransition(
            scale: Tween<double>(begin: 0.92, end: 1.0).animate(curved),
            alignment: Alignment.bottomRight,
            child: child,
          ),
        );
      },
    );
  }

  void _showRenameDocDialog(BuildContext context, CloudFile file) {
    final ctrl = TextEditingController(text: file.filename);
    final state = Provider.of<CloudState>(context, listen: false);
    showCupertinoDialog(
      context: context,
      builder: (ctx) => CupertinoAlertDialog(
        title: const Text('Rename'),
        content: Padding(
          padding: const EdgeInsets.only(top: 12),
          child: CupertinoTextField(
            controller: ctrl,
            autofocus: true,
            style: const TextStyle(color: Colors.white, fontSize: 14),
          ),
        ),
        actions: [
          CupertinoDialogAction(
            onPressed: () => Navigator.pop(ctx),
            child: const Text('Cancel'),
          ),
          CupertinoDialogAction(
            isDefaultAction: true,
            onPressed: () async {
              final next = ctrl.text.trim();
              if (next.isNotEmpty) {
                Navigator.pop(ctx);
                await state.renameFile(file, next);
                if (mounted) {
                  setState(() {
                    _selectionMode = false;
                    _selectedFilePaths.clear();
                  });
                }
              }
            },
            child: const Text('Save'),
          ),
        ],
      ),
    );
  }

  Future<String?> _showCreateCloudFolderDialog(
    BuildContext context,
    CloudState state,
  ) async {
    final ctrl = TextEditingController();
    final created = await showCupertinoDialog<String>(
      context: context,
      builder: (ctx) => CupertinoAlertDialog(
        title: const Text('New Folder'),
        content: Padding(
          padding: const EdgeInsets.only(top: 12),
          child: CupertinoTextField(
            controller: ctrl,
            autofocus: true,
            placeholder: 'Folder name',
          ),
        ),
        actions: [
          CupertinoDialogAction(
            onPressed: () => Navigator.pop(ctx),
            child: const Text('Cancel'),
          ),
          CupertinoDialogAction(
            isDefaultAction: true,
            onPressed: () {
              final name = ctrl.text.trim();
              if (name.isNotEmpty) {
                state.createFolder(name, isVault: false);
                Navigator.pop(ctx, name);
              }
            },
            child: const Text('Create'),
          ),
        ],
      ),
    );
    ctrl.dispose();
    return created;
  }

  Future<void> _applyDocFolderTransfer(
    BuildContext context,
    CloudState state,
    List<CloudFile> files,
    String folderName,
  ) async {
    final mode = await CompactActionSheet.askMoveOrCopy(
      context,
      destinationName: folderName,
      count: files.length,
    );
    if (mode == null || !mounted) return;
    if (mode == 'copy') {
      await state.copyFilesToFolder(files, folderName);
    } else {
      await state.moveFilesToFolder(files, folderName);
    }
    if (!mounted) return;
    setState(() {
      _selectionMode = false;
      _selectedFilePaths.clear();
    });
    if (context.mounted) {
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text(
            '${mode == 'copy' ? 'Copied' : 'Moved'} ${files.length} item(s) to "$folderName".',
          ),
        ),
      );
    }
  }

  Future<void> _moveFilesDialog(
      BuildContext context, List<CloudFile> files) async {
    if (files.isEmpty) return;
    final state = Provider.of<CloudState>(context, listen: false);
    final palette = AppPalette.of(context);
    final folders = state.galleryFolders(isVault: false);
    final mergedNames = <String>{
      for (final f in folders) f.name,
      ..._customFolders,
    }.toList();

    await showModalBottomSheet<void>(
      context: context,
      backgroundColor: palette.secondarySurface,
      shape: const RoundedRectangleBorder(
        borderRadius: BorderRadius.vertical(top: Radius.circular(24)),
      ),
      builder: (ctx) => SafeArea(
        child: Padding(
          padding: const EdgeInsets.fromLTRB(20, 16, 20, 20),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Row(
                mainAxisAlignment: MainAxisAlignment.spaceBetween,
                children: [
                  Text(
                    'Place ${files.length} item${files.length == 1 ? '' : 's'} in Folder',
                    style: TextStyle(
                      color: palette.primaryText,
                      fontSize: 17,
                      fontWeight: FontWeight.w700,
                    ),
                  ),
                  CupertinoButton(
                    padding: EdgeInsets.zero,
                    onPressed: () async {
                      Navigator.pop(ctx);
                      final newName =
                          await _showCreateCloudFolderDialog(context, state);
                      if (newName != null &&
                          newName.isNotEmpty &&
                          context.mounted) {
                        if (!_customFolders.contains(newName)) {
                          setState(() => _customFolders.add(newName));
                          await _saveFolderMetadata();
                        }
                        if (context.mounted) {
                          await _applyDocFolderTransfer(
                              context, state, files, newName);
                        }
                      }
                    },
                    child: Text(
                      '+ New Folder',
                      style: TextStyle(
                        color: palette.primaryAccent,
                        fontSize: 13.5,
                        fontWeight: FontWeight.w700,
                      ),
                    ),
                  ),
                ],
              ),
              const SizedBox(height: 10),
              ListTile(
                contentPadding: EdgeInsets.zero,
                leading: Icon(CupertinoIcons.doc_on_doc,
                    color: palette.secondaryText),
                title: Text(
                  'All Files (Root)',
                  style: TextStyle(
                    color: palette.primaryText,
                    fontSize: 14,
                    fontWeight: FontWeight.w600,
                  ),
                ),
                onTap: () async {
                  Navigator.pop(ctx);
                  await state.moveFilesToFolder(files, null);
                  if (!mounted) return;
                  setState(() {
                    for (final f in files) {
                      _fileFolderOverrides.remove(f.path);
                    }
                    _selectionMode = false;
                    _selectedFilePaths.clear();
                  });
                  await _saveFolderMetadata();
                },
              ),
              if (mergedNames.isEmpty)
                Padding(
                  padding: const EdgeInsets.symmetric(vertical: 14),
                  child: Text(
                    'No folders yet. Tap "+ New Folder" above to create one.',
                    style: TextStyle(color: palette.mutedText, fontSize: 13),
                  ),
                )
              else
                ConstrainedBox(
                  constraints: const BoxConstraints(maxHeight: 260),
                  child: ListView.separated(
                    shrinkWrap: true,
                    itemCount: mergedNames.length,
                    separatorBuilder: (_, __) =>
                        Divider(color: palette.border, height: 1),
                    itemBuilder: (_, idx) {
                      final folderName = mergedNames[idx];
                      return ListTile(
                        contentPadding: EdgeInsets.zero,
                        leading: Icon(CupertinoIcons.folder_fill,
                            color: palette.primaryAccent),
                        title: Text(
                          folderName,
                          style: TextStyle(
                            color: palette.primaryText,
                            fontSize: 14,
                            fontWeight: FontWeight.w600,
                          ),
                        ),
                        trailing: Icon(CupertinoIcons.chevron_forward,
                            size: 16, color: palette.mutedText),
                        onTap: () async {
                          Navigator.pop(ctx);
                          await _applyDocFolderTransfer(
                              context, state, files, folderName);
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

  Widget _buildCategoryCard(
      String label, int count, IconData icon, Color color, String filterKey) {
    final isSelected = _activeCategoryFilter == filterKey;
    final palette = AppPalette.of(context);

    return GestureDetector(
      onTap: () => setState(() => _activeCategoryFilter = filterKey),
      child: AnimatedContainer(
        duration: const Duration(milliseconds: 200),
        padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 10),
        decoration: BoxDecoration(
          color: isSelected
              ? color.withValues(alpha: palette.isDark ? 0.25 : 0.14)
              : palette.primarySurface,
          borderRadius: BorderRadius.circular(16),
          border: Border.all(
            color: isSelected ? color.withValues(alpha: 0.6) : palette.border,
            width: isSelected ? 1.5 : 1,
          ),
        ),
        child: Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            Icon(icon, color: color, size: 18),
            const SizedBox(width: 8),
            Text(
              label,
              style: TextStyle(
                color: isSelected
                    ? (palette.isDark ? Colors.white : color)
                    : palette.primaryText,
                fontWeight: isSelected ? FontWeight.bold : FontWeight.w500,
                fontSize: 12,
              ),
            ),
            const SizedBox(width: 6),
            Container(
              padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 2),
              decoration: BoxDecoration(
                color: isSelected ? color : palette.secondarySurface,
                borderRadius: BorderRadius.circular(10),
              ),
              child: Text(
                '$count',
                style: TextStyle(
                  color: isSelected ? Colors.white : palette.secondaryText,
                  fontSize: 10,
                  fontWeight: FontWeight.bold,
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }

  Widget _buildEmptyState(BuildContext context, bool noDocsAtAll) {
    final palette = AppPalette.of(context);

    return Padding(
      padding: const EdgeInsets.symmetric(horizontal: 32, vertical: 72),
      child: Column(
        mainAxisAlignment: MainAxisAlignment.center,
        children: [
          Icon(
            CupertinoIcons.doc_text,
            size: 44,
            color: palette.mutedText.withValues(alpha: 0.65),
          ),
          const SizedBox(height: 14),
          Text(
            noDocsAtAll ? 'No documents found' : 'No files in this category',
            style: TextStyle(
              color: palette.secondaryText,
              fontWeight: FontWeight.w600,
              fontSize: 15,
            ),
          ),
          const SizedBox(height: 6),
          Text(
            noDocsAtAll
                ? 'Tap ⋮ to upload documents, PDFs, or packages.'
                : 'Try switching categories or uploading a file.',
            textAlign: TextAlign.center,
            style: TextStyle(
              color: palette.mutedText,
              fontSize: 12.5,
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildListView(BuildContext context, List<CloudFile> docFiles) {
    final palette = AppPalette.of(context);
    final dividerColor =
        palette.isDark ? Colors.white.withValues(alpha: 0.06) : palette.border;

    return ListView.separated(
      shrinkWrap: true,
      physics: const NeverScrollableScrollPhysics(),
      itemCount: docFiles.length,
      separatorBuilder: (_, __) => Divider(
        color: dividerColor,
        height: 0.5,
        indent: 51,
      ),
      itemBuilder: (context, index) {
        final file = docFiles[index];
        final isSelected = _selectedFilePaths.contains(file.path);
        return InkWell(
          borderRadius: BorderRadius.circular(10),
          onLongPress: () {
            setState(() {
              _selectionMode = true;
              _selectedFilePaths.add(file.path);
            });
          },
          onTap: () {
            if (_selectionMode) {
              setState(() {
                if (isSelected) {
                  _selectedFilePaths.remove(file.path);
                  if (_selectedFilePaths.isEmpty) _selectionMode = false;
                } else {
                  _selectedFilePaths.add(file.path);
                }
              });
            } else {
              final state = Provider.of<CloudState>(context, listen: false);
              state.recordFileOpened(file);
              ExternalFileOpener.openCloudFile(file, state, context: context);
            }
          },
          child: Padding(
            padding: const EdgeInsets.symmetric(vertical: 10),
            child: Row(
              children: [
                if (_selectionMode)
                  Padding(
                    padding: const EdgeInsets.only(right: 12),
                    child: Icon(
                      isSelected
                          ? CupertinoIcons.check_mark_circled_solid
                          : CupertinoIcons.circle,
                      color: isSelected
                          ? palette.primaryAccent
                          : palette.mutedText,
                      size: 21,
                    ),
                  )
                else
                  _buildFileIcon(file),
                const SizedBox(width: 13),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        file.filename,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: TextStyle(
                          color: palette.primaryText,
                          fontWeight: FontWeight.w500,
                          fontSize: 14,
                        ),
                      ),
                      const SizedBox(height: 2),
                      Text(
                        '${file.extension.toUpperCase()} · ${file.formattedSize}',
                        style: TextStyle(
                          color: palette.mutedText,
                          fontSize: 12,
                        ),
                      ),
                    ],
                  ),
                ),
                CupertinoButton(
                  padding: const EdgeInsets.only(left: 8),
                  minimumSize: Size.zero,
                  child: Icon(CupertinoIcons.ellipsis,
                      color: palette.mutedText, size: 17),
                  onPressed: () => _showDocActions(context, file),
                ),
              ],
            ),
          ),
        );
      },
    );
  }

  Widget _buildGridView(BuildContext context, List<CloudFile> docFiles) {
    final palette = AppPalette.of(context);

    return GridView.builder(
      shrinkWrap: true,
      physics: const NeverScrollableScrollPhysics(),
      gridDelegate: const SliverGridDelegateWithFixedCrossAxisCount(
        crossAxisCount: 2,
        crossAxisSpacing: 10,
        mainAxisSpacing: 10,
        childAspectRatio: 1.35,
      ),
      itemCount: docFiles.length,
      itemBuilder: (context, index) {
        final file = docFiles[index];
        final isSelected = _selectedFilePaths.contains(file.path);
        return GestureDetector(
          onLongPress: () {
            setState(() {
              _selectionMode = true;
              _selectedFilePaths.add(file.path);
            });
          },
          onTap: () {
            if (_selectionMode) {
              setState(() {
                if (isSelected) {
                  _selectedFilePaths.remove(file.path);
                  if (_selectedFilePaths.isEmpty) _selectionMode = false;
                } else {
                  _selectedFilePaths.add(file.path);
                }
              });
            } else {
              _showDocActions(context, file);
            }
          },
          child: Container(
            decoration: BoxDecoration(
              color: palette.primarySurface,
              borderRadius: BorderRadius.circular(18),
              border: Border.all(
                color: isSelected ? palette.primaryAccent : palette.border,
                width: isSelected ? 1.5 : 1,
              ),
            ),
            padding: const EdgeInsets.all(12),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              mainAxisAlignment: MainAxisAlignment.spaceBetween,
              children: [
                Row(
                  mainAxisAlignment: MainAxisAlignment.spaceBetween,
                  children: [
                    _buildFileIcon(file),
                    Icon(
                      _selectionMode
                          ? (isSelected
                              ? CupertinoIcons.check_mark_circled_solid
                              : CupertinoIcons.circle)
                          : CupertinoIcons.ellipsis,
                      color: isSelected
                          ? palette.primaryAccent
                          : palette.mutedText,
                      size: 16,
                    ),
                  ],
                ),
                Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      file.filename,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: TextStyle(
                        color: palette.primaryText,
                        fontWeight: FontWeight.bold,
                        fontSize: 12,
                      ),
                    ),
                    const SizedBox(height: 2),
                    Text(
                      '${file.extension.toUpperCase()} • ${file.formattedSize}',
                      style: TextStyle(
                        color: palette.secondaryText,
                        fontSize: 10,
                      ),
                    ),
                  ],
                ),
              ],
            ),
          ),
        );
      },
    );
  }

  void _showDocActions(BuildContext context, CloudFile file) {
    final state = Provider.of<CloudState>(context, listen: false);
    final aiConfigured = state.intelligenceService.isAiEnabled &&
        state.intelligenceService.settings.apiKey.trim().isNotEmpty;
    CompactActionSheet.show(
      context,
      title: file.filename,
      subtitle: '${file.formattedSize} · ${file.extension.toUpperCase()}',
      actions: [
        CompactActionItem(
          icon: CupertinoIcons.arrow_up_right_square_fill,
          label: 'Open with App',
          onTap: () => ExternalFileOpener.openCloudFile(
            file,
            state,
            forceExternal: true,
          ),
        ),
        CompactActionItem(
          icon: CupertinoIcons.info_circle_fill,
          label: 'File Information',
          onTap: () => FileInformationSheet.show(
            context,
            file: file,
            state: state,
            onMoveFolderRequested: () => _moveFilesDialog(context, [file]),
          ),
        ),
        CompactActionItem(
          icon: CupertinoIcons.cloud_download_fill,
          label: 'Download to Device',
          onTap: () => state.downloadFileToDevice(file, context),
        ),
        CompactActionItem(
          icon: CupertinoIcons.folder_fill,
          label: 'Move to Folder',
          onTap: () => _moveFilesDialog(context, [file]),
        ),
        CompactActionItem(
          icon: CupertinoIcons.person_2_fill,
          label: 'Share with Friend',
          onTap: () => Navigator.of(context).push(
            CupertinoPageRoute(
              builder: (_) => FriendsSharingScreen(initialFileToShare: file),
            ),
          ),
        ),
        if (aiConfigured) ...[
          CompactActionItem(
            icon: CupertinoIcons.chat_bubble_2_fill,
            label: 'Ask Bytex AI',
            onTap: () => AiAskDialog.show(context, file),
          ),
          CompactActionItem(
            icon: CupertinoIcons.pencil,
            label: 'Smart Rename',
            onTap: () => AiSmartNameDialog.show(context, file),
          ),
        ],
        CompactActionItem(
          icon: file.isFavorite
              ? CupertinoIcons.heart_slash_fill
              : CupertinoIcons.heart_fill,
          label: file.isFavorite ? 'Remove Favorite' : 'Add to Favorites',
          onTap: () => state.toggleFavorite(file),
        ),
        CompactActionItem(
          icon: CupertinoIcons.trash_fill,
          label: 'Move to Trash',
          isDestructive: true,
          onTap: () async {
            await state.deleteFile(file, permanent: false);
            SystemNoticeService.instance.show(
              'Moved "${file.filename}" to Trash (30-day retention).',
              type: SystemNoticeType.info,
            );
          },
        ),
      ],
    );
  }

  Widget _buildFileIcon(CloudFile file) {
    final ext = file.extension.toLowerCase();

    // For APK files, render the APK's actual app icon image if available
    if (ext == 'apk' || ext == 'aab' || ext == 'xapk') {
      final thumb = file.thumbnailUrl ?? '';
      Widget? apkImg;
      if (thumb.startsWith('assets/')) {
        apkImg = Image.asset(thumb, fit: BoxFit.cover);
      } else if (thumb.startsWith('http')) {
        apkImg = Image.network(
          thumb,
          fit: BoxFit.cover,
          errorBuilder: (_, __, ___) => Container(
            color: const Color(0xFF16A34A),
            child: const Icon(Icons.android_rounded,
                color: Colors.white, size: 20),
          ),
        );
      } else if (file.filename.toLowerCase().contains('cloudex')) {
        apkImg = Image.asset('assets/icon/app_icon.png', fit: BoxFit.cover);
      }

      if (apkImg != null) {
        return ClipRRect(
          borderRadius: BorderRadius.circular(9),
          child: SizedBox(width: 36, height: 36, child: apkImg),
        );
      }
      return Container(
        width: 36,
        height: 36,
        decoration: BoxDecoration(
          color: const Color(0xFF16A34A),
          borderRadius: BorderRadius.circular(9),
        ),
        child: const Icon(Icons.android_rounded, color: Colors.white, size: 20),
      );
    }

    Color bg;
    IconData icon;

    switch (ext) {
      case 'pdf':
        bg = const Color(0xFFDC2626);
        icon = CupertinoIcons.doc_text_fill;
        break;
      case 'btx':
        bg = const Color(0xFF7C3AED);
        icon = CupertinoIcons.book_fill;
        break;
      case 'doc':
      case 'docx':
      case 'rtf':
      case 'odt':
        bg = const Color(0xFF2563EB);
        icon = CupertinoIcons.doc_fill;
        break;
      case 'xls':
      case 'xlsx':
      case 'csv':
      case 'ods':
        bg = const Color(0xFF16A34A);
        icon = CupertinoIcons.table_fill;
        break;
      case 'ppt':
      case 'pptx':
      case 'key':
      case 'odp':
        bg = const Color(0xFFEA580C);
        icon = CupertinoIcons.tv_fill;
        break;
      case 'zip':
      case 'rar':
      case '7z':
      case 'tar':
      case 'gz':
      case 'iso':
        bg = const Color(0xFFD97706);
        icon = CupertinoIcons.archivebox_fill;
        break;
      case 'epub':
      case 'mobi':
      case 'azw3':
        bg = const Color(0xFF9333EA);
        icon = CupertinoIcons.book_solid;
        break;
      case 'dart':
      case 'ts':
      case 'js':
      case 'py':
      case 'c':
      case 'cpp':
      case 'java':
      case 'kt':
      case 'json':
      case 'yaml':
      case 'xml':
      case 'html':
      case 'css':
      case 'sql':
      case 'sh':
      case 'md':
      case 'txt':
      case 'log':
        bg = const Color(0xFF3F3F46);
        icon = CupertinoIcons.doc_plaintext;
        break;
      default:
        bg = const Color(0xFF3F3F46);
        icon = CupertinoIcons.doc_fill;
    }

    return Container(
      width: 36,
      height: 36,
      decoration: BoxDecoration(
        color: bg,
        borderRadius: BorderRadius.circular(9),
      ),
      child: Icon(icon, color: Colors.white, size: 18),
    );
  }
}
