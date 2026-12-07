import 'package:flutter/foundation.dart';

/// Live playback fields the host can push while the sheet is open.
@immutable
class LyricsCaptionsPlayback {
  const LyricsCaptionsPlayback({
    required this.song,
    required this.artist,
    this.album = '',
    this.songUrl = '',
    this.deviceName = '',
    this.positionSec = 0,
    this.durationSec = 0,
    this.isPlaying = false,
    this.useLiveCaptions = false,
    this.matchProgress = false,
  });

  final String song;
  final String artist;
  final String album;
  final String songUrl;
  final String deviceName;
  final int positionSec;
  final int durationSec;
  final bool isPlaying;
  final bool useLiveCaptions;
  final bool matchProgress;
}
