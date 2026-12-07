/// Host-provided playback history used to recover a direct media URL.
abstract class LyricsMediaCache {
  Future<String> lastPlayedJsonForDevice(String deviceName);

  Future<String> lastPlayedJson();

  /// Recent media payloads for [deviceName] (newest first preferred).
  ///
  /// Each map may include `streamUrl`, `title`, and `artist`.
  Future<List<Map<String, dynamic>>> mediaHistoryForDevice(String deviceName);
}
