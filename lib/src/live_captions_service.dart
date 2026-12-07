import 'dart:async';
import 'dart:collection';
import 'dart:io';

import 'package:lyrics_captions/src/lyrics_log.dart';
import 'package:lyrics_captions/src/lyrics_captions_host.dart';
import 'package:lyrics_captions/src/captions_stream_url_resolver.dart';
import 'package:lyrics_captions/src/stream_audio_capture.dart';
import 'package:lyrics_captions/src/whisper_captions_engine.dart';

enum LiveCaptionsStatus {
  idle,
  preparing,
  noStreamUrl,
  unsupported,
  listening,
  paused,
  error,
}

/// Live captions from the locally stored castable media URL (not the mic).
class LiveCaptionsService {
  LiveCaptionsService({
    this.song = '',
    this.artist = '',
    this.songUrl = '',
    this.deviceName = '',
    this.positionSec = 0,
    this.durationSec = 0,
    this.matchProgress = false,
    CaptionsStreamUrlResolver? urlResolver,
    StreamAudioCapture? capture,
    WhisperCaptionsEngine? whisper,
  })  : _urlResolver = urlResolver ??
            CaptionsStreamUrlResolver(
              cache: LyricsCaptions.mediaCache,
              extractHttpUrl: LyricsCaptions.extractHttpUrl,
            ),
        _capture = capture ?? StreamAudioCapture(),
        _whisper = whisper ?? WhisperCaptionsEngine();

  String song;
  String artist;
  String songUrl;
  String deviceName;

  /// Current playback position (podcasts) — captions start near here.
  int positionSec;

  /// Total media duration when known (improves Range seek accuracy).
  int durationSec;

  /// When true (podcast / VOD), seek capture to [positionSec].
  bool matchProgress;

  final CaptionsStreamUrlResolver _urlResolver;
  final StreamAudioCapture _capture;
  final WhisperCaptionsEngine _whisper;

  LiveCaptionsStatus _status = LiveCaptionsStatus.idle;
  String _partial = '';
  final List<String> _finalLines = <String>[];
  String? _errorMessage;
  bool _wantListening = false;
  bool _disposed = false;
  bool _processingQueue = false;
  int _emptyTranscriptions = 0;
  StreamSubscription? _chunkSub;
  final Queue<File> _pending = Queue<File>();

  final _controller = StreamController<LiveCaptionsSnapshot>.broadcast();

  Stream<LiveCaptionsSnapshot> get snapshots => _controller.stream;

  LiveCaptionsSnapshot get current => LiveCaptionsSnapshot(
        status: _status,
        partial: _partial,
        finalLines: List.unmodifiable(_finalLines),
        errorMessage: _errorMessage,
      );

  Future<void> start() async {
    if (_disposed) return;
    _wantListening = true;
    _errorMessage = null;
    _partial = '';
    _pending.clear();

    _setStatus(LiveCaptionsStatus.preparing);
    _emit();

    final resolved = await _urlResolver.resolve(
      song: song,
      artist: artist,
      songUrl: songUrl,
      deviceName: deviceName,
    );
    if (_disposed || !_wantListening) return;

    if (resolved == null || resolved.isEmpty) {
      logger.warning('LiveCaptionsService: no castable stream URL');
      _setStatus(LiveCaptionsStatus.noStreamUrl);
      _emit();
      return;
    }

    await _startStreamPath(resolved);
  }

  Future<void> _startStreamPath(String url) async {
    _setStatus(LiveCaptionsStatus.preparing);
    _emit();

    try {
      // Warm model in parallel with opening the stream when possible.
      final modelFuture = _whisper.ensureModel();

      await _chunkSub?.cancel();
      _chunkSub = _capture.completedChunks.listen(_enqueueChunk);

      await _capture.start(
        url,
        startAt: Duration(seconds: positionSec.clamp(0, 1 << 30)),
        totalDuration:
            durationSec > 0 ? Duration(seconds: durationSec) : null,
        matchProgress: matchProgress,
      );
      if (_disposed || !_wantListening) return;

      // Model download can be slow on first run — don't block capture forever.
      try {
        await modelFuture.timeout(const Duration(seconds: 90));
      } on TimeoutException {
        throw StateError('Whisper model download timed out');
      }
      if (_disposed || !_wantListening) return;

      _emptyTranscriptions = 0;
      _setStatus(LiveCaptionsStatus.listening);
      _emit();
      logger.info('LiveCaptionsService: capturing → $url');
    } catch (e, st) {
      logger.warning('LiveCaptionsService: stream path failed: $e\n$st');
      await _capture.stop();
      await _chunkSub?.cancel();
      _chunkSub = null;
      if (_disposed || !_wantListening) return;
      final msg = e.toString();
      if (msg.toLowerCase().contains('unsupported') ||
          msg.toLowerCase().contains('whisper')) {
        _setStatus(LiveCaptionsStatus.unsupported);
      } else {
        _errorMessage = null; // keep UI generic
        _setStatus(LiveCaptionsStatus.error);
      }
      _emit();
    }
  }

  void _enqueueChunk(File file) {
    if (_disposed || !_wantListening) {
      unawaited(_safeDelete(file));
      return;
    }
    _pending.add(file);
    // Keep queue short — always transcribe the freshest audio.
    while (_pending.length > 3) {
      final old = _pending.removeFirst();
      unawaited(_safeDelete(old));
    }
    unawaited(_drainQueue());
  }

  Future<void> _drainQueue() async {
    if (_processingQueue || _disposed) return;
    _processingQueue = true;
    try {
      while (_wantListening && !_disposed && _pending.isNotEmpty) {
        final file = _pending.removeFirst();
        try {
          final text = await _whisper.transcribeFile(file);
          if (_disposed || !_wantListening) return;
          if (text != null && text.isNotEmpty) {
            _emptyTranscriptions = 0;
            if (_finalLines.isEmpty || _finalLines.last != text) {
              _finalLines.add(text);
              if (_finalLines.length > 60) {
                _finalLines.removeRange(0, _finalLines.length - 60);
              }
            }
            _partial = '';
            _emit();
          } else {
            _emptyTranscriptions++;
            // HLS radio can be music-only for a while; after several silent
            // chunks surface a recoverable error instead of an endless spinner.
            if (_finalLines.isEmpty && _emptyTranscriptions >= 4) {
              logger.warning(
                'LiveCaptionsService: no speech after '
                '$_emptyTranscriptions chunks',
              );
              _setStatus(LiveCaptionsStatus.error);
              _emit();
              await stop();
              return;
            }
          }
        } finally {
          await _safeDelete(file);
        }
      }
    } finally {
      _processingQueue = false;
    }
  }

  Future<void> _safeDelete(File file) async {
    try {
      if (await file.exists()) await file.delete();
    } catch (_) {}
  }

  Future<void> stop() async {
    _wantListening = false;
    _partial = '';
    _pending.clear();
    await _chunkSub?.cancel();
    _chunkSub = null;
    await _capture.stop();
    if (_status == LiveCaptionsStatus.listening ||
        _status == LiveCaptionsStatus.preparing) {
      _setStatus(LiveCaptionsStatus.paused);
      _emit();
    }
  }

  Future<void> retry() async {
    await stop();
    _finalLines.clear();
    _partial = '';
    _errorMessage = null;
    await start();
  }

  void _setStatus(LiveCaptionsStatus status) {
    _status = status;
  }

  void _emit() {
    if (_disposed || _controller.isClosed) return;
    _controller.add(current);
  }

  void dispose() {
    _disposed = true;
    _wantListening = false;
    _pending.clear();
    unawaited(_chunkSub?.cancel() ?? Future<void>.value());
    unawaited(_capture.dispose());
    unawaited(_whisper.dispose());
    unawaited(_controller.close());
  }
}

class LiveCaptionsSnapshot {
  const LiveCaptionsSnapshot({
    required this.status,
    required this.partial,
    required this.finalLines,
    this.errorMessage,
  });

  final LiveCaptionsStatus status;
  final String partial;
  final List<String> finalLines;
  final String? errorMessage;

  bool get hasContent => partial.isNotEmpty || finalLines.isNotEmpty;
}
