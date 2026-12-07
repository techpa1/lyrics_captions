/// One timed lyric line from LRC `syncedLyrics`.
class LyricLine {
  const LyricLine({required this.timeSec, required this.text});

  final double timeSec;
  final String text;
}

/// Lyrics payload for a track (plain and/or synced).
class TrackLyrics {
  const TrackLyrics({
    required this.trackName,
    required this.artistName,
    required this.albumName,
    required this.instrumental,
    this.plainLyrics,
    this.syncedLines = const [],
  });

  final String trackName;
  final String artistName;
  final String albumName;
  final bool instrumental;
  final String? plainLyrics;
  final List<LyricLine> syncedLines;

  bool get hasSynced => syncedLines.isNotEmpty;
  bool get hasPlain =>
      plainLyrics != null && plainLyrics!.trim().isNotEmpty;
  bool get hasContent => !instrumental && (hasSynced || hasPlain);
}

enum LyricsLoadStatus { idle, loading, ready, notFound, error }

class LyricsViewState {
  const LyricsViewState({
    this.status = LyricsLoadStatus.idle,
    this.lyrics,
    this.errorMessage,
    this.querySong = '',
    this.queryArtist = '',
  });

  final LyricsLoadStatus status;
  final TrackLyrics? lyrics;
  final String? errorMessage;
  final String querySong;
  final String queryArtist;

  LyricsViewState copyWith({
    LyricsLoadStatus? status,
    TrackLyrics? lyrics,
    String? errorMessage,
    bool clearError = false,
    bool clearLyrics = false,
    String? querySong,
    String? queryArtist,
  }) {
    return LyricsViewState(
      status: status ?? this.status,
      lyrics: clearLyrics ? null : (lyrics ?? this.lyrics),
      errorMessage: clearError ? null : (errorMessage ?? this.errorMessage),
      querySong: querySong ?? this.querySong,
      queryArtist: queryArtist ?? this.queryArtist,
    );
  }
}
