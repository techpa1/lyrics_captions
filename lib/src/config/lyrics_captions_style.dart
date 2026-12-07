import 'package:flutter/material.dart';
import 'package:lyrics_captions/src/config/lyrics_captions_builders.dart';
import 'package:lyrics_captions/src/config/lyrics_captions_colors.dart';
import 'package:lyrics_captions/src/config/lyrics_captions_radius.dart';
import 'package:lyrics_captions/src/config/lyrics_captions_spacing.dart';
import 'package:lyrics_captions/src/config/lyrics_captions_strings.dart';
import 'package:lyrics_captions/src/config/lyrics_captions_typography.dart';

/// Single host style object for lyrics / captions UI (same idea as Cast/Airable).
@immutable
class LyricsCaptionsStyle {
  const LyricsCaptionsStyle({
    this.colors = const LyricsCaptionsColors(),
    this.typography = const LyricsCaptionsTypography(),
    this.radius = const LyricsCaptionsRadius(),
    this.spacing = const LyricsCaptionsSpacing(),
    this.strings = const LyricsCaptionsStrings(),
    this.builders = const LyricsCaptionsBuilders(),
  });

  final LyricsCaptionsColors colors;
  final LyricsCaptionsTypography typography;
  final LyricsCaptionsRadius radius;
  final LyricsCaptionsSpacing spacing;
  final LyricsCaptionsStrings strings;
  final LyricsCaptionsBuilders builders;

  factory LyricsCaptionsStyle.light({
    LyricsCaptionsTypography? typography,
    LyricsCaptionsRadius? radius,
    LyricsCaptionsSpacing? spacing,
    LyricsCaptionsStrings? strings,
    LyricsCaptionsBuilders? builders,
  }) {
    return LyricsCaptionsStyle(
      colors: LyricsCaptionsColors.light(),
      typography: typography ?? const LyricsCaptionsTypography(),
      radius: radius ?? const LyricsCaptionsRadius(),
      spacing: spacing ?? const LyricsCaptionsSpacing(),
      strings: strings ?? const LyricsCaptionsStrings(),
      builders: builders ?? const LyricsCaptionsBuilders(),
    );
  }

  factory LyricsCaptionsStyle.dark({
    LyricsCaptionsTypography? typography,
    LyricsCaptionsRadius? radius,
    LyricsCaptionsSpacing? spacing,
    LyricsCaptionsStrings? strings,
    LyricsCaptionsBuilders? builders,
  }) {
    return LyricsCaptionsStyle(
      colors: LyricsCaptionsColors.dark(),
      typography: typography ?? const LyricsCaptionsTypography(),
      radius: radius ?? const LyricsCaptionsRadius(),
      spacing: spacing ?? const LyricsCaptionsSpacing(),
      strings: strings ?? const LyricsCaptionsStrings(),
      builders: builders ?? const LyricsCaptionsBuilders(),
    );
  }

  LyricsCaptionsStyle copyWith({
    LyricsCaptionsColors? colors,
    LyricsCaptionsTypography? typography,
    LyricsCaptionsRadius? radius,
    LyricsCaptionsSpacing? spacing,
    LyricsCaptionsStrings? strings,
    LyricsCaptionsBuilders? builders,
  }) {
    return LyricsCaptionsStyle(
      colors: colors ?? this.colors,
      typography: typography ?? this.typography,
      radius: radius ?? this.radius,
      spacing: spacing ?? this.spacing,
      strings: strings ?? this.strings,
      builders: builders ?? this.builders,
    );
  }
}

/// Provides [LyricsCaptionsStyle] to the lyrics / captions subtree.
class LyricsCaptionsScope extends StatelessWidget {
  const LyricsCaptionsScope({
    super.key,
    required this.style,
    required this.child,
  });

  final LyricsCaptionsStyle style;
  final Widget child;

  static LyricsCaptionsStyle of(BuildContext context) {
    final scope =
        context.dependOnInheritedWidgetOfExactType<_LyricsCaptionsInherited>();
    assert(scope != null, 'No LyricsCaptionsScope found in context');
    return scope!.style;
  }

  static LyricsCaptionsStyle? maybeOf(BuildContext context) {
    return context
        .dependOnInheritedWidgetOfExactType<_LyricsCaptionsInherited>()
        ?.style;
  }

  @override
  Widget build(BuildContext context) {
    return _LyricsCaptionsInherited(style: style, child: child);
  }
}

class _LyricsCaptionsInherited extends InheritedWidget {
  const _LyricsCaptionsInherited({
    required this.style,
    required super.child,
  });

  final LyricsCaptionsStyle style;

  @override
  bool updateShouldNotify(_LyricsCaptionsInherited oldWidget) {
    return style != oldWidget.style;
  }
}
