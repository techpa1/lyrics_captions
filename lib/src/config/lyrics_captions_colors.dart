import 'package:flutter/material.dart';

/// Colors for lyrics / captions UI. Hosts supply these via [LyricsCaptionsStyle].
@immutable
class LyricsCaptionsColors {
  const LyricsCaptionsColors({
    this.accent = const Color(0xFF4C8DFF),
    this.onAccent = const Color(0xFFFFFFFF),
    this.textPrimary = const Color(0xFF111111),
    this.textSecondary = const Color(0xFF666666),
    this.iconPrimary = const Color(0xFF111111),
    this.surface = const Color(0xFFF5F5F5),
    this.surfaceMuted = const Color(0xFFE8E8E8),
    this.sheetBackground = const Color(0xFFFFFFFF),
    this.handle = const Color(0xFFD0D0D0),
  });

  final Color accent;
  final Color onAccent;
  final Color textPrimary;
  final Color textSecondary;
  final Color iconPrimary;
  final Color surface;
  final Color surfaceMuted;
  final Color sheetBackground;
  final Color handle;

  factory LyricsCaptionsColors.light() => const LyricsCaptionsColors();

  factory LyricsCaptionsColors.dark() => const LyricsCaptionsColors(
        accent: Color(0xFF7EB1FF),
        onAccent: Color(0xFF0B0B0B),
        textPrimary: Color(0xFFF5F5F5),
        textSecondary: Color(0xFFB0B0B0),
        iconPrimary: Color(0xFFF5F5F5),
        surface: Color(0xFF1E1E1E),
        surfaceMuted: Color(0xFF2A2A2A),
        sheetBackground: Color(0xFF121212),
        handle: Color(0xFF3A3A3A),
      );

  LyricsCaptionsColors copyWith({
    Color? accent,
    Color? onAccent,
    Color? textPrimary,
    Color? textSecondary,
    Color? iconPrimary,
    Color? surface,
    Color? surfaceMuted,
    Color? sheetBackground,
    Color? handle,
  }) {
    return LyricsCaptionsColors(
      accent: accent ?? this.accent,
      onAccent: onAccent ?? this.onAccent,
      textPrimary: textPrimary ?? this.textPrimary,
      textSecondary: textSecondary ?? this.textSecondary,
      iconPrimary: iconPrimary ?? this.iconPrimary,
      surface: surface ?? this.surface,
      surfaceMuted: surfaceMuted ?? this.surfaceMuted,
      sheetBackground: sheetBackground ?? this.sheetBackground,
      handle: handle ?? this.handle,
    );
  }
}
