## 0.1.2

* Timed caption lines with progress-based highlight (podcasts) and latest-line
  highlight (live radio).
* `LyricsCaptionsInlinePreview` for showing the current lyric / caption lines
  on a Now Playing surface; pauses capture when `active` is false.
* Pass `isPlaying` into `LiveCaptionsPanel` for smoother position sync.
* Inline Start/Stop for live captions so Now Playing does not run STT until
  the user opts in (saves CPU, battery, and data).

## 0.1.1

* Genericize public API and docs for standalone publishing.
* Rename `TuneInMediaResolver` → `RadioMediaResolver`.
* Rename `castHistoryForDevice` → `mediaHistoryForDevice`.
* Soften user-facing copy (“direct stream URL” instead of cast-specific wording).
* Cap `topics` to 5 for pub.dev validation.
* Expand package metadata / README for host-app theming.

## 0.1.0

### Added
* Synced and plain lyrics fetch via LRCLIB.
* Live captions from direct HTTP(S) progressive streams.
* HLS live / VOD capture with playlist polling and segment download.
* Radio profile `/media` JSON → playable stream URL (skips short preroll clips).
* MPEG-TS demux so Whisper can transcribe HLS `.ts` segments.
* Podcast progress matching via HTTP `Range` and HLS VOD segment seek.
* Themeable UI: `LyricsCaptionsStyle`, `LyricsCaptionsScope`, colors,
  typography, radius, spacing, strings, and optional builders.
* Host hooks: `LyricsCaptions.enabled`, `styleResolver`, `mediaCache`,
  `extractHttpUrl`, `playbackFactory`, and `opener`.
* `LyricsMediaCache` for last-played / media history URL recovery.
* Example app under `example/`.
