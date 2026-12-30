/// Datei-Header: `lib/features/profile/widgets/user_avatar_circle.dart`
/// Zweck: Wiederverwendbares, reaktives Avatar-Widget für Topbar (`AppBar`) und
/// Profil-Ansichten, das `photoUrl`/`avatarUrl` (HTTPS oder Data-URI) sowie
/// optionale lokale Vorschau-Bytes konsistent und absturzfrei darstellt.
/// Architektur-Einordnung: Präsentationsschicht (`lib/features/profile/widgets/`),
/// nutzt granulare Riverpod-Selektoren (`.select(...)`) ohne unnötige Rebuilds
/// (`AGENTS.md` Regel 10).
library;

import 'dart:convert';
import 'dart:typed_data';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import '../../../core/design/app_colors.dart';
import '../../auth/providers/auth_provider.dart';
import '../../auth/providers/user_provider.dart';
import '../services/profile_avatar_service.dart';

/// Stellt ein Benutzer-Profilbild reaktiv über Firestore (`photoUrl` / `avatarUrl`)
/// und Firebase-Auth-Fallback dar.
///
/// Was: Unterstützt lokale Vorschau-Bytes während/vor Upload (`previewBytes`),
/// explizit übergebene URLs (`photoUrlOverride`) sowie automatische Riverpod-Bindung
/// an [userDocumentProvider] und [authStateChangesProvider].
/// Warum: Vermeidet duplizierte Base64-/NetworkImage-Logik in Topbar und Profilbildern
/// und fängt Netzwerkfehler ohne Crash ab (`AGENTS.md` Regel 10).
class UserAvatarCircle extends ConsumerWidget {
  /// Radius des kreisförmigen Avatars.
  final double radius;

  /// Optionale explizite URL (falls vorhanden, überschreibt den Provider-Lookup).
  final String? photoUrlOverride;

  /// Optionale lokale Bild-Bytes (z. B. direkt nach Auswahl im Onboarding/Profil).
  final Uint8List? previewBytes;

  /// Optionale Hintergrundfarbe des Platzhalter-Kreises.
  final Color? backgroundColor;

  /// Optionale Icon-Farbe des Standard-Platzhalters.
  final Color? iconColor;

  /// Erstellt einen [UserAvatarCircle].
  const UserAvatarCircle({
    super.key,
    this.radius = 16,
    this.photoUrlOverride,
    this.previewBytes,
    this.backgroundColor,
    this.iconColor,
  });

  /// Erzeugt sicher den passenden [ImageProvider] für lokale Bytes, Data-URIs oder HTTPS-URLs.
  static ImageProvider? buildImageProvider({
    String? url,
    Uint8List? previewBytes,
  }) {
    if (previewBytes != null && previewBytes.isNotEmpty) {
      return MemoryImage(previewBytes);
    }
    if (url == null || url.trim().isEmpty) return null;
    final clean = url.trim();
    if (clean.startsWith('data:image')) {
      try {
        return MemoryImage(base64Decode(clean.split(',').last));
      } catch (_) {
        return null;
      }
    }
    if (clean.startsWith('http://') || clean.startsWith('https://')) {
      return NetworkImage(clean);
    }
    return null;
  }

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final bool isDark = Theme.of(context).brightness == Brightness.dark;
    final String? effectiveUrl;
    String? initials;
    if (photoUrlOverride != null) {
      effectiveUrl = photoUrlOverride;
    } else {
      final authUser = ref.watch(
        authStateChangesProvider.select((s) => s.valueOrNull),
      );
      final userDoc = ref.watch(
        userDocumentProvider.select((docAsync) => docAsync.valueOrNull),
      );
      effectiveUrl = ProfileAvatarService.resolveAvatarUrl(
        userDoc,
        authUser: authUser,
      );
      initials = _resolveInitials(userDoc, authEmail: authUser?.email, authName: authUser?.displayName);
    }

    final ImageProvider? imageProvider = buildImageProvider(
      url: effectiveUrl,
      previewBytes: previewBytes,
    );

    final Color fallbackBg = backgroundColor ??
        AppColors.subtleSurface(isDark: isDark);
    final Color fallbackIcon =
        iconColor ?? AppColors.primaryAccent(isDark: isDark);
    final Color borderColor = AppColors.cardBorderFor(isDark: isDark);

    return Container(
      decoration: BoxDecoration(
        shape: BoxShape.circle,
        border: Border.all(color: borderColor, width: 1),
      ),
      child: CircleAvatar(
        radius: radius,
        backgroundColor: fallbackBg,
        backgroundImage: imageProvider,
        onBackgroundImageError: imageProvider != null ? (_, __) {} : null,
        child: imageProvider == null
            ? (initials != null
                ? Text(
                    initials,
                    style: TextStyle(
                      fontSize: radius >= 18 ? 13 : 11.5,
                      fontWeight: FontWeight.w700,
                      color: fallbackIcon,
                      height: 1.0,
                    ),
                  )
                : Icon(
                    Icons.person,
                    size: radius,
                    color: fallbackIcon,
                  ))
            : null,
      ),
    );
  }

  /// Ermittelt kompakte 1- bis 2-stellige Initialen aus Profildaten oder E-Mail
  /// als ruhigen Fallback, wenn noch kein Profilbild hinterlegt ist.
  static String? _resolveInitials(
    Map<String, dynamic>? doc, {
    String? authName,
    String? authEmail,
  }) {
    final profile = doc?['profile'] is Map
        ? Map<String, dynamic>.from(doc!['profile'] as Map)
        : const <String, dynamic>{};
    final first = (profile['firstName'] as String? ?? doc?['firstName'] as String? ?? '').trim();
    final last = (profile['lastName'] as String? ?? doc?['lastName'] as String? ?? '').trim();
    if (first.isNotEmpty && last.isNotEmpty) {
      return '${first[0]}${last[0]}'.toUpperCase();
    }
    final displayName = (profile['displayName'] as String? ??
            doc?['displayName'] as String? ??
            authName ??
            '')
        .trim();
    if (displayName.isNotEmpty) {
      final parts = displayName.split(RegExp(r'\s+'));
      if (parts.length >= 2 && parts[0].isNotEmpty && parts[1].isNotEmpty) {
        return '${parts[0][0]}${parts[1][0]}'.toUpperCase();
      }
      return displayName[0].toUpperCase();
    }
    final email = (doc?['email'] as String? ?? authEmail ?? '').trim();
    if (email.isNotEmpty) {
      return email[0].toUpperCase();
    }
    return null;
  }
}
