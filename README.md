# lyrics_captions

On-device **synced lyrics** and **live stream captions** for Flutter.

Themeable UI, progressive + HLS capture, radio media JSON resolution, and
Whisper transcription — **no server and no API keys** for captions.

[![pub package](https://img.shields.io/pub/v/lyrics_captions.svg)](https://pub.dev/packages/lyrics_captions)

## Features

- Synced + plain lyrics from [LRCLIB](https://lrclib.net)
- Live captions from direct HTTP(S) streams (progressive + HLS)
- Radio profile `/media` JSON → playable stream URL (skips short preroll clips)
- MPEG-TS demux so Whisper can read HLS `.ts` segments
- Podcast progress matching (HTTP `Range` / HLS VOD seek)
- Host theming: `LyricsCaptionsStyle`, `LyricsCaptionsScope`, builders
- Easy enable/disable via `LyricsCaptions.enabled`

## Platforms

| Platform | Notes |
|----------|--------|
| Android  | API 24+ (`whisper_ggml`) |
| iOS      | 15.6+ (set deployment target accordingly) |
| macOS    | Supported by Whisper stack |
| Windows / Linux | Whisper needs WAV or system `ffmpeg` on PATH |

## Install

```yaml
dependencies:
  lyrics_captions: ^0.1.0
```

Or from Git while iterating:

```yaml
dependencies:
  lyrics_captions:
    git:
      url: https://github.com/techpa1/lyrics_captions.git
      ref: main
```

Then:

```bash
flutter pub get
```

## Quick start

```dart
import 'package:flutter/material.dart';
import 'package:lyrics_captions/lyrics_captions.dart';

Future<void> openLyrics(BuildContext context) {
  return LyricsCaptions.show(
    context,
    const LyricsCaptionsRequest(
      song: 'Song title',
      artist: 'Artist',
      album: 'Album',
      durationSec: 240,
      useLiveCaptions: false,
    ),
  );
}
```

### Live captions (radio / podcast)

```dart
LyricsCaptions.mediaCache = myMediaCache; // optional
LyricsCaptions.extractHttpUrl = myPayloadExtractor; // optional

await LyricsCaptions.show(
  context,
  LyricsCaptionsRequest(
    song: stationOrEpisodeTitle,
    artist: '',
    songUrl: streamOrRadioMediaUrl,
    deviceName: playerName,
    useLiveCaptions: true,
    matchProgress: isPodcast, // seek captions near playhead
    positionSec: currentSeconds,
    durationSec: totalSeconds,
  ),
);
```

### Theme from the host app

```dart
LyricsCaptions.styleResolver = (context) {
  final dark = Theme.of(context).brightness == Brightness.dark;
  return dark
      ? LyricsCaptionsStyle.dark(
          typography: LyricsCaptionsTypography.fromFontFamily('Inter'),
        )
      : LyricsCaptionsStyle.light(
          typography: LyricsCaptionsTypography.fromFontFamily('Inter'),
        );
};
```

Or wrap a subtree:

```dart
LyricsCaptionsScope(
  style: LyricsCaptionsStyle.light(),
  child: MyApp(),
);
```

### Feature flag

```dart
LyricsCaptions.enabled = false; // hide / no-op show()
```

## Architecture

```text
LyricsCaptions.show
  └─ showLyricsCaptionsSheet (themed UI)
       ├─ LyricsService          → LRCLIB
       └─ LiveCaptionsService
            ├─ CaptionsStreamUrlResolver (+ RadioMediaResolver)
            ├─ StreamAudioCapture (progressive / HLS)
            ├─ MpegTsAudioDemux
            └─ WhisperCaptionsEngine (whisper_ggml)
```

Host apps optionally supply:

- `LyricsMediaCache` — last-played / media history JSON
- `extractHttpUrl` — unwrap device playback payloads
- `playbackFactory` — stream position updates into the open sheet
- `styleResolver` — host colors / fonts / copy

## Privacy

Captions use the **media URL** (not the microphone by default). Audio chunks
are buffered and transcribed **on device**. Nothing is uploaded by this package.

## Example

See the [`example/`](example/) app for a minimal host integration.

## License

MIT
