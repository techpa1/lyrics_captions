import 'dart:convert';

import 'package:lyrics_captions/src/lyrics_log.dart';
import 'package:lyrics_captions/src/lyrics_media_cache.dart';
import 'package:lyrics_captions/src/stream_audio_capture.dart';
import 'package:lyrics_captions/src/tunein_media_resolver.dart';

/// Resolves a direct HTTP(S) media URL for live captions — typically the same
/// castable stream URL stored locally by the host app.
///
/// TuneIn stores `api.radiotime.com/profiles/…/media` JSON gateways; those are
/// expanded to a real PlayUrl (skipping ad bumps) via [TuneInMediaResolver].
class CaptionsStreamUrlResolver {
  CaptionsStreamUrlResolver({
    LyricsMediaCache? cache,
    TuneInMediaResolver? mediaResolver,
    this.extractHttpUrl,
  })  : _cache = cache,
        _mediaResolver = mediaResolver ?? TuneInMediaResolver();

  final LyricsMediaCache? _cache;
  final TuneInMediaResolver _mediaResolver;
  final String? Function(String raw)? extractHttpUrl;

  Future<String?> resolve({
    required String song,
    required String artist,
    required String songUrl,
    String deviceName = '',
  }) async {
    // 1) Fast path: extract from current PlayUrl / songUrl envelope.
    final fromDevice = await _finalizeUrl(_normalizeCastableUrl(songUrl));
    if (fromDevice != null) {
      logger.info(
        'CaptionsStreamUrlResolver: PlayUrl → ${_short(fromDevice)}',
      );
      return fromDevice;
    }

    final device = deviceName.trim();
    final cache = _cache;
    if (cache == null) {
      logger.warning(
        'CaptionsStreamUrlResolver: no castable stream URL '
        '(song="$song", artist="$artist", device="$device", '
        'songUrl="${_short(songUrl)}")',
      );
      return null;
    }

    // 2) Last-played Cast payload for this device (no title match required).
    if (device.isNotEmpty) {
      final lastJson = await cache.lastPlayedJsonForDevice(device);
      final fromLast = await _finalizeUrl(_urlFromCastJson(lastJson));
      if (fromLast != null) {
        logger.info(
          'CaptionsStreamUrlResolver: last-played → ${_short(fromLast)}',
        );
        return fromLast;
      }

      // 3) Cast history — prefer title/artist match, else first castable URL.
      String? fallback;
      for (final entry in await cache.castHistoryForDevice(device)) {
        final url = await _finalizeUrl(_urlFromCastMap(entry));
        if (url == null) continue;
        if (_matchesPlayback(entry, song, artist)) {
          logger.info(
            'CaptionsStreamUrlResolver: history match → ${_short(url)}',
          );
          return url;
        }
        fallback ??= url;
      }
      if (fallback != null) {
        logger.info(
          'CaptionsStreamUrlResolver: history fallback → ${_short(fallback)}',
        );
        return fallback;
      }
    }

    // 4) Global last-played.
    final anyLast = await cache.lastPlayedJson();
    final fromAny = await _finalizeUrl(_urlFromCastJson(anyLast));
    if (fromAny != null) {
      logger.info(
        'CaptionsStreamUrlResolver: global last-played → ${_short(fromAny)}',
      );
      return fromAny;
    }

    logger.warning(
      'CaptionsStreamUrlResolver: no castable stream URL '
      '(song="$song", artist="$artist", device="$device", '
      'songUrl="${_short(songUrl)}")',
    );
    return null;
  }

  /// Expand TuneIn `/media` profile JSON → direct PlayUrl when needed.
  Future<String?> _finalizeUrl(String? url) async {
    if (url == null || url.isEmpty) return null;
    if (!TuneInMediaResolver.isProfileMediaUrl(url)) return url;

    final direct = await _mediaResolver.resolveProfileMediaUrl(url);
    if (direct == null || direct.isEmpty) {
      logger.warning(
        'CaptionsStreamUrlResolver: TuneIn /media did not resolve → '
        '${_short(url)}',
      );
      return null;
    }
    if (!isCapturableStreamUrl(direct)) {
      logger.warning(
        'CaptionsStreamUrlResolver: TuneIn PlayUrl not capturable → '
        '${_short(direct)}',
      );
      return null;
    }
    logger.info(
      'CaptionsStreamUrlResolver: TuneIn /media → ${_short(direct)}',
    );
    return direct;
  }

  String? _urlFromCastJson(String json) {
    if (json.trim().isEmpty) return null;
    try {
      final decoded = jsonDecode(json);
      if (decoded is! Map) return null;
      return _urlFromCastMap(Map<String, dynamic>.from(decoded));
    } catch (_) {
      return null;
    }
  }

  String? _urlFromCastMap(Map<String, dynamic> map) {
    final raw = (map['streamUrl'] as String?)?.trim() ?? '';
    return _normalizeCastableUrl(raw);
  }

  bool _matchesPlayback(Map<String, dynamic> map, String song, String artist) {
    final title = (map['title'] as String?)?.trim().toLowerCase() ?? '';
    final cachedArtist =
        (map['artist'] as String?)?.trim().toLowerCase() ?? '';
    final s = song.trim().toLowerCase();
    final a = artist.trim().toLowerCase();
    if (s.isEmpty && a.isEmpty) return true;
    if (s.isNotEmpty &&
        (title == s || title.contains(s) || s.contains(title))) {
      return true;
    }
    if (a.isNotEmpty &&
        cachedArtist.isNotEmpty &&
        (cachedArtist.contains(a) || a.contains(cachedArtist))) {
      return true;
    }
    return false;
  }

  String? _normalizeCastableUrl(String raw) {
    if (raw.trim().isEmpty) return null;
    final extracted = extractHttpUrl?.call(raw) ?? raw.trim();
    if (!isCapturableStreamUrl(extracted)) return null;
    return extracted;
  }

  String _short(String url) {
    if (url.length <= 96) return url;
    return '${url.substring(0, 96)}…';
  }
}
