import 'dart:convert';
import 'dart:io';

import 'package:lyrics_captions/src/lyrics_log.dart';

/// Resolves radio profile `/media` JSON gateways (e.g. RadioTime) to a direct
/// playable HTTP(S) stream URL.
///
/// When multiple URLs are present, short preroll/ad clips are skipped in favor
/// of the real station stream.
class RadioMediaResolver {
  RadioMediaResolver({
    this.requestTimeout = const Duration(seconds: 8),
  });

  final Duration requestTimeout;

  static final RegExp _profileMediaUrlPattern = RegExp(
    r'radiotime\.com/profiles/[a-z]?\d+/media',
    caseSensitive: false,
  );

  /// Whether [url] looks like a RadioTime-style profile media JSON endpoint.
  static bool isProfileMediaUrl(String url) {
    return _profileMediaUrlPattern.hasMatch(url.trim());
  }

  Future<String?> resolveProfileMediaUrl(String url) async {
    final uri = Uri.tryParse(url.trim());
    if (uri == null || !uri.hasScheme) return null;

    final client = HttpClient()
      ..connectionTimeout = requestTimeout
      ..idleTimeout = const Duration(seconds: 5);

    try {
      final request = await client.getUrl(uri).timeout(requestTimeout);
      request.headers.set(HttpHeaders.userAgentHeader, 'LyricsCaptions/1.0');
      request.headers.set(HttpHeaders.acceptHeader, 'application/json');

      final response = await request.close().timeout(requestTimeout);
      if (response.statusCode < 200 || response.statusCode >= 300) {
        await response.drain();
        return null;
      }

      final body = await response
          .transform(utf8.decoder)
          .join()
          .timeout(requestTimeout);
      return extractPlayUrl(jsonDecode(body));
    } catch (e) {
      logger.warning('RadioMediaResolver: resolve failed → $e');
      return null;
    } finally {
      client.close(force: true);
    }
  }

  /// Prefer non-preroll PlayUrls from a radio `/media` JSON payload.
  static String? extractPlayUrl(dynamic json) {
    final candidates = <String>[];
    _collectPlayUrls(json, candidates);
    if (candidates.isEmpty) return null;
    for (final url in candidates) {
      if (!_isAdOrBumpUrl(url)) return url;
    }
    return candidates.first;
  }

  static void _collectPlayUrls(dynamic node, List<String> out) {
    if (node is Map) {
      for (final entry in node.entries) {
        final key = entry.key.toString().toLowerCase();
        final value = entry.value;
        if ((key == 'playurl' || key == 'play_url' || key == 'url') &&
            value is String &&
            (value.startsWith('http://') || value.startsWith('https://'))) {
          out.add(value);
        } else {
          _collectPlayUrls(value, out);
        }
      }
    } else if (node is List) {
      for (final item in node) {
        _collectPlayUrls(item, out);
      }
    }
  }

  static bool _isAdOrBumpUrl(String url) {
    final lower = url.toLowerCase();
    return lower.contains('multi_bump') ||
        lower.contains('bump_sonic') ||
        lower.contains('preroll') ||
        lower.contains('pre_pre.mp3') ||
        (lower.contains('tunein-ondemand.cdnstream') &&
            lower.contains('aw_0_1st.'));
  }
}
