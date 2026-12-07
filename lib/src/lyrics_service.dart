import 'dart:convert';

import 'package:http/http.dart' as http;
import 'package:lyrics_captions/src/lyrics_log.dart';
import 'package:lyrics_captions/src/lyrics_models.dart';

/// Fetches lyrics from LRCLIB (free, no API key) by title / artist.
class LyricsService {
  LyricsService({http.Client? client}) : _client = client ?? http.Client();

  final http.Client _client;
  static const _userAgent = 'LyricsCaptions/1.0';

  final Map<String, TrackLyrics> _cache = {};

  Future<TrackLyrics?> fetch({
    required String song,
    required String artist,
    String album = '',
    int durationSec = 0,
  }) async {
    final cleanedSong = _clean(song);
    final cleanedArtist = _clean(artist);
    if (cleanedSong.isEmpty) {
      logger.info('LyricsService: empty song title, skip');
      return null;
    }

    final cleanedAlbum = _usableAlbum(_clean(album));
    final cacheKey =
        '${cleanedSong.toLowerCase()}|${cleanedArtist.toLowerCase()}';
    final cached = _cache[cacheKey];
    if (cached != null) return cached;

    try {
      // 1) Broad search first — most reliable with messy player metadata.
      TrackLyrics? result = await _searchBest(
        track: cleanedSong,
        artist: cleanedArtist,
      );

      // 2) Precise get without duration (device duration rarely matches ±2s).
      if (result == null && cleanedArtist.isNotEmpty) {
        result = await _getExact(
          track: cleanedSong,
          artist: cleanedArtist,
          album: cleanedAlbum,
          durationSec: 0,
        );
      }

      // 3) Last try: get with duration only if we have a sane value.
      if (result == null &&
          cleanedArtist.isNotEmpty &&
          durationSec >= 30 &&
          durationSec <= 3600) {
        result = await _getExact(
          track: cleanedSong,
          artist: cleanedArtist,
          album: cleanedAlbum,
          durationSec: durationSec,
        );
      }

      if (result != null) {
        _cache[cacheKey] = result;
        logger.info(
          'LyricsService: hit "${result.trackName}" / "${result.artistName}" '
          '(synced=${result.hasSynced}, plain=${result.hasPlain})',
        );
      } else {
        logger.info(
          'LyricsService: no lyrics for "$cleanedSong" / "$cleanedArtist"',
        );
      }
      return result;
    } catch (e) {
      logger.warning('LyricsService: fetch failed: $e');
      rethrow;
    }
  }

  Future<TrackLyrics?> _getExact({
    required String track,
    required String artist,
    required String album,
    required int durationSec,
  }) async {
    final params = <String, String>{
      'track_name': track,
      'artist_name': artist,
    };
    if (album.isNotEmpty) params['album_name'] = album;
    if (durationSec > 0 && durationSec <= 3600) {
      params['duration'] = '$durationSec';
    }

    final uri = Uri.https('lrclib.net', '/api/get', params);
    try {
      final res = await _client
          .get(
            uri,
            headers: {
              'User-Agent': _userAgent,
              'Accept': 'application/json',
            },
          )
          .timeout(const Duration(seconds: 12));

      if (res.statusCode == 404) return null;
      if (res.statusCode != 200) {
        logger.warning('LyricsService: get HTTP ${res.statusCode}');
        return null;
      }
      return _parseRecord(jsonDecode(res.body));
    } catch (e) {
      logger.warning('LyricsService: get error: $e');
      return null;
    }
  }

  Future<TrackLyrics?> _searchBest({
    required String track,
    required String artist,
  }) async {
    // Prefer a single `q` query — better recall with messy player metadata.
    final queries = <String>[
      [track, if (artist.isNotEmpty) artist].join(' '),
      track,
    ];

    for (final q in queries) {
      final uri = Uri.https('lrclib.net', '/api/search', {'q': q});
      try {
        final res = await _client
            .get(
              uri,
              headers: {
                'User-Agent': _userAgent,
                'Accept': 'application/json',
              },
            )
            .timeout(const Duration(seconds: 12));
        if (res.statusCode != 200) {
          logger.warning('LyricsService: search HTTP ${res.statusCode}');
          continue;
        }
        final decoded = jsonDecode(res.body);
        if (decoded is! List || decoded.isEmpty) continue;

        TrackLyrics? bestPlain;
        for (final item in decoded) {
          if (item is! Map) continue;
          final lyrics = _parseRecord(Map<String, dynamic>.from(item));
          if (lyrics == null || !lyrics.hasContent) continue;
          if (_looksLikeMatch(lyrics, track, artist)) {
            if (lyrics.hasSynced) return lyrics;
            bestPlain ??= lyrics;
          }
        }
        if (bestPlain != null) return bestPlain;

        // Soft fallback: first usable record from this query.
        for (final item in decoded) {
          if (item is! Map) continue;
          final lyrics = _parseRecord(Map<String, dynamic>.from(item));
          if (lyrics != null && lyrics.hasContent) return lyrics;
        }
      } catch (e) {
        logger.warning('LyricsService: search error: $e');
      }
    }
    return null;
  }

  bool _looksLikeMatch(TrackLyrics lyrics, String track, String artist) {
    final t = track.toLowerCase();
    final a = _normalizeArtist(artist.toLowerCase());
    final lt = lyrics.trackName.toLowerCase();
    final la = _normalizeArtist(lyrics.artistName.toLowerCase());
    final titleOk = lt.contains(t) || t.contains(lt) || _tokensOverlap(t, lt);
    if (!titleOk) return false;
    if (a.isEmpty) return true;
    return la.contains(a) || a.contains(la) || _tokensOverlap(a, la);
  }

  /// Common metadata typos / aliases (e.g. Weekend → Weeknd).
  String _normalizeArtist(String artist) {
    var a = artist.trim().toLowerCase();
    a = a.replaceAll(RegExp(r'\bthe weekend\b'), 'the weeknd');
    a = a.replaceAll(RegExp(r'\bweekend\b'), 'weeknd');
    return a;
  }

  bool _tokensOverlap(String a, String b) {
    final ta = a
        .split(RegExp(r'[^a-z0-9]+'))
        .where((t) => t.length > 2)
        .toSet();
    final tb = b
        .split(RegExp(r'[^a-z0-9]+'))
        .where((t) => t.length > 2)
        .toSet();
    if (ta.isEmpty || tb.isEmpty) return false;
    return ta.intersection(tb).isNotEmpty;
  }

  TrackLyrics? _parseRecord(Object? raw) {
    if (raw is! Map) return null;
    final map = Map<String, dynamic>.from(raw);
    final instrumental = map['instrumental'] == true;
    final plain = map['plainLyrics']?.toString();
    final synced = map['syncedLyrics']?.toString();
    final lines = parseSyncedLyrics(synced);

    final lyrics = TrackLyrics(
      trackName: map['trackName']?.toString() ?? map['name']?.toString() ?? '',
      artistName: map['artistName']?.toString() ?? '',
      albumName: map['albumName']?.toString() ?? '',
      instrumental: instrumental,
      plainLyrics: plain,
      syncedLines: lines,
    );
    if (instrumental) return lyrics;
    if (!lyrics.hasContent) return null;
    return lyrics;
  }

  /// Parses LRC lines like `[mm:ss.xx] text`.
  static List<LyricLine> parseSyncedLyrics(String? raw) {
    if (raw == null || raw.trim().isEmpty || raw.toLowerCase() == 'null') {
      return const [];
    }
    final re = RegExp(r'\[(\d{1,2}):(\d{2})(?:\.(\d{1,3}))?\]\s*(.*)');
    final out = <LyricLine>[];
    for (final line in raw.split('\n')) {
      final match = re.firstMatch(line.trim());
      if (match == null) continue;
      final min = int.tryParse(match.group(1)!) ?? 0;
      final sec = int.tryParse(match.group(2)!) ?? 0;
      final fracRaw = match.group(3) ?? '0';
      final frac = int.tryParse(fracRaw.padRight(3, '0').substring(0, 3)) ?? 0;
      final text = (match.group(4) ?? '').trim();
      if (text.isEmpty) continue;
      final timeSec = min * 60 + sec + frac / 1000.0;
      out.add(LyricLine(timeSec: timeSec, text: text));
    }
    return out;
  }

  /// Album fields from players are often source names, not real albums.
  static String _usableAlbum(String album) {
    if (album.isEmpty) return '';
    final upper = album.toUpperCase();
    const junk = {
      'TUNEIN',
      'SPOTIFY',
      'AIRABLE',
      'TIDAL',
      'DEEZER',
      'QOBUZ',
      'AMAZON',
      'AMAZON_MUSIC',
      'USB',
      'DMP',
      'DMR',
      'UNKNOWN',
      'NULL',
    };
    if (junk.contains(upper)) return '';
    return album;
  }

  static String _clean(String value) {
    var s = value.trim();
    if (s.isEmpty || s.toLowerCase() == 'null') return '';
    // Keep feat. text; only strip remaster/live-style parentheses.
    s = s.replaceAll(
      RegExp(
        r'\s*\((?:remaster(?:ed)?|live|radio\s*edit|album\s*version).*?\)\s*',
        caseSensitive: false,
      ),
      ' ',
    );
    s = s.replaceAll(RegExp(r'\s+'), ' ').trim();
    return s;
  }

  void dispose() {
    _client.close();
  }
}
