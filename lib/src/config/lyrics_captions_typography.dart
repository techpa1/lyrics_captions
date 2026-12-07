import 'package:flutter/material.dart';

/// Typography for lyrics / captions UI.
@immutable
class LyricsCaptionsTypography {
  const LyricsCaptionsTypography({
    this.title = const TextStyle(
      fontSize: 20,
      fontWeight: FontWeight.w600,
      height: 1.25,
    ),
    this.subtitle = const TextStyle(
      fontSize: 13,
      fontWeight: FontWeight.w400,
      height: 1.3,
    ),
    this.lyricActive = const TextStyle(
      fontSize: 18,
      fontWeight: FontWeight.w600,
      height: 1.25,
    ),
    this.lyricInactive = const TextStyle(
      fontSize: 14,
      fontWeight: FontWeight.w400,
      height: 1.25,
    ),
    this.plainLyrics = const TextStyle(
      fontSize: 16,
      fontWeight: FontWeight.w400,
      height: 1.55,
    ),
    this.captionLine = const TextStyle(
      fontSize: 16,
      fontWeight: FontWeight.w400,
      height: 1.45,
    ),
    this.captionPartial = const TextStyle(
      fontSize: 16,
      fontWeight: FontWeight.w600,
      height: 1.45,
    ),
    this.bodySmall = const TextStyle(
      fontSize: 13,
      fontWeight: FontWeight.w400,
      height: 1.35,
    ),
    this.overline = const TextStyle(
      fontSize: 12,
      fontWeight: FontWeight.w600,
      height: 1.25,
    ),
    this.button = const TextStyle(
      fontSize: 14,
      fontWeight: FontWeight.w600,
      height: 1.2,
    ),
  });

  final TextStyle title;
  final TextStyle subtitle;
  final TextStyle lyricActive;
  final TextStyle lyricInactive;
  final TextStyle plainLyrics;
  final TextStyle captionLine;
  final TextStyle captionPartial;
  final TextStyle bodySmall;
  final TextStyle overline;
  final TextStyle button;

  factory LyricsCaptionsTypography.fromFontFamily(String? fontFamily) {
    TextStyle withFamily(TextStyle style) =>
        style.copyWith(fontFamily: fontFamily);
    const base = LyricsCaptionsTypography();
    return LyricsCaptionsTypography(
      title: withFamily(base.title),
      subtitle: withFamily(base.subtitle),
      lyricActive: withFamily(base.lyricActive),
      lyricInactive: withFamily(base.lyricInactive),
      plainLyrics: withFamily(base.plainLyrics),
      captionLine: withFamily(base.captionLine),
      captionPartial: withFamily(base.captionPartial),
      bodySmall: withFamily(base.bodySmall),
      overline: withFamily(base.overline),
      button: withFamily(base.button),
    );
  }
}
