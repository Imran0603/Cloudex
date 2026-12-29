import 'package:flutter/material.dart';

/// A deliberately small, data-only allow-list for UI changes delivered remotely.
/// It cannot introduce widgets, routes, or executable code.
@immutable
class RemoteUiConfig {
  static const int supportedSchemaVersion = 1;

  static const RemoteUiConfig defaults = RemoteUiConfig(
    revision: 0,
    enabled: false,
    accent: 'blue',
    cardStyle: 'solid',
    motion: 'ios',
    showStudioShortcut: true,
    showAlbums: true,
    homeTitle: 'Imran',
  );

  final int revision;
  final bool enabled;
  final String accent;
  final String cardStyle;
  final String motion;
  final bool showStudioShortcut;
  final bool showAlbums;
  final String homeTitle;

  const RemoteUiConfig({
    required this.revision,
    required this.enabled,
    required this.accent,
    required this.cardStyle,
    required this.motion,
    required this.showStudioShortcut,
    required this.showAlbums,
    required this.homeTitle,
  });

  Color get accentColor => switch (accent) {
        'violet' => const Color(0xFFBF5AF2),
        'cyan' => const Color(0xFF64D2FF),
        'green' => const Color(0xFF30D158),
        'orange' => const Color(0xFFFF9F0A),
        _ => const Color(0xFF0A84FF),
      };

  bool get animationsEnabled => motion != 'reduced';
  bool get usesGlassCards => cardStyle == 'glass';

  static RemoteUiConfig? tryParse(
    Map<String, dynamic> json, {
    required int installedVersionCode,
  }) {
    final schemaVersion = json['schemaVersion'];
    final revision = json['revision'];
    if (schemaVersion is! int || schemaVersion != supportedSchemaVersion) {
      return null;
    }
    if (revision is! int || revision < 1) {
      return null;
    }

    final minVersionCode = json['minAppVersionCode'] ?? 1;
    final maxVersionCode = json['maxAppVersionCode'] ?? 0x7fffffff;
    if (minVersionCode is! int ||
        maxVersionCode is! int ||
        minVersionCode < 1 ||
        maxVersionCode < minVersionCode) {
      return null;
    }
    if (installedVersionCode < minVersionCode ||
        installedVersionCode > maxVersionCode) {
      return null;
    }

    final enabled = json['enabled'] ?? true;
    final accent = json['accent'] ?? 'blue';
    final cardStyle = json['cardStyle'] ?? 'solid';
    final motion = json['motion'] ?? 'ios';
    final showStudioShortcut = json['showStudioShortcut'] ?? true;
    final showAlbums = json['showAlbums'] ?? true;
    final homeTitle = json['homeTitle'] ?? 'Imran';

    if (enabled is! bool ||
        accent is! String ||
        !const {'blue', 'violet', 'cyan', 'green', 'orange'}.contains(accent) ||
        cardStyle is! String ||
        !const {'solid', 'glass'}.contains(cardStyle) ||
        motion is! String ||
        !const {'ios', 'reduced'}.contains(motion) ||
        showStudioShortcut is! bool ||
        showAlbums is! bool ||
        homeTitle is! String ||
        homeTitle.trim().isEmpty ||
        homeTitle.length > 24 ||
        homeTitle.contains(RegExp(r'[\x00-\x1F]'))) {
      return null;
    }

    if (!enabled) return defaults.copyWith(revision: revision);
    return RemoteUiConfig(
      revision: revision,
      enabled: enabled,
      accent: accent,
      cardStyle: cardStyle,
      motion: motion,
      showStudioShortcut: showStudioShortcut,
      showAlbums: showAlbums,
      homeTitle: homeTitle.trim(),
    );
  }

  Map<String, dynamic> toJson() => {
        'schemaVersion': supportedSchemaVersion,
        'revision': revision,
        'enabled': enabled,
        'accent': accent,
        'cardStyle': cardStyle,
        'motion': motion,
        'showStudioShortcut': showStudioShortcut,
        'showAlbums': showAlbums,
        'homeTitle': homeTitle,
      };

  RemoteUiConfig copyWith({int? revision}) => RemoteUiConfig(
        revision: revision ?? this.revision,
        enabled: enabled,
        accent: accent,
        cardStyle: cardStyle,
        motion: motion,
        showStudioShortcut: showStudioShortcut,
        showAlbums: showAlbums,
        homeTitle: homeTitle,
      );
}
