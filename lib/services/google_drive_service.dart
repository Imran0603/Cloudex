import 'dart:async';
import 'package:html/parser.dart' as html_parser;
import 'package:http/http.dart' as http;
import 'social_media_download_service.dart';

class GoogleDriveEntry {
  final String id;
  final String name;
  final bool isFolder;
  final String webUrl;
  final String downloadUrl;
  final String? parentFolderName;

  const GoogleDriveEntry({
    required this.id,
    required this.name,
    required this.isFolder,
    required this.webUrl,
    required this.downloadUrl,
    this.parentFolderName,
  });

  String get extension {
    final dot = name.lastIndexOf('.');
    if (dot <= 0 || dot >= name.length - 1) return '';
    return name.substring(dot + 1).toLowerCase();
  }

  SocialMediaItemKind get itemKind {
    switch (extension) {
      case 'mp4':
      case 'mov':
      case 'mkv':
      case 'webm':
      case 'avi':
      case 'm4v':
      case '3gp':
        return SocialMediaItemKind.video;
      case 'mp3':
      case 'm4a':
      case 'wav':
      case 'flac':
      case 'aac':
      case 'ogg':
      case 'opus':
        return SocialMediaItemKind.audio;
      case 'jpg':
      case 'jpeg':
      case 'png':
      case 'webp':
      case 'gif':
      case 'heic':
      case 'bmp':
        return SocialMediaItemKind.image;
      default:
        return SocialMediaItemKind.file;
    }
  }

  String get mimeType {
    switch (extension) {
      case 'mp4':
      case 'm4v':
        return 'video/mp4';
      case 'mov':
        return 'video/quicktime';
      case 'mkv':
        return 'video/x-matroska';
      case 'webm':
        return 'video/webm';
      case 'mp3':
        return 'audio/mpeg';
      case 'm4a':
        return 'audio/mp4';
      case 'wav':
        return 'audio/wav';
      case 'flac':
        return 'audio/flac';
      case 'jpg':
      case 'jpeg':
        return 'image/jpeg';
      case 'png':
        return 'image/png';
      case 'webp':
        return 'image/webp';
      case 'gif':
        return 'image/gif';
      case 'pdf':
        return 'application/pdf';
      case 'zip':
        return 'application/zip';
      case 'docx':
        return 'application/vnd.openxmlformats-officedocument.wordprocessingml.document';
      case 'xlsx':
        return 'application/vnd.openxmlformats-officedocument.spreadsheetml.sheet';
      case 'pptx':
        return 'application/vnd.openxmlformats-officedocument.presentationml.presentation';
      case 'txt':
        return 'text/plain';
      default:
        return 'application/octet-stream';
    }
  }

  SocialMediaItem toSocialMediaItem() {
    final ext = extension.isNotEmpty ? extension : 'bin';
    return SocialMediaItem(
      id: 'gdrive_$id',
      label: name,
      kind: itemKind,
      ext: ext,
      mimeType: mimeType,
      directUrl: downloadUrl,
      refererUrl: webUrl,
    );
  }
}

class GoogleDriveBrowseResult {
  final String rootId;
  final String title;
  final String sourceUrl;
  final bool isFolderLink;
  final List<GoogleDriveEntry> folders;
  final List<GoogleDriveEntry> files;

  const GoogleDriveBrowseResult({
    required this.rootId,
    required this.title,
    required this.sourceUrl,
    required this.isFolderLink,
    required this.folders,
    required this.files,
  });

  bool get isEmpty => folders.isEmpty && files.isEmpty;
  int get totalCount => folders.length + files.length;
}

class GoogleDriveParsedLink {
  final String id;
  final bool isDefinitelyFolder;
  final bool isDefinitelyFile;
  final String? docsExportExt; // docx | xlsx | pptx | pdf

  const GoogleDriveParsedLink({
    required this.id,
    this.isDefinitelyFolder = false,
    this.isDefinitelyFile = false,
    this.docsExportExt,
  });
}

/// Public Google Drive Folder & File Resolver (zero API key required for shared links).
class GoogleDriveService {
  GoogleDriveService._();

  static const String _ua =
      'Mozilla/5.0 (Windows NT 10.0; Win64; x64) AppleWebKit/537.36 '
      '(KHTML, like Gecko) Chrome/131.0.0.0 Safari/537.36';

  static bool isGoogleDriveUrl(String raw) {
    final low = raw.trim().toLowerCase();
    return low.contains('drive.google.com/') ||
        low.contains('drive.usercontent.google.com/') ||
        low.contains('docs.google.com/document/') ||
        low.contains('docs.google.com/spreadsheets/') ||
        low.contains('docs.google.com/presentation/');
  }

  static GoogleDriveParsedLink? parseLink(String raw) {
    final uri = Uri.tryParse(raw.trim());
    if (uri == null) return null;
    final host = uri.host.toLowerCase();
    final path = uri.path;

    if (host.contains('docs.google.com')) {
      final m = RegExp(r'/(document|spreadsheets|presentation)/d/([a-zA-Z0-9_-]{10,})')
          .firstMatch(path);
      if (m != null) {
        final kind = m.group(1)!;
        final id = m.group(2)!;
        final ext = kind == 'spreadsheets'
            ? 'xlsx'
            : (kind == 'presentation' ? 'pptx' : 'pdf');
        return GoogleDriveParsedLink(
          id: id,
          isDefinitelyFile: true,
          docsExportExt: ext,
        );
      }
    }

    if (!host.contains('drive.google.com') &&
        !host.contains('drive.usercontent.google.com')) {
      return null;
    }

    final folderMatch =
        RegExp(r'/folders/([a-zA-Z0-9_-]{10,})').firstMatch(path);
    if (folderMatch != null) {
      return GoogleDriveParsedLink(
        id: folderMatch.group(1)!,
        isDefinitelyFolder: true,
      );
    }

    final fileMatch = RegExp(r'/file/d/([a-zA-Z0-9_-]{10,})').firstMatch(path);
    if (fileMatch != null) {
      return GoogleDriveParsedLink(
        id: fileMatch.group(1)!,
        isDefinitelyFile: true,
      );
    }

    final qId = uri.queryParameters['id']?.trim();
    if (qId != null && RegExp(r'^[a-zA-Z0-9_-]{10,}$').hasMatch(qId)) {
      return GoogleDriveParsedLink(id: qId);
    }

    return null;
  }

  static String buildDirectDownloadUrl(String fileId, {String? docsExportExt}) {
    if (docsExportExt == 'xlsx') {
      return 'https://docs.google.com/spreadsheets/d/$fileId/export?format=xlsx';
    }
    if (docsExportExt == 'pptx') {
      return 'https://docs.google.com/presentation/d/$fileId/export/pptx';
    }
    if (docsExportExt == 'pdf') {
      return 'https://docs.google.com/document/d/$fileId/export?format=pdf';
    }
    return 'https://drive.usercontent.google.com/download?id=$fileId&export=download&confirm=t';
  }

  /// Resolves a pasted Google Drive link into either a folder listing (subfolders + files)
  /// or a single-file listing.
  static Future<GoogleDriveBrowseResult> browseLink(String rawUrl) async {
    final parsed = parseLink(rawUrl);
    if (parsed == null) {
      throw Exception('Invalid Google Drive link.');
    }

    if (parsed.isDefinitelyFile) {
      final entry = await _resolveSingleFile(
        parsed.id,
        rawUrl,
        docsExportExt: parsed.docsExportExt,
      );
      return GoogleDriveBrowseResult(
        rootId: parsed.id,
        title: entry.name,
        sourceUrl: rawUrl,
        isFolderLink: false,
        folders: const [],
        files: [entry],
      );
    }

    // Try listing as a folder first (handles both /folders/<id> and /open?id=<id>)
    try {
      final folderRes = await browseFolderById(parsed.id, sourceUrl: rawUrl);
      if (parsed.isDefinitelyFolder || !folderRes.isEmpty) {
        return folderRes;
      }
    } catch (e) {
      if (parsed.isDefinitelyFolder) rethrow;
    }

    // Fallback for /open?id=<id> pointing to a single file
    final entry = await _resolveSingleFile(parsed.id, rawUrl);
    return GoogleDriveBrowseResult(
      rootId: parsed.id,
      title: entry.name,
      sourceUrl: rawUrl,
      isFolderLink: false,
      folders: const [],
      files: [entry],
    );
  }

  /// Lists all immediate subfolders and files inside a public Google Drive folder.
  static Future<GoogleDriveBrowseResult> browseFolderById(
    String folderId, {
    String? sourceUrl,
    String? fallbackTitle,
  }) async {
    final embedUrl =
        'https://drive.google.com/embeddedfolderview?id=$folderId#list';
    final res = await http.get(
      Uri.parse(embedUrl),
      headers: const {
        'User-Agent': _ua,
        'Accept': 'text/html,application/xhtml+xml,*/*;q=0.8',
        'Accept-Language': 'en-US,en;q=0.9',
      },
    ).timeout(const Duration(seconds: 18));

    if (res.statusCode == 403 || res.statusCode == 401) {
      throw Exception(
        'This Google Drive folder is private. Set sharing to "Anyone with the link" first.',
      );
    }
    if (res.statusCode != 200) {
      throw Exception('Could not load Google Drive folder (HTTP ${res.statusCode}).');
    }

    final body = res.body;
    if (body.contains('accounts.google.com/ServiceLogin') ||
        body.contains('You need access')) {
      throw Exception(
        'This Google Drive folder requires permission. Set it to "Anyone with the link".',
      );
    }

    final doc = html_parser.parse(body);
    var title = doc.querySelector('title')?.text.trim() ?? '';
    title = title.replaceAll(RegExp(r'\s*-\s*Google Drive\s*$', caseSensitive: false), '').trim();
    if (title.isEmpty) title = fallbackTitle ?? 'Google Drive Folder';

    final folders = <GoogleDriveEntry>[];
    final files = <GoogleDriveEntry>[];
    final seenIds = <String>{};

    // Primary parser: embeddedfolderview `.flip-entry` items
    for (final entryEl in doc.querySelectorAll('.flip-entry')) {
      final rawDomId = entryEl.id.trim(); // e.g. entry-1a2B3c...
      final linkEl = entryEl.querySelector('a[href]');
      final href = linkEl?.attributes['href']?.trim() ?? '';
      final nameEl = entryEl.querySelector('.flip-entry-title');
      final name = (nameEl?.text ?? linkEl?.text ?? '').trim();
      if (name.isEmpty) continue;

      String itemId = '';
      if (rawDomId.startsWith('entry-') && rawDomId.length > 10) {
        itemId = rawDomId.substring(6).trim();
      }
      final parsedHref = parseLink(href);
      if (itemId.isEmpty && parsedHref != null) {
        itemId = parsedHref.id;
      }
      if (itemId.isEmpty || !seenIds.add(itemId)) continue;

      final isFolder = href.contains('/folders/') ||
          (parsedHref?.isDefinitelyFolder ?? false) ||
          entryEl.innerHtml.contains('folder');

      if (isFolder) {
        folders.add(GoogleDriveEntry(
          id: itemId,
          name: name,
          isFolder: true,
          webUrl: 'https://drive.google.com/drive/folders/$itemId',
          downloadUrl: '',
          parentFolderName: title,
        ));
      } else {
        final docsExt = parsedHref?.docsExportExt;
        final finalName = (docsExt != null && !name.toLowerCase().endsWith('.$docsExt'))
            ? '$name.$docsExt'
            : name;
        files.add(GoogleDriveEntry(
          id: itemId,
          name: finalName,
          isFolder: false,
          webUrl: href.isNotEmpty
              ? href
              : 'https://drive.google.com/file/d/$itemId/view',
          downloadUrl: buildDirectDownloadUrl(itemId, docsExportExt: docsExt),
          parentFolderName: title,
        ));
      }
    }

    // Secondary fallback: anchor tags if Google changes class names
    if (folders.isEmpty && files.isEmpty) {
      for (final a in doc.querySelectorAll('a[href]')) {
        final href = a.attributes['href']?.trim() ?? '';
        final parsedHref = parseLink(href);
        if (parsedHref == null || parsedHref.id == folderId) continue;
        if (!seenIds.add(parsedHref.id)) continue;
        final name = a.text.trim();
        if (name.isEmpty) continue;
        if (parsedHref.isDefinitelyFolder) {
          folders.add(GoogleDriveEntry(
            id: parsedHref.id,
            name: name,
            isFolder: true,
            webUrl: 'https://drive.google.com/drive/folders/${parsedHref.id}',
            downloadUrl: '',
            parentFolderName: title,
          ));
        } else {
          files.add(GoogleDriveEntry(
            id: parsedHref.id,
            name: name,
            isFolder: false,
            webUrl: href,
            downloadUrl: buildDirectDownloadUrl(
              parsedHref.id,
              docsExportExt: parsedHref.docsExportExt,
            ),
            parentFolderName: title,
          ));
        }
      }
    }

    return GoogleDriveBrowseResult(
      rootId: folderId,
      title: title,
      sourceUrl: sourceUrl ?? 'https://drive.google.com/drive/folders/$folderId',
      isFolderLink: true,
      folders: folders,
      files: files,
    );
  }

  static Future<GoogleDriveEntry> _resolveSingleFile(
    String fileId,
    String rawUrl, {
    String? docsExportExt,
  }) async {
    String name = 'Google_Drive_$fileId';
    try {
      final viewUrl = docsExportExt != null
          ? rawUrl
          : 'https://drive.google.com/file/d/$fileId/view';
      final res = await http.get(
        Uri.parse(viewUrl),
        headers: const {'User-Agent': _ua},
      ).timeout(const Duration(seconds: 12));
      if (res.statusCode == 200) {
        final doc = html_parser.parse(res.body);
        final ogTitle = doc
            .querySelector('meta[property="og:title"]')
            ?.attributes['content']
            ?.trim();
        final pageTitle = doc.querySelector('title')?.text.trim();
        var candidate = (ogTitle != null && ogTitle.isNotEmpty)
            ? ogTitle
            : (pageTitle ?? '');
        candidate = candidate
            .replaceAll(RegExp(r'\s*-\s*Google (Drive|Docs|Sheets|Slides)\s*$', caseSensitive: false), '')
            .trim();
        if (candidate.isNotEmpty &&
            candidate.toLowerCase() != 'google drive' &&
            !candidate.toLowerCase().contains('sign in')) {
          name = candidate;
        }
      }
    } catch (_) {}

    if (docsExportExt != null && !name.toLowerCase().endsWith('.$docsExportExt')) {
      name = '$name.$docsExportExt';
    }

    return GoogleDriveEntry(
      id: fileId,
      name: name,
      isFolder: false,
      webUrl: rawUrl,
      downloadUrl: buildDirectDownloadUrl(fileId, docsExportExt: docsExportExt),
    );
  }

  /// Recursively expands selected folders + direct files into a flat list of
  /// downloadable files (preserving each file's folder name for Cloud organization).
  static Future<List<GoogleDriveEntry>> expandSelectionToFiles({
    required List<GoogleDriveEntry> selectedFolders,
    required List<GoogleDriveEntry> selectedFiles,
    int maxDepth = 4,
    int maxTotalFiles = 200,
  }) async {
    final result = <GoogleDriveEntry>[];
    final seenFileIds = <String>{};

    for (final f in selectedFiles) {
      if (seenFileIds.add(f.id)) result.add(f);
    }

    Future<void> walkFolder(GoogleDriveEntry folder, int depth) async {
      if (depth > maxDepth || result.length >= maxTotalFiles) return;
      try {
        final res = await browseFolderById(
          folder.id,
          fallbackTitle: folder.name,
        );
        for (final file in res.files) {
          if (result.length >= maxTotalFiles) break;
          if (seenFileIds.add(file.id)) {
            result.add(GoogleDriveEntry(
              id: file.id,
              name: file.name,
              isFolder: false,
              webUrl: file.webUrl,
              downloadUrl: file.downloadUrl,
              parentFolderName: folder.name,
            ));
          }
        }
        for (final sub in res.folders) {
          if (result.length >= maxTotalFiles) break;
          await walkFolder(sub, depth + 1);
        }
      } catch (_) {}
    }

    for (final folder in selectedFolders) {
      if (result.length >= maxTotalFiles) break;
      await walkFolder(folder, 1);
    }

    return result;
  }
}
