import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:http/http.dart' as http;
import 'package:lyrics_captions/src/lyrics_log.dart';
import 'package:lyrics_captions/src/tunein_media_resolver.dart';
import 'package:path_provider/path_provider.dart';

/// Whether [url] can be tapped as an HTTP(S) playback stream for captions.
/// Rejects Luci `/content/` hosts and Airable `/play/` gateways (same as Cast).
/// TuneIn `radiotime.com/profiles/…/media` JSON gateways are allowed — they are
/// expanded to a PlayUrl before capture starts.
bool isCapturableStreamUrl(String? url) {
  final u = (url ?? '').trim();
  if (u.isEmpty) return false;
  final lower = u.toLowerCase();
  if (lower.startsWith('spotify:')) return false;
  if (!lower.startsWith('http://') && !lower.startsWith('https://')) {
    return false;
  }
  if (lower.contains('/content/')) return false;
  // Airable play gateways need device/session auth and return 403 to the app.
  if (lower.contains('airable.io') &&
      lower.contains('/play/') &&
      !lower.contains('redirect.airable.io')) {
    return false;
  }
  return true;
}

bool _looksLikeHlsUrl(String url) {
  final lower = url.toLowerCase();
  return lower.contains('.m3u8') || lower.contains('m3u8');
}

bool _looksLikeHlsContentType(String contentType) {
  final ct = contentType.toLowerCase();
  return ct.contains('mpegurl') ||
      ct.contains('m3u8') ||
      ct.contains('x-mpegURL'.toLowerCase());
}

/// Taps an HTTP(S) media URL (progressive or HLS) into local chunk files.
class StreamAudioCapture {
  StreamAudioCapture({
    http.Client? client,
    this.maxChunks = 6,
    /// Progressive-stream rotate size (~few seconds of radio).
    this.bytesPerChunk = 96 * 1024,
  }) : _client = client ?? http.Client();

  final http.Client _client;
  final int maxChunks;
  final int bytesPerChunk;

  final _chunkController = StreamController<File>.broadcast();
  StreamSubscription<List<int>>? _sub;
  Timer? _hlsPollTimer;
  IOSink? _sink;
  File? _currentFile;
  Directory? _dir;
  Directory? _exportDir;
  String _extension = 'mp3';
  int _chunkIndex = 0;
  int _bytesInChunk = 0;
  bool _running = false;
  bool _disposed = false;
  bool _rotating = false;
  bool _hlsPolling = false;
  final Set<String> _seenHlsSegments = <String>{};

  /// Podcast / VOD: start capturing near this playback offset.
  Duration _startAt = Duration.zero;
  Duration? _totalDuration;
  bool _matchProgress = false;

  /// For HLS VOD progress matching — next segment index to pull.
  int? _hlsVodNextIndex;
  bool _hlsIsVod = false;

  Stream<File> get completedChunks => _chunkController.stream;

  bool get isRunning => _running;

  /// Starts capturing [streamUrl].
  ///
  /// When [matchProgress] is true (podcasts), capture begins near [startAt]
  /// using HTTP Range (progressive) or HLS VOD segment seeking.
  Future<void> start(
    String streamUrl, {
    Duration startAt = Duration.zero,
    Duration? totalDuration,
    bool matchProgress = false,
  }) async {
    if (_disposed) return;
    await stop(clearExports: false);
    if (!isCapturableStreamUrl(streamUrl)) {
      throw StateError('Stream URL is not capturable: $streamUrl');
    }

    final root = await getTemporaryDirectory();
    final stamp = DateTime.now().millisecondsSinceEpoch;
    _dir = Directory('${root.path}/captions_$stamp');
    _exportDir = Directory('${root.path}/captions_export_$stamp');
    await _dir!.create(recursive: true);
    await _exportDir!.create(recursive: true);

    _running = true;
    _chunkIndex = 0;
    _bytesInChunk = 0;
    _seenHlsSegments.clear();
    _hlsVodNextIndex = null;
    _hlsIsVod = false;
    _startAt = startAt < Duration.zero ? Duration.zero : startAt;
    _totalDuration = totalDuration;
    _matchProgress = matchProgress && _startAt > const Duration(seconds: 2);

    var url = streamUrl.trim();
    // Defense in depth: expand TuneIn /media JSON if resolver left a profile URL.
    if (TuneInMediaResolver.isProfileMediaUrl(url)) {
      final direct = await TuneInMediaResolver().resolveProfileMediaUrl(url);
      if (direct == null || direct.isEmpty) {
        _running = false;
        throw StateError('TuneIn /media did not resolve: $url');
      }
      logger.info('StreamAudioCapture: TuneIn /media → $direct');
      url = direct;
    }

    logger.info(
      'StreamAudioCapture: starting $url'
      '${_matchProgress ? ' @ ${_startAt.inSeconds}s' : ''}',
    );

    if (_looksLikeHlsUrl(url)) {
      await _startHls(Uri.parse(url));
      return;
    }

    await _startProgressiveOrDetectHls(url);
  }

  Future<void> _startProgressiveOrDetectHls(String streamUrl) async {
    final request = http.Request('GET', Uri.parse(streamUrl));
    _applyHeaders(request);
    if (_matchProgress) {
      final rangeStart = await _estimateByteOffset(streamUrl);
      if (rangeStart != null && rangeStart > 0) {
        request.headers['Range'] = 'bytes=$rangeStart-';
        logger.info('StreamAudioCapture: Range bytes=$rangeStart-');
      }
    }

    final response = await _client.send(request).timeout(
      const Duration(seconds: 20),
    );
    // 200 OK or 206 Partial Content (Range).
    if (response.statusCode != 200 && response.statusCode != 206) {
      // Some CDNs reject Range — retry without it once.
      if (_matchProgress &&
          request.headers.containsKey('Range') &&
          (response.statusCode == 416 ||
              response.statusCode == 401 ||
              response.statusCode == 403 ||
              response.statusCode == 405)) {
        logger.warning(
          'StreamAudioCapture: Range rejected (${response.statusCode}), '
          'retrying from start',
        );
        _matchProgress = false;
        await _startProgressiveOrDetectHls(streamUrl);
        return;
      }
      _running = false;
      throw HttpException(
        'Stream capture HTTP ${response.statusCode}',
        uri: request.url,
      );
    }

    final contentType = response.headers['content-type'] ?? '';
    final forceHls = _looksLikeHlsContentType(contentType);

    final pending = <List<int>>[];
    var total = 0;
    var decided = false;
    var isHls = forceHls;

    _sub = response.stream.listen(
      (data) {
        if (!_running || _disposed) return;
        if (!decided) {
          pending.add(data);
          total += data.length;
          if (forceHls || total >= 64) {
            final headBytes = <int>[
              for (final c in pending) ...c,
            ];
            final head = utf8.decode(
              headBytes.take(32).toList(),
              allowMalformed: true,
            );
            isHls = forceHls || head.trimLeft().startsWith('#EXTM3U');
            decided = true;
            if (isHls) {
              // Keep accumulating playlist text until stream ends.
              return;
            }
            _extension = _extensionForContentType(contentType, streamUrl);
            unawaited(() async {
              await _openNextChunk();
              for (final c in pending) {
                await _onBytes(c);
              }
              pending.clear();
            }());
            return;
          }
          return;
        }

        if (isHls) {
          pending.add(data);
          return;
        }
        unawaited(_onBytes(data));
      },
      onError: (Object e, StackTrace st) {
        logger.warning('StreamAudioCapture: stream error: $e\n$st');
        unawaited(stop(clearExports: false));
      },
      onDone: () {
        if (isHls || (!decided && forceHls)) {
          final body = utf8.decode(
            [for (final c in pending) ...c],
            allowMalformed: true,
          );
          unawaited(_startHlsFromPlaylist(Uri.parse(streamUrl), body));
          return;
        }
        if (!decided && pending.isNotEmpty) {
          // Tiny response — treat as progressive.
          unawaited(() async {
            _extension = _extensionForContentType(contentType, streamUrl);
            await _openNextChunk();
            for (final c in pending) {
              await _onBytes(c);
            }
            await _finalizeCurrent(complete: true);
            _running = false;
          }());
          return;
        }
        logger.info('StreamAudioCapture: upstream closed');
        unawaited(_finalizeCurrent(complete: true));
        _running = false;
      },
      cancelOnError: true,
    );
  }

  Future<int?> _estimateByteOffset(String streamUrl) async {
    try {
      final head = await _client
          .head(Uri.parse(streamUrl), headers: _headers())
          .timeout(const Duration(seconds: 8));
      final lenHeader = head.headers['content-length'];
      final acceptRanges = (head.headers['accept-ranges'] ?? '').toLowerCase();
      final length = int.tryParse(lenHeader ?? '');
      if (length == null || length <= 0) return null;
      if (acceptRanges.contains('none')) return null;

      final total = _totalDuration;
      int offset;
      if (total != null && total.inMilliseconds > 0) {
        final ratio =
            (_startAt.inMilliseconds / total.inMilliseconds).clamp(0.0, 0.98);
        offset = (length * ratio).floor();
      } else {
        // ~128 kbps fallback when duration unknown.
        const bytesPerSec = 16000;
        offset = _startAt.inSeconds * bytesPerSec;
      }
      // Align roughly to MP3 frame / leave room for headers.
      offset = (offset ~/ 1024) * 1024;
      if (offset < 64 * 1024) return null;
      if (offset >= length - 32 * 1024) {
        offset = length - 32 * 1024;
      }
      return offset.clamp(0, length - 1);
    } catch (e) {
      logger.warning('StreamAudioCapture: HEAD for Range failed: $e');
      return null;
    }
  }

  Future<void> _startHls(Uri masterUri) async {
    final body = await _getText(masterUri);
    await _startHlsFromPlaylist(masterUri, body);
  }

  Future<void> _startHlsFromPlaylist(Uri playlistUri, String body) async {
    final mediaUri = _resolveMediaPlaylistUri(playlistUri, body);
    logger.info('StreamAudioCapture: HLS media playlist → $mediaUri');
    _extension = 'ts';

    // Immediate pull, then poll for live updates / next VOD segments.
    await _pollHls(mediaUri);
    if (!_running || _disposed) return;
    _hlsPollTimer?.cancel();
    _hlsPollTimer = Timer.periodic(const Duration(seconds: 2), (_) {
      unawaited(_pollHls(mediaUri));
    });
  }

  Uri _resolveMediaPlaylistUri(Uri playlistUri, String body) {
    // Master playlist has EXT-X-STREAM-INF; media has EXTINF / media sequence.
    final isMaster = body.contains('#EXT-X-STREAM-INF');
    if (!isMaster) return playlistUri;

    final variant = _playlistEntries(body).firstOrNull;
    if (variant == null || variant.isEmpty) {
      throw StateError('HLS master playlist has no variants');
    }
    return playlistUri.resolve(variant);
  }

  Future<void> _pollHls(Uri mediaPlaylistUri) async {
    if (!_running || _disposed || _hlsPolling) return;
    _hlsPolling = true;
    try {
      final body = await _getText(mediaPlaylistUri);
      final segments = _playlistSegments(body);
      if (segments.isEmpty) return;

      _hlsIsVod = body.contains('#EXT-X-ENDLIST');
      final entries = <String>[];

      if (_matchProgress && _hlsIsVod) {
        if (_hlsVodNextIndex == null) {
          _hlsVodNextIndex = _segmentIndexForTime(segments, _startAt);
          logger.info(
            'StreamAudioCapture: HLS VOD seek → segment '
            '$_hlsVodNextIndex @ ${_startAt.inSeconds}s',
          );
        }
        final start = _hlsVodNextIndex!.clamp(0, segments.length);
        final end = (start + 2).clamp(0, segments.length);
        for (var i = start; i < end; i++) {
          entries.add(segments[i].uri);
        }
        _hlsVodNextIndex = end;
      } else {
        // Live radio: prefer newest 1–2 segments for captions latency.
        final uris = segments.map((s) => s.uri).toList(growable: false);
        if (uris.length <= 2) {
          entries.addAll(uris);
        } else {
          entries.addAll(uris.sublist(uris.length - 2));
        }
      }

      for (final entry in entries) {
        if (!_running || _disposed) return;
        final segUri = mediaPlaylistUri.resolve(entry);
        final key = segUri.toString();
        if (!_seenHlsSegments.add(key)) continue;
        await _downloadHlsSegment(segUri);
      }
      // Bound memory of seen keys.
      if (_seenHlsSegments.length > 40) {
        final drop = _seenHlsSegments.length - 30;
        final list = _seenHlsSegments.toList();
        _seenHlsSegments
          ..clear()
          ..addAll(list.sublist(drop));
      }
    } catch (e, st) {
      logger.warning('StreamAudioCapture: HLS poll failed: $e\n$st');
    } finally {
      _hlsPolling = false;
    }
  }

  int _segmentIndexForTime(
    List<({String uri, double durationSec})> segments,
    Duration startAt,
  ) {
    final target = startAt.inMilliseconds / 1000.0;
    var cum = 0.0;
    for (var i = 0; i < segments.length; i++) {
      final next = cum + segments[i].durationSec;
      if (target < next || i == segments.length - 1) {
        return i;
      }
      cum = next;
    }
    return 0;
  }

  Future<void> _downloadHlsSegment(Uri segUri) async {
    logger.info('StreamAudioCapture: HLS segment $segUri');
    final bytes = await _client
        .readBytes(segUri, headers: _headers())
        .timeout(const Duration(seconds: 20));
    if (bytes.length < 8 * 1024) return;

    final exportDir = _exportDir;
    if (exportDir == null) return;
    final export = File(
      '${exportDir.path}/ready_${DateTime.now().microsecondsSinceEpoch}.ts',
    );
    await export.writeAsBytes(bytes, flush: true);
    if (!_chunkController.isClosed) {
      _chunkController.add(export);
    }
    await _pruneExports();
  }

  Future<String> _getText(Uri uri) async {
    final res = await _client
        .get(uri, headers: _headers())
        .timeout(const Duration(seconds: 15));
    if (res.statusCode < 200 || res.statusCode >= 300) {
      throw HttpException('HLS HTTP ${res.statusCode}', uri: uri);
    }
    return res.body;
  }

  List<String> _playlistEntries(String body) {
    return body
        .split('\n')
        .map((l) => l.trim())
        .where((l) => l.isNotEmpty && !l.startsWith('#'))
        .toList(growable: false);
  }

  List<({String uri, double durationSec})> _playlistSegments(String body) {
    final out = <({String uri, double durationSec})>[];
    double? pending;
    for (final raw in body.split('\n')) {
      final line = raw.trim();
      if (line.startsWith('#EXTINF:')) {
        final value = line.substring(8).split(',').first.trim();
        pending = double.tryParse(value) ?? 0;
        continue;
      }
      if (line.isEmpty || line.startsWith('#')) continue;
      out.add((uri: line, durationSec: pending ?? 0));
      pending = null;
    }
    return out;
  }

  void _applyHeaders(http.Request request) {
    request.headers.addAll(_headers());
  }

  Map<String, String> _headers() => {
        'User-Agent': 'Mozilla/5.0 (compatible; LyricsCaptions/1.0)',
        'Accept': '*/*',
        'Icy-MetaData': '0',
      };

  Future<void> _onBytes(List<int> data) async {
    if (!_running || _disposed || _sink == null) return;
    try {
      _sink!.add(data);
      _bytesInChunk += data.length;
      if (_bytesInChunk >= bytesPerChunk && !_rotating) {
        await _rotate();
      }
    } catch (e) {
      logger.warning('StreamAudioCapture: write failed: $e');
    }
  }

  Future<void> _rotate() async {
    if (_rotating) return;
    _rotating = true;
    try {
      await _finalizeCurrent(complete: true);
      if (!_running || _disposed) return;
      await _openNextChunk();
      await _pruneOldChunks();
    } finally {
      _rotating = false;
    }
  }

  Future<void> _openNextChunk() async {
    final dir = _dir;
    if (dir == null) return;
    _currentFile = File(
      '${dir.path}/chunk_${_chunkIndex.toString().padLeft(5, '0')}.$_extension',
    );
    _chunkIndex++;
    _bytesInChunk = 0;
    _sink = _currentFile!.openWrite(mode: FileMode.writeOnly);
  }

  Future<void> _finalizeCurrent({required bool complete}) async {
    final sink = _sink;
    final file = _currentFile;
    _sink = null;
    _currentFile = null;
    if (sink != null) {
      try {
        await sink.flush();
        await sink.close();
      } catch (_) {}
    }
    if (!complete || file == null) return;
    if (!await file.exists()) return;
    final len = await file.length();
    if (len < 8 * 1024) {
      try {
        await file.delete();
      } catch (_) {}
      return;
    }

    final exportDir = _exportDir;
    if (exportDir == null) return;
    final export = File(
      '${exportDir.path}/ready_${DateTime.now().microsecondsSinceEpoch}.$_extension',
    );
    try {
      await file.copy(export.path);
    } catch (e) {
      logger.warning('StreamAudioCapture: export copy failed: $e');
      return;
    }

    if (!_chunkController.isClosed) {
      _chunkController.add(export);
    }
  }

  Future<void> _pruneOldChunks() async {
    final dir = _dir;
    if (dir == null || !await dir.exists()) return;
    final files = dir
        .listSync()
        .whereType<File>()
        .where((f) => f.path.contains('/chunk_'))
        .toList()
      ..sort((a, b) => a.path.compareTo(b.path));
    while (files.length > maxChunks) {
      final old = files.removeAt(0);
      try {
        await old.delete();
      } catch (_) {}
    }
  }

  Future<void> _pruneExports() async {
    final exportDir = _exportDir;
    if (exportDir == null || !await exportDir.exists()) return;
    final files = exportDir
        .listSync()
        .whereType<File>()
        .toList()
      ..sort((a, b) => a.path.compareTo(b.path));
    while (files.length > maxChunks) {
      final old = files.removeAt(0);
      try {
        await old.delete();
      } catch (_) {}
    }
  }

  static String _extensionForContentType(String contentType, String url) {
    final ct = contentType.toLowerCase();
    if (ct.contains('aac') || ct.contains('mp4') || ct.contains('m4a')) {
      return 'aac';
    }
    if (ct.contains('ogg') || ct.contains('opus')) return 'ogg';
    if (ct.contains('wav')) return 'wav';
    if (ct.contains('mp2t') || ct.contains('mpegts')) return 'ts';
    if (ct.contains('mpeg') || ct.contains('mp3')) return 'mp3';
    final lower = url.toLowerCase();
    if (lower.contains('.aac') || lower.contains('format=aac')) return 'aac';
    if (lower.contains('.ts')) return 'ts';
    if (lower.contains('.ogg')) return 'ogg';
    if (lower.contains('.wav')) return 'wav';
    return 'mp3';
  }

  Future<void> stop({bool clearExports = true}) async {
    _running = false;
    _hlsPollTimer?.cancel();
    _hlsPollTimer = null;
    _hlsVodNextIndex = null;
    _hlsIsVod = false;
    await _sub?.cancel();
    _sub = null;
    await _finalizeCurrent(complete: true);
    final dir = _dir;
    _dir = null;
    if (dir != null && await dir.exists()) {
      try {
        await dir.delete(recursive: true);
      } catch (e) {
        logger.warning('StreamAudioCapture: cleanup failed: $e');
      }
    }
    if (clearExports) {
      final export = _exportDir;
      _exportDir = null;
      if (export != null && await export.exists()) {
        try {
          await export.delete(recursive: true);
        } catch (_) {}
      }
    }
  }

  Future<void> dispose() async {
    _disposed = true;
    await stop(clearExports: true);
    await _chunkController.close();
    _client.close();
  }
}
