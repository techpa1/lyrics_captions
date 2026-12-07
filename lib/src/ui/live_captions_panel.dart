import 'dart:async';

import 'package:flutter/material.dart';
import 'package:lyrics_captions/src/config/lyrics_captions_style.dart';
import 'package:lyrics_captions/src/live_captions_service.dart';

/// Live captions view driven by [LyricsCaptionsStyle].
///
/// Finalized lines are timed and highlighted against playback progress when
/// [matchProgress] is true (podcasts). Live radio highlights the newest line.
class LiveCaptionsPanel extends StatefulWidget {
  const LiveCaptionsPanel({
    super.key,
    this.song = '',
    this.artist = '',
    this.songUrl = '',
    this.deviceName = '',
    this.positionSec = 0,
    this.durationSec = 0,
    this.matchProgress = false,
    this.isPlaying = true,
  });

  final String song;
  final String artist;
  final String songUrl;
  final String deviceName;
  final int positionSec;
  final int durationSec;
  final bool matchProgress;
  final bool isPlaying;

  @override
  State<LiveCaptionsPanel> createState() => _LiveCaptionsPanelState();
}

class _LiveCaptionsPanelState extends State<LiveCaptionsPanel> {
  late final LiveCaptionsService _service = LiveCaptionsService(
    song: widget.song,
    artist: widget.artist,
    songUrl: widget.songUrl,
    deviceName: widget.deviceName,
    positionSec: widget.positionSec,
    durationSec: widget.durationSec,
    matchProgress: widget.matchProgress,
  );
  final _scrollController = ScrollController();
  StreamSubscription<LiveCaptionsSnapshot>? _sub;
  LiveCaptionsSnapshot _snapshot = const LiveCaptionsSnapshot(
    status: LiveCaptionsStatus.idle,
    partial: '',
    finalLines: [],
  );
  int _lastSeekRestartSec = 0;
  int _activeIndex = -1;
  int _anchorSecond = 0;
  DateTime? _anchorWall;
  Timer? _syncTimer;
  bool _isPlaying = true;

  @override
  void initState() {
    super.initState();
    _lastSeekRestartSec = widget.positionSec;
    _anchorSecond = widget.positionSec;
    _anchorWall = DateTime.now();
    _isPlaying = widget.isPlaying;
    _sub = _service.snapshots.listen((snap) {
      if (!mounted) return;
      setState(() => _snapshot = snap);
      _syncActiveLine(forceScroll: true);
    });
    _syncTimer = Timer.periodic(const Duration(milliseconds: 220), (_) {
      if (!mounted) return;
      if (!_snapshot.hasContent) return;
      _syncActiveLine();
    });
    unawaited(_service.start());
  }

  @override
  void didUpdateWidget(covariant LiveCaptionsPanel oldWidget) {
    super.didUpdateWidget(oldWidget);
    final trackChanged = oldWidget.songUrl != widget.songUrl ||
        oldWidget.song != widget.song ||
        oldWidget.artist != widget.artist ||
        oldWidget.deviceName != widget.deviceName;
    if (trackChanged) {
      _service
        ..song = widget.song
        ..artist = widget.artist
        ..songUrl = widget.songUrl
        ..deviceName = widget.deviceName
        ..positionSec = widget.positionSec
        ..durationSec = widget.durationSec
        ..matchProgress = widget.matchProgress;
      _lastSeekRestartSec = widget.positionSec;
      _anchorSecond = widget.positionSec;
      _anchorWall = DateTime.now();
      _activeIndex = -1;
      unawaited(_service.retry());
      return;
    }

    _service
      ..durationSec = widget.durationSec
      ..matchProgress = widget.matchProgress;
    _isPlaying = widget.isPlaying;

    if (widget.positionSec != oldWidget.positionSec) {
      _anchorSecond = widget.positionSec;
      _anchorWall = DateTime.now();
    }

    if (widget.matchProgress) {
      final jump = (widget.positionSec - _lastSeekRestartSec).abs();
      if (jump >= 8) {
        _service.positionSec = widget.positionSec;
        _lastSeekRestartSec = widget.positionSec;
        unawaited(_service.retry());
      } else {
        _service.positionSec = widget.positionSec;
      }
    }

    _syncActiveLine();
  }

  @override
  void dispose() {
    _syncTimer?.cancel();
    unawaited(_sub?.cancel() ?? Future<void>.value());
    _service.dispose();
    _scrollController.dispose();
    super.dispose();
  }

  double _effectivePosition() {
    final base = widget.positionSec.toDouble();
    if (!widget.matchProgress) return base;
    if (!_isPlaying) return base;
    final wall = _anchorWall;
    if (wall == null) return base;
    final elapsed =
        DateTime.now().difference(wall).inMilliseconds / 1000.0;
    if (_anchorSecond != widget.positionSec) {
      _anchorSecond = widget.positionSec;
      _anchorWall = DateTime.now();
      return base;
    }
    return base + elapsed.clamp(0.0, 1.25);
  }

  void _syncActiveLine({bool forceScroll = false}) {
    final lines = _snapshot.finalLines;
    final index = activeCaptionIndex(
      lines,
      _effectivePosition(),
      matchProgress: widget.matchProgress,
      hasPartial: _snapshot.partial.isNotEmpty,
    );
    // While a partial is rolling, treat it as the live focus: keep scroll at end.
    final focusPartial = _snapshot.partial.isNotEmpty;
    if (index == _activeIndex && !forceScroll && !focusPartial) return;
    setState(() => _activeIndex = index);
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted) return;
      if (focusPartial || !widget.matchProgress) {
        _scrollToEnd();
      } else if (index >= 0) {
        _scrollToIndex(index);
      }
    });
  }

  void _scrollToEnd() {
    if (!_scrollController.hasClients) return;
    _scrollController.animateTo(
      _scrollController.position.maxScrollExtent,
      duration: const Duration(milliseconds: 220),
      curve: Curves.easeOut,
    );
  }

  void _scrollToIndex(int index) {
    if (!_scrollController.hasClients) return;
    const itemExtent = 52.0;
    final viewport = _scrollController.position.viewportDimension;
    final maxExtent = _scrollController.position.maxScrollExtent;
    final target =
        (index * itemExtent - viewport * 0.35).clamp(0.0, maxExtent).toDouble();
    _scrollController.animateTo(
      target,
      duration: const Duration(milliseconds: 260),
      curve: Curves.easeOutCubic,
    );
  }

  Widget _spinner(LyricsCaptionsStyle style, String label) {
    final custom = style.builders.loadingBuilder;
    if (custom != null) return custom(context, label);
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
          const SizedBox(height: 12),
          Text(
            label,
            textAlign: TextAlign.center,
            style: style.typography.bodySmall.copyWith(
              color: style.colors.textSecondary,
            ),
          ),
        ],
      ),
    );
  }

  Widget _message({
    required LyricsCaptionsStyle style,
    required String title,
    required String body,
    required String actionLabel,
    required VoidCallback onAction,
  }) {
    return Center(
      child: Padding(
        padding: EdgeInsets.symmetric(
          horizontal: style.spacing.horizontalPadding,
        ),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            Icon(
              Icons.closed_caption_outlined,
              size: 40,
              color: style.colors.accent,
            ),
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
          ],
        ),
      ),
    );
  }

  Widget _lineText({
    required LyricsCaptionsStyle style,
    required String text,
    required bool active,
    required bool upcoming,
    bool partial = false,
  }) {
    final base = partial
        ? style.typography.captionPartial
        : (active
            ? style.typography.lyricActive
            : style.typography.captionLine);
    return Padding(
      padding: const EdgeInsets.only(bottom: 12),
      child: AnimatedDefaultTextStyle(
        duration: const Duration(milliseconds: 180),
        curve: Curves.easeOut,
        style: base.copyWith(
          color: active || partial
              ? style.colors.accent
              : style.colors.textSecondary.withValues(
                  alpha: upcoming ? 0.72 : 0.42,
                ),
        ),
        textAlign: TextAlign.center,
        child: Text(text, textAlign: TextAlign.center),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final style = LyricsCaptionsScope.of(context);
    final strings = style.strings;
    switch (_snapshot.status) {
      case LiveCaptionsStatus.idle:
      case LiveCaptionsStatus.preparing:
        return _spinner(style, strings.preparing);
      case LiveCaptionsStatus.listening when !_snapshot.hasContent:
      case LiveCaptionsStatus.paused when !_snapshot.hasContent:
        return _spinner(style, strings.waitingForSpeech);
      case LiveCaptionsStatus.noStreamUrl:
        return _message(
          style: style,
          title: strings.captionsNoStreamTitle,
          body: strings.captionsNoStreamBody,
          actionLabel: strings.retry,
          onAction: () => unawaited(_service.retry()),
        );
      case LiveCaptionsStatus.unsupported:
        return _message(
          style: style,
          title: strings.captionsUnsupportedTitle,
          body: strings.captionsUnsupportedBody,
          actionLabel: strings.retry,
          onAction: () => unawaited(_service.retry()),
        );
      case LiveCaptionsStatus.error:
        return _message(
          style: style,
          title: strings.captionsErrorTitle,
          body: strings.captionsErrorBody,
          actionLabel: strings.retry,
          onAction: () => unawaited(_service.retry()),
        );
      case LiveCaptionsStatus.listening:
      case LiveCaptionsStatus.paused:
        final lines = _snapshot.finalLines;
        final partialActive = _snapshot.partial.isNotEmpty;
        return ListView.builder(
          controller: _scrollController,
          padding: EdgeInsets.fromLTRB(
            style.spacing.horizontalPadding,
            8,
            style.spacing.horizontalPadding,
            32,
          ),
          itemCount: lines.length + (partialActive ? 1 : 0),
          itemBuilder: (context, index) {
            if (partialActive && index == lines.length) {
              return _lineText(
                style: style,
                text: _snapshot.partial,
                active: true,
                upcoming: false,
                partial: true,
              );
            }
            final active = !partialActive && index == _activeIndex;
            final upcoming = !active &&
                !partialActive &&
                _activeIndex >= 0 &&
                index == _activeIndex + 1;
            return _lineText(
              style: style,
              text: lines[index].text,
              active: active,
              upcoming: upcoming,
            );
          },
        );
    }
  }
}
