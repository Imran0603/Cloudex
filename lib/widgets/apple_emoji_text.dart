import 'package:cached_network_image/cached_network_image.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';

/// Renders text with authentic Apple iOS Emoji PNGs (via cached CDN) on Android/Linux/Windows,
/// falling back gracefully to native emoji glyphs on iOS/macOS or when offline.
class AppleEmojiText extends StatelessWidget {
  final String text;
  final TextStyle? style;
  final int? maxLines;
  final TextOverflow? overflow;
  final TextAlign? textAlign;
  final bool enlargeEmojiOnly;

  const AppleEmojiText(
    this.text, {
    super.key,
    this.style,
    this.maxLines,
    this.overflow,
    this.textAlign,
    this.enlargeEmojiOnly = false,
  });

  static bool get _useNativeAppleEmoji =>
      !kIsWeb &&
      (defaultTargetPlatform == TargetPlatform.iOS ||
          defaultTargetPlatform == TargetPlatform.macOS);

  /// Converts a Unicode emoji grapheme cluster into the Apple 15.1.2 CDN PNG URL.
  static String appleEmojiCdnUrl(String emoji) {
    final hasKeycap = emoji.contains('\u20E3');
    final runes = emoji.runes
        .where((r) => hasKeycap ? true : r != 0xFE0F)
        .map((r) => r.toRadixString(16).toLowerCase().padLeft(4, '0'))
        .join('-');
    return 'https://cdn.jsdelivr.net/npm/emoji-datasource-apple@15.1.2/img/apple/64/$runes.png';
  }

  /// Returns true if a single grapheme cluster represents an emoji.
  static bool isEmojiCluster(String cluster) {
    if (cluster.isEmpty) return false;
    final runes = cluster.runes.toList();
    if (runes.contains(0x20E3)) return true; // Keycap emojis (1️⃣, #️⃣)
    if (runes.contains(0xFE0F)) {
      // Variation selector-16 explicitly requests emoji presentation (❤️, ‼️, ❓)
      final first = runes.first;
      if (first >= 0x00A9) return true;
    }
    for (final r in runes) {
      if ((r >= 0x1F000 && r <= 0x1FAFF) ||
          (r >= 0x2600 && r <= 0x27BF) ||
          (r >= 0x231A && r <= 0x23FA) ||
          (r >= 0x2B05 && r <= 0x2B55) ||
          (r >= 0x1F1E6 && r <= 0x1F1FF) ||
          r == 0x203C ||
          r == 0x2049 ||
          r == 0x3030 ||
          r == 0x303D ||
          r == 0x3297 ||
          r == 0x3299) {
        return true;
      }
    }
    return false;
  }

  static bool _isPureEmojiMessage(String raw) {
    final trimmed = raw.trim();
    if (trimmed.isEmpty) return false;
    int emojiCount = 0;
    for (final g in trimmed.characters) {
      if (g.trim().isEmpty) continue;
      if (!isEmojiCluster(g)) return false;
      emojiCount++;
      if (emojiCount > 4) return false;
    }
    return emojiCount > 0;
  }

  static Widget buildEmojiGlyph(
    String emoji, {
    required double size,
    TextStyle? fallbackStyle,
  }) {
    if (_useNativeAppleEmoji) {
      return Text(
        emoji,
        style: (fallbackStyle ?? const TextStyle()).copyWith(
          fontSize: size * 0.88,
          height: 1.0,
        ),
      );
    }
    return CachedNetworkImage(
      imageUrl: appleEmojiCdnUrl(emoji),
      width: size,
      height: size,
      fit: BoxFit.contain,
      fadeInDuration: const Duration(milliseconds: 60),
      placeholder: (_, __) => SizedBox(
        width: size,
        height: size,
        child: Center(
          child: Text(
            emoji,
            style: (fallbackStyle ?? const TextStyle()).copyWith(
              fontSize: size * 0.84,
              height: 1.0,
            ),
          ),
        ),
      ),
      errorWidget: (_, __, ___) => Text(
        emoji,
        style: (fallbackStyle ?? const TextStyle()).copyWith(
          fontSize: size * 0.84,
          height: 1.0,
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final effectiveStyle = style ?? DefaultTextStyle.of(context).style;
    final baseFontSize = effectiveStyle.fontSize ?? 15.5;

    if (text.isEmpty) {
      return Text(
        text,
        style: effectiveStyle,
        maxLines: maxLines,
        overflow: overflow,
        textAlign: textAlign,
      );
    }

    final isJumbo = enlargeEmojiOnly && _isPureEmojiMessage(text);
    final glyphSize = isJumbo ? (baseFontSize * 1.95).clamp(26.0, 36.0) : baseFontSize * 1.22;

    if (_useNativeAppleEmoji) {
      return Text(
        text,
        style: isJumbo
            ? effectiveStyle.copyWith(fontSize: glyphSize, height: 1.15)
            : effectiveStyle,
        maxLines: maxLines,
        overflow: overflow,
        textAlign: textAlign,
      );
    }

    final spans = <InlineSpan>[];
    final buf = StringBuffer();
    bool hasAnyEmoji = false;

    for (final g in text.characters) {
      if (isEmojiCluster(g)) {
        hasAnyEmoji = true;
        if (buf.isNotEmpty) {
          spans.add(TextSpan(text: buf.toString(), style: effectiveStyle));
          buf.clear();
        }
        spans.add(
          WidgetSpan(
            alignment: PlaceholderAlignment.middle,
            child: Padding(
              padding: EdgeInsets.symmetric(horizontal: isJumbo ? 2.0 : 0.8),
              child: buildEmojiGlyph(
                g,
                size: glyphSize,
                fallbackStyle: effectiveStyle,
              ),
            ),
          ),
        );
      } else {
        buf.write(g);
      }
    }

    if (!hasAnyEmoji) {
      return Text(
        text,
        style: effectiveStyle,
        maxLines: maxLines,
        overflow: overflow,
        textAlign: textAlign,
      );
    }

    if (buf.isNotEmpty) {
      spans.add(TextSpan(text: buf.toString(), style: effectiveStyle));
    }

    return Text.rich(
      TextSpan(children: spans, style: effectiveStyle),
      maxLines: maxLines,
      overflow: overflow ?? TextOverflow.clip,
      textAlign: textAlign ?? TextAlign.start,
    );
  }
}
