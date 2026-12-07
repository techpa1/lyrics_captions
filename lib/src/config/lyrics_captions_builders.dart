import 'package:flutter/material.dart';

/// Optional host overrides for structural UI pieces.
@immutable
class LyricsCaptionsBuilders {
  const LyricsCaptionsBuilders({
    this.loadingBuilder,
    this.sheetBackgroundBuilder,
  });

  /// Replaces the default spinner + label while loading / preparing.
  final Widget Function(BuildContext context, String label)? loadingBuilder;

  /// Replaces the default solid sheet background.
  final Widget Function(BuildContext context, Widget child)?
      sheetBackgroundBuilder;
}
