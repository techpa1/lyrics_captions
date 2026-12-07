import 'dart:io';
import 'dart:typed_data';

import 'package:lyrics_captions/src/lyrics_log.dart';
import 'package:path_provider/path_provider.dart';

/// Extracts an elementary audio stream (usually MP3/AAC) from MPEG-TS bytes.
///
/// HLS live segments (`.ts`) are transport streams; Whisper's min FFmpeg build
/// often cannot convert them. Demuxing to `.mp3` / `.aac` first makes captions
/// work for Airable Bitgravity and similar radios.
class MpegTsAudioDemux {
  MpegTsAudioDemux._();

  static const int _packetSize = 188;
  static const int _nullPid = 0x1fff;

  /// Returns a temp file with elementary audio, or `null` if demux fails.
  static Future<File?> demuxToTempFile(File tsFile) async {
    try {
      final bytes = await tsFile.readAsBytes();
      final es = extractElementaryAudio(bytes);
      if (es == null || es.length < 8 * 1024) return null;

      final ext = _guessExtension(es);
      final root = await getTemporaryDirectory();
      final out = File(
        '${root.path}/ts_demux_${DateTime.now().microsecondsSinceEpoch}.$ext',
      );
      await out.writeAsBytes(es, flush: true);
      logger.info(
        'MpegTsAudioDemux: ${tsFile.path} → ${out.path} (${es.length} bytes)',
      );
      return out;
    } catch (e, st) {
      logger.warning('MpegTsAudioDemux: failed: $e\n$st');
      return null;
    }
  }

  /// Pulls PES audio payloads from [tsBytes].
  static Uint8List? extractElementaryAudio(List<int> tsBytes) {
    if (tsBytes.length < _packetSize) return null;

    final pidPayloads = <int, BytesBuilder>{};
    final pidCounts = <int, int>{};

    for (var i = 0; i + _packetSize <= tsBytes.length; i += _packetSize) {
      if (tsBytes[i] != 0x47) continue;
      final pid = ((tsBytes[i + 1] & 0x1f) << 8) | tsBytes[i + 2];
      if (pid == 0 || pid == _nullPid) continue;

      final adaptation = (tsBytes[i + 3] >> 4) & 0x3;
      var offset = 4;
      if (adaptation == 2 || adaptation == 3) {
        final adaptationLength = tsBytes[i + 4];
        offset = 5 + adaptationLength;
      }
      if (adaptation == 2) continue;
      if (offset >= _packetSize) continue;

      pidCounts[pid] = (pidCounts[pid] ?? 0) + 1;
      final builder = pidPayloads.putIfAbsent(pid, BytesBuilder.new);
      builder.add(tsBytes.sublist(i + offset, i + _packetSize));
    }

    if (pidPayloads.isEmpty) return null;

    // Prefer the busiest non-PSI PID (audio-only radio has one media PID).
    final audioPid = pidCounts.entries
        .reduce((a, b) => a.value >= b.value ? a : b)
        .key;
    final pesBytes = pidPayloads[audioPid]!.toBytes();
    final es = _pesToElementary(pesBytes);
    if (es.isEmpty) return null;
    return Uint8List.fromList(es);
  }

  static List<int> _pesToElementary(List<int> buf) {
    final es = BytesBuilder();
    var i = 0;
    while (i < buf.length - 9) {
      if (buf[i] != 0 || buf[i + 1] != 0 || buf[i + 2] != 1) {
        i++;
        continue;
      }
      final streamId = buf[i + 3];
      final isAudio = streamId >= 0xc0 && streamId <= 0xdf;
      final isPrivate = streamId == 0xbd; // sometimes AAC
      if (!isAudio && !isPrivate) {
        i += 4;
        continue;
      }

      final packetLength = (buf[i + 4] << 8) | buf[i + 5];
      var start = i + 6;
      if (i + 8 < buf.length && (buf[i + 6] & 0xc0) == 0x80) {
        final pesHeaderLen = buf[i + 8];
        start = i + 9 + pesHeaderLen;
      }

      if (packetLength == 0) {
        var end = buf.length;
        for (var j = start; j < buf.length - 3; j++) {
          if (buf[j] == 0 && buf[j + 1] == 0 && buf[j + 2] == 1) {
            end = j;
            break;
          }
        }
        if (start < end) es.add(buf.sublist(start, end));
        i = end;
      } else {
        final packetEnd = i + 6 + packetLength;
        final end = packetEnd.clamp(start, buf.length);
        if (start < end) es.add(buf.sublist(start, end));
        i = packetEnd;
      }
    }
    return es.toBytes();
  }

  static String _guessExtension(List<int> es) {
    if (es.length >= 2 && es[0] == 0xff && (es[1] & 0xe0) == 0xe0) {
      // ADTS AAC uses 0xFFF sync with layer bits 00; MP3 uses layer 01/10/11.
      final layer = (es[1] >> 1) & 0x3;
      if (layer == 0) return 'aac';
      return 'mp3';
    }
    return 'mp3';
  }
}
