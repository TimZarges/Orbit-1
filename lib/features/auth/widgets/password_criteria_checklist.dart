import 'package:flutter/material.dart';
import '../../../core/design/app_colors.dart';

/// Reusable Widget zur interaktiven Live-Validierung von Passwort-Kriterien.
///
/// Prüft und visualisiert folgende Sicherheitskriterien in Echtzeit (Light & Dark,
/// DE & EN, Option-A+-Kontrast):
/// 1. Mindestens 8 Zeichen Länge
/// 2. Mindestens 1 Großbuchstabe (A-Z)
/// 3. Mindestens 1 Kleinbuchstabe (a-z)
/// 4. Mindestens 1 Zahl oder Sonderzeichen (0-9, !@#$%...)
/// 5. Optionale Übereinstimmung von Passwort und Passwort-Bestätigung
class PasswordCriteriaChecklist extends StatelessWidget {
  /// Das aktuell eingegebene Passwort.
  final String password;

  /// Optionales Bestätigungspasswort. Wenn gesetzt, wird die Übereinstimmung geprüft.
  final String? confirmPassword;

  /// Optionaler Sprachcode (`de` oder `en`).
  final String languageCode;

  /// Optionaler Override für dunklen Hintergrund (z. B. Legacy-Navy-Screen).
  final bool? forceDark;

  const PasswordCriteriaChecklist({
    super.key,
    required this.password,
    this.confirmPassword,
    this.languageCode = 'de',
    this.forceDark,
  });

  /// Prüft, ob ein Passwort alle Mindestsicherheitskriterien erfüllt.
  static bool isPasswordValid(String password, [String? confirmPassword]) {
    final hasMinLength = password.length >= 8;
    final hasUpper = password.contains(RegExp(r'[A-Z]'));
    final hasLower = password.contains(RegExp(r'[a-z]'));
    final hasDigitOrSpecial =
        password.contains(RegExp(r'[0-9!@#\$%^&*(),.?":{}|<>]'));

    if (!hasMinLength || !hasUpper || !hasLower || !hasDigitOrSpecial) {
      return false;
    }

    if (confirmPassword != null) {
      return confirmPassword.isNotEmpty && confirmPassword == password;
    }

    return true;
  }

  @override
  Widget build(BuildContext context) {
    final isDark =
        forceDark ?? (Theme.of(context).brightness == Brightness.dark);
    final isEn = languageCode == 'en';
    final hasMinLength = password.length >= 8;
    final hasUpper = password.contains(RegExp(r'[A-Z]'));
    final hasLower = password.contains(RegExp(r'[a-z]'));
    final hasDigitOrSpecial =
        password.contains(RegExp(r'[0-9!@#\$%^&*(),.?":{}|<>]'));
    final checkMatch = confirmPassword != null;
    final matchesConfirm = checkMatch &&
        confirmPassword!.isNotEmpty &&
        confirmPassword == password;

    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        _buildItem(
          key: const Key('pwd_rule_min_length'),
          satisfied: hasMinLength,
          isDark: isDark,
          text: isEn ? 'At least 8 characters' : 'Mindestens 8 Zeichen',
        ),
        _buildItem(
          key: const Key('pwd_rule_uppercase'),
          satisfied: hasUpper,
          isDark: isDark,
          text: isEn
              ? 'At least 1 uppercase letter (A-Z)'
              : 'Mindestens 1 Großbuchstabe (A-Z)',
        ),
        _buildItem(
          key: const Key('pwd_rule_lowercase'),
          satisfied: hasLower,
          isDark: isDark,
          text: isEn
              ? 'At least 1 lowercase letter (a-z)'
              : 'Mindestens 1 Kleinbuchstabe (a-z)',
        ),
        _buildItem(
          key: const Key('pwd_rule_digit_special'),
          satisfied: hasDigitOrSpecial,
          isDark: isDark,
          text: isEn
              ? 'At least 1 digit or special character'
              : 'Mindestens 1 Zahl oder Sonderzeichen',
        ),
        if (checkMatch)
          _buildItem(
            key: const Key('pwd_rule_match'),
            satisfied: matchesConfirm,
            isDark: isDark,
            text: isEn ? 'Passwords match' : 'Passwörter stimmen überein',
          ),
      ],
    );
  }

  Widget _buildItem({
    required Key key,
    required bool satisfied,
    required bool isDark,
    required String text,
  }) {
    final successColor = AppColors.statusSuccess(isDark: isDark);
    final mutedColor = AppColors.secondaryText(isDark: isDark);
    final activeTextColor = AppColors.primaryText(isDark: isDark);

    return Padding(
      key: key,
      padding: const EdgeInsets.symmetric(vertical: 2.0),
      child: Row(
        children: [
          Icon(
            satisfied
                ? Icons.check_circle_rounded
                : Icons.radio_button_unchecked_rounded,
            size: 14,
            color: satisfied ? successColor : mutedColor,
          ),
          const SizedBox(width: 8),
          Expanded(
            child: Text(
              text,
              style: TextStyle(
                color: satisfied ? activeTextColor : mutedColor,
                fontSize: 11.5,
                fontWeight: satisfied ? FontWeight.w600 : FontWeight.normal,
              ),
            ),
          ),
        ],
      ),
    );
  }
}
