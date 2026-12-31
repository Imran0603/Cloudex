import 'dart:io';
import 'package:cached_network_image/cached_network_image.dart';
import 'package:flutter/cupertino.dart';
import 'package:flutter/material.dart';
import 'package:share_plus/share_plus.dart';
import '../services/ai_web_search_service.dart';

/// Clean ChatGPT + iOS native rich multimedia card strip rendered inside
/// CloudeX AI Chat replies (Photos, YouTube Videos, Music Studio Tracks,
/// OpenStreetMap/Google Maps Locations, Public Cloud Files, and Web Links).
class AiRichMediaStrip extends StatelessWidget {
  final List<AiRichMediaCard> cards;
  final bool isDark;
  final Color textColor;
  final Color secondaryText;
  final Color accentColor;
  final void Function(String url) onOpenUrl;
  final void Function(AiRichMediaCard card)? onPlayMusic;
  final void Function(AiRichMediaCard card)? onOpenFile;

  const AiRichMediaStrip({
    super.key,
    required this.cards,
    required this.isDark,
    required this.textColor,
    required this.secondaryText,
    required this.accentColor,
    required this.onOpenUrl,
    this.onPlayMusic,
    this.onOpenFile,
  });

  @override
  Widget build(BuildContext context) {
    if (cards.isEmpty) return const SizedBox.shrink();

    final photos = cards.where((c) => c.type == 'photo').toList(growable: false);
    final videos = cards.where((c) => c.type == 'video').toList(growable: false);
    final locations =
        cards.where((c) => c.type == 'location').toList(growable: false);
    final music = cards.where((c) => c.type == 'music').toList(growable: false);
    final files = cards.where((c) => c.type == 'file').toList(growable: false);
    final links = cards.where((c) => c.type == 'link').toList(growable: false);

    final surface = isDark
        ? Colors.white.withValues(alpha: 0.06)
        : Colors.black.withValues(alpha: 0.035);
    final border = isDark
        ? Colors.white.withValues(alpha: 0.11)
        : Colors.black.withValues(alpha: 0.08);

    final sections = <Widget>[];

    if (photos.isNotEmpty) {
      sections.add(_buildPhotoStrip(photos, surface, border));
    }
    if (videos.isNotEmpty) {
      sections.add(_buildVideoStrip(videos, surface, border));
    }
    for (final loc in locations) {
      sections.add(_buildLocationCard(loc, surface, border));
    }
    for (final track in music) {
      sections.add(_buildMusicCard(track, surface, border));
    }
    for (final file in files) {
      sections.add(_buildFileCard(file, surface, border));
    }
    for (final link in links) {
      sections.add(_buildLinkCard(link, surface, border));
    }

    if (sections.isEmpty) return const SizedBox.shrink();

    return Padding(
      padding: const EdgeInsets.only(top: 10),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          for (int i = 0; i < sections.length; i++) ...[
            if (i > 0) const SizedBox(height: 8),
            sections[i],
          ],
        ],
      ),
    );
  }

  Widget _buildPhotoStrip(
    List<AiRichMediaCard> photos,
    Color surface,
    Color border,
  ) {
    return SizedBox(
      height: 136,
      child: ListView.separated(
        scrollDirection: Axis.horizontal,
        itemCount: photos.length,
        separatorBuilder: (_, __) => const SizedBox(width: 8),
        itemBuilder: (context, index) {
          final p = photos[index];
          final imgUrl = p.thumbnailUrl ?? p.url;
          final isLocalFile = imgUrl.startsWith('file://');
          final localPath = isLocalFile ? imgUrl.substring(7) : '';
          return GestureDetector(
            onTap: () {
              if (isLocalFile && localPath.isNotEmpty) {
                Share.shareXFiles([XFile(localPath)], text: p.title);
              } else if (p.url.isNotEmpty) {
                onOpenUrl(p.url);
              }
            },
            child: Container(
              width: isLocalFile ? 220 : 168,
              decoration: BoxDecoration(
                color: surface,
                borderRadius: BorderRadius.circular(14),
                border: Border.all(color: border),
              ),
              clipBehavior: Clip.antiAlias,
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Expanded(
                    child: SizedBox(
                      width: double.infinity,
                      child: isLocalFile
                          ? Image.file(
                              File(localPath),
                              fit: BoxFit.cover,
                              errorBuilder: (_, __, ___) => Container(
                                color: surface,
                                alignment: Alignment.center,
                                child: Icon(
                                  CupertinoIcons.photo,
                                  size: 22,
                                  color: secondaryText,
                                ),
                              ),
                            )
                          : CachedNetworkImage(
                              imageUrl: imgUrl,
                              fit: BoxFit.cover,
                              placeholder: (_, __) => Container(
                                color: surface,
                                alignment: Alignment.center,
                                child: Icon(
                                  CupertinoIcons.photo,
                                  size: 22,
                                  color: secondaryText,
                                ),
                              ),
                              errorWidget: (_, __, ___) => Container(
                                color: surface,
                                alignment: Alignment.center,
                                child: Icon(
                                  CupertinoIcons.photo,
                                  size: 22,
                                  color: secondaryText,
                                ),
                              ),
                            ),
                    ),
                  ),
                  Padding(
                    padding:
                        const EdgeInsets.symmetric(horizontal: 8, vertical: 6),
                    child: Text(
                      p.subtitle.isNotEmpty ? p.subtitle : p.title,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: TextStyle(
                        fontSize: 11,
                        fontWeight: FontWeight.w500,
                        color: secondaryText,
                      ),
                    ),
                  ),
                ],
              ),
            ),
          );
        },
      ),
    );
  }

  Widget _buildVideoStrip(
    List<AiRichMediaCard> videos,
    Color surface,
    Color border,
  ) {
    return SizedBox(
      height: 164,
      child: ListView.separated(
        scrollDirection: Axis.horizontal,
        itemCount: videos.length,
        separatorBuilder: (_, __) => const SizedBox(width: 10),
        itemBuilder: (context, index) {
          final v = videos[index];
          return GestureDetector(
            onTap: v.url.isNotEmpty ? () => onOpenUrl(v.url) : null,
            child: Container(
              width: 214,
              decoration: BoxDecoration(
                color: surface,
                borderRadius: BorderRadius.circular(14),
                border: Border.all(color: border),
              ),
              clipBehavior: Clip.antiAlias,
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  SizedBox(
                    height: 114,
                    width: double.infinity,
                    child: Stack(
                      fit: StackFit.expand,
                      children: [
                        if (v.thumbnailUrl != null &&
                            v.thumbnailUrl!.isNotEmpty)
                          CachedNetworkImage(
                            imageUrl: v.thumbnailUrl!,
                            fit: BoxFit.cover,
                            errorWidget: (_, __, ___) => Container(
                              color: surface,
                              alignment: Alignment.center,
                              child: Icon(
                                CupertinoIcons.play_rectangle,
                                size: 28,
                                color: secondaryText,
                              ),
                            ),
                          )
                        else
                          Container(
                            color: surface,
                            alignment: Alignment.center,
                            child: Icon(
                              CupertinoIcons.play_rectangle,
                              size: 28,
                              color: secondaryText,
                            ),
                          ),
                        Center(
                          child: Container(
                            width: 40,
                            height: 40,
                            decoration: BoxDecoration(
                              color: Colors.black.withValues(alpha: 0.62),
                              shape: BoxShape.circle,
                              border: Border.all(
                                color: Colors.white.withValues(alpha: 0.35),
                              ),
                            ),
                            child: const Icon(
                              CupertinoIcons.play_fill,
                              size: 18,
                              color: Colors.white,
                            ),
                          ),
                        ),
                      ],
                    ),
                  ),
                  Expanded(
                    child: Padding(
                      padding: const EdgeInsets.symmetric(
                        horizontal: 10,
                        vertical: 7,
                      ),
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        mainAxisAlignment: MainAxisAlignment.center,
                        children: [
                          Text(
                            v.title,
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: TextStyle(
                              fontSize: 12.5,
                              fontWeight: FontWeight.w600,
                              color: textColor,
                            ),
                          ),
                          const SizedBox(height: 2),
                          Text(
                            v.subtitle.isNotEmpty ? v.subtitle : 'YouTube',
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: TextStyle(
                              fontSize: 11,
                              color: secondaryText,
                            ),
                          ),
                        ],
                      ),
                    ),
                  ),
                ],
              ),
            ),
          );
        },
      ),
    );
  }

  Widget _buildLocationCard(
    AiRichMediaCard loc,
    Color surface,
    Color border,
  ) {
    final coords = (loc.lat != null && loc.lng != null)
        ? '${loc.lat!.toStringAsFixed(4)}, ${loc.lng!.toStringAsFixed(4)}'
        : '';
    return GestureDetector(
      onTap: loc.url.isNotEmpty ? () => onOpenUrl(loc.url) : null,
      child: Container(
        width: double.infinity,
        padding: const EdgeInsets.all(12),
        decoration: BoxDecoration(
          color: surface,
          borderRadius: BorderRadius.circular(14),
          border: Border.all(color: border),
        ),
        child: Row(
          children: [
            Container(
              width: 40,
              height: 40,
              decoration: BoxDecoration(
                color: accentColor.withValues(alpha: 0.14),
                borderRadius: BorderRadius.circular(11),
              ),
              child: Icon(
                CupertinoIcons.map_pin_ellipse,
                size: 20,
                color: accentColor,
              ),
            ),
            const SizedBox(width: 11),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    loc.title,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: TextStyle(
                      fontSize: 13.5,
                      fontWeight: FontWeight.w600,
                      color: textColor,
                    ),
                  ),
                  if (loc.subtitle.isNotEmpty) ...[
                    const SizedBox(height: 2),
                    Text(
                      loc.subtitle,
                      maxLines: 2,
                      overflow: TextOverflow.ellipsis,
                      style: TextStyle(
                        fontSize: 11.5,
                        color: secondaryText,
                        height: 1.3,
                      ),
                    ),
                  ],
                  if (coords.isNotEmpty) ...[
                    const SizedBox(height: 3),
                    Text(
                      coords,
                      style: TextStyle(
                        fontSize: 10.5,
                        fontFamily: 'monospace',
                        color: secondaryText,
                      ),
                    ),
                  ],
                ],
              ),
            ),
            const SizedBox(width: 8),
            Container(
              padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 7),
              decoration: BoxDecoration(
                color: isDark ? Colors.white : Colors.black,
                borderRadius: BorderRadius.circular(999),
              ),
              child: Text(
                'Peta',
                style: TextStyle(
                  fontSize: 11.5,
                  fontWeight: FontWeight.w600,
                  color: isDark ? Colors.black : Colors.white,
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }

  Widget _buildMusicCard(
    AiRichMediaCard track,
    Color surface,
    Color border,
  ) {
    return GestureDetector(
      onTap: () {
        if (onPlayMusic != null) {
          onPlayMusic!(track);
        } else if (track.url.isNotEmpty) {
          onOpenUrl(track.url);
        }
      },
      child: Container(
        width: double.infinity,
        padding: const EdgeInsets.all(11),
        decoration: BoxDecoration(
          color: surface,
          borderRadius: BorderRadius.circular(14),
          border: Border.all(color: border),
        ),
        child: Row(
          children: [
            Container(
              width: 42,
              height: 42,
              decoration: BoxDecoration(
                color: accentColor.withValues(alpha: 0.14),
                borderRadius: BorderRadius.circular(10),
              ),
              clipBehavior: Clip.antiAlias,
              child: track.thumbnailUrl != null &&
                      track.thumbnailUrl!.startsWith('http')
                  ? CachedNetworkImage(
                      imageUrl: track.thumbnailUrl!,
                      fit: BoxFit.cover,
                      errorWidget: (_, __, ___) => Icon(
                        CupertinoIcons.music_note_2,
                        size: 20,
                        color: accentColor,
                      ),
                    )
                  : Icon(
                      CupertinoIcons.music_note_2,
                      size: 20,
                      color: accentColor,
                    ),
            ),
            const SizedBox(width: 11),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    track.title,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: TextStyle(
                      fontSize: 13.5,
                      fontWeight: FontWeight.w600,
                      color: textColor,
                    ),
                  ),
                  if (track.subtitle.isNotEmpty) ...[
                    const SizedBox(height: 2),
                    Text(
                      track.subtitle,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: TextStyle(
                        fontSize: 11.5,
                        color: secondaryText,
                      ),
                    ),
                  ],
                ],
              ),
            ),
            const SizedBox(width: 8),
            Container(
              padding: const EdgeInsets.symmetric(horizontal: 11, vertical: 7),
              decoration: BoxDecoration(
                color: isDark ? Colors.white : Colors.black,
                borderRadius: BorderRadius.circular(999),
              ),
              child: Row(
                mainAxisSize: MainAxisSize.min,
                children: [
                  Icon(
                    CupertinoIcons.play_fill,
                    size: 11,
                    color: isDark ? Colors.black : Colors.white,
                  ),
                  const SizedBox(width: 4),
                  Text(
                    'Main',
                    style: TextStyle(
                      fontSize: 11.5,
                      fontWeight: FontWeight.w600,
                      color: isDark ? Colors.black : Colors.white,
                    ),
                  ),
                ],
              ),
            ),
          ],
        ),
      ),
    );
  }

  Widget _buildFileCard(
    AiRichMediaCard file,
    Color surface,
    Color border,
  ) {
    final subLower = file.subtitle.toLowerCase();
    IconData icon = CupertinoIcons.doc_text;
    if (subLower.contains('jpg') ||
        subLower.contains('jpeg') ||
        subLower.contains('png') ||
        subLower.contains('webp')) {
      icon = CupertinoIcons.photo;
    } else if (subLower.contains('mp4') ||
        subLower.contains('mov') ||
        subLower.contains('mkv')) {
      icon = CupertinoIcons.film;
    } else if (subLower.contains('mp3') ||
        subLower.contains('wav') ||
        subLower.contains('flac')) {
      icon = CupertinoIcons.music_note;
    }

    return GestureDetector(
      onTap: () {
        if (onOpenFile != null) {
          onOpenFile!(file);
        } else if (file.url.isNotEmpty) {
          onOpenUrl(file.url);
        }
      },
      child: Container(
        width: double.infinity,
        padding: const EdgeInsets.all(11),
        decoration: BoxDecoration(
          color: surface,
          borderRadius: BorderRadius.circular(14),
          border: Border.all(color: border),
        ),
        child: Row(
          children: [
            Container(
              width: 38,
              height: 38,
              decoration: BoxDecoration(
                color: isDark
                    ? Colors.white.withValues(alpha: 0.08)
                    : Colors.black.withValues(alpha: 0.06),
                borderRadius: BorderRadius.circular(10),
              ),
              child: Icon(icon, size: 19, color: textColor),
            ),
            const SizedBox(width: 11),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    file.title,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: TextStyle(
                      fontSize: 13,
                      fontWeight: FontWeight.w600,
                      color: textColor,
                    ),
                  ),
                  if (file.subtitle.isNotEmpty) ...[
                    const SizedBox(height: 2),
                    Text(
                      file.subtitle,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: TextStyle(fontSize: 11.5, color: secondaryText),
                    ),
                  ],
                ],
              ),
            ),
            Icon(
              CupertinoIcons.chevron_right,
              size: 15,
              color: secondaryText,
            ),
          ],
        ),
      ),
    );
  }

  Widget _buildLinkCard(
    AiRichMediaCard link,
    Color surface,
    Color border,
  ) {
    return GestureDetector(
      onTap: link.url.isNotEmpty ? () => onOpenUrl(link.url) : null,
      child: Container(
        width: double.infinity,
        padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 10),
        decoration: BoxDecoration(
          color: surface,
          borderRadius: BorderRadius.circular(12),
          border: Border.all(color: border),
        ),
        child: Row(
          children: [
            Icon(CupertinoIcons.globe, size: 16, color: accentColor),
            const SizedBox(width: 9),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    link.title,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: TextStyle(
                      fontSize: 12.5,
                      fontWeight: FontWeight.w600,
                      color: textColor,
                    ),
                  ),
                  if (link.subtitle.isNotEmpty)
                    Text(
                      link.subtitle,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: TextStyle(fontSize: 11, color: secondaryText),
                    ),
                ],
              ),
            ),
            Icon(
              CupertinoIcons.arrow_up_right,
              size: 14,
              color: secondaryText,
            ),
          ],
        ),
      ),
    );
  }
}
