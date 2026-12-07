import 'package:flutter/widgets.dart';
import 'package:lyrics_captions/src/config/lyrics_captions_style.dart';
import 'package:lyrics_captions/src/lyrics_media_cache.dart';
import 'package:lyrics_captions/src/ui/lyrics_captions_playback.dart';
import 'package:lyrics_captions/src/ui/lyrics_captions_sheet.dart';

/// Snapshot a host passes when opening lyrics or live captions.
class LyricsCaptionsRequest {
  const LyricsCaptionsRequest({
    required this.song,
    required this.artist,
    this.album = '',
    this.songUrl = '',
    this.deviceName = '',
    this.durationSec = 0,
    this.positionSec = 0,
    this.useLiveCaptions = false,
    this.matchProgress = false,
  });

  final String song;
  final String artist;
  final String album;
  final String songUrl;
  final String deviceName;
  final int durationSec;
  final int positionSec;
  final bool useLiveCaptions;
  final bool matchProgress;
}

/// Host UI that presents the lyrics / captions sheet.
typedef LyricsCaptionsOpener = Future<void> Function(
  BuildContext context,
  LyricsCaptionsRequest request,
);

/// Optional live playback stream while the sheet is open.
typedef LyricsCaptionsPlaybackFactory = Stream<LyricsCaptionsPlayback>? Function(
  BuildContext context,
  LyricsCaptionsRequest request,
);

/// Resolves style from context / brightness (same idea as Cast/Airable host themes).
typedef LyricsCaptionsStyleResolver = LyricsCaptionsStyle Function(
  BuildContext context,
);

/// App-wide switch and hooks for the lyrics / captions SDK.
///
/// Set [enabled] to `false` to hide entry points.
/// Set [style] / [styleResolver] so OEMs can theme like Airable / TuneIn UI.
/// Optionally set [opener] to replace the default sheet.
class LyricsCaptions {
  LyricsCaptions._();

  static bool enabled = true;

  /// Default style when no [LyricsCaptionsScope] / [styleResolver] is present.
  static LyricsCaptionsStyle style = LyricsCaptionsStyle.light();

  /// Host theme bridge — preferred over the static [style] when set.
  static LyricsCaptionsStyleResolver? styleResolver;

  static LyricsCaptionsOpener? opener;

  /// Host can push Now Playing updates into the open sheet.
  static LyricsCaptionsPlaybackFactory? playbackFactory;

  static LyricsMediaCache? mediaCache;

  /// Pulls an http(s) URL out of a device playback payload. Optional.
  static String? Function(String raw)? extractHttpUrl;

  static LyricsCaptionsStyle resolveStyle(BuildContext context) {
    return LyricsCaptionsScope.maybeOf(context) ??
        styleResolver?.call(context) ??
        style;
  }

  static Future<void> show(
    BuildContext context,
    LyricsCaptionsRequest request,
  ) {
    if (!enabled) return Future<void>.value();
    final open = opener;
    if (open != null) return open(context, request);
    return showLyricsCaptionsSheet(
      context,
      request: request,
      style: resolveStyle(context),
      playback: playbackFactory?.call(context, request),
    );
  }
}
