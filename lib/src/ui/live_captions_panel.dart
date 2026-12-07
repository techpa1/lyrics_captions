import 'dart:async';

import 'package:flutter/material.dart';
import 'package:lyrics_captions/src/config/lyrics_captions_style.dart';
import 'package:lyrics_captions/src/live_captions_service.dart';

/// Live captions view driven by [LyricsCaptionsStyle].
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
  });

  final String song;
  final String artist;
  final String songUrl;
  final String deviceName;
  final int positionSec;
  final int durationSec;
  final bool matchProgress;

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

  @override
  void initState() {
    super.initState();
    _lastSeekRestartSec = widget.positionSec;
    _sub = _service.snapshots.listen((snap) {
      if (!mounted) return;
      setState(() => _snapshot = snap);
      WidgetsBinding.instance.addPostFrameCallback((_) => _scrollToEnd());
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
      unawaited(_service.retry());
      return;
    }

    _service
      ..durationSec = widget.durationSec
      ..matchProgress = widget.matchProgress;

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
  }

  @override
  void dispose() {
    unawaited(_sub?.cancel() ?? Future<void>.value());
    _service.dispose();
    _scrollController.dispose();
    super.dispose();
  }

  void _scrollToEnd() {
    if (!_scrollController.hasClients) return;
    _scrollController.animateTo(
      _scrollController.position.maxScrollExtent,
      duration: const Duration(milliseconds: 220),
      curve: Curves.easeOut,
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
        return ListView(
          controller: _scrollController,
          padding: EdgeInsets.fromLTRB(
            style.spacing.horizontalPadding,
            8,
            style.spacing.horizontalPadding,
            32,
          ),
          children: [
            for (final line in _snapshot.finalLines)
              Padding(
                padding: const EdgeInsets.only(bottom: 12),
                child: Text(
                  line,
                  textAlign: TextAlign.center,
                  style: style.typography.captionLine.copyWith(
                    color: style.colors.textPrimary.withValues(alpha: 0.85),
                  ),
                ),
              ),
            if (_snapshot.partial.isNotEmpty)
              Padding(
                padding: const EdgeInsets.only(bottom: 12),
                child: Text(
                  _snapshot.partial,
                  textAlign: TextAlign.center,
                  style: style.typography.captionPartial.copyWith(
                    color: style.colors.accent,
                  ),
                ),
              ),
          ],
        );
    }
  }
}
