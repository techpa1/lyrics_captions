/// Host-provided Cast history used to recover a direct media URL.
abstract class LyricsMediaCache {
  Future<String> lastPlayedJsonForDevice(String deviceName);

  Future<String> lastPlayedJson();

  Future<List<Map<String, dynamic>>> castHistoryForDevice(String deviceName);
}
