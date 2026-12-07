import 'package:flutter/foundation.dart';

@immutable
class LyricsCaptionsSpacing {
  const LyricsCaptionsSpacing({
    this.sheetHeightFactor = 0.78,
    this.lyricItemExtent = 56,
    this.horizontalPadding = 24,
    this.handleWidth = 40,
    this.handleHeight = 4,
  });

  final double sheetHeightFactor;
  final double lyricItemExtent;
  final double horizontalPadding;
  final double handleWidth;
  final double handleHeight;
}
