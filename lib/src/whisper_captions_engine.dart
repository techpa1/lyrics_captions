import 'dart:async';
import 'dart:io';

import 'package:lyrics_captions/src/lyrics_log.dart';
import 'package:lyrics_captions/src/mpeg_ts_audio_demux.dart';
import 'package:whisper_ggml/whisper_ggml.dart';

/// On-device Whisper transcription over local audio chunk files.
class WhisperCaptionsEngine {
  WhisperCaptionsEngine({
    WhisperController? controller,
    this.model = WhisperModel.tiny,
    this.lang = 'auto',
  }) : _controller = controller ?? WhisperController();

  final WhisperController _controller;
  final WhisperModel model;
  final String lang;

  bool _busy = false;
  bool _modelReady = false;
  bool _disposed = false;

  bool get isBusy => _busy;

  Future<void> ensureModel() async {
    if (_disposed || _modelReady) return;
    logger.info('WhisperCaptionsEngine: ensuring model ${model.name}');
    try {
      await _controller.downloadModel(model);
      if (_disposed) return;
      await _controller.initModel(model);
      if (_disposed) return;
      _modelReady = true;
      logger.info('WhisperCaptionsEngine: model ready');
    } catch (e, st) {
      logger.warning('WhisperCaptionsEngine: model setup failed: $e\n$st');
      rethrow;
    }
  }

  Future<String?> transcribeFile(File file) async {
    if (_disposed) return null;
    if (_busy) return null;
    if (!await file.exists()) return null;

    _busy = true;
    File? demuxed;
    try {
      await ensureModel();
      if (_disposed) return null;

      var audioPath = file.path;
      if (file.path.toLowerCase().endsWith('.ts')) {
        demuxed = await MpegTsAudioDemux.demuxToTempFile(file);
        if (demuxed != null) {
          audioPath = demuxed.path;
        } else {
          logger.warning(
            'WhisperCaptionsEngine: TS demux failed, trying raw .ts',
          );
        }
      }

      final result = await _controller.transcribe(
        model: model,
        audioPath: audioPath,
        lang: lang,
        keepModelLoaded: true,
        suppressNonSpeechTokens: true,
      );
      final text = result?.transcription.text.trim() ?? '';
      if (text.isEmpty) return null;
      return _sanitizeCaption(text);
    } catch (e, st) {
      logger.warning('WhisperCaptionsEngine: transcribe failed: $e\n$st');
      return null;
    } finally {
      _busy = false;
      if (demuxed != null) {
        try {
          if (await demuxed.exists()) await demuxed.delete();
        } catch (_) {}
      }
    }
  }

  /// Drop pure hallucination / non-speech tokens; keep real speech even if a
  /// `[Music]` tag appears alongside lyrics or talk.
  static String? _sanitizeCaption(String text) {
    var t = text.trim();
    if (t.isEmpty) return null;
    t = t
        .replaceAll(RegExp(r'\[music\]', caseSensitive: false), '')
        .replaceAll(RegExp(r'\(music\)', caseSensitive: false), '')
        .replaceAll(RegExp(r'\s+'), ' ')
        .trim();
    if (t.isEmpty) return null;
    final lower = t.toLowerCase();
    if (lower == '[blank_audio]' ||
        lower == '(silence)' ||
        lower == 'silence' ||
        lower == 'you' ||
        lower == 'thank you.' ||
        lower == 'thanks for watching!') {
      return null;
    }
    return t;
  }

  Future<void> dispose() async {
    _disposed = true;
    try {
      await _controller.releaseModel();
    } catch (_) {}
  }
}
