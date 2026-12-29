import 'dart:io';

import 'package:flutter/cupertino.dart';
import 'package:flutter/foundation.dart' show kIsWeb;
import 'package:flutter/material.dart';
import 'package:provider/provider.dart';

import '../screens/profile_screen.dart';
import '../services/account_service.dart';
import '../theme/app_tokens.dart';

/// Shared account avatar used in the app bars.
class ProfileAvatarButton extends StatelessWidget {
  final double size;
  final EdgeInsetsGeometry? padding;

  const ProfileAvatarButton({
    super.key,
    this.size = 36,
    this.padding,
  });

  String _initials(String name) {
    final parts = name.trim().split(RegExp(r'\s+')).where((p) => p.isNotEmpty);
    final selected = parts.take(2).toList();
    if (selected.isEmpty) return 'U';
    return selected.map((part) => part.characters.first.toUpperCase()).join();
  }

  @override
  Widget build(BuildContext context) {
    final account = context.watch<AccountService>().account;
    final palette = AppPalette.of(context);
    final accent = Theme.of(context).colorScheme.primary;
    final path = account.avatarPath;
    final hasImage = !kIsWeb &&
        account.isSignedIn &&
        path != null &&
        path.isNotEmpty &&
        File(path).existsSync();

    return Padding(
      padding: padding ?? const EdgeInsets.only(right: 16),
      child: Semantics(
        button: true,
        label: 'Open profile',
        child: GestureDetector(
          onTap: () => Navigator.of(context).push(
            CupertinoPageRoute(builder: (_) => const ProfileScreen()),
          ),
          child: CircleAvatar(
            radius: size / 2,
            backgroundColor: account.isSignedIn
                ? accent.withValues(alpha: 0.2)
                : palette.secondarySurface,
            backgroundImage: hasImage ? FileImage(File(path)) : null,
            child: hasImage
                ? null
                : account.isSignedIn
                    ? Text(
                        _initials(account.username),
                        style: TextStyle(
                          color: accent,
                          fontWeight: FontWeight.w600,
                          fontSize: size * 0.34,
                        ),
                      )
                    : Icon(
                        CupertinoIcons.person_fill,
                        color: palette.mutedText,
                        size: size * 0.48,
                      ),
          ),
        ),
      ),
    );
  }
}
