# lyrics_captions

On-device **synced lyrics** and **live stream captions** for Flutter.

Themeable UI (Cast / Airable-style), HLS + progressive capture, TuneIn media
resolution, and Whisper transcription — **no server and no API keys** for
captions.

[![pub package](https://img.shields.io/pub/v/lyrics_captions.svg)](https://pub.dev/packages/lyrics_captions)

## Features

- Synced + plain lyrics from LRCLIB
- Live captions from castable HTTP(S) streams (progressive + HLS)
- TuneIn `…/profiles/{id}/media` JSON → real PlayUrl (skips ad bumps)
- MPEG-TS demux so Whisper can read HLS `.ts` segments
- Podcast progress matching (HTTP `Range` / HLS VOD seek)
- OEM-friendly theming: `LyricsCaptionsStyle`, `LyricsCaptionsScope`, builders
- Easy host enable/disable via `LyricsCaptions.enabled`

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
      url: https://github.com/YOUR_GITHUB_USERNAME/lyrics_captions.git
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
LyricsCaptions.mediaCache = myCastHistoryCache; // optional
LyricsCaptions.extractHttpUrl = myPayloadExtractor; // optional

await LyricsCaptions.show(
  context,
  LyricsCaptionsRequest(
    song: stationName,
    artist: '',
    songUrl: streamOrTuneInMediaUrl,
    deviceName: speakerName,
    useLiveCaptions: true,
    matchProgress: isPodcast, // seek captions near playhead
    positionSec: currentSeconds,
    durationSec: totalSeconds,
  ),
);
```

### Theme like Airable / Cast UI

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
            ├─ CaptionsStreamUrlResolver (+ TuneInMediaResolver)
            ├─ StreamAudioCapture (progressive / HLS)
            ├─ MpegTsAudioDemux
            └─ WhisperCaptionsEngine (whisper_ggml)
```

Host apps optionally supply:

- `LyricsMediaCache` — last-played / cast history JSON
- `extractHttpUrl` — unwrap device playback payloads
- `playbackFactory` — stream position updates into the open sheet
- `styleResolver` — OEM colors / fonts / copy

## Privacy

Captions use the **media URL** (not the microphone by default). Audio chunks
are buffered and transcribed **on device**. Nothing is uploaded by this package.

## Example

See the [`example/`](example/) app for a minimal host integration.

## Pub points checklist

- MIT license
- `analysis_options.yaml` with `flutter_lints`
- Documented public entrypoints in README
- Example app
- Multi-platform Flutter support via `whisper_ggml`
- No private/path-only dependencies

Before publishing, replace `YOUR_GITHUB_USERNAME` in `pubspec.yaml` and this
README, then run:

```bash
dart pub publish --dry-run
```

## License

MIT
