import 'dart:async';

import 'package:flutter/material.dart';
import 'package:lyrics_captions/src/config/lyrics_captions_style.dart';
import 'package:lyrics_captions/src/live_captions_service.dart';
import 'package:lyrics_captions/src/lyrics_captions_host.dart';
import 'package:lyrics_captions/src/lyrics_models.dart';
import 'package:lyrics_captions/src/lyrics_service.dart';
import 'package:lyrics_captions/src/ui/lyrics_captions_playback.dart';

/// Compact Now Playing strip showing the current lyric / caption lines.
///
/// Live captions stay **off** until the user taps Start (avoids CPU / data
/// drain). Tap [onOpen] to open the full sheet. Set [active] to `false` while
/// the sheet is open so Whisper is not double-running.
class LyricsCaptionsInlinePreview extends StatefulWidget {
  const LyricsCaptionsInlinePreview({
    super.key,
    required this.song,
    required this.artist,
    this.album = '',
    this.songUrl = '',
    this.deviceName = '',
    this.positionSec = 0,
    this.durationSec = 0,
    this.isPlaying = true,
    this.useLiveCaptions = false,
    this.matchProgress = false,
    this.active = true,
    this.playback,
    this.onOpen,
    this.padding = EdgeInsets.zero,
  });

  final String song;
  final String artist;
  final String album;
  final String songUrl;
  final String deviceName;
  final int positionSec;
  final int durationSec;
  final bool isPlaying;
  final bool useLiveCaptions;
  final bool matchProgress;

  /// When false, pauses captions capture (e.g. full sheet is open).
  final bool active;

  /// Optional live playback updates from the host.
  final Stream<LyricsCaptionsPlayback>? playback;

  final VoidCallback? onOpen;
  final EdgeInsetsGeometry padding;

  @override
  State<LyricsCaptionsInlinePreview> createState() =>
      _LyricsCaptionsInlinePreviewState();
}

class _LyricsCaptionsInlinePreviewState
    extends State<LyricsCaptionsInlinePreview> {
  final _lyricsService = LyricsService();
  LiveCaptionsService? _captions;
  StreamSubscription<LiveCaptionsSnapshot>? _captionsSub;
  StreamSubscription<LyricsCaptionsPlayback>? _playbackSub;
  Timer? _syncTimer;

  LyricsLoadStatus _lyricsStatus = LyricsLoadStatus.idle;
  TrackLyrics? _lyrics;
  LiveCaptionsSnapshot _captionsSnap = const LiveCaptionsSnapshot(
    status: LiveCaptionsStatus.idle,
    partial: '',
    finalLines: [],
  );

  late String _song = widget.song;
  late String _artist = widget.artist;
  late String _album = widget.album;
  late String _songUrl = widget.songUrl;
  late String _deviceName = widget.deviceName;
  late int _positionSec = widget.positionSec;
  late int _durationSec = widget.durationSec;
  late bool _isPlaying = widget.isPlaying;
  late bool _useLiveCaptions = widget.useLiveCaptions;
  late bool _matchProgress = widget.matchProgress;

  int _activeIndex = -1;
  int _loadGeneration = 0;
  int _anchorSecond = 0;
  DateTime? _anchorWall;
  bool _seenNonZeroPosition = false;

  /// Last painted preview identity — skip rebuilds that would flash the same UI.
  String _paintedKey = '';

  /// User opt-in for on-device STT on the Now Playing strip (default off).
  bool _captionsRunning = false;

  @override
  void initState() {
    super.initState();
    _anchorSecond = _positionSec;
    _anchorWall = DateTime.now();
    _seenNonZeroPosition = _positionSec >= 1;
    _playbackSub = widget.playback?.listen(_onPlayback);
    _syncTimer = Timer.periodic(const Duration(milliseconds: 250), (_) {
      if (!mounted || !widget.active || !_captionsRunning) return;
      _syncActive();
    });
    _bootstrap();
  }

  @override
  void didUpdateWidget(covariant LyricsCaptionsInlinePreview oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (widget.playback != oldWidget.playback) {
      unawaited(_playbackSub?.cancel() ?? Future<void>.value());
      _playbackSub = widget.playback?.listen(_onPlayback);
    }

    final propsChanged = widget.song != oldWidget.song ||
        widget.artist != oldWidget.artist ||
        widget.songUrl != oldWidget.songUrl ||
        widget.useLiveCaptions != oldWidget.useLiveCaptions ||
        widget.matchProgress != oldWidget.matchProgress ||
        widget.deviceName != oldWidget.deviceName;

    if (widget.song != _song && widget.song.trim().isNotEmpty) {
      _song = widget.song;
    }
    if (widget.artist != _artist) _artist = widget.artist;
    if (widget.album != _album) _album = widget.album;
    if (widget.songUrl != _songUrl) _songUrl = widget.songUrl;
    if (widget.deviceName != _deviceName) _deviceName = widget.deviceName;
    if (widget.durationSec > 0) _durationSec = widget.durationSec;

    // Progress props are authoritative only when the host is not streaming them.
    if (widget.playback == null) {
      if (widget.positionSec != _positionSec) {
        _positionSec = widget.positionSec;
        _anchorSecond = _positionSec;
        _anchorWall = DateTime.now();
        if (_positionSec >= 1) _seenNonZeroPosition = true;
      }
      _isPlaying = widget.isPlaying;
    }

    _useLiveCaptions = widget.useLiveCaptions;
    _matchProgress = widget.matchProgress;

    if (oldWidget.active && !widget.active) {
      unawaited(_pauseCaptions());
    } else if (!oldWidget.active && widget.active) {
      _bootstrap();
    } else if (propsChanged && widget.active) {
      _bootstrap();
    } else if (widget.playback == null) {
      _syncActive();
    }
  }

  @override
  void dispose() {
    _syncTimer?.cancel();
    unawaited(_playbackSub?.cancel() ?? Future<void>.value());
    unawaited(_captionsSub?.cancel() ?? Future<void>.value());
    _captions?.dispose();
    _lyricsService.dispose();
    super.dispose();
  }

  void _onPlayback(LyricsCaptionsPlayback next) {
    if (!mounted) return;
    final nextSong = next.song.trim();
    final nextArtist = next.artist.trim();
    final nextUrl = next.songUrl.trim();
    // Ignore empty URL / whitespace-only flaps — those were reloading lyrics
    // every tick and freezing the preview on "loading".
    final trackChanged = nextSong.isNotEmpty &&
        (nextSong != _song.trim() ||
            (nextArtist.isNotEmpty && nextArtist != _artist.trim()) ||
            (nextUrl.isNotEmpty && nextUrl != _songUrl.trim()));
    final modeChanged = next.useLiveCaptions != _useLiveCaptions;

    // Update clocks without setState — progress ticks must not flash the strip.
    if (nextSong.isNotEmpty) _song = next.song;
    if (nextArtist.isNotEmpty) _artist = next.artist;
    if (next.album.trim().isNotEmpty) _album = next.album;
    if (nextUrl.isNotEmpty) _songUrl = next.songUrl;
    if (next.deviceName.trim().isNotEmpty) _deviceName = next.deviceName;
    if (next.durationSec > 0) _durationSec = next.durationSec;
    // Match the full sheet: always re-anchor on playback ticks so the
    // interpolator stays aligned with device time.
    _positionSec = next.positionSec;
    _anchorSecond = next.positionSec;
    _anchorWall = DateTime.now();
    if (_positionSec >= 1) _seenNonZeroPosition = true;
    _isPlaying = next.isPlaying;
    _matchProgress = next.matchProgress;
    _useLiveCaptions = next.useLiveCaptions;

    if (modeChanged && next.useLiveCaptions == false) {
      _captionsRunning = false;
    }
    if (trackChanged || modeChanged) {
      if (widget.active) _bootstrap();
    } else if (_captionsRunning || !_useLiveCaptions) {
      _syncActive();
    }
  }

  void _bootstrap() {
    if (!widget.active) return;
    _paintedKey = '';
    if (_useLiveCaptions) {
      // STT stays off until the user presses Start.
      if (_captionsRunning) {
        unawaited(_startCaptions());
      } else {
        unawaited(_pauseCaptions());
        if (mounted) {
          setState(() {
            _captionsSnap = const LiveCaptionsSnapshot(
              status: LiveCaptionsStatus.idle,
              partial: '',
              finalLines: [],
            );
            _activeIndex = -1;
          });
        }
      }
    } else {
      _captionsRunning = false;
      unawaited(_pauseCaptions());
      unawaited(_loadLyrics());
    }
  }

  void _setCaptionsRunning(bool running) {
    if (_captionsRunning == running) return;
    setState(() => _captionsRunning = running);
    if (!widget.active) return;
    if (running) {
      unawaited(_startCaptions());
    } else {
      unawaited(_pauseCaptions());
      setState(() {
        _captionsSnap = const LiveCaptionsSnapshot(
          status: LiveCaptionsStatus.idle,
          partial: '',
          finalLines: [],
        );
        _activeIndex = -1;
        _paintedKey = '';
      });
    }
  }

  Future<void> _pauseCaptions() async {
    await _captionsSub?.cancel();
    _captionsSub = null;
    final svc = _captions;
    _captions = null;
    svc?.dispose();
  }

  Future<void> _startCaptions() async {
    await _pauseCaptions();
    if (!mounted || !widget.active) return;
    final svc = LiveCaptionsService(
      song: _song,
      artist: _artist,
      songUrl: _songUrl,
      deviceName: _deviceName,
      positionSec: _positionSec,
      durationSec: _durationSec,
      matchProgress: _matchProgress,
    );
    _captions = svc;
    _captionsSub = svc.snapshots.listen(_onCaptionsSnapshot);
    await svc.start();
  }

  void _onCaptionsSnapshot(LiveCaptionsSnapshot snap) {
    if (!mounted) return;
    // Ignore no-op emissions that would rebuild identical text.
    if (snap.status == _captionsSnap.status &&
        snap.partial == _captionsSnap.partial &&
        _sameCaptionLines(snap.finalLines, _captionsSnap.finalLines)) {
      return;
    }
    _captionsSnap = snap;
    _syncActive(forcePaint: true);
  }

  bool _sameCaptionLines(List<CaptionLine> a, List<CaptionLine> b) {
    if (identical(a, b)) return true;
    if (a.length != b.length) return false;
    for (var i = 0; i < a.length; i++) {
      if (a[i].text != b[i].text) return false;
    }
    return true;
  }

  Future<void> _loadLyrics() async {
    final gen = ++_loadGeneration;
    setState(() {
      _lyricsStatus = LyricsLoadStatus.loading;
      _lyrics = null;
      _activeIndex = -1;
      _paintedKey = '';
      _seenNonZeroPosition = _positionSec >= 1;
    });
    try {
      final lyrics = await _lyricsService.fetch(
        song: _song,
        artist: _artist,
        album: _album,
        durationSec: _durationSec,
      );
      if (!mounted || gen != _loadGeneration) return;
      if (lyrics == null || (!lyrics.hasContent && !lyrics.instrumental)) {
        setState(() => _lyricsStatus = LyricsLoadStatus.notFound);
        return;
      }
      setState(() {
        _lyrics = lyrics;
        _lyricsStatus = LyricsLoadStatus.ready;
      });
      _syncActive(forcePaint: true);
    } catch (_) {
      if (!mounted || gen != _loadGeneration) return;
      setState(() => _lyricsStatus = LyricsLoadStatus.error);
    }
  }

  double _effectivePosition() {
    final base = _positionSec.toDouble();
    if (_positionSec < 1 && !_seenNonZeroPosition) return 0;
    if (!_isPlaying) return base;
    final wall = _anchorWall;
    if (wall == null) return base;
    if (_anchorSecond != _positionSec) {
      _anchorSecond = _positionSec;
      _anchorWall = DateTime.now();
      return base;
    }
    final elapsed =
        DateTime.now().difference(wall).inMilliseconds / 1000.0;
    return base + elapsed.clamp(0.0, 1.25);
  }

  int _lyricsIndexForTime(List<LyricLine> lines, double positionSec) {
    if (lines.isEmpty) return -1;
    if (positionSec < 0.5 && !_seenNonZeroPosition) return -1;
    if (positionSec + 0.05 < lines.first.timeSec) return -1;
    var lo = 0;
    var hi = lines.length - 1;
    var best = -1;
    while (lo <= hi) {
      final mid = (lo + hi) >> 1;
      if (lines[mid].timeSec <= positionSec + 0.12) {
        best = mid;
        lo = mid + 1;
      } else {
        hi = mid - 1;
      }
    }
    return best;
  }

  void _syncActive({bool forcePaint = false}) {
    if (_useLiveCaptions) {
      final index = activeCaptionIndex(
        _captionsSnap.finalLines,
        _effectivePosition(),
        matchProgress: _matchProgress,
        hasPartial: _captionsSnap.partial.isNotEmpty,
      );
      final key = _captionsPaintKey(index);
      if (!forcePaint && index == _activeIndex && key == _paintedKey) return;
      if (!mounted) return;
      setState(() {
        _activeIndex = index;
        _paintedKey = key;
      });
      return;
    }

    final lines = _lyrics?.syncedLines;
    if (lines == null || lines.isEmpty) return;
    final position = _effectivePosition();
    final best = _lyricsIndexForTime(lines, position);
    // Only the active index drives lyrics UI — same as the full sheet.
    if (!forcePaint && best == _activeIndex) return;
    if (!mounted) return;
    setState(() {
      _activeIndex = best;
      _paintedKey = 'lyrics:$_song|$best';
    });
  }

  String _captionsPaintKey(int index) {
    final lines = _captionsSnap.finalLines;
    final last = lines.isEmpty ? '' : lines.last.text;
    return 'cap:${_captionsSnap.status.index}|$index|${lines.length}|'
        '${_captionsSnap.partial}|$last';
  }

  @override
  Widget build(BuildContext context) {
    final style = LyricsCaptions.resolveStyle(context);
    final strings = style.strings;
    final title =
        _useLiveCaptions ? strings.captionsTitle : strings.lyricsTitle;

    return LyricsCaptionsScope(
      style: style,
      child: Padding(
        padding: widget.padding,
        child: Material(
          color: style.colors.surface,
          borderRadius: BorderRadius.circular(style.radius.card),
          child: InkWell(
            borderRadius: BorderRadius.circular(style.radius.card),
            onTap: widget.onOpen,
            child: Padding(
              padding: const EdgeInsets.fromLTRB(14, 12, 8, 12),
              child: Row(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Padding(
                    padding: const EdgeInsets.only(top: 2),
                    child: Icon(
                      _useLiveCaptions
                          ? Icons.closed_caption_outlined
                          : Icons.lyrics_outlined,
                      size: 18,
                      color: style.colors.accent,
                    ),
                  ),
                  const SizedBox(width: 10),
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          title,
                          style: style.typography.overline.copyWith(
                            color: style.colors.textPrimary,
                          ),
                        ),
                        const SizedBox(height: 6),
                        ..._previewLines(style),
                      ],
                    ),
                  ),
                  if (_useLiveCaptions) ...[
                    const SizedBox(width: 4),
                    _captionsToggle(style),
                  ],
                  Padding(
                    padding: const EdgeInsets.only(top: 2),
                    child: Icon(
                      Icons.chevron_right,
                      size: 18,
                      color: style.colors.accent,
                    ),
                  ),
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }

  Widget _captionsToggle(LyricsCaptionsStyle style) {
    final strings = style.strings;
    final running = _captionsRunning;
    return TextButton(
      onPressed: () => _setCaptionsRunning(!running),
      style: TextButton.styleFrom(
        foregroundColor: style.colors.accent,
        padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 4),
        minimumSize: Size.zero,
        tapTargetSize: MaterialTapTargetSize.shrinkWrap,
        visualDensity: VisualDensity.compact,
      ),
      child: Text(
        running ? strings.stopCaptions : strings.startCaptions,
        style: style.typography.button.copyWith(
          color: style.colors.accent,
          fontSize: 13,
        ),
      ),
    );
  }

  List<Widget> _previewLines(LyricsCaptionsStyle style) {
    if (_useLiveCaptions) {
      return _captionsPreview(style);
    }
    return _lyricsPreview(style);
  }

  List<Widget> _lyricsPreview(LyricsCaptionsStyle style) {
    final strings = style.strings;
    if (_lyricsStatus == LyricsLoadStatus.loading ||
        _lyricsStatus == LyricsLoadStatus.idle) {
      return [_hint(style, strings.loading)];
    }
    if (_lyricsStatus == LyricsLoadStatus.error) {
      return [_hint(style, strings.errorBody)];
    }
    if (_lyricsStatus == LyricsLoadStatus.notFound) {
      final instrumental = _lyrics?.instrumental == true;
      return [
        _hint(
          style,
          instrumental ? strings.instrumentalBody : strings.notFoundBody,
        ),
      ];
    }
    final lyrics = _lyrics;
    if (lyrics == null) return [_hint(style, strings.notFoundBody)];
    if (lyrics.hasSynced) {
      // Drive intro solely from the synced active index (sheet behavior).
      // Re-checking wall-clock intro here caused the strip to stick / skip
      // updates while the full sheet kept advancing.
      if (_activeIndex < 0) {
        return [
          Text(
            strings.introTitle,
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
            style: style.typography.lyricActive.copyWith(
              color: style.colors.accent,
              fontSize: 15,
            ),
          ),
          const SizedBox(height: 4),
          Text(
            strings.introBody,
            maxLines: 2,
            overflow: TextOverflow.ellipsis,
            style: style.typography.bodySmall.copyWith(
              color: style.colors.textSecondary,
            ),
          ),
        ];
      }
      return _windowedLines(
        style: style,
        texts: lyrics.syncedLines.map((e) => e.text).toList(growable: false),
        activeIndex: _activeIndex,
      );
    }
    if (lyrics.hasPlain) {
      final plain = lyrics.plainLyrics!.trim();
      final first = plain.split(RegExp(r'\n+')).firstWhere(
            (e) => e.trim().isNotEmpty,
            orElse: () => plain,
          );
      return [
        Text(
          first,
          maxLines: 2,
          overflow: TextOverflow.ellipsis,
          style: style.typography.lyricActive.copyWith(
            color: style.colors.accent,
            fontSize: 15,
          ),
        ),
      ];
    }
    return [_hint(style, strings.notFoundBody)];
  }

  List<Widget> _captionsPreview(LyricsCaptionsStyle style) {
    final strings = style.strings;
    if (!_captionsRunning) {
      return [_hint(style, strings.captionsOffHint)];
    }
    switch (_captionsSnap.status) {
      case LiveCaptionsStatus.idle:
      case LiveCaptionsStatus.preparing:
        return [_hint(style, strings.preparing)];
      case LiveCaptionsStatus.listening when !_captionsSnap.hasContent:
      case LiveCaptionsStatus.paused when !_captionsSnap.hasContent:
        return [_hint(style, strings.waitingForSpeech)];
      case LiveCaptionsStatus.noStreamUrl:
        return [_hint(style, strings.captionsNoStreamTitle)];
      case LiveCaptionsStatus.unsupported:
        return [_hint(style, strings.captionsUnsupportedTitle)];
      case LiveCaptionsStatus.error:
        return [_hint(style, strings.captionsErrorTitle)];
      case LiveCaptionsStatus.listening:
      case LiveCaptionsStatus.paused:
        final texts =
            _captionsSnap.finalLines.map((e) => e.text).toList(growable: false);
        // Music / silence with no new speech: keep last stable lines; don't
        // invent a partial highlight or bounce the window.
        if (texts.isEmpty) {
          return [_hint(style, strings.waitingForSpeech)];
        }
        if (_captionsSnap.partial.isNotEmpty) {
          final withPartial = [...texts, _captionsSnap.partial];
          return _windowedLines(
            style: style,
            texts: withPartial,
            activeIndex: withPartial.length - 1,
          );
        }
        final focus = _activeIndex < 0 ? texts.length - 1 : _activeIndex;
        return _windowedLines(
          style: style,
          texts: texts,
          activeIndex: focus,
        );
    }
  }

  List<Widget> _windowedLines({
    required LyricsCaptionsStyle style,
    required List<String> texts,
    required int activeIndex,
  }) {
    if (texts.isEmpty) {
      return [_hint(style, style.strings.waitingForSpeech)];
    }
    final focus = activeIndex.clamp(0, texts.length - 1);
    final start = (focus - 1).clamp(0, texts.length - 1);
    final end = (focus + 1).clamp(0, texts.length - 1);
    final widgets = <Widget>[];
    for (var i = start; i <= end; i++) {
      final active = i == focus;
      widgets.add(
        Padding(
          padding: EdgeInsets.only(top: i == start ? 0 : 4),
          child: Text(
            texts[i],
            maxLines: active ? 2 : 1,
            overflow: TextOverflow.ellipsis,
            style: (active
                    ? style.typography.lyricActive
                    : style.typography.lyricInactive)
                .copyWith(
              color: active
                  ? style.colors.accent
                  : style.colors.textSecondary.withValues(alpha: 0.55),
              fontSize: active ? 15 : 13,
            ),
          ),
        ),
      );
    }
    return widgets;
  }

  Widget _hint(LyricsCaptionsStyle style, String text) {
    return Text(
      text,
      maxLines: 2,
      overflow: TextOverflow.ellipsis,
      style: style.typography.bodySmall.copyWith(
        color: style.colors.textSecondary,
      ),
    );
  }
}
