import 'dart:async';
import 'dart:math' as math;
import 'dart:ui' as ui;

import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:flutter/scheduler.dart';
import 'package:wakelock_plus/wakelock_plus.dart';

import '../../../../core/settings/app_settings_controller.dart';
import '../../../../core/utils/rtl_helper.dart';
import '../../../../core/widgets/album_art_view.dart';
import '../../../../core/widgets/glass_app_bar.dart';
import '../../../now_playing/data/models/parsed_lyrics.dart';
import '../../../now_playing/data/models/track_info.dart';
import '../../../now_playing/presentation/controllers/now_playing_controller.dart';
import '../../data/services/lyrics_overlay_bridge.dart';
import '../widgets/lyrics_screenshot_sheet.dart';

// Shared depth-of-field filters. Allocating one per line per build is pure
// garbage on a mid-range device; every blurred line reuses these two.
final ui.ImageFilter _inactiveBlurNear = ui.ImageFilter.blur(
  sigmaX: 1.8,
  sigmaY: 1.8,
);
final ui.ImageFilter _inactiveBlurFar = ui.ImageFilter.blur(
  sigmaX: 3.2,
  sigmaY: 3.2,
);

class LiveLyricsScreen extends StatefulWidget {
  final NowPlayingController controller;
  final AppSettingsController settings;
  final bool isActive;
  final LyricsOverlayBridge overlayBridge;

  const LiveLyricsScreen({
    super.key,
    required this.controller,
    required this.settings,
    required this.isActive,
    required this.overlayBridge,
  });

  @override
  State<LiveLyricsScreen> createState() => _LiveLyricsScreenState();
}

class _LiveLyricsScreenState extends State<LiveLyricsScreen>
    with SingleTickerProviderStateMixin, WidgetsBindingObserver {
  late final Ticker _ticker;
  final ScrollController _scrollController = ScrollController();

  Duration? _draggingPosition;
  int _activeLineIndex = -1;

  // Bumped whenever the sung line actually moves; the background turns each bump
  // into one soft swell.
  int _pulseToken = 0;
  String? _lastLiveTrackKey;
  List<GlobalKey> _lineKeys = [];
  int _lastLineCount = 0;
  ParsedLyrics? _lastParsedForKeys;

  // Heights recorded by built rows so a far-away seek through the lazy lyric
  // list can estimate an offset before the target row exists.
  final Map<int, double> _lineHeights = {};

  // Publish on every vsync (~60fps) so karaoke sweeps and per-letter swells
  // track the display instead of stepping at 30fps. Only the active word
  // rebuilds per tick (see _AnimatedWord); the rest of the screen stays still.
  static const int _minPublishDeltaMs = 16;
  int _lastPublishedMs = -999999999;
  int _lastTickWallMs = -999999999;
  bool _forceNextTick = false;

  // Playback position is published through a notifier so that per-frame
  // motion (the seek bar) repaints only the widgets that draw it, instead of
  // rebuilding the whole screen 60 times a second. `_lyricLive` carries the
  // same timeline shifted by the global lyrics offset for lyric rendering.
  final ValueNotifier<Duration> _live = ValueNotifier(Duration.zero);
  final ValueNotifier<Duration> _lyricLive = ValueNotifier(Duration.zero);
  int _lastPublishedOffsetMs = 0;

  // The lyric list is expensive to construct (image filters, gesture areas,
  // per-word animation widgets). Cache the built subtree so tab switches and
  // unrelated screen rebuilds reuse it instead of rebuilding every line.
  Object? _lyricsBodyCacheKey;
  Widget? _lyricsBodyCache;

  // The ticker only runs while this tab is the visible one and the app is
  // in the foreground; the PageView keeps this screen alive, so without
  // gating it we'd keep rebuilding lyrics nobody is looking at.
  bool _appVisible = true;

  bool _wakelockEnabled = false;
  void _openScreenshotSheet() {
    final track = widget.controller.currentTrack;
    final parsed = widget.controller.lyricsResult?.parsed;
    if (track == null || parsed == null || parsed.lines.isEmpty) return;

    showModalBottomSheet(
      context: context,
      isScrollControlled: true,
      useSafeArea: true,
      showDragHandle: true,
      builder: (_) => LyricsScreenshotSheet(
        track: track,
        parsedLyrics: parsed,
        initialActiveIndex: _activeLineIndex,
        mediaService: widget.controller.mediaService,
      ),
    );
  }

  Future<void> _handleToggleOverlay() async {
    final wasActive = widget.overlayBridge.isOverlayActive;
    if (!wasActive && !widget.controller.hasOverlayPermission) {
      if (!mounted) return;
      final messenger = ScaffoldMessenger.of(context);
      messenger.hideCurrentSnackBar();
      messenger.showSnackBar(
        SnackBar(
          behavior: SnackBarBehavior.floating,
          content: const Text(
            'Enable "Display over other apps" permission to use Floating Lyrics.',
          ),
          action: SnackBarAction(
            label: 'Enable',
            onPressed: () {
              unawaited(widget.controller.requestOverlayPermission());
            },
          ),
        ),
      );
      return;
    }

    final isNowActive = await widget.overlayBridge.toggleOverlay();

    if (!wasActive && !isNowActive && mounted) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(
          behavior: SnackBarBehavior.floating,
          content: Text(
            'Grant "Display over other apps" permission to use Floating Lyrics.',
          ),
        ),
      );
    }
  }

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    widget.settings.addListener(_syncWakelock);
    widget.controller.addListener(_onControllerChanged);
    _ticker = createTicker(_onTick);
    _onControllerChanged();
    _syncWakelock();
    final initialTrack = widget.controller.currentTrack;
    if (initialTrack != null) {
      _publishPosition(initialTrack.estimatedLivePosition, force: true);
    }
    _syncTicker();
    _scrollToActiveLine(_activeLineIndex);
  }

  @override
  void dispose() {
    widget.settings.removeListener(_syncWakelock);
    WidgetsBinding.instance.removeObserver(this);
    WakelockPlus.disable();
    widget.controller.removeListener(_onControllerChanged);
    _ticker.dispose();
    _live.dispose();
    _lyricLive.dispose();
    _scrollController.dispose();
    super.dispose();
  }

  @override
  void didUpdateWidget(covariant LiveLyricsScreen oldWidget) {
    super.didUpdateWidget(oldWidget);
    // Re-evaluate when this tab becomes active/inactive (PageView, etc.)
    if (oldWidget.isActive != widget.isActive) {
      _syncWakelock();
      _syncTicker();
    }
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    super.didChangeAppLifecycleState(state);
    if (state == AppLifecycleState.resumed) {
      // Force a re-sync on return so we don't stay in a disabled state.
      _wakelockEnabled = false;
      _syncWakelock();
      _appVisible = true;
      _syncTicker();
      // Rebuild so the blob background picks the running clock back up.
      if (mounted) setState(() {});
    } else {
      // paused / inactive / detached: don't hold the screen on, and stop
      // painting lyrics nobody can see.
      _wakelockEnabled = false;
      WakelockPlus.disable();
      _appVisible = false;
      _syncTicker();
      if (mounted) setState(() {});
    }
  }

  Future<void> _syncWakelock() async {
    final shouldEnable = widget.settings.keepScreenAwake && widget.isActive;

    if (shouldEnable == _wakelockEnabled) return;
    _wakelockEnabled = shouldEnable;
    await WakelockPlus.toggle(enable: shouldEnable);
  }

  void _onControllerChanged() {
    final track = widget.controller.currentTrack;
    if (track == null) {
      _lastLiveTrackKey = null;
      _activeLineIndex = -1;
      return;
    }

    final trackKey = track.identityKey;

    // A new (or externally seeked/paused) track must move the fill right away,
    // whether or not the ticker is currently allowed to run.
    if (_lastLiveTrackKey != trackKey || !track.isPlaying) {
      _lastLiveTrackKey = trackKey;
      _publishPosition(
        _draggingPosition ?? track.estimatedLivePosition,
        force: true,
      );
    }

    unawaited(widget.controller.autoFetchLyricsIfNeeded(widget.settings));
  }

  void _onTick(Duration elapsed) {
    // Wall-clock gate: everything below only needs to run once per vsync,
    // so a high-refresh display doesn't double the lyric rebuild rate.
    final nowMs = elapsed.inMilliseconds;
    if (!_forceNextTick && nowMs - _lastTickWallMs < _minPublishDeltaMs) {
      return;
    }
    _forceNextTick = false;
    _lastTickWallMs = nowMs;

    final track = widget.controller.currentTrack;
    if (track == null || !mounted) return;

    // While the user scrubs, the dragged position wins over the extrapolated
    // one, so the lyrics preview the seek.
    final newPos = _draggingPosition ?? track.estimatedLivePosition;
    final lyricPos = widget.settings.lyricsPositionFromPlayback(newPos);
    final parsed = widget.controller.lyricsResult?.parsed;

    int newActiveIndex = -1;
    if (parsed != null && parsed.syncType != LyricsSyncType.plain) {
      for (var i = 0; i < parsed.lines.length; i++) {
        if (lyricPos >= parsed.lines[i].startTime) {
          newActiveIndex = i;
        } else {
          break;
        }
      }
    }

    // Steady state: publish the position on the notifier only. The active
    // word and the seek bar listen to it; the rest of the screen (every
    // other lyric line, the track island chrome) is left untouched.
    _publishPosition(newPos);

    if (newActiveIndex != _activeLineIndex) {
      setState(() {
        _activeLineIndex = newActiveIndex;
        _pulseToken++;
      });
      if (_draggingPosition == null && newActiveIndex >= 0) {
        _scrollToActiveLine(newActiveIndex);
      }
    }
  }

  // Every lyric frame is a pure function of the playback position, so the
  // notifier publishes at most once per vsync. While the track is paused
  // or absent, nothing changes and nothing is published at all.
  void _publishPosition(Duration position, {bool force = false}) {
    final offsetMs = widget.settings.lyricsOffsetMs;
    final lyricPosition = position - Duration(milliseconds: offsetMs);
    final ms = lyricPosition.inMilliseconds;
    if (!force &&
        offsetMs == _lastPublishedOffsetMs &&
        (ms - _lastPublishedMs).abs() < _minPublishDeltaMs) {
      return;
    }
    _lastPublishedOffsetMs = offsetMs;
    _lastPublishedMs = ms;
    _live.value = position;
    _lyricLive.value = lyricPosition;
  }

  /// Republish position after the ticker was paused (hidden tab / background)
  /// so the display never shows a stale line or fill.
  void _resyncPosition() {
    if (!mounted) return;
    final track = widget.controller.currentTrack;
    if (track == null) return;
    _forceNextTick = true;
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted) _onTick(Duration.zero);
    });
  }

  /// The ticker runs only while this page is the visible one and the app is
  /// in the foreground.
  void _syncTicker() {
    final shouldRun = widget.isActive && _appVisible;
    if (shouldRun && !_ticker.isActive) {
      _ticker.start();
      _resyncPosition();
    } else if (!shouldRun && _ticker.isActive) {
      _ticker.stop();
    }
  }

  void _scrollToActiveLine(int index, {int attempt = 0}) {
    if (index < 0 || index >= _lineKeys.length) return;
    // Do not force focus/scroll if the user is currently browsing another tab (e.g. Library or Settings)
    if (!mounted || !widget.isActive) return;

    final ctx = _lineKeys[index].currentContext;
    if (ctx != null) {
      Scrollable.ensureVisible(
        ctx,
        alignment: 0.34,
        duration: const Duration(milliseconds: 550),
        curve: Curves.easeOutCubic,
      );
      return;
    }

    // The lyric list is lazy, so a line far from the viewport has no context
    // yet. Move near an estimated offset, then correct once it is built.
    if (attempt >= 6 || !_scrollController.hasClients) return;
    final parsed = widget.controller.lyricsResult?.parsed;
    if (parsed == null || index >= parsed.lines.length) return;

    // Find the range the lazy list currently has mounted; anchoring the
    // estimate to the nearest mounted edge keeps it accurate for wrapped or
    // variable-height lines in the middle of a long song.
    int? minBuilt;
    int? maxBuilt;
    for (var i = 0; i < _lineKeys.length; i++) {
      if (_lineKeys[i].currentContext != null) {
        minBuilt ??= i;
        maxBuilt = i;
      }
    }

    final position = _scrollController.position;
    final averageHeight = _lineHeights.isEmpty
        ? (widget.settings.lyricsFontSize * 1.35 + 28.0)
        : _lineHeights.values.reduce((a, b) => a + b) / _lineHeights.length;

    double target;
    if (maxBuilt != null && index > maxBuilt) {
      target =
          position.pixels +
          (index - maxBuilt) * averageHeight +
          position.viewportDimension * 0.1;
    } else if (minBuilt != null && index < minBuilt) {
      target =
          position.pixels -
          (minBuilt - index) * averageHeight -
          position.viewportDimension * 0.1;
    } else {
      final media = MediaQuery.of(context);
      final topPadding = media.padding.top + media.size.height * 0.14;
      target =
          topPadding +
          averageHeight * index -
          position.viewportDimension * 0.34;
    }
    target = target.clamp(position.minScrollExtent, position.maxScrollExtent);

    if ((target - position.pixels).abs() < 0.5) {
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (mounted && widget.isActive && _activeLineIndex == index) {
          _scrollToActiveLine(index, attempt: attempt + 1);
        }
      });
      return;
    }

    _scrollController
        .animateTo(
          target,
          duration: Duration(milliseconds: attempt == 0 ? 360 : 200),
          curve: Curves.easeOutCubic,
        )
        .whenComplete(() {
          if (!mounted || !widget.isActive || _activeLineIndex != index) {
            return;
          }
          WidgetsBinding.instance.addPostFrameCallback((_) {
            if (mounted && widget.isActive && _activeLineIndex == index) {
              _scrollToActiveLine(index, attempt: attempt + 1);
            }
          });
        });
  }

  void _recordLineHeight(int index, double height) {
    if (height > 0) _lineHeights[index] = height;
  }

  void _seekToPosition(Duration lyricTarget, int lineIndex) {
    final playbackTarget = widget.settings.playbackPositionForLyrics(
      lyricTarget,
    );
    widget.controller.seekTo(playbackTarget);
    _publishPosition(playbackTarget, force: true);
    if (_activeLineIndex != lineIndex) {
      setState(() {
        _activeLineIndex = lineIndex;
        _pulseToken++;
      });
    }
    _scrollToActiveLine(lineIndex);
  }

  void _seekFromProgressBar(Duration target) {
    final lyricTarget = widget.settings.lyricsPositionFromPlayback(target);
    final parsed = widget.controller.lyricsResult?.parsed;
    int targetLineIndex = -1;
    if (parsed != null && parsed.syncType != LyricsSyncType.plain) {
      for (var i = 0; i < parsed.lines.length; i++) {
        if (lyricTarget >= parsed.lines[i].startTime) {
          targetLineIndex = i;
        } else {
          break;
        }
      }
    }

    widget.controller.seekTo(target);
    _publishPosition(target, force: true);
    setState(() {
      _draggingPosition = null;
      if (_activeLineIndex != targetLineIndex) {
        _activeLineIndex = targetLineIndex;
        _pulseToken++;
      }
    });

    if (targetLineIndex >= 0) {
      _scrollToActiveLine(targetLineIndex);
    }
  }

  void _ensureLineKeys(ParsedLyrics parsed) {
    final count = parsed.lines.length;
    if (_lastLineCount != count || !identical(_lastParsedForKeys, parsed)) {
      _lastLineCount = count;
      _lastParsedForKeys = parsed;
      _lineKeys = List.generate(count, (_) => GlobalKey());
      _lineHeights.clear();
    }
  }

  @override
  Widget build(BuildContext context) {
    return ListenableBuilder(
      listenable: Listenable.merge([
        widget.settings,
        widget.overlayBridge,
        widget.controller,
      ]),
      builder: (context, _) {
        final scheme = Theme.of(context).colorScheme;
        final textTheme = Theme.of(context).textTheme;
        final track = widget.controller.currentTrack;
        final lyricsResult = widget.controller.lyricsResult;

        if (track == null) {
          return Scaffold(
            extendBodyBehindAppBar: true,
            appBar: const GlassAppBar(title: Text('Live Lyrics')),
            body: Center(
              child: Column(
                mainAxisSize: MainAxisSize.min,
                children: [
                  Icon(Icons.lyrics_outlined, size: 64, color: scheme.outline),
                  const SizedBox(height: 16),
                  Text('No Active Track', style: textTheme.titleLarge),
                  const SizedBox(height: 8),
                  Text(
                    'Play a song in your music player to see live synced lyrics.',
                    style: textTheme.bodyMedium?.copyWith(
                      color: scheme.onSurfaceVariant,
                    ),
                    textAlign: TextAlign.center,
                  ),
                ],
              ),
            ),
          );
        }

        final parsed = lyricsResult?.parsed;
        if (parsed != null) {
          _ensureLineKeys(parsed);
        }

        return Scaffold(
          extendBodyBehindAppBar: true,
          body: Stack(
            fit: StackFit.expand,
            children: [
              // 1. Animated Moving Color Blobs Extracted from Song Cover Art
              _AnimatedCoverBlobsBackground(
                artBytes: track.artBytes,
                isPlaying: track.isPlaying,
                pulseToken: _pulseToken,
                animating: widget.isActive && _appVisible,
              ),

              // 2. Full-Screen Lyrics Viewport
              Positioned.fill(child: _lyricsBodyFor(context, parsed)),

              // 3. Combined Bottom Floating Island (Header + Controls + Progress)
              SafeArea(
                child: Align(
                  alignment: Alignment.bottomCenter,
                  child: Padding(
                    padding: const EdgeInsets.fromLTRB(16, 0, 16, 16),
                    child: _FloatingTrackIsland(
                      track: track,
                      controller: widget.controller,
                      live: _live,
                      syncType: parsed?.syncType,
                      isOverlayActive: widget.overlayBridge.isOverlayActive,
                      onToggleOverlay: _handleToggleOverlay,
                      onShareCard: parsed != null && parsed.lines.isNotEmpty
                          ? _openScreenshotSheet
                          : null,
                      onScrubUpdate: (pos) {
                        // Plain field write: the slider draws its own drag
                        // state and the notifier drives the lyrics, so a
                        // pointer move must not rebuild the whole screen.
                        _draggingPosition = pos;
                        _publishPosition(pos, force: true);
                      },
                      onSeekSelected: _seekFromProgressBar,
                    ),
                  ),
                ),
              ),
            ],
          ),
        );
      },
    );
  }

  Widget _lyricsBodyFor(BuildContext context, ParsedLyrics? parsed) {
    final theme = Theme.of(context);
    final media = MediaQuery.of(context);
    final cacheKey = Object.hash(
      parsed,
      widget.controller.isFetchingLyrics,
      widget.controller.lyricsError,
      widget.settings.centerLyrics,
      widget.settings.blurInactiveLyrics,
      widget.settings.lyricsFontSize,
      widget.settings.animateLetters,
      _activeLineIndex,
      theme,
      media.padding.top,
      media.size,
    );
    if (_lyricsBodyCache != null && _lyricsBodyCacheKey == cacheKey) {
      return _lyricsBodyCache!;
    }
    final body = _buildLyricsBody(context, parsed);
    _lyricsBodyCacheKey = cacheKey;
    _lyricsBodyCache = body;
    return body;
  }

  Widget _buildLyricsBody(BuildContext context, ParsedLyrics? parsed) {
    final scheme = Theme.of(context).colorScheme;
    final textTheme = Theme.of(context).textTheme;
    final topInset = MediaQuery.of(context).padding.top;

    if (widget.controller.isFetchingLyrics) {
      return const Center(child: CircularProgressIndicator());
    }

    if (parsed == null || parsed.lines.isEmpty) {
      return Center(
        child: Padding(
          padding: const EdgeInsets.only(left: 32, right: 32, bottom: 140),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              Icon(Icons.music_note_rounded, size: 48, color: scheme.outline),
              const SizedBox(height: 12),
              Text(
                widget.controller.lyricsError ?? 'No lyrics loaded yet.',
                textAlign: TextAlign.center,
                style: textTheme.titleMedium,
              ),
              const SizedBox(height: 16),
              FilledButton.tonalIcon(
                onPressed: () => widget.controller.fetchLyrics(widget.settings),
                icon: const Icon(Icons.lyrics_rounded),
                label: const Text('Fetch Lyrics'),
              ),
            ],
          ),
        ),
      );
    }

    // Plain Unsynced Mode
    if (parsed.syncType == LyricsSyncType.plain) {
      return ListView.builder(
        controller: _scrollController,
        padding: EdgeInsets.fromLTRB(28, topInset + 24, 28, 220),
        itemCount: parsed.lines.length,
        itemBuilder: (context, index) {
          final lineText = parsed.lines[index].text;
          final isRtl = RtlHelper.isRtl(lineText);
          return Padding(
            padding: const EdgeInsets.symmetric(vertical: 8),
            child: Text(
              lineText,
              textDirection: isRtl ? TextDirection.rtl : TextDirection.ltr,
              textAlign: widget.settings.centerLyrics
                  ? TextAlign.center
                  : isRtl
                  ? TextAlign.right
                  : TextAlign.left,
              style: textTheme.titleLarge?.copyWith(
                fontFamily: isRtl ? 'Vazirmatn' : null,
                color: scheme.onSurface.withValues(alpha: 0.88),
                fontSize: widget.settings.lyricsFontSize,
                height: 1.45,
                fontWeight: FontWeight.w600,
              ),
            ),
          );
        },
      );
    }

    // Synced Mode (Word-by-Word & Line-by-Line). Built lazily so opening the
    // tab (and switching to it) only builds the handful of visible lines
    // instead of every line in the song, each with its own blur layer.
    final blurEnabled = widget.settings.blurInactiveLyrics;
    final isCentered = widget.settings.centerLyrics;
    final fontSize = widget.settings.lyricsFontSize;
    final animateLetters = widget.settings.animateLetters;

    return ListView.builder(
      controller: _scrollController,
      physics: const BouncingScrollPhysics(),
      padding: EdgeInsets.fromLTRB(
        24,
        topInset + MediaQuery.of(context).size.height * 0.14,
        24,
        240,
      ),
      itemCount: parsed.lines.length,
      itemBuilder: (context, index) {
        final line = parsed.lines[index];
        final isActive = index == _activeLineIndex;
        final isPast = index < _activeLineIndex;
        final distance = (_activeLineIndex - index).abs();
        final isRtl = RtlHelper.isRtl(line.text);
        final blurSigma = (!blurEnabled || isActive)
            ? 0.0
            : (distance == 1 ? 1.8 : 3.2);

        return _SyncedLyricLine(
          key: _lineKeys[index],
          line: line,
          isActive: isActive,
          isPast: isPast,
          distance: distance,
          isRtl: isRtl,
          isCentered: isCentered,
          blurSigma: blurSigma,
          fontSize: fontSize,
          animateLetters: animateLetters,
          live: _lyricLive,
          onTap: () => _seekToPosition(line.startTime, index),
          onWordTap: (wordStart) => _seekToPosition(wordStart, index),
          onHeight: (height) => _recordLineHeight(index, height),
        );
      },
    );
  }
}

class _SyncedLyricLine extends StatelessWidget {
  final LyricLine line;
  final bool isActive;
  final bool isPast;
  final int distance;
  final bool isRtl;
  final bool isCentered;
  final double blurSigma;
  final double fontSize;
  final bool animateLetters;
  final ValueListenable<Duration> live;
  final VoidCallback onTap;
  final ValueChanged<Duration> onWordTap;
  final ValueChanged<double> onHeight;

  const _SyncedLyricLine({
    super.key,
    required this.line,
    required this.isActive,
    required this.isPast,
    required this.distance,
    required this.isRtl,
    required this.isCentered,
    required this.blurSigma,
    required this.fontSize,
    required this.animateLetters,
    required this.live,
    required this.onTap,
    required this.onWordTap,
    required this.onHeight,
  });

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final textTheme = Theme.of(context).textTheme;

    // Report the laid-out height once the frame settles so far-away seeks
    // have a good average to estimate with. No rebuild is triggered.
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!context.mounted) return;
      final height = context.size?.height;
      if (height != null && height > 0) onHeight(height);
    });

    // Centering overrides the RTL/LTR side-anchoring in all three spots.
    final Alignment lineAlignment = isCentered
        ? Alignment.center
        : (isRtl ? Alignment.centerRight : Alignment.centerLeft);
    final TextAlign lineTextAlign = isCentered
        ? TextAlign.center
        : (isRtl ? TextAlign.right : TextAlign.left);

    Widget lineContent;
    if (isActive && (line.isInstrumental || line.text.trim().isEmpty)) {
      // Instrumental/empty line: three dots light up one by one across the
      // wait. Finishing all three means the next line is due.
      lineContent = _InstrumentDots(
        gap: line.endTime - line.startTime,
        live: live,
        lineStart: line.startTime,
        fontSize: fontSize,
      );
    } else if (line.hasWords && isActive) {
      lineContent = _WordByWordActiveLine(
        line: line,
        live: live,
        isRtl: isRtl,
        fontSize: fontSize,
        onWordTap: onWordTap,
        isCenter: isCentered,
        perLetterAnimation: animateLetters,
      );
    } else {
      lineContent = Text(
        line.text.isEmpty ? '•••' : line.text,
        textDirection: isRtl ? TextDirection.rtl : TextDirection.ltr,
        textAlign: lineTextAlign,
        style: textTheme.headlineSmall?.copyWith(
          fontFamily: isRtl ? 'Vazirmatn' : null,
          fontWeight: isActive ? FontWeight.w800 : FontWeight.w600,
          color: isActive ? scheme.primary : scheme.onSurface,
          height: 1.35,
          fontSize: fontSize,
          shadows: isActive
              ? [
                  Shadow(
                    color: scheme.primary.withValues(alpha: 0.35),
                    blurRadius: 18,
                  ),
                ]
              : null,
        ),
      );
    }

    if (blurSigma > 0) {
      lineContent = ImageFiltered(
        imageFilter: blurSigma <= 2.0 ? _inactiveBlurNear : _inactiveBlurFar,
        child: lineContent,
      );
    }

    // ListView.builder already gives each row its own repaint boundary, so
    // the cached row is re-composited during fades/scales without repainting
    // the rest of the viewport.
    return GestureDetector(
      behavior: HitTestBehavior.opaque,
      onTap: onTap,
      child: Container(
        width: double.infinity,
        alignment: lineAlignment,
        padding: const EdgeInsets.symmetric(vertical: 14, horizontal: 4),
        child: AnimatedScale(
          // Neutralized when centered (kept, not removed): scaling around
          // Alignment.center spreads words sideways away from the center,
          // which reads as a shift. Side-anchored modes keep the pop, where
          // the anchored edge stays pinned.
          scale: isCentered ? 1.0 : (isActive ? 1.03 : 0.94),
          alignment: lineAlignment,
          duration: const Duration(milliseconds: 450),
          curve: Curves.easeOutCubic,
          child: AnimatedOpacity(
            duration: const Duration(milliseconds: 450),
            curve: Curves.easeOutCubic,
            opacity: isActive
                ? 1.0
                : (isPast ? 0.32 : (distance == 1 ? 0.58 : 0.38)),
            child: lineContent,
          ),
        ),
      ),
    );
  }
}

// ============================================================================
// ANIMATED COVER ART COLOR BLOBS BACKGROUND
// ============================================================================

class _AnimatedCoverBlobsBackground extends StatefulWidget {
  final Uint8List? artBytes;
  final bool isPlaying;

  /// Bumped by the parent every time the sung line changes; each bump fires one
  /// soft swell through the blob field.
  final int pulseToken;

  /// False while the page is hidden or the app is backgrounded: the blob field
  /// is kept at its last frame instead of burning a full-screen blur on 60
  /// invisible seconds.
  final bool animating;

  const _AnimatedCoverBlobsBackground({
    required this.artBytes,
    required this.isPlaying,
    required this.pulseToken,
    this.animating = true,
  });

  @override
  State<_AnimatedCoverBlobsBackground> createState() =>
      _AnimatedCoverBlobsBackgroundState();
}

class _AnimatedCoverBlobsBackgroundState
    extends State<_AnimatedCoverBlobsBackground>
    with SingleTickerProviderStateMixin {
  // A full-screen blurred layer is the most expensive thing on this page, so
  // the blob field is driven by its own throttled ticker rather than a 60 fps
  // AnimationController: ~25 fps while playing (ambient motion does not read
  // any faster) and ~10 fps while paused.
  static const int _playFrameMs = 40;
  static const int _idleFrameMs = 100;
  static const int _maxStepMs = 250;
  static const double _cycleSeconds = 28.0;
  static const double _fieldShortSide = 260;

  /// How fast a line-change swell relaxes (per second of elapsed time).
  static const double _pulseDecay = 2.2;

  late final Ticker _ticker;
  final ValueNotifier<double> _phase = ValueNotifier(0.0);

  int _lastPaintMs = 0;

  // 0..1 line-change swell. A plain field, not a notifier: it only ever changes
  // while the ticker is already publishing _phase, or inside didUpdateWidget
  // where the surrounding rebuild repaints it anyway.
  double _pulse = 0.0;
  List<Color> _palette = [];
  int _paletteRequestId = 0;

  @override
  void initState() {
    super.initState();
    _ticker = createTicker(_onTick);
    if (widget.animating) {
      _ticker.start();
    }
    _extractPalette(widget.artBytes);
  }

  void _onTick(Duration elapsed) {
    final ms = elapsed.inMilliseconds;
    final budget = widget.isPlaying ? _playFrameMs : _idleFrameMs;
    // Clamped: after the ticker was parked (hidden tab) the elapsed gap is
    // huge, and the field should ease back in rather than teleport.
    final sincePaint = _lastPaintMs == 0
        ? budget
        : (ms - _lastPaintMs).clamp(0, _maxStepMs);
    if (sincePaint < budget) return;

    // Advance by the real time since the last painted frame, so throttling
    // changes the frame rate but never the speed of the drift.
    _lastPaintMs = ms;

    // Paused: the field keeps breathing, just much slower, so the page never
    // feels frozen over a stopped track.
    final drift = widget.isPlaying ? 1.0 : 0.35;
    _phase.value =
        (_phase.value + (sincePaint / 1000.0) / _cycleSeconds * drift) % 1.0;

    // A line-change swell relaxes exponentially; snapping to zero below a
    // threshold keeps it from wobbling the field forever.
    if (_pulse > 0) {
      final next = _pulse * math.exp(-(sincePaint / 1000.0) * _pulseDecay);
      _pulse = next < 0.01 ? 0.0 : next;
    }
  }

  @override
  void didUpdateWidget(covariant _AnimatedCoverBlobsBackground oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.artBytes != widget.artBytes) {
      _extractPalette(widget.artBytes);
      // A new song is a new scene: swell in fresh rather than carrying over the
      // old palette's momentum.
      _pulse = widget.animating ? 1.0 : 0.0;
    } else if (oldWidget.pulseToken != widget.pulseToken && widget.animating) {
      _pulse = 1.0;
    }
    if (oldWidget.animating != widget.animating) {
      if (widget.animating) {
        _lastPaintMs = 0;
        _ticker.start();
      } else {
        _ticker.stop();
      }
    }
  }

  @override
  void dispose() {
    _ticker.dispose();
    _phase.dispose();
    super.dispose();
  }

  Future<void> _extractPalette(Uint8List? bytes) async {
    final requestId = ++_paletteRequestId;
    if (bytes == null || bytes.isEmpty) {
      if (mounted && requestId == _paletteRequestId) {
        setState(() => _palette = []);
      }
      return;
    }

    ui.Codec? codec;
    ui.Image? image;
    try {
      // Decode cover art to a tiny 6x6 grid to sample dominant colors rapidly
      codec = await ui.instantiateImageCodec(
        bytes,
        targetWidth: 6,
        targetHeight: 6,
      );
      if (!mounted || requestId != _paletteRequestId) return;

      final frame = await codec.getNextFrame();
      image = frame.image;
      final byteData = await image.toByteData(
        format: ui.ImageByteFormat.rawRgba,
      );
      if (!mounted || requestId != _paletteRequestId) return;
      if (byteData == null) return;

      final data = byteData.buffer.asUint8List();
      final extracted = <Color>[];

      // Sample 5 spread-out regions across the cover art
      const sampleIndices = [0, 5, 14, 21, 30, 35];
      for (final idx in sampleIndices) {
        final offset = idx * 4;
        if (offset + 3 < data.length) {
          final r = data[offset];
          final g = data[offset + 1];
          final b = data[offset + 2];
          final rawColor = Color.fromARGB(255, r, g, b);

          // Boost saturation slightly so background blobs look vibrant
          final hsl = HSLColor.fromColor(rawColor);
          final vibrant = hsl
              .withSaturation((hsl.saturation * 1.35).clamp(0.35, 0.95))
              .withLightness(hsl.lightness.clamp(0.25, 0.68))
              .toColor();
          extracted.add(vibrant);
        }
      }

      if (mounted && requestId == _paletteRequestId && extracted.isNotEmpty) {
        setState(() => _palette = extracted);
      }
    } catch (_) {
      // Ignore decode failures and keep the previous palette.
    } finally {
      image?.dispose();
      codec?.dispose();
    }
  }

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final isDark = Theme.of(context).brightness == Brightness.dark;

    final colors = _palette.length >= 4
        ? _palette
        : [
            scheme.primary,
            scheme.tertiary,
            scheme.secondary,
            scheme.primaryContainer,
            scheme.tertiaryContainer,
          ];

    return RepaintBoundary(
      child: LayoutBuilder(
        builder: (context, constraints) {
          final width = constraints.hasBoundedWidth
              ? constraints.maxWidth
              : 400.0;
          final height = constraints.hasBoundedHeight
              ? constraints.maxHeight
              : 800.0;

          // The blob field is made of smooth radial gradients. Rendering it
          // small and letting the compositor upscale it gives the same soft,
          // dreamy diffusion as a huge gaussian blur without a full-screen
          // blur pass on every frame — which is what made tab switches stutter.
          final downscale = (math.min(width, height) / _fieldShortSide).clamp(
            1.0,
            4.0,
          );

          return Stack(
            fit: StackFit.expand,
            children: [
              ColoredBox(color: scheme.surface),

              // Blob field. Repaints are driven by _phase (≈25 fps playing,
              // ≈10 fps paused) instead of a 60 fps controller. The inner
              // boundary keeps those repaints local to this low-res layer.
              IgnorePointer(
                child: FittedBox(
                  fit: BoxFit.fill,
                  child: RepaintBoundary(
                    child: SizedBox(
                      width: width / downscale,
                      height: height / downscale,
                      child: AnimatedBuilder(
                        animation: _phase,
                        builder: (context, _) => CustomPaint(
                          painter: _ColorBlobsPainter(
                            phase: _phase.value,
                            pulse: _pulse,
                            colors: colors,
                            isDark: isDark,
                          ),
                        ),
                      ),
                    ),
                  ),
                ),
              ),

              // Contrast scrim with depth: lighter in the lyric band so the
              // cover colours show through, closing down toward the edges
              // and the island.
              DecoratedBox(
                decoration: BoxDecoration(
                  gradient: LinearGradient(
                    begin: Alignment.topCenter,
                    end: Alignment.bottomCenter,
                    stops: const [0.0, 0.42, 1.0],
                    colors: isDark
                        ? [
                            scheme.surface.withValues(alpha: 0.44),
                            scheme.surface.withValues(alpha: 0.5),
                            scheme.surface.withValues(alpha: 0.76),
                          ]
                        : [
                            scheme.surface.withValues(alpha: 0.56),
                            scheme.surface.withValues(alpha: 0.62),
                            scheme.surface.withValues(alpha: 0.82),
                          ],
                  ),
                ),
              ),
            ],
          );
        },
      ),
    );
  }
}

class _ColorBlobsPainter extends CustomPainter {
  final double phase;

  /// 0..1 swell fired when the sung line changes, so the field breathes with
  /// the lyric rather than only with its own clock.
  final double pulse;
  final List<Color> colors;
  final bool isDark;

  const _ColorBlobsPainter({
    required this.phase,
    required this.pulse,
    required this.colors,
    required this.isDark,
  });

  /// Blob recipes: anchor, wobble amplitude, harmonics, phase offsets, radius,
  /// breathing and strength — [ax, ay, ampX, ampY, hx, hy, px, py, radius,
  /// breathH, breathPhase, alpha]. Every harmonic is an integer multiple of
  /// the base cycle, so the field loops seamlessly instead of snapping when
  /// the phase wraps.
  static const List<List<double>> _recipes = [
    [0.26, 0.16, 0.26, 0.14, 1, 2, 0.0, 1.1, 0.78, 1, 0.0, 1.0],
    [0.78, 0.26, 0.20, 0.16, 2, 1, 2.1, 0.7, 0.66, 2, 1.9, 1.0],
    [0.22, 0.62, 0.24, 0.18, 1, 3, 3.2, 2.5, 0.80, 1, 3.3, 1.0],
    [0.80, 0.70, 0.18, 0.20, 2, 1, 4.5, 1.8, 0.70, 3, 4.7, 1.0],
    [0.50, 0.42, 0.30, 0.22, 1, 2, 5.1, 3.9, 0.92, 2, 2.4, 1.0],
    [0.55, 0.92, 0.28, 0.10, 3, 1, 1.3, 5.2, 0.62, 1, 0.8, 1.0],
    // Wide, slow wash: keeps a tint under the travelling pools so corners
    // never fall back to flat surface colour.
    [0.45, 0.50, 0.12, 0.16, 1, 1, 2.7, 0.6, 1.65, 1, 1.6, 0.45],
  ];

  /// Drifting glints — [ax, ay, ampX, ampY, hx, hy, px, py, radius, alpha].
  /// They ride higher harmonics than the pools, so they cross the field faster:
  /// blurred to a soft glow that reads as depth and keeps the surface moving
  /// even where a big pool has barely shifted.
  static const List<List<double>> _motes = [
    [0.18, 0.24, 0.26, 0.20, 3, 2, 0.4, 2.2, 0.215, 0.46],
    [0.86, 0.34, 0.20, 0.26, 2, 3, 1.7, 4.1, 0.185, 0.40],
    [0.30, 0.80, 0.24, 0.16, 4, 3, 2.8, 0.9, 0.170, 0.36],
    [0.68, 0.60, 0.20, 0.22, 3, 5, 5.0, 3.1, 0.200, 0.32],
    [0.46, 0.14, 0.28, 0.12, 2, 3, 3.6, 1.4, 0.160, 0.42],
    [0.80, 0.88, 0.22, 0.18, 5, 4, 1.1, 5.3, 0.190, 0.34],
  ];

  @override
  void paint(Canvas canvas, Size size) {
    final t = phase * 2 * math.pi;
    final shortest = size.shortestSide;
    final colorCount = colors.length;
    if (colorCount == 0) return;

    // The whole field sways a few degrees, so no two sweeps cross alike.
    final cx = size.width / 2;
    final cy = size.height / 2;
    canvas.translate(cx, cy);
    canvas.rotate(0.08 * math.sin(t) + 0.03 * math.sin(3 * t + 1.2));
    canvas.translate(-cx, -cy);

    final paint = Paint()
      ..blendMode = isDark ? BlendMode.screen : BlendMode.srcOver;
    final baseAlpha = (isDark ? 0.55 : 0.42) * (1.0 + 0.16 * pulse);

    for (var i = 0; i < _recipes.length; i++) {
      final r = _recipes[i];

      final center = Offset(
        size.width * (r[0] + r[2] * math.sin(r[4] * t + r[6])),
        size.height * (r[1] + r[3] * math.cos(r[5] * t + r[7])),
      );

      // Slow breathing keeps each blob from looking like a rigid disc, and the
      // stretch + turn make it a soft ellipse that rolls as it travels.
      final radius =
          shortest *
          r[8] *
          (1.0 + 0.14 * math.sin(r[9] * t + r[10])) *
          (1.0 + 0.06 * pulse);
      final stretch = 1.0 + 0.20 * math.sin(2 * t + i * 2.3);
      final spin = 0.45 * math.sin(r[5] * t + r[6]);

      // Neighbouring cover colours melt into one another over time, so the
      // palette itself drifts instead of sitting static for the whole song.
      final mix = 0.5 + 0.5 * math.sin(t + i * 1.7);
      final color = Color.lerp(
        colors[i % colorCount],
        colors[(i + 1) % colorCount],
        mix,
      )!;

      // A touch of white in the core turns overlapping blobs into light
      // rather than paint.
      final core = isDark ? Color.lerp(color, Colors.white, 0.22)! : color;
      final alpha =
          baseAlpha * r[11] * (1.0 + 0.12 * math.sin(3 * t + i * 1.9));

      canvas.save();
      canvas.translate(center.dx, center.dy);
      canvas.rotate(spin);
      canvas.scale(stretch, 1.0 / stretch);

      // The hot spot orbits inside the blob, so the light looks directional
      // and keeps shifting even when the centre has barely moved.
      final focal = Offset.fromDirection(radius * 0.30, 2 * t + i * 1.1);
      paint.shader = ui.Gradient.radial(
        Offset.zero,
        radius,
        [
          core.withValues(alpha: alpha),
          color.withValues(alpha: alpha * 0.62),
          color.withValues(alpha: alpha * 0.20),
          color.withValues(alpha: 0.0),
        ],
        const [0.0, 0.34, 0.72, 1.0],
        TileMode.clamp,
        null,
        focal,
      );

      canvas.drawCircle(Offset.zero, radius, paint);
      canvas.restore();
    }

    // Glints: fast enough to notice as motion, faint enough to never read as
    // speckle under the blur.
    for (var i = 0; i < _motes.length; i++) {
      final m = _motes[i];
      final center = Offset(
        size.width * (m[0] + m[2] * math.sin(m[4] * t + m[6])),
        size.height * (m[1] + m[3] * math.cos(m[5] * t + m[7])),
      );
      final radius =
          shortest *
          m[8] *
          (1.0 + 0.30 * math.sin(2 * t + i * 2.7)) *
          (1.0 + 0.25 * pulse);
      final tint = Color.lerp(
        colors[i % colorCount],
        Colors.white,
        isDark ? 0.45 : 0.15,
      )!;
      final alpha = (isDark ? 0.90 : 0.75) * m[9] * (1.0 + 0.45 * pulse);

      paint.shader = ui.Gradient.radial(
        center,
        radius,
        [
          tint.withValues(alpha: alpha),
          tint.withValues(alpha: alpha * 0.45),
          tint.withValues(alpha: 0.0),
        ],
        const [0.0, 0.45, 1.0],
      );
      canvas.drawCircle(center, radius, paint);
    }

    // One wide, very faint sweep crossing the field: the cover colours brighten
    // as it passes, which reads as movement even where a pool stands still.
    final sweep = 0.5 + 0.5 * math.sin(2 * t + 0.8);
    final sx = size.width * (-0.4 + 1.8 * sweep);
    final sheen = isDark
        ? Colors.white.withValues(alpha: 0.07)
        : colors[0].withValues(alpha: 0.13);
    paint.blendMode = isDark ? BlendMode.screen : BlendMode.srcOver;
    paint.shader = ui.Gradient.linear(
      Offset(sx, 0),
      Offset(sx + size.width * 0.8, size.height),
      [Colors.transparent, sheen, Colors.transparent],
      const [0.0, 0.5, 1.0],
    );
    canvas.drawRect(Offset.zero & size, paint);
  }

  @override
  bool shouldRepaint(covariant _ColorBlobsPainter oldDelegate) {
    return oldDelegate.phase != phase ||
        oldDelegate.pulse != pulse ||
        oldDelegate.colors != colors ||
        oldDelegate.isDark != isDark;
  }
}

class _FloatingTrackIsland extends StatelessWidget {
  final TrackInfo track;
  final NowPlayingController controller;
  final ValueListenable<Duration> live;
  final LyricsSyncType? syncType;
  final bool isOverlayActive;
  final VoidCallback onToggleOverlay;
  final VoidCallback? onShareCard;
  final ValueChanged<Duration> onScrubUpdate;
  final ValueChanged<Duration> onSeekSelected;

  const _FloatingTrackIsland({
    required this.track,
    required this.controller,
    required this.live,
    required this.syncType,
    required this.isOverlayActive,
    required this.onToggleOverlay,
    this.onShareCard,
    required this.onScrubUpdate,
    required this.onSeekSelected,
  });

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final textTheme = Theme.of(context).textTheme;
    final overlayAvailable = isOverlayActive || controller.hasOverlayPermission;

    return ClipRRect(
      borderRadius: BorderRadius.circular(28),
      child: BackdropFilter(
        filter: ui.ImageFilter.blur(sigmaX: 18, sigmaY: 18),
        child: Container(
          padding: const EdgeInsets.fromLTRB(14, 12, 14, 12),
          decoration: BoxDecoration(
            color: scheme.surfaceContainerHigh.withValues(alpha: 0.85),
            borderRadius: BorderRadius.circular(28),
            border: Border.all(
              color: scheme.outlineVariant.withValues(alpha: 0.35),
            ),
            boxShadow: [
              BoxShadow(
                color: Colors.black.withValues(alpha: 0.2),
                blurRadius: 16,
                offset: const Offset(0, 6),
              ),
            ],
          ),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              Row(
                children: [
                  AlbumArtView(
                    track: track,
                    mediaService: controller.mediaService,
                    size: 44,
                    borderRadius: 12,
                  ),
                  const SizedBox(width: 12),
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          track.title,
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: textTheme.titleSmall?.copyWith(
                            fontWeight: FontWeight.bold,
                          ),
                        ),
                        const SizedBox(height: 2),
                        Text(
                          '${track.artist} • ${track.sourceAppName}',
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: textTheme.bodySmall?.copyWith(
                            color: scheme.onSurfaceVariant,
                            fontSize: 11.5,
                          ),
                        ),
                      ],
                    ),
                  ),
                  IconButton(
                    visualDensity: VisualDensity.compact,
                    icon: Icon(
                      isOverlayActive
                          ? Icons.picture_in_picture_rounded
                          : overlayAvailable
                          ? Icons.picture_in_picture_alt_rounded
                          : Icons.picture_in_picture_alt_outlined,
                      size: 20,
                      color: isOverlayActive
                          ? scheme.primary
                          : overlayAvailable
                          ? scheme.onSurfaceVariant
                          : scheme.onSurface.withValues(alpha: 0.30),
                    ),
                    tooltip: isOverlayActive
                        ? 'Close Floating Lyrics'
                        : overlayAvailable
                        ? 'Float Lyrics Over Apps'
                        : 'Enable permission for Floating Lyrics',
                    onPressed: onToggleOverlay,
                  ),
                  if (onShareCard != null)
                    IconButton(
                      visualDensity: VisualDensity.compact,
                      icon: const Icon(
                        Icons.photo_camera_back_rounded,
                        size: 20,
                      ),
                      tooltip: 'Create Lyrics Card',
                      onPressed: onShareCard,
                    ),
                  const SizedBox(width: 2),
                  IconButton.filledTonal(
                    style: IconButton.styleFrom(
                      tapTargetSize: MaterialTapTargetSize.shrinkWrap,
                      minimumSize: const Size(38, 38),
                      padding: EdgeInsets.zero,
                    ),
                    onPressed: controller.togglePlayPause,
                    icon: Icon(
                      track.isPlaying
                          ? Icons.pause_rounded
                          : Icons.play_arrow_rounded,
                      size: 22,
                    ),
                    tooltip: track.isPlaying ? 'Pause' : 'Play',
                  ),
                ],
              ),
              const SizedBox(height: 8),

              // Material Design 3 Interactive Seek Bar (Tap & Slide).
              // Isolated so the per-frame position only repaints this row.
              _LiveSeekRow(
                track: track,
                live: live,
                onScrubUpdate: onScrubUpdate,
                onSeekSelected: onSeekSelected,
              ),
            ],
          ),
        ),
      ),
    );
  }
}

/// Seek bar + elapsed/total labels. Listens to the live position directly so
/// playback ticking never rebuilds the rest of the island (art, titles,
/// buttons) 60 times a second.
class _LiveSeekRow extends StatelessWidget {
  final TrackInfo track;
  final ValueListenable<Duration> live;
  final ValueChanged<Duration> onScrubUpdate;
  final ValueChanged<Duration> onSeekSelected;

  const _LiveSeekRow({
    required this.track,
    required this.live,
    required this.onScrubUpdate,
    required this.onSeekSelected,
  });

  static String _format(Duration d) {
    final min = d.inMinutes;
    final sec = (d.inSeconds % 60).toString().padLeft(2, '0');
    return '$min:$sec';
  }

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final textTheme = Theme.of(context).textTheme;

    final maxMs = track.duration.inMilliseconds > 0
        ? track.duration.inMilliseconds.toDouble()
        : 1.0;
    final seekEnabled = track.duration.inMilliseconds > 0;

    final labelStyle = textTheme.labelSmall?.copyWith(
      color: scheme.onSurfaceVariant,
      fontFeatures: const [ui.FontFeature.tabularFigures()],
    );

    return Column(
      children: [
        SliderTheme(
          data: SliderTheme.of(context).copyWith(
            trackHeight: 5.0,
            trackShape: const RoundedRectSliderTrackShape(),
            activeTrackColor: scheme.primary,
            inactiveTrackColor: scheme.surfaceContainerHighest,
            thumbColor: scheme.primary,
            thumbShape: const RoundSliderThumbShape(
              enabledThumbRadius: 6.5,
              pressedElevation: 4.0,
            ),
            overlayColor: scheme.primary.withValues(alpha: 0.16),
            overlayShape: const RoundSliderOverlayShape(overlayRadius: 12.0),
          ),
          child: SizedBox(
            height: 22,
            child: ValueListenableBuilder<Duration>(
              valueListenable: live,
              builder: (context, position, _) => Slider(
                value: position.inMilliseconds.toDouble().clamp(0.0, maxMs),
                min: 0.0,
                max: maxMs,
                allowedInteraction: SliderInteraction.tapAndSlide,
                onChanged: seekEnabled
                    ? (val) =>
                          onScrubUpdate(Duration(milliseconds: val.round()))
                    : null,
                onChangeEnd: seekEnabled
                    ? (val) =>
                          onSeekSelected(Duration(milliseconds: val.round()))
                    : null,
              ),
            ),
          ),
        ),
        const SizedBox(height: 2),
        Row(
          mainAxisAlignment: MainAxisAlignment.spaceBetween,
          children: [
            ValueListenableBuilder<Duration>(
              valueListenable: live,
              builder: (context, position, _) =>
                  Text(_format(position), style: labelStyle),
            ),
            Text(track.formattedDuration, style: labelStyle),
          ],
        ),
      ],
    );
  }
}

/// Position-independent facts about one word's animation slot.
///
/// These only depend on the parsed line and the display settings, so they are
/// computed once per line instead of once per lyric frame (~30/s).
class _WordSlot {
  const _WordSlot({
    required this.start,
    required this.durationMs,
    required this.letters,
    required this.letterStarts,
    required this.letterWindowMs,
    required this.displayText,
    required this.isLast,
    required this.tapAt,
  });

  final Duration start;
  final double durationMs;

  /// Empty when the word renders as a single unit: RTL or combining/astral
  /// text (splitting would break cursive joining), or "Animate letters" off.
  final List<String> letters;

  /// When each letter's swell starts, relative to [start].
  final List<double> letterStarts;
  final double letterWindowMs;

  final String displayText;
  final bool isLast;
  final Duration tapAt;

  bool get splitsLetters => letters.isNotEmpty;

  /// Traveling letter emphasis: ONE letter at a time swells while the fill
  /// sweep crosses its slice, returning a 0..1 amplitude. The caller skips
  /// transforms at rest, and rides the fill sweep so the bump travels through
  /// the word and exits exactly as the word completes. Paint-only: layout
  /// boxes never change.
  double swell(int index, int elapsedMs) {
    if (!splitsLetters || elapsedMs <= 0 || elapsedMs >= durationMs) {
      return 0;
    }
    final t = ((elapsedMs - letterStarts[index]) / letterWindowMs).clamp(
      0.0,
      1.0,
    );
    if (t <= 0.0 || t >= 1.0) return 0;
    // sin² rises and settles with zero velocity at both ends, so the swell
    // glides instead of popping in or snapping back.
    final s = math.sin(t * math.pi);
    return s * s;
  }
}

class _WordByWordActiveLine extends StatefulWidget {
  final LyricLine line;
  final ValueListenable<Duration> live;
  final double fontSize;
  final bool isRtl;
  final bool isCenter;
  final bool perLetterAnimation;
  final ValueChanged<Duration>? onWordTap;

  const _WordByWordActiveLine({
    required this.line,
    required this.live,
    required this.fontSize,
    this.isRtl = false,
    this.isCenter = false,
    this.perLetterAnimation = true,
    this.onWordTap,
  });

  @override
  State<_WordByWordActiveLine> createState() => _WordByWordActiveLineState();
}

class _WordByWordActiveLineState extends State<_WordByWordActiveLine> {
  List<_WordSlot> _slots = const [];

  @override
  void initState() {
    super.initState();
    _buildSlots();
  }

  @override
  void didUpdateWidget(covariant _WordByWordActiveLine oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.line != widget.line ||
        oldWidget.fontSize != widget.fontSize ||
        oldWidget.isRtl != widget.isRtl ||
        oldWidget.perLetterAnimation != widget.perLetterAnimation) {
      _buildSlots();
    }
  }

  void _buildSlots() {
    final line = widget.line;
    final words = line.words;
    final count = words.length;
    if (count == 0) {
      _slots = const [];
      return;
    }

    // Word slots: eLRC words carry their own <start>-<end> times. When they
    // don't (endTime <= startTime) or all pile up at the line start (plain
    // [mm:ss] LRC with inline tags), synthesize equal sequential windows
    // across the line, so words fill one after another instead of every slot
    // expiring at once and the whole line snapping to primary and bunching
    // together.
    var allDegenerate = true;
    for (final word in words) {
      if ((word.endTime - word.startTime).inMilliseconds > 0) {
        allDegenerate = false;
        break;
      }
    }

    final lineEndMs = (line.endTime - line.startTime).inMilliseconds.toDouble();
    final usableMs = lineEndMs > 0
        ? lineEndMs
        : math.max(count * 350.0, 1500.0);

    final slots = <_WordSlot>[];
    for (var i = 0; i < count; i++) {
      final word = words[i];
      var slotStart = word.startTime;
      var slotMs = (word.endTime - word.startTime).inMilliseconds.toDouble();
      if (allDegenerate) {
        slotMs = usableMs / count;
        slotStart =
            line.startTime + Duration(milliseconds: (slotMs * i).round());
      } else if (slotMs <= 0) {
        slotMs = 1;
      }

      // No trailing space on the last word: it would widen the centered line
      // with invisible width the inactive rendering doesn't have.
      final isLast = i == count - 1;
      final coreText = word.text.trimRight();
      final displayText = isLast
          ? coreText
          : (word.text.endsWith(' ') ? word.text : '${word.text} ');

      final canSplit =
          widget.perLetterAnimation &&
          !widget.isRtl &&
          coreText.isNotEmpty &&
          !coreText.runes.any(
            (r) =>
                (r >= 0x0300 && r <= 0x036F) || // combining marks
                r == 0x200C || // ZWNJ
                r == 0x200D || // ZWJ
                (r >= 0xFE00 && r <= 0xFE0F) || // variation selectors
                (r >= 0xFE20 && r <= 0xFE2F) || // combining half marks
                r > 0xFFFF, // astral plane (emoji, etc.)
          );
      if (!canSplit) {
        slots.add(
          _WordSlot(
            start: slotStart,
            durationMs: slotMs,
            letters: const [],
            letterStarts: const [],
            letterWindowMs: 0,
            displayText: displayText,
            isLast: isLast,
            tapAt: word.startTime,
          ),
        );
        continue;
      }

      final letters = coreText.runes.map(String.fromCharCode).toList();
      // Swell window per letter: two slices wide, but never long enough that
      // the last swell outlives the word.
      final windowMs = math.min(
        math.max(slotMs / letters.length * 2, 240.0),
        slotMs * 0.7,
      );
      final last = letters.length - 1;
      slots.add(
        _WordSlot(
          start: slotStart,
          durationMs: slotMs,
          letters: letters,
          // Spread the starts so the last letter's swell finishes right as the
          // word ends (no snap on exit); with one letter it spans the word.
          letterStarts: [
            for (var l = 0; l <= last; l++)
              if (last > 0) (slotMs - windowMs) * l / last else 0.0,
          ],
          letterWindowMs: windowMs,
          displayText: displayText,
          isLast: isLast,
          tapAt: word.startTime,
        ),
      );
    }
    _slots = slots;
  }

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final isRtl = widget.isRtl;
    final baseStyle = Theme.of(context).textTheme.headlineSmall?.copyWith(
      fontFamily: isRtl ? 'Vazirmatn' : null,
      fontWeight: FontWeight.w800,
      height: 1.35,
      fontSize: widget.fontSize,
    );

    final content = Wrap(
      // Still useful for multi-run lines: centers shorter runs
      // relative to the widest run.
      alignment: widget.isCenter ? WrapAlignment.center : WrapAlignment.start,
      spacing: 0,
      runSpacing: 6,
      children: [
        for (final slot in _slots)
          GestureDetector(
            behavior: HitTestBehavior.opaque,
            onTap: widget.onWordTap != null
                ? () => widget.onWordTap!(slot.tapAt)
                : null,
            child: RepaintBoundary(
              child: _AnimatedWord(
                slot: slot,
                live: widget.live,
                baseStyle: baseStyle,
                scheme: scheme,
                isRtl: isRtl,
                fontSize: widget.fontSize,
              ),
            ),
          ),
      ],
    );

    return Directionality(
      textDirection: isRtl ? TextDirection.rtl : TextDirection.ltr,
      // Center expands to the parent's width when it's bounded, giving the
      // Wrap a full-width area to center within. When uncentered, the Wrap
      // is returned unchanged.
      child: widget.isCenter ? Center(child: content) : content,
    );
  }
}

/// One word of the active lyric line. Only this widget listens to the live
/// playback position: upcoming and finished words return their cached widget
/// unchanged, so a 60fps tick rebuilds the single word currently being sung
/// instead of every letter on the line. Paint-only transforms keep layout
/// rock steady while letters swell.
class _AnimatedWord extends StatefulWidget {
  final _WordSlot slot;
  final ValueListenable<Duration> live;
  final TextStyle? baseStyle;
  final ColorScheme scheme;
  final bool isRtl;
  final double fontSize;

  const _AnimatedWord({
    required this.slot,
    required this.live,
    required this.baseStyle,
    required this.scheme,
    required this.isRtl,
    required this.fontSize,
  });

  @override
  State<_AnimatedWord> createState() => _AnimatedWordState();
}

class _AnimatedWordState extends State<_AnimatedWord> {
  Widget? _restChild;
  bool? _restDim;

  @override
  void didUpdateWidget(covariant _AnimatedWord oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.slot != widget.slot ||
        oldWidget.baseStyle != widget.baseStyle ||
        oldWidget.scheme != widget.scheme ||
        oldWidget.isRtl != widget.isRtl ||
        oldWidget.fontSize != widget.fontSize) {
      _restChild = null;
      _restDim = null;
    }
  }

  @override
  Widget build(BuildContext context) {
    return ValueListenableBuilder<Duration>(
      valueListenable: widget.live,
      builder: (context, livePosition, _) {
        final slot = widget.slot;
        final elapsedMs = (livePosition - slot.start).inMilliseconds;
        if (elapsedMs <= 0) return _rest(dim: true);
        if (elapsedMs >= slot.durationMs) return _rest(dim: false);
        return _activeWord(elapsedMs);
      },
    );
  }

  Color get _dimColor => widget.scheme.onSurface.withValues(alpha: 0.35);

  Widget _styledText(String text, {required bool dim}) {
    final scheme = widget.scheme;
    return Text(
      text,
      style: widget.baseStyle?.copyWith(
        // Inside a ShaderMask this color is replaced by the gradient; at rest
        // it stays a soft theme tint with a gentle glow, so the hand-off from
        // the finished sweep to the resting word is seamless.
        color: dim ? _dimColor : scheme.primary,
        shadows: dim
            ? null
            : [
                Shadow(
                  color: scheme.primary.withValues(alpha: 0.45),
                  blurRadius: 14,
                ),
              ],
      ),
    );
  }

  Widget _letter(int index, {required bool dim, int? elapsedMs}) {
    final text = _styledText(widget.slot.letters[index], dim: dim);
    final swell = elapsedMs == null ? 0.0 : widget.slot.swell(index, elapsedMs);
    if (swell <= 0.001) return text;

    return Transform.translate(
      offset: Offset(0, -widget.fontSize * 0.05 * swell),
      child: Transform.scale(
        scale: 1.0 + 0.16 * swell,
        alignment: Alignment.bottomCenter,
        child: text,
      ),
    );
  }

  Widget _letterRow({required bool dim, int? elapsedMs}) {
    final slot = widget.slot;
    return Row(
      mainAxisSize: MainAxisSize.min,
      children: [
        for (var i = 0; i < slot.letters.length; i++)
          _letter(i, dim: dim, elapsedMs: elapsedMs),
        if (!slot.isLast) Text(' ', style: widget.baseStyle),
      ],
    );
  }

  Widget _rest({required bool dim}) {
    if (_restChild != null && _restDim == dim) return _restChild!;
    final slot = widget.slot;
    final child = slot.splitsLetters
        ? _letterRow(dim: dim)
        : _styledText(slot.displayText, dim: dim);
    _restDim = dim;
    return _restChild = child;
  }

  Widget _activeWord(int elapsedMs) {
    final slot = widget.slot;
    final scheme = widget.scheme;
    final progress = (elapsedMs / slot.durationMs).clamp(0.0, 1.0);

    // Soft feather behind the sweep edge with a bright leading glint, so the
    // fill flows into the unfilled word instead of stepping with a hard edge.
    final lead = progress;
    final start = (lead - 0.16).clamp(0.0, 1.0);
    final end = (lead + 0.055).clamp(0.0, 1.0);
    final dim = _dimColor;
    // The glint fades out at both ends of the word, so the hand-off from the
    // sweep to the resting primary-colored word never snaps.
    final glint = math.sin(progress * math.pi);
    final highlight = Color.lerp(
      scheme.primary,
      Colors.white,
      (scheme.brightness == Brightness.dark ? 0.42 : 0.18) * glint,
    )!;

    final child = slot.splitsLetters
        ? _letterRow(dim: false, elapsedMs: elapsedMs)
        : _styledText(slot.displayText, dim: false);

    return ShaderMask(
      blendMode: BlendMode.srcIn,
      shaderCallback: (bounds) {
        return LinearGradient(
          begin: widget.isRtl ? Alignment.centerRight : Alignment.centerLeft,
          end: widget.isRtl ? Alignment.centerLeft : Alignment.centerRight,
          stops: [0.0, start, lead, end, 1.0],
          colors: [scheme.primary, scheme.primary, highlight, dim, dim],
        ).createShader(bounds);
      },
      child: child,
    );
  }
}

/// Three dots for instrumental/empty lines. Each dot lights up and swells
/// to 1.2x in sequence — exactly like the per-letter animation — with the
/// swell timed to the length of the wait, so the third dot finishes its
/// bounce precisely when the next line is due. Paint-only transforms, so
/// the line never shifts (centered lyrics included).
class _InstrumentDots extends StatelessWidget {
  final Duration gap;
  final ValueListenable<Duration> live;
  final Duration lineStart;
  final double fontSize;

  const _InstrumentDots({
    required this.gap,
    required this.live,
    required this.lineStart,
    required this.fontSize,
  });

  @override
  Widget build(BuildContext context) {
    return ValueListenableBuilder<Duration>(
      valueListenable: live,
      builder: (context, livePosition, _) => _build(context, livePosition),
    );
  }

  Widget _build(BuildContext context, Duration livePosition) {
    final scheme = Theme.of(context).colorScheme;
    const dotCount = 3;
    final gapMs = gap.inMilliseconds > 0
        ? gap.inMilliseconds.toDouble()
        : 3000.0;
    final elapsedMs = (livePosition - lineStart).inMilliseconds.toDouble();
    // Gradient sweep across all three dots, timed to the wait: the fill
    // edge (primary -> dim, same band style as the lyric sweep) crosses
    // dot i at its slot, so all three are filled exactly when the gap ends.
    final progress = (elapsedMs / gapMs).clamp(0.0, 1.0);
    // Pop window per dot: two slots, floored at 240ms for fast gaps and
    // capped at 1100ms so long waits still read as distinct beats rather
    // than one long mush; spacing spreads the three across the full gap.
    final slotMs = gapMs / dotCount;
    final windowMs = (slotMs * 1.3).clamp(240.0, gapMs);

    Widget dot(int i) {
      // Pop starts at the dot's slot, so its peak lands as the gradient
      // fill edge reaches it — one beat per dot across the whole gap. The
      // last pop is clamped to finish with the gap so it never snaps off.
      final startMs = slotMs * i;
      final window = math.min(windowMs, gapMs - startMs);
      final t = ((elapsedMs - startMs) / window).clamp(0.0, 1.0);
      final bump = (t <= 0 || t >= 1) ? 0.0 : math.sin(t * math.pi);

      return Transform.scale(
        scale: 1.0 + 0.25 * bump,
        alignment: Alignment.center,
        child: Padding(
          padding: const EdgeInsets.symmetric(horizontal: 4),
          child: Icon(Icons.circle, size: fontSize * 0.34, color: Colors.white),
        ),
      );
    }

    return ShaderMask(
      blendMode: BlendMode.srcIn,
      shaderCallback: (bounds) {
        return LinearGradient(
          begin: Alignment.centerLeft,
          end: Alignment.centerRight,
          stops: [
            (progress - 0.06).clamp(0.0, 1.0),
            (progress + 0.06).clamp(0.0, 1.0),
          ],
          colors: [scheme.primary, scheme.onSurface.withValues(alpha: 0.35)],
        ).createShader(bounds);
      },
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: List.generate(dotCount, dot),
      ),
    );
  }
}
