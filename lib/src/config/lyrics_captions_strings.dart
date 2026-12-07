import 'package:flutter/foundation.dart';

/// Overridable copy for lyrics / captions UI.
@immutable
class LyricsCaptionsStrings {
  const LyricsCaptionsStrings({
    this.lyricsTitle = 'Lyrics',
    this.captionsTitle = 'Live captions',
    this.lyricsSubtitle = 'Follow along with the track',
    this.captionsSubtitle = 'Transcribe what’s playing nearby',
    this.loading = 'Loading lyrics…',
    this.preparing = 'Preparing on-device captions…',
    this.waitingForSpeech = 'Waiting for speech…',
    this.retry = 'Retry',
    this.tryCaptions = 'Try live captions',
    this.jumpToCurrent = 'Jump to current line',
    this.introTitle = 'Intro',
    this.introBody = 'Lyrics will highlight when the vocals begin.',
    this.errorTitle = 'Couldn’t load lyrics',
    this.errorBody = 'Something went wrong while fetching lyrics.',
    this.notFoundTitle = 'No lyrics found',
    this.notFoundBody = 'We couldn’t find lyrics for this track.',
    this.notFoundCaptionsHint =
        'You can still try live captions from the stream.',
    this.instrumentalTitle = 'Instrumental',
    this.instrumentalBody = 'This track looks instrumental — no lyrics found.',
    this.captionsNoStreamTitle = 'Stream unavailable',
    this.captionsNoStreamBody =
        'We couldn’t find a direct stream URL for this track.',
    this.captionsUnsupportedTitle = 'Captions unavailable',
    this.captionsUnsupportedBody =
        'On-device transcription isn’t available on this device.',
    this.captionsErrorTitle = 'Captions stopped',
    this.captionsErrorBody =
        'Something went wrong while listening. Try again.',
    this.startCaptions = 'Start',
    this.stopCaptions = 'Stop',
    this.captionsOffHint =
        'Captions are off. Start them only when you need them — they use CPU and data.',
  });

  final String lyricsTitle;
  final String captionsTitle;
  final String lyricsSubtitle;
  final String captionsSubtitle;
  final String loading;
  final String preparing;
  final String waitingForSpeech;
  final String retry;
  final String tryCaptions;
  final String jumpToCurrent;
  final String introTitle;
  final String introBody;
  final String errorTitle;
  final String errorBody;
  final String notFoundTitle;
  final String notFoundBody;
  final String notFoundCaptionsHint;
  final String instrumentalTitle;
  final String instrumentalBody;
  final String captionsNoStreamTitle;
  final String captionsNoStreamBody;
  final String captionsUnsupportedTitle;
  final String captionsUnsupportedBody;
  final String captionsErrorTitle;
  final String captionsErrorBody;
  final String startCaptions;
  final String stopCaptions;
  final String captionsOffHint;
}
