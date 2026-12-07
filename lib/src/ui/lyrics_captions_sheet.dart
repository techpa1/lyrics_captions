import 'dart:async';

import 'package:flutter/material.dart';
import 'package:lyrics_captions/src/config/lyrics_captions_style.dart';
import 'package:lyrics_captions/src/lyrics_captions_host.dart';
import 'package:lyrics_captions/src/lyrics_models.dart';
import 'package:lyrics_captions/src/lyrics_service.dart';
import 'package:lyrics_captions/src/ui/live_captions_panel.dart';
import 'package:lyrics_captions/src/ui/lyrics_captions_playback.dart';

/// Opens the themed lyrics / captions sheet.
Future<void> showLyricsCaptionsSheet(
  BuildContext context, {
  required LyricsCaptionsRequest request,
  LyricsCaptionsStyle? style,
  Stream<LyricsCaptionsPlayback>? playback,
}) {
  final resolved =
      style ?? LyricsCaptionsScope.maybeOf(context) ?? LyricsCaptions.style;
  return showModalBottomSheet<void>(
    context: context,
    isScrollControlled: true,
    useRootNavigator: true,
    backgroundColor: Colors.transparent,
    builder: (ctx) {
      return LyricsCaptionsScope(
        style: resolved,
        child: _LyricsCaptionsSheet(
          request: request,
          playback: playback,
        ),
      );
    },
  );
}

class _LyricsCaptionsSheet extends StatefulWidget {
  const _LyricsCaptionsSheet({
    required this.request,
    this.playback,
  });

  final LyricsCaptionsRequest request;
  final Stream<LyricsCaptionsPlayback>? playback;

  @override
  State<_LyricsCaptionsSheet> createState() => _LyricsCaptionsSheetState();
}

class _LyricsCaptionsSheetState extends State<_LyricsCaptionsSheet> {
  final _service = LyricsService();
  final _scrollController = ScrollController();
  StreamSubscription<LyricsCaptionsPlayback>? _playbackSub;

  late String _song = widget.request.song;
  late String _artist = widget.request.artist;
  late String _album = widget.request.album;
  late int _durationSec = widget.request.durationSec;
  late String _songUrl = widget.request.songUrl;
  late String _deviceName = widget.request.deviceName;
  late bool _liveCaptionsMode = widget.request.useLiveCaptions;
  late bool _matchProgress = widget.request.matchProgress;
  late int _positionSec = widget.request.positionSec;
  bool _isPlaying = true;

  int _captionsGeneration = 0;
  LyricsViewState _state = const LyricsViewState();
  int _activeIndex = -1;
  int _loadGeneration = 0;
  bool _followPlayback = true;
  Timer? _resumeFollowTimer;
  Timer? _syncTimer;
  bool _programmaticScroll = false;
  int _scrollToken = 0;
  int _anchorSecond = 0;
  DateTime? _anchorWall;
  bool _seenNonZeroPosition = false;
  double _lastSyncedPosition = 0;

  @override
  void initState() {
    super.initState();
    _anchorSecond = _positionSec;
    if (_positionSec >= 1) _seenNonZeroPosition = true;
    _playbackSub = widget.playback?.listen(_onPlayback);
    if (_liveCaptionsMode) {
      // Captions panel starts itself.
    } else {
      unawaited(_load());
      _startSyncTimer();
    }
  }

  @override
  void dispose() {
    _resumeFollowTimer?.cancel();
    _syncTimer?.cancel();
    unawaited(_playbackSub?.cancel() ?? Future<void>.value());
    _scrollController.dispose();
    _service.dispose();
    super.dispose();
  }

  void _onPlayback(LyricsCaptionsPlayback next) {
    if (!mounted) return;
    final nextSong = next.song.trim();
    final nextArtist = next.artist.trim();
    final nextUrl = next.songUrl.trim();
    final trackChanged = nextSong.isNotEmpty &&
        (nextSong != _song.trim() ||
            (nextArtist.isNotEmpty && nextArtist != _artist.trim()) ||
            (nextUrl.isNotEmpty && nextUrl != _songUrl.trim()));
    final nextLive = next.useLiveCaptions;

    setState(() {
      if (next.song.trim().isNotEmpty) _song = next.song;
      if (next.artist.trim().isNotEmpty) _artist = next.artist;
      if (next.album.trim().isNotEmpty) _album = next.album;
      if (next.songUrl.trim().isNotEmpty) _songUrl = next.songUrl;
      if (next.deviceName.trim().isNotEmpty) _deviceName = next.deviceName;
      if (next.durationSec > 0) _durationSec = next.durationSec;
      _positionSec = next.positionSec;
      _isPlaying = next.isPlaying;
      _matchProgress = next.matchProgress;
      if (next.positionSec >= 1) _seenNonZeroPosition = true;
      _anchorSecond = next.positionSec;
      _anchorWall = DateTime.now();
    });

    if (nextLive != _liveCaptionsMode) {
      setState(() {
        _liveCaptionsMode = nextLive;
        if (_liveCaptionsMode) {
          _captionsGeneration++;
          _syncTimer?.cancel();
        } else {
          unawaited(_load());
          _startSyncTimer();
        }
      });
      return;
    }

    if (trackChanged) {
      if (_liveCaptionsMode) {
        setState(() => _captionsGeneration++);
      } else {
        unawaited(_load());
        _startSyncTimer();
      }
      return;
    }

    if (!_liveCaptionsMode && _state.lyrics?.hasSynced == true) {
      _syncActiveLine(_effectivePosition(), forceScroll: false);
    }
  }

  void _startSyncTimer() {
    _syncTimer?.cancel();
    _syncTimer = Timer.periodic(const Duration(milliseconds: 200), (_) {
      if (!mounted || _liveCaptionsMode) return;
      if (_state.lyrics?.hasSynced != true) return;
      if (!_isPlaying && _positionSec < 1) return;
      _syncActiveLine(_effectivePosition());
    });
  }

  double _effectivePosition() {
    final base = _positionSec.toDouble();
    if (_positionSec < 1 && !_seenNonZeroPosition) return 0;
    if (!_isPlaying) return base;
    if (_anchorWall == null || _anchorSecond != _positionSec) {
      _anchorSecond = _positionSec;
      _anchorWall = DateTime.now();
      return base;
    }
    final elapsed =
        DateTime.now().difference(_anchorWall!).inMilliseconds / 1000.0;
    return base + elapsed.clamp(0.0, 1.2);
  }

  Future<void> _load() async {
    final gen = ++_loadGeneration;
    setState(() {
      _state = LyricsViewState(
        status: LyricsLoadStatus.loading,
        querySong: _song,
        queryArtist: _artist,
      );
      _activeIndex = -1;
      _seenNonZeroPosition = _positionSec >= 1;
      _lastSyncedPosition = 0;
      _followPlayback = true;
    });
    try {
      final lyrics = await _service.fetch(
        song: _song,
        artist: _artist,
        album: _album,
        durationSec: _durationSec,
      );
      if (!mounted || gen != _loadGeneration) return;
      if (lyrics == null || (!lyrics.hasContent && !lyrics.instrumental)) {
        setState(() {
          _state = _state.copyWith(
            status: LyricsLoadStatus.notFound,
            clearLyrics: true,
          );
        });
        return;
      }
      if (lyrics.instrumental && !lyrics.hasContent) {
        setState(() {
          _state = _state.copyWith(
            status: LyricsLoadStatus.notFound,
            lyrics: lyrics,
          );
        });
        return;
      }
      setState(() {
        _state = _state.copyWith(
          status: LyricsLoadStatus.ready,
          lyrics: lyrics,
          clearError: true,
        );
      });
      if (lyrics.hasSynced) {
        WidgetsBinding.instance.addPostFrameCallback((_) {
          if (!mounted) return;
          _syncActiveLine(_effectivePosition(), forceScroll: true);
        });
      }
    } catch (_) {
      if (!mounted || gen != _loadGeneration) return;
      setState(() {
        _state = _state.copyWith(
          status: LyricsLoadStatus.error,
          errorMessage: LyricsCaptionsScope.of(context).strings.errorBody,
        );
      });
    }
  }

  int _indexForTime(List<LyricLine> lines, double positionSec) {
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

  bool _isInIntro(List<LyricLine> lines, double positionSec) {
    if (lines.isEmpty) return false;
    if (positionSec < 0.5 && !_seenNonZeroPosition) return true;
    return positionSec + 0.05 < lines.first.timeSec;
  }

  void _syncActiveLine(double positionSec, {bool forceScroll = false}) {
    final lines = _state.lyrics?.syncedLines;
    if (lines == null || lines.isEmpty) return;
    final index = _indexForTime(lines, positionSec);
    final jumped = (positionSec - _lastSyncedPosition).abs() >= 1.5;
    _lastSyncedPosition = positionSec;
    if (index == _activeIndex && !forceScroll && !jumped) return;
    setState(() => _activeIndex = index);
    if (!_followPlayback && !forceScroll) return;
    if (index < 0) return;
    _scrollToIndex(index, animated: !jumped && !forceScroll);
  }

  void _scrollToIndex(int index, {required bool animated}) {
    if (!_scrollController.hasClients) return;
    final style = LyricsCaptionsScope.of(context);
    final extent = style.spacing.lyricItemExtent;
    final viewport = _scrollController.position.viewportDimension;
    final maxExtent = _scrollController.position.maxScrollExtent;
    final target =
        (index * extent - viewport * 0.35).clamp(0.0, maxExtent).toDouble();
    final token = ++_scrollToken;
    _programmaticScroll = true;
    if (animated) {
      _scrollController
          .animateTo(
        target,
        duration: const Duration(milliseconds: 280),
        curve: Curves.easeOutCubic,
      )
          .whenComplete(() {
        if (token == _scrollToken) _programmaticScroll = false;
      });
    } else {
      _scrollController.jumpTo(target);
      _programmaticScroll = false;
    }
  }

  void _onUserScroll() {
    if (_programmaticScroll) return;
    setState(() => _followPlayback = false);
    _resumeFollowTimer?.cancel();
    _resumeFollowTimer = Timer(const Duration(seconds: 4), () {
      if (!mounted) return;
      setState(() => _followPlayback = true);
      _syncActiveLine(_effectivePosition(), forceScroll: true);
    });
  }

  void _enableLiveCaptionsFallback() {
    setState(() {
      _liveCaptionsMode = true;
      _captionsGeneration++;
      _syncTimer?.cancel();
    });
  }

  @override
  Widget build(BuildContext context) {
    final style = LyricsCaptionsScope.of(context);
    final strings = style.strings;
    final sheetH =
        MediaQuery.sizeOf(context).height * style.spacing.sheetHeightFactor;
    final lines = _state.lyrics?.syncedLines;
    final position = _effectivePosition();
    final inIntro = !_liveCaptionsMode &&
        _state.lyrics?.hasSynced == true &&
        lines != null &&
        _isInIntro(lines, position);
    final showJumpChip = !_liveCaptionsMode &&
        _state.lyrics?.hasSynced == true &&
        _activeIndex >= 0 &&
        !_followPlayback;
    final title =
        _liveCaptionsMode ? strings.captionsTitle : strings.lyricsTitle;
    final subtitle =
        _liveCaptionsMode ? strings.captionsSubtitle : strings.lyricsSubtitle;

    Widget content = Column(
      children: [
        const SizedBox(height: 10),
        Container(
          width: style.spacing.handleWidth,
          height: style.spacing.handleHeight,
          decoration: BoxDecoration(
            color: style.colors.handle,
            borderRadius: BorderRadius.circular(style.radius.card),
          ),
        ),
        Padding(
          padding: EdgeInsets.fromLTRB(
            style.spacing.horizontalPadding,
            16,
            12,
            8,
          ),
          child: Row(
            children: [
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      title,
                      style: style.typography.title.copyWith(
                        color: style.colors.textPrimary,
                      ),
                    ),
                    Text(
                      subtitle,
                      style: style.typography.subtitle.copyWith(
                        color: style.colors.textSecondary,
                      ),
                    ),
                  ],
                ),
              ),
              IconButton(
                onPressed: () => Navigator.of(context).maybePop(),
                icon: Icon(Icons.close, color: style.colors.iconPrimary),
              ),
            ],
          ),
        ),
        if (!_liveCaptionsMode && inIntro)
          Padding(
            padding: EdgeInsets.fromLTRB(
              style.spacing.horizontalPadding,
              0,
              style.spacing.horizontalPadding,
              8,
            ),
            child: _IntroBanner(style: style),
          ),
        Expanded(
          child: _liveCaptionsMode
              ? LiveCaptionsPanel(
                  key: ValueKey(
                    'captions-$_captionsGeneration-$_songUrl-$_deviceName',
                  ),
                  song: _song,
                  artist: _artist,
                  songUrl: _songUrl,
                  deviceName: _deviceName,
                  positionSec: _positionSec,
                  durationSec: _durationSec,
                  matchProgress: _matchProgress,
                  isPlaying: _isPlaying,
                )
              : _buildBody(style),
        ),
      ],
    );

    final chrome = style.builders.sheetBackgroundBuilder;
    final body = Material(
      color: Colors.transparent,
      borderRadius: BorderRadius.vertical(
        top: Radius.circular(style.radius.sheet),
      ),
      child: SizedBox(
        height: sheetH,
        width: double.infinity,
        child: clipSheet(
          style,
          chrome != null
              ? chrome(context, content)
              : ColoredBox(
                  color: style.colors.sheetBackground,
                  child: content,
                ),
        ),
      ),
    );

    return Align(
      alignment: Alignment.bottomCenter,
      child: Stack(
        children: [
          body,
          if (showJumpChip)
            Positioned(
              left: 0,
              right: 0,
              bottom: 24,
              child: Center(
                child: Material(
                  color: style.colors.accent,
                  borderRadius: BorderRadius.circular(style.radius.card),
                  child: InkWell(
                    borderRadius: BorderRadius.circular(style.radius.card),
                    onTap: () {
                      setState(() => _followPlayback = true);
                      _syncActiveLine(_effectivePosition(), forceScroll: true);
                    },
                    child: Padding(
                      padding: const EdgeInsets.symmetric(
                        horizontal: 14,
                        vertical: 10,
                      ),
                      child: Text(
                        strings.jumpToCurrent,
                        style: style.typography.overline.copyWith(
                          color: style.colors.onAccent,
                        ),
                      ),
                    ),
                  ),
                ),
              ),
            ),
        ],
      ),
    );
  }

  Widget clipSheet(LyricsCaptionsStyle style, Widget child) {
    return ClipRRect(
      borderRadius: BorderRadius.vertical(
        top: Radius.circular(style.radius.sheet),
      ),
      child: child,
    );
  }

  Widget _buildBody(LyricsCaptionsStyle style) {
    final strings = style.strings;
    switch (_state.status) {
      case LyricsLoadStatus.idle:
      case LyricsLoadStatus.loading:
        final custom = style.builders.loadingBuilder;
        if (custom != null) return custom(context, strings.loading);
        return Center(
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              SizedBox(
                width: 28,
                height: 28,
                child: CircularProgressIndicator(
                  strokeWidth: 2.5,
                  color: style.colors.accent,
                ),
              ),
              const SizedBox(height: 16),
              Text(
                strings.loading,
                style: style.typography.overline.copyWith(
                  color: style.colors.textSecondary,
                ),
              ),
            ],
          ),
        );
      case LyricsLoadStatus.error:
        return _MessageState(
          style: style,
          title: strings.errorTitle,
          body: [
            _state.errorMessage ?? strings.errorBody,
            strings.notFoundCaptionsHint,
          ].join('\n\n'),
          actionLabel: strings.retry,
          onAction: () => unawaited(_load()),
          secondaryLabel: strings.tryCaptions,
          onSecondary: _enableLiveCaptionsFallback,
        );
      case LyricsLoadStatus.notFound:
        final instrumental = _state.lyrics?.instrumental == true;
        return _MessageState(
          style: style,
          title: instrumental
              ? strings.instrumentalTitle
              : strings.notFoundTitle,
          body: [
            instrumental ? strings.instrumentalBody : strings.notFoundBody,
            strings.notFoundCaptionsHint,
          ].join('\n\n'),
          actionLabel: strings.tryCaptions,
          onAction: _enableLiveCaptionsFallback,
          secondaryLabel: strings.retry,
          onSecondary: () => unawaited(_load()),
        );
      case LyricsLoadStatus.ready:
        final lyrics = _state.lyrics!;
        if (lyrics.hasSynced) {
          return NotificationListener<ScrollNotification>(
            onNotification: (notification) {
              if (_programmaticScroll) return false;
              if (notification is UserScrollNotification ||
                  (notification is ScrollUpdateNotification &&
                      notification.dragDetails != null)) {
                _onUserScroll();
              }
              return false;
            },
            child: ListView.builder(
              controller: _scrollController,
              itemExtent: style.spacing.lyricItemExtent,
              padding: EdgeInsets.fromLTRB(
                style.spacing.horizontalPadding,
                8,
                style.spacing.horizontalPadding,
                56,
              ),
              itemCount: lyrics.syncedLines.length,
              itemBuilder: (context, index) {
                final line = lyrics.syncedLines[index];
                final active = index == _activeIndex;
                final upcoming = !active &&
                    _activeIndex >= 0 &&
                    index == _activeIndex + 1;
                final base = active
                    ? style.typography.lyricActive
                    : style.typography.lyricInactive;
                return Center(
                  child: AnimatedDefaultTextStyle(
                    duration: const Duration(milliseconds: 180),
                    curve: Curves.easeOut,
                    style: base.copyWith(
                      color: active
                          ? style.colors.accent
                          : style.colors.textSecondary.withValues(
                              alpha: upcoming ? 0.72 : 0.45,
                            ),
                    ),
                    textAlign: TextAlign.center,
                    child: Text(
                      line.text,
                      maxLines: 2,
                      overflow: TextOverflow.ellipsis,
                    ),
                  ),
                );
              },
            ),
          );
        }
        return SingleChildScrollView(
          padding: EdgeInsets.fromLTRB(
            style.spacing.horizontalPadding,
            8,
            style.spacing.horizontalPadding,
            32,
          ),
          child: SelectableText(
            lyrics.plainLyrics!.trim(),
            textAlign: TextAlign.center,
            style: style.typography.plainLyrics.copyWith(
              color: style.colors.textPrimary,
            ),
          ),
        );
    }
  }
}

class _IntroBanner extends StatelessWidget {
  const _IntroBanner({required this.style});

  final LyricsCaptionsStyle style;

  @override
  Widget build(BuildContext context) {
    final strings = style.strings;
    return Container(
      width: double.infinity,
      padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 12),
      decoration: BoxDecoration(
        color: style.colors.surface,
        borderRadius: BorderRadius.circular(style.radius.card),
      ),
      child: Row(
        children: [
          Icon(Icons.graphic_eq_rounded, size: 18, color: style.colors.accent),
          const SizedBox(width: 10),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  strings.introTitle,
                  style: style.typography.overline.copyWith(
                    color: style.colors.textPrimary,
                  ),
                ),
                Text(
                  strings.introBody,
                  style: style.typography.subtitle.copyWith(
                    color: style.colors.textSecondary,
                  ),
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }
}

class _MessageState extends StatelessWidget {
  const _MessageState({
    required this.style,
    required this.title,
    required this.body,
    required this.actionLabel,
    required this.onAction,
    this.secondaryLabel,
    this.onSecondary,
  });

  final LyricsCaptionsStyle style;
  final String title;
  final String body;
  final String actionLabel;
  final VoidCallback onAction;
  final String? secondaryLabel;
  final VoidCallback? onSecondary;

  @override
  Widget build(BuildContext context) {
    return Center(
      child: Padding(
        padding: EdgeInsets.symmetric(
          horizontal: style.spacing.horizontalPadding,
        ),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            Icon(Icons.lyrics_outlined, size: 40, color: style.colors.accent),
            const SizedBox(height: 16),
            Text(
              title,
              textAlign: TextAlign.center,
              style: style.typography.title.copyWith(
                color: style.colors.textPrimary,
              ),
            ),
            const SizedBox(height: 8),
            Text(
              body,
              textAlign: TextAlign.center,
              style: style.typography.bodySmall.copyWith(
                color: style.colors.textSecondary,
              ),
            ),
            const SizedBox(height: 12),
            TextButton(
              onPressed: onAction,
              child: Text(
                actionLabel,
                style: style.typography.button.copyWith(
                  color: style.colors.accent,
                ),
              ),
            ),
            if (secondaryLabel != null && onSecondary != null)
              TextButton(
                onPressed: onSecondary,
                child: Text(
                  secondaryLabel!,
                  style: style.typography.button.copyWith(
                    color: style.colors.textSecondary,
                  ),
                ),
              ),
          ],
        ),
      ),
    );
  }
}
