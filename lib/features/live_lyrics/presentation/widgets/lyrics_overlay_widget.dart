import 'dart:async';
import 'dart:convert';
import 'dart:isolate';
import 'dart:math' as math;
import 'dart:ui' as ui;

import 'package:dynamic_color/dynamic_color.dart';
import 'package:flutter/foundation.dart' show ValueListenable;
import 'package:flutter/material.dart';
import 'package:flutter/scheduler.dart';
import 'package:flutter_overlay_window/flutter_overlay_window.dart';

import '../../../../core/settings/app_settings_controller.dart';
import '../../../../core/utils/rtl_helper.dart';
import '../../../now_playing/data/models/parsed_lyrics.dart';
import '../../data/services/lyrics_overlay_bridge.dart';

class LyricsOverlayApp extends StatefulWidget {
  const LyricsOverlayApp({super.key});

  @override
  State<LyricsOverlayApp> createState() => _LyricsOverlayAppState();
}

class _LyricsOverlayAppState extends State<LyricsOverlayApp>
    with SingleTickerProviderStateMixin {
  late final Ticker _ticker;
  StreamSubscription<dynamic>? _sub;
  ReceivePort? _stateReceivePort;
  StreamSubscription<dynamic>? _statePortSub;

  // Synced Theme & Lyrics Settings
  ThemeMode _themeMode = ThemeMode.system;
  bool _useDynamicColor = true;
  bool _amoledDark = false;
  Color _seedColor = const Color(0xFF6750A4);
  AppFont _appFont = AppFont.system;
  double _lyricsFontSize = 24.0;
  bool _blurInactiveLyrics = true;
  double _lyricsOffsetSeconds = 0.0;

  // Synced Overlay Customization
  OverlayShape _overlayShape = OverlayShape.rounded;
  OverlayBackgroundStyle _overlayBackgroundStyle =
      OverlayBackgroundStyle.themeSurface;
  Color _overlayCustomColor = const Color(0xFF1A1B26);
  double _overlayOpacity = 0.92;
  bool _overlayShowBorder = true;
  bool _overlayFullWidth = true;
  double _overlayWidthDp = 320.0;
  double _overlayHeightDp = 240.0;
  int _lastSizeRevision = -1;

  // Resize Mode State
  bool _isResizeMode = false;
  DateTime _lastResizeCall = DateTime.fromMillisecondsSinceEpoch(0);

  // Synced Track & Lyrics State
  bool _isFetching = false;
  String? _title;
  String? _artist;
  int _durationMs = 0;
  int _positionMs = 0;
  bool _isPlaying = false;
  double _playbackSpeed = 1.0;
  int _timestampEpochMs = 0;

  String? _lastRawLrc;
  ParsedLyrics? _parsedLyrics;

  // MaterialApp needs both themes every build; rebuilding ThemeData per lyric
  // frame dominated the overlay isolate's frame time.
  ThemeData? _lightTheme;
  ThemeData? _darkTheme;
  int _lightThemeSignature = -1;
  int _darkThemeSignature = -1;

  // The overlay is a second isolate with its own raster surface. Position is
  // published to the active word line through a notifier at ~60 fps, so the
  // rest of the overlay chrome is only rebuilt when the track or line changes.
  final ValueNotifier<Duration> _livePosition = ValueNotifier(Duration.zero);
  final ValueNotifier<Duration> _playbackPosition = ValueNotifier(
    Duration.zero,
  );
  int _activeLineIndex = -1;
  int _slideDirection = 1;

  static const int _republishStepMs = 16;
  int _lastPaintedMs = -999999;

  // Fitted font size for the lyric block (see _fitLyricBlock). Depends only on
  // the text and the window box, so it is memoised instead of re-measured on
  // every lyric frame.
  static const double _minActiveSize = 11.0;
  static const double _wordRunSpacing = 4.0;
  static const double _blockLineGap = 6.0;

  /// Runs a dim neighbour line may take before the fit starts trading them for
  /// active-line size.
  static const int _maxSecondaryRuns = 3;
  int _fitSignature = -1;
  double _fitSize = 0;
  int _fitCap = _maxSecondaryRuns;
  LyricLine? _labelLine;
  List<String> _labels = const [];

  // Auto-close liveness check when current song ends
  DateTime? _lastMainReplyAt;
  DateTime? _endPingSentAt;
  bool _isAutoClosing = false;

  void _sendCommandToMain(String action, [Map<String, dynamic>? extra]) {
    final payload = jsonEncode({
      'type': 'cmd',
      'action': action,
      'reqId': DateTime.now().microsecondsSinceEpoch,
      ...?extra,
    });
    final sendPort = ui.IsolateNameServer.lookupPortByName(
      kLrcSyncOverlayCmdPort,
    );
    sendPort?.send(payload);
    FlutterOverlayWindow.shareData(payload);
  }

  @override
  void initState() {
    super.initState();
    _ticker = createTicker(_onTick)..start();

    ui.IsolateNameServer.removePortNameMapping(kLrcSyncOverlayStatePort);
    _stateReceivePort = ReceivePort();
    ui.IsolateNameServer.registerPortWithName(
      _stateReceivePort!.sendPort,
      kLrcSyncOverlayStatePort,
    );
    _statePortSub = _stateReceivePort!.listen(_onMessageReceived);
    _sub = FlutterOverlayWindow.overlayListener.listen(_onMessageReceived);

    WidgetsBinding.instance.addPostFrameCallback((_) {
      _sendCommandToMain('ready');
      Future.delayed(const Duration(milliseconds: 300), () {
        if (mounted && _title == null) {
          _sendCommandToMain('ready');
        }
      });
    });
  }

  @override
  void dispose() {
    _ticker.dispose();
    _livePosition.dispose();
    _playbackPosition.dispose();
    _sub?.cancel();
    _statePortSub?.cancel();
    _stateReceivePort?.close();
    ui.IsolateNameServer.removePortNameMapping(kLrcSyncOverlayStatePort);
    super.dispose();
  }

  Future<void> _applyWindowResize({required bool enableDrag}) async {
    final targetW = _overlayFullWidth
        ? WindowSize.matchParent
        : _overlayWidthDp.round();
    final targetH = _overlayHeightDp.round();
    try {
      await FlutterOverlayWindow.resizeOverlay(targetW, targetH, enableDrag);
    } catch (_) {}
  }

  Future<void> _toggleResizeMode() async {
    final entering = !_isResizeMode;
    setState(() => _isResizeMode = entering);

    // Disable native window dragging while resizing so corner drags don't move the window
    await _applyWindowResize(enableDrag: !entering);

    if (!entering) {
      _sendCommandToMain('save_overlay_size', {
        'fullWidth': _overlayFullWidth,
        'widthDp': _overlayWidthDp,
        'heightDp': _overlayHeightDp,
      });
    }
  }

  void _handleCornerDrag(DragUpdateDetails details, double currentWidthDp) {
    final nextWidth =
        ((_overlayFullWidth ? currentWidthDp : _overlayWidthDp) +
                details.delta.dx)
            .clamp(220.0, 420.0);
    final nextHeight = (_overlayHeightDp + details.delta.dy).clamp(
      120.0,
      400.0,
    );

    setState(() {
      if (details.delta.dx.abs() > 1.2) {
        _overlayFullWidth = false;
      }
      _overlayWidthDp = nextWidth;
      _overlayHeightDp = nextHeight;
    });

    final now = DateTime.now();
    if (now.difference(_lastResizeCall).inMilliseconds >= 50) {
      _lastResizeCall = now;
      _applyWindowResize(enableDrag: false);
    }
  }

  void _nudgeHeight(double deltaDp) {
    setState(() {
      _overlayHeightDp = (_overlayHeightDp + deltaDp).clamp(120.0, 400.0);
    });
    _applyWindowResize(enableDrag: !_isResizeMode);
  }

  void _toggleFullWidthInOverlay() {
    setState(() => _overlayFullWidth = !_overlayFullWidth);
    _applyWindowResize(enableDrag: !_isResizeMode);
  }

  void _onMessageReceived(dynamic event) {
    if (event is! String || !mounted) return;
    try {
      final decoded = jsonDecode(event);
      if (decoded is! Map<String, dynamic>) return;

      if (decoded['type'] == 'pong') {
        _lastMainReplyAt = DateTime.now();
        return;
      }

      if (decoded['type'] != 'state') return;

      _lastMainReplyAt = DateTime.now();
      _endPingSentAt = null;

      final settingsMap = decoded['settings'] as Map<String, dynamic>?;
      final trackMap = decoded['track'] as Map<String, dynamic>?;
      final rawLrc = decoded['rawLrc'] as String?;

      bool shouldResizeFromSettings = false;

      setState(() {
        _isFetching = (decoded['isFetching'] as bool?) ?? false;

        if (settingsMap != null) {
          final themeName = settingsMap['themeMode'] as String?;
          if (themeName != null) {
            _themeMode = ThemeMode.values.firstWhere(
              (e) => e.name == themeName,
              orElse: () => ThemeMode.system,
            );
          }
          _useDynamicColor =
              (settingsMap['useDynamicColor'] as bool?) ?? _useDynamicColor;
          _amoledDark = (settingsMap['amoledDark'] as bool?) ?? _amoledDark;

          final seedInt = settingsMap['seedColor'] as int?;
          if (seedInt != null) _seedColor = Color(seedInt);

          final fontName = settingsMap['appFont'] as String?;
          if (fontName != null) {
            _appFont = AppFont.values.firstWhere(
              (e) => e.name == fontName,
              orElse: () => AppFont.system,
            );
          }
          _lyricsFontSize =
              (settingsMap['lyricsFontSize'] as num?)?.toDouble() ??
              _lyricsFontSize;
          _blurInactiveLyrics =
              (settingsMap['blurInactiveLyrics'] as bool?) ??
              _blurInactiveLyrics;
          final lyricsOffset = (settingsMap['lyricsOffsetSeconds'] as num?)
              ?.toDouble();
          if (lyricsOffset != null) {
            _lyricsOffsetSeconds = lyricsOffset.clamp(-10.0, 10.0);
          }

          final shapeName = settingsMap['overlayShape'] as String?;
          if (shapeName != null) {
            _overlayShape = OverlayShape.values.firstWhere(
              (e) => e.name == shapeName,
              orElse: () => OverlayShape.rounded,
            );
          }

          final bgStyleName = settingsMap['overlayBackgroundStyle'] as String?;
          if (bgStyleName != null) {
            _overlayBackgroundStyle = OverlayBackgroundStyle.values.firstWhere(
              (e) => e.name == bgStyleName,
              orElse: () => OverlayBackgroundStyle.themeSurface,
            );
          }

          final customColorInt = settingsMap['overlayCustomColor'] as int?;
          if (customColorInt != null) {
            _overlayCustomColor = Color(customColorInt);
          }

          final opacity = (settingsMap['overlayOpacity'] as num?)?.toDouble();
          if (opacity != null) _overlayOpacity = opacity.clamp(0.15, 1.0);

          _overlayShowBorder =
              (settingsMap['overlayShowBorder'] as bool?) ?? _overlayShowBorder;

          final sizeRevision =
              (settingsMap['overlaySizeRevision'] as num?)?.toInt() ?? 0;
          if (!_isResizeMode) {
            _overlayFullWidth =
                (settingsMap['overlayFullWidth'] as bool?) ?? _overlayFullWidth;
            _overlayWidthDp =
                (settingsMap['overlayWidthDp'] as num?)?.toDouble() ??
                _overlayWidthDp;
            _overlayHeightDp =
                (settingsMap['overlayHeightDp'] as num?)?.toDouble() ??
                _overlayHeightDp;

            if (_lastSizeRevision != -1 && sizeRevision != _lastSizeRevision) {
              shouldResizeFromSettings = true;
            }
            _lastSizeRevision = sizeRevision;
          }
        }

        if (trackMap != null) {
          _title = trackMap['title'] as String?;
          _artist = trackMap['artist'] as String?;
          _durationMs = (trackMap['durationMs'] as num?)?.toInt() ?? 0;
          _positionMs = (trackMap['positionMs'] as num?)?.toInt() ?? 0;
          _isPlaying = (trackMap['isPlaying'] as bool?) ?? false;
          _playbackSpeed =
              (trackMap['playbackSpeed'] as num?)?.toDouble() ?? 1.0;
          _timestampEpochMs =
              (trackMap['timestampEpochMs'] as num?)?.toInt() ??
              DateTime.now().millisecondsSinceEpoch;
        } else {
          _title = null;
          _artist = null;
          _isPlaying = false;
        }

        if (rawLrc != _lastRawLrc) {
          _lastRawLrc = rawLrc;
          _parsedLyrics = (rawLrc != null && rawLrc.trim().isNotEmpty)
              ? ParsedLyrics.parse(rawLrc)
              : null;
          _activeLineIndex = -1;
          _slideDirection = 1;
        }

        final rawPos = _estimateLivePosition();
        final updatedPos = _lyricPositionFrom(rawPos);
        _playbackPosition.value = rawPos;
        _livePosition.value = updatedPos;
        _lastPaintedMs = updatedPos.inMilliseconds;
        final parsed = _parsedLyrics;
        if (parsed != null && parsed.syncType != LyricsSyncType.plain) {
          int idx = -1;
          for (var i = 0; i < parsed.lines.length; i++) {
            if (updatedPos >= parsed.lines[i].startTime) {
              idx = i;
            } else {
              break;
            }
          }
          if (idx != _activeLineIndex && _activeLineIndex != -1) {
            _slideDirection = idx > _activeLineIndex ? 1 : -1;
          }
          _activeLineIndex = idx;
        }
      });

      if (shouldResizeFromSettings) {
        _applyWindowResize(enableDrag: !_isResizeMode);
      }
    } catch (_) {}
  }

  Duration _estimateLivePosition() {
    final maxMs = _durationMs > 0 ? _durationMs : 86400000;
    if (!_isPlaying || _timestampEpochMs <= 0) {
      return Duration(milliseconds: _positionMs.clamp(0, maxMs));
    }
    final elapsed = DateTime.now().millisecondsSinceEpoch - _timestampEpochMs;
    final extrapolated = _positionMs + (elapsed * _playbackSpeed).round();
    return Duration(milliseconds: extrapolated.clamp(0, maxMs));
  }

  Duration _lyricPositionFrom(Duration playbackPosition) =>
      playbackPosition -
      Duration(milliseconds: (_lyricsOffsetSeconds * 1000).round());

  void _onTick(Duration _) {
    if (!mounted || _title == null) return;

    if (_isPlaying &&
        _durationMs > 0 &&
        _timestampEpochMs > 0 &&
        !_isAutoClosing) {
      final elapsed = DateTime.now().millisecondsSinceEpoch - _timestampEpochMs;
      final unclampedMs = _positionMs + (elapsed * _playbackSpeed).round();

      if (unclampedMs >= _durationMs) {
        if (_endPingSentAt == null) {
          _endPingSentAt = DateTime.now();
          _sendCommandToMain('ping');
        } else if (DateTime.now().difference(_endPingSentAt!).inMilliseconds >=
            1500) {
          final mainReplied =
              _lastMainReplyAt != null &&
              _lastMainReplyAt!.isAfter(_endPingSentAt!);
          if (!mainReplied) {
            _isAutoClosing = true;
            FlutterOverlayWindow.closeOverlay();
            return;
          }
        }
      } else {
        _endPingSentAt = null;
      }
    }

    final rawPos = _estimateLivePosition();
    final newPos = _lyricPositionFrom(rawPos);
    int newActiveIndex = -1;
    final parsed = _parsedLyrics;

    if (parsed != null && parsed.syncType != LyricsSyncType.plain) {
      for (var i = 0; i < parsed.lines.length; i++) {
        if (newPos >= parsed.lines[i].startTime) {
          newActiveIndex = i;
        } else {
          break;
        }
      }
    }

    // Nothing visible moves unless the line changed or the fill advanced by a
    // frame's worth of travel, so skip the rebuild otherwise. Paused overlays
    // stop repainting entirely. Position-only ticks feed the live notifier;
    // full rebuilds happen only when the active line changes.
    final indexChanged = newActiveIndex != _activeLineIndex;
    final travelled = (newPos.inMilliseconds - _lastPaintedMs).abs();
    if (!indexChanged && travelled < _republishStepMs) return;
    _lastPaintedMs = newPos.inMilliseconds;
    _livePosition.value = newPos;
    _playbackPosition.value = rawPos;

    if (indexChanged) {
      setState(() {
        if (_activeLineIndex != -1) {
          _slideDirection = newActiveIndex > _activeLineIndex ? 1 : -1;
        }
        _activeLineIndex = newActiveIndex;
      });
    }
  }

  void _handlePlayPauseTap() {
    _sendCommandToMain('toggle_play_pause');
  }

  ThemeData _buildOverlayTheme(
    ColorScheme? dynamicScheme,
    Brightness brightness,
  ) {
    // The overlay rebuilds on every lyric frame, inside its own isolate, and
    // ThemeData is one of the heaviest objects in the framework (it derives a
    // full component theme graph). Reuse it unless an input actually changed.
    final signature = Object.hash(
      brightness,
      _useDynamicColor,
      _seedColor,
      _amoledDark,
      _appFont,
      dynamicScheme,
    );
    final isDark = brightness == Brightness.dark;
    final cached = isDark ? _darkTheme : _lightTheme;
    final cachedSignature = isDark ? _darkThemeSignature : _lightThemeSignature;
    if (cached != null && cachedSignature == signature) return cached;

    ColorScheme scheme = (_useDynamicColor && dynamicScheme != null)
        ? dynamicScheme
        : ColorScheme.fromSeed(seedColor: _seedColor, brightness: brightness);

    if (brightness == Brightness.dark && _amoledDark) {
      scheme = scheme.copyWith(
        surface: Colors.black,
        surfaceContainerHigh: const Color(0xFF0A0A0A),
      );
    }

    final theme = ThemeData(
      useMaterial3: true,
      colorScheme: scheme,
      fontFamily: _appFont.fontFamily,
      fontFamilyFallback: const ['Vazirmatn'],
    );

    if (isDark) {
      _darkTheme = theme;
      _darkThemeSignature = signature;
    } else {
      _lightTheme = theme;
      _lightThemeSignature = signature;
    }
    return theme;
  }

  Color _resolveCardBackground(ColorScheme scheme, bool isDark) {
    switch (_overlayBackgroundStyle) {
      case OverlayBackgroundStyle.themeSurface:
        final base = (isDark && _amoledDark)
            ? Colors.black
            : scheme.surfaceContainerHigh;
        return base.withValues(alpha: _overlayOpacity);
      case OverlayBackgroundStyle.amoledBlack:
        return Colors.black.withValues(alpha: _overlayOpacity);
      case OverlayBackgroundStyle.frostedDark:
        return const Color(0xFF14151A).withValues(alpha: _overlayOpacity);
      case OverlayBackgroundStyle.frostedLight:
        return const Color(0xFFF6F7FB).withValues(alpha: _overlayOpacity);
      case OverlayBackgroundStyle.transparent:
        return Colors.transparent;
      case OverlayBackgroundStyle.customColor:
        return _overlayCustomColor.withValues(alpha: _overlayOpacity);
    }
  }

  Color _resolveSecondaryTextColor(ColorScheme scheme, bool isDark) {
    switch (_overlayBackgroundStyle) {
      case OverlayBackgroundStyle.amoledBlack:
      case OverlayBackgroundStyle.frostedDark:
        return Colors.white;
      case OverlayBackgroundStyle.frostedLight:
        return const Color(0xFF1A1C1E);
      case OverlayBackgroundStyle.customColor:
        return ThemeData.estimateBrightnessForColor(_overlayCustomColor) ==
                Brightness.dark
            ? Colors.white
            : const Color(0xFF1A1C1E);
      case OverlayBackgroundStyle.transparent:
        return Colors.white;
      case OverlayBackgroundStyle.themeSurface:
        return scheme.onSurface;
    }
  }

  @override
  Widget build(BuildContext context) {
    return DynamicColorBuilder(
      builder: (ColorScheme? lightDynamic, ColorScheme? darkDynamic) {
        return MaterialApp(
          debugShowCheckedModeBanner: false,
          themeMode: _themeMode,
          theme: _buildOverlayTheme(lightDynamic, Brightness.light),
          darkTheme: _buildOverlayTheme(darkDynamic, Brightness.dark),
          home: Builder(builder: (context) => _buildOverlayCard(context)),
        );
      },
    );
  }

  Widget _buildOverlayCard(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final textTheme = Theme.of(context).textTheme;
    final isDark = Theme.of(context).brightness == Brightness.dark;
    final isTransparent =
        _overlayBackgroundStyle == OverlayBackgroundStyle.transparent;

    final cardBg = _resolveCardBackground(scheme, isDark);
    final fgBase = _resolveSecondaryTextColor(scheme, isDark);
    final radius = _overlayShape.borderRadius;

    final double scaledFontSize = (_lyricsFontSize * 0.78).clamp(13.0, 26.0);

    return Material(
      color: Colors.transparent,
      child: LayoutBuilder(
        builder: (context, constraints) {
          final showThreeLines = constraints.maxHeight >= 150;

          return Padding(
            padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 6),
            child: ClipRRect(
              borderRadius: BorderRadius.circular(radius),
              child: Container(
                decoration: BoxDecoration(
                  color: _isResizeMode && isTransparent
                      ? Colors.black.withValues(alpha: 0.45)
                      : cardBg,
                  borderRadius: BorderRadius.circular(radius),
                  border: _isResizeMode
                      ? Border.all(color: scheme.primary, width: 2.0)
                      : (_overlayShowBorder && !isTransparent
                            ? Border.all(color: fgBase.withValues(alpha: 0.16))
                            : null),
                  boxShadow: isTransparent
                      ? null
                      : [
                          BoxShadow(
                            color: Colors.black.withValues(
                              alpha: 0.28 * _overlayOpacity,
                            ),
                            blurRadius: 14,
                            offset: const Offset(0, 4),
                          ),
                        ],
                ),
                child: Stack(
                  children: [
                    Column(
                      children: [
                        // Top Mini Controls Bar
                        Container(
                          padding: const EdgeInsets.fromLTRB(12, 5, 6, 2),
                          decoration: isTransparent
                              ? BoxDecoration(
                                  color: Colors.black.withValues(alpha: 0.32),
                                )
                              : null,
                          child: Row(
                            children: [
                              Icon(
                                _isResizeMode
                                    ? Icons.aspect_ratio_rounded
                                    : Icons.drag_indicator_rounded,
                                size: 15,
                                color: _isResizeMode
                                    ? scheme.primary
                                    : fgBase.withValues(alpha: 0.65),
                              ),
                              const SizedBox(width: 8),
                              Expanded(
                                child: Text(
                                  _isResizeMode
                                      ? 'Drag corner to resize'
                                      : (_title != null
                                            ? '$_title • ${_artist ?? ''}'
                                            : 'LRCSync Overlay'),
                                  maxLines: 1,
                                  overflow: TextOverflow.ellipsis,
                                  style: textTheme.labelSmall?.copyWith(
                                    color: fgBase.withValues(alpha: 0.80),
                                    fontWeight: FontWeight.w700,
                                  ),
                                ),
                              ),
                              IconButton(
                                visualDensity: VisualDensity.compact,
                                padding: EdgeInsets.zero,
                                constraints: const BoxConstraints(
                                  minWidth: 32,
                                  minHeight: 32,
                                ),
                                icon: Icon(
                                  _isResizeMode
                                      ? Icons.check_rounded
                                      : Icons.open_in_full_rounded,
                                  size: 17,
                                  color: _isResizeMode
                                      ? scheme.primary
                                      : fgBase.withValues(alpha: 0.78),
                                ),
                                onPressed: _toggleResizeMode,
                              ),
                              if (!_isResizeMode)
                                IconButton(
                                  visualDensity: VisualDensity.compact,
                                  padding: EdgeInsets.zero,
                                  constraints: const BoxConstraints(
                                    minWidth: 32,
                                    minHeight: 32,
                                  ),
                                  icon: Icon(
                                    _isPlaying
                                        ? Icons.pause_rounded
                                        : Icons.play_arrow_rounded,
                                    size: 20,
                                    color: scheme.primary,
                                  ),
                                  onPressed: _handlePlayPauseTap,
                                ),
                              IconButton(
                                visualDensity: VisualDensity.compact,
                                padding: EdgeInsets.zero,
                                constraints: const BoxConstraints(
                                  minWidth: 32,
                                  minHeight: 32,
                                ),
                                icon: Icon(
                                  Icons.open_in_new,
                                  size: 18,
                                  color: fgBase.withValues(alpha: 0.78),
                                ),
                                onPressed: () {
                                  _sendCommandToMain('openApp');
                                  FlutterOverlayWindow.closeOverlay();
                                },
                              ),
                              IconButton(
                                visualDensity: VisualDensity.compact,
                                padding: EdgeInsets.zero,
                                constraints: const BoxConstraints(
                                  minWidth: 32,
                                  minHeight: 32,
                                ),
                                icon: Icon(
                                  Icons.close_rounded,
                                  size: 18,
                                  color: fgBase.withValues(alpha: 0.78),
                                ),
                                onPressed: () {
                                  _sendCommandToMain('close');
                                  FlutterOverlayWindow.closeOverlay();
                                },
                              ),
                            ],
                          ),
                        ),

                        // Animated Lyrics Area
                        Expanded(
                          child: ClipRect(
                            child: Padding(
                              padding: const EdgeInsets.symmetric(
                                horizontal: 16,
                                vertical: 4,
                              ),
                              child: LayoutBuilder(
                                builder: (context, box) {
                                  Widget contentFor(double progress) {
                                    return Center(
                                      child: _buildLyricsContent(
                                        context,
                                        scheme,
                                        textTheme,
                                        fgBase,
                                        isTransparent,
                                        scaledFontSize,
                                        progress,
                                        showThreeLines,
                                        box.maxWidth,
                                        box.maxHeight,
                                      ),
                                    );
                                  }

                                  // Plain lyrics advance by progress; synced
                                  // word-by-word lines listen to the notifier
                                  // themselves so the chrome never rebuilds
                                  // on a lyric frame.
                                  final isPlain =
                                      _parsedLyrics?.syncType ==
                                      LyricsSyncType.plain;
                                  if (!isPlain) return contentFor(0.0);
                                  return ValueListenableBuilder<Duration>(
                                    valueListenable: _livePosition,
                                    builder: (context, livePos, _) {
                                      final progress = _durationMs > 0
                                          ? (livePos.inMilliseconds /
                                                    _durationMs)
                                                .clamp(0.0, 1.0)
                                          : 0.0;
                                      return contentFor(progress);
                                    },
                                  );
                                },
                              ),
                            ),
                          ),
                        ),

                        // Quick Resize Controls Bar (shown only in Resize Mode)
                        if (_isResizeMode)
                          Container(
                            padding: const EdgeInsets.fromLTRB(10, 2, 42, 4),
                            child: Row(
                              mainAxisSize: MainAxisSize.min,
                              children: [
                                _MiniResizeChip(
                                  label: _overlayFullWidth
                                      ? 'Full W'
                                      : 'Custom W',
                                  active: _overlayFullWidth,
                                  onTap: _toggleFullWidthInOverlay,
                                ),
                                const SizedBox(width: 6),
                                _MiniResizeChip(
                                  label: 'H −',
                                  onTap: () => _nudgeHeight(-24),
                                ),
                                const SizedBox(width: 6),
                                _MiniResizeChip(
                                  label: 'H +',
                                  onTap: () => _nudgeHeight(24),
                                ),
                              ],
                            ),
                          ),

                        // Bottom Live Progress Bar
                        if (!isTransparent || _isResizeMode)
                          ValueListenableBuilder<Duration>(
                            valueListenable: _playbackPosition,
                            builder: (context, playbackPos, _) {
                              final progress = _durationMs > 0
                                  ? (playbackPos.inMilliseconds / _durationMs)
                                        .clamp(0.0, 1.0)
                                  : 0.0;
                              return LinearProgressIndicator(
                                minHeight: 3,
                                value: progress,
                                backgroundColor: fgBase.withValues(alpha: 0.12),
                              );
                            },
                          ),
                      ],
                    ),

                    // Bottom-Right Corner Drag Handle (active in Resize Mode)
                    if (_isResizeMode)
                      Positioned(
                        right: 0,
                        bottom: 0,
                        child: GestureDetector(
                          behavior: HitTestBehavior.opaque,
                          onPanUpdate: (details) =>
                              _handleCornerDrag(details, constraints.maxWidth),
                          onPanEnd: (_) =>
                              _applyWindowResize(enableDrag: false),
                          child: Container(
                            width: 38,
                            height: 38,
                            alignment: Alignment.bottomRight,
                            padding: const EdgeInsets.all(6),
                            child: Container(
                              width: 22,
                              height: 22,
                              decoration: BoxDecoration(
                                color: scheme.primary,
                                borderRadius: BorderRadius.circular(8),
                              ),
                              child: Icon(
                                Icons.south_east_rounded,
                                size: 14,
                                color: scheme.onPrimary,
                              ),
                            ),
                          ),
                        ),
                      ),
                  ],
                ),
              ),
            ),
          );
        },
      ),
    );
  }

  Widget _buildSecondaryLine(
    String text,
    TextTheme textTheme,
    Color fgBase,
    bool isTransparent,
    double fontSize,
    double opacity,
    int runs,
  ) {
    final trimmed = text.trim();
    if (trimmed.isEmpty) {
      return SizedBox(height: fontSize * 1.0);
    }

    final isRtl = RtlHelper.isRtl(trimmed);
    Widget lineWidget = Text(
      trimmed,
      textDirection: isRtl ? TextDirection.rtl : TextDirection.ltr,
      textAlign: TextAlign.center,
      softWrap: true,
      maxLines: runs < 1 ? 1 : runs,
      style: textTheme.bodyMedium?.copyWith(
        fontFamily: isRtl ? 'Vazirmatn' : null,
        fontSize: _secondarySize(fontSize),
        fontWeight: FontWeight.w600,
        color: fgBase.withValues(alpha: opacity),
        height: 1.25,
        shadows: isTransparent
            ? const [
                Shadow(
                  color: Colors.black87,
                  blurRadius: 8,
                  offset: Offset(0, 1),
                ),
              ]
            : null,
      ),
    );

    if (_blurInactiveLyrics) {
      lineWidget = ImageFiltered(
        imageFilter: ui.ImageFilter.blur(sigmaX: 1.4, sigmaY: 1.4),
        child: lineWidget,
      );
    }

    return lineWidget;
  }

  /// Neighbour-line size for an active-line size. The floor is deliberately low:
  /// shrinking the dim context lines is part of how a long line is made to fit.
  static double _secondarySize(double activeSize) =>
      (activeSize * 0.68).clamp(9.0, 17.0);

  /// The lyric block sized to fit: [size] is the largest active-line font size
  /// (<= startSize) at which previous + active + next fit in the window, [cap]
  /// how many runs each neighbour may take.
  ///
  /// Nothing is ellipsized or cut horizontally: long text wraps freely and the
  /// block shrinks instead. When even the smallest readable active line won't
  /// fit, the neighbours surrender runs before the active line surrenders size.
  ///
  /// Memoised by text, box and theme, so the measuring runs on a line change or a
  /// window resize — never on a ~30 fps lyric frame.
  ({double size, int cap}) _fitLyricBlock({
    required TextTheme textTheme,
    required String activeText,
    required LyricLine? activeWordLine,
    required String? prevText,
    required String? nextText,
    required double maxWidth,
    required double maxHeight,
    required double startSize,
    required bool isRtl,
    required bool showThreeLines,
  }) {
    if (maxWidth <= 24 || maxHeight <= 24) {
      return (size: startSize, cap: _maxSecondaryRuns);
    }

    final signature = Object.hash(
      activeText,
      identityHashCode(activeWordLine),
      prevText,
      nextText,
      maxWidth.round(),
      maxHeight.round(),
      startSize.round(),
      isRtl,
      showThreeLines,
      textTheme.titleLarge,
      textTheme.bodyMedium,
    );
    if (signature == _fitSignature && _fitSize > 0) {
      return (size: _fitSize, cap: _fitCap);
    }

    // Only built here, once per fit, not once per lyric frame.
    final labels = activeWordLine == null
        ? const <String>[]
        : _wordLabels(activeWordLine);

    double blockAt(double size, int cap) => _blockHeightAt(
      textTheme: textTheme,
      size: size,
      activeText: activeText,
      activeWordLabels: labels,
      prevText: prevText,
      nextText: nextText,
      maxWidth: maxWidth,
      isRtl: isRtl,
      showThreeLines: showThreeLines,
      secondaryCap: cap,
    );

    double search(int cap) {
      double lo = _minActiveSize;
      double hi = startSize;
      // The block height is a step function of the size, so half a point is far
      // finer than the eye can follow — and it keeps the whole search to a
      // handful of text layouts on the overlay isolate.
      for (var i = 0; i < 9 && hi - lo > 0.5; i++) {
        final mid = (lo + hi) / 2;
        if (blockAt(mid, cap) <= maxHeight) {
          lo = mid;
        } else {
          hi = mid;
        }
      }
      return lo;
    }

    double best = _minActiveSize;
    int cap = _maxSecondaryRuns;
    var fitted = false;
    if (!showThreeLines) {
      // No neighbours to trade: it's the active line's height against the box.
      cap = 0;
      if (blockAt(startSize, 0) <= maxHeight) {
        best = startSize;
        fitted = true;
      } else if (blockAt(_minActiveSize, 0) <= maxHeight) {
        best = search(0);
        fitted = true;
      }
    } else {
      for (var tries = 0; tries < _maxSecondaryRuns && !fitted; tries++) {
        final tryCap = _maxSecondaryRuns - tries;
        if (blockAt(startSize, tryCap) <= maxHeight) {
          best = startSize;
          cap = tryCap;
          fitted = true;
        } else if (blockAt(_minActiveSize, tryCap) <= maxHeight) {
          best = search(tryCap);
          cap = tryCap;
          fitted = true;
        }
      }
    }
    if (!fitted) {
      // Desperate: the box is smaller than one legible line. Keep the floor size
      // and the single-run neighbours; the SingleChildScrollView absorbs the rest.
      best = _minActiveSize;
      cap = showThreeLines ? 1 : 0;
    }

    _fitSignature = signature;
    _fitSize = best;
    _fitCap = cap;
    return (size: best, cap: cap);
  }

  double _blockHeightAt({
    required TextTheme textTheme,
    required double size,
    required String activeText,
    required List<String> activeWordLabels,
    required String? prevText,
    required String? nextText,
    required double maxWidth,
    required bool isRtl,
    required bool showThreeLines,
    required int secondaryCap,
  }) {
    final activeStyle = textTheme.titleLarge?.copyWith(
      fontFamily: isRtl ? 'Vazirmatn' : null,
      fontSize: size,
      fontWeight: FontWeight.w800,
      height: 1.25,
    );
    var height = activeWordLabels.isEmpty
        ? _measureWrapped(activeText, activeStyle!, maxWidth, 0)
        : // The word-by-word line is a Wrap, and a Wrap keeps trailing spaces
          // inside the run where a paragraph hangs them over the edge — so
          // simulate the Wrap instead of measuring the text as one paragraph.
          _wordWrapHeight(activeWordLabels, activeStyle!, maxWidth);
    if (!showThreeLines) return height;

    height += _blockLineGap * 2;
    final subStyle = textTheme.bodyMedium?.copyWith(
      fontFamily: isRtl ? 'Vazirmatn' : null,
      fontSize: _secondarySize(size),
      fontWeight: FontWeight.w600,
      height: 1.25,
    );
    height += _secondaryHeight(
      prevText ?? '',
      subStyle!,
      maxWidth,
      size,
      secondaryCap,
    );
    height += _secondaryHeight(
      nextText ?? '',
      subStyle,
      maxWidth,
      size,
      secondaryCap,
    );
    return height;
  }

  double _secondaryHeight(
    String text,
    TextStyle style,
    double maxWidth,
    double emptyHeight,
    int maxLines,
  ) {
    final trimmed = text.trim();
    // Mirrors _buildSecondaryLine: an empty neighbour reserves one active line.
    if (trimmed.isEmpty) return emptyHeight;
    return _measureWrapped(trimmed, style, maxWidth, 0, maxLines: maxLines);
  }

  /// The word labels exactly as [_OverlayWordByWordLine] renders them (trailing
  /// space on every word), cached per line so a lyric frame never re-allocates.
  List<String> _wordLabels(LyricLine line) {
    if (identical(line, _labelLine) && _labels.isNotEmpty) return _labels;
    _labelLine = line;
    return _labels = [
      for (final w in line.words) w.text.endsWith(' ') ? w.text : '${w.text} ',
    ];
  }

  /// Height of the word-by-word Wrap, simulating RenderWrap's greedy packing:
  /// trailing spaces count against the run (a Wrap hangs none of them over the
  /// edge, unlike a paragraph), and a word wider than the box wraps inside its
  /// own child. So a long line grows runs here and the block shrinks to match,
  /// instead of the tail being cut off.
  double _wordWrapHeight(
    List<String> labels,
    TextStyle style,
    double maxWidth,
  ) {
    if (labels.isEmpty) return 0;
    // Half a pixel shy of the box: the engine rounds each child's width up to the
    // device pixel grid, so an exact-fit run can still be one child too wide.
    final fitWidth = maxWidth - 0.5;
    final painter = TextPainter(textDirection: TextDirection.ltr);
    // Run height measured, not fontSize * height: what the engine reports for a
    // single-line Text is what each Wrap run actually occupies.
    painter.text = TextSpan(text: labels.first, style: style);
    painter.layout();
    final lineHeight = painter.height;
    var runs = 1;
    var x = 0.0;
    for (final label in labels) {
      painter.text = TextSpan(text: label, style: style);
      painter.layout();
      var width = painter.width;
      var inner = 1;
      if (width > fitWidth) {
        inner = (width / fitWidth).ceil();
        width = fitWidth;
      }
      if (x > 0 && x + width > fitWidth) {
        runs++;
        x = width;
      } else {
        x += width;
      }
      runs += inner - 1;
    }
    painter.dispose();
    return runs * lineHeight + (runs - 1) * _wordRunSpacing;
  }

  double _measureWrapped(
    String text,
    TextStyle style,
    double maxWidth,
    double extraPerBreak, {
    int? maxLines,
  }) {
    final painter = TextPainter(
      text: TextSpan(text: text, style: style),
      textDirection: RtlHelper.isRtl(text)
          ? TextDirection.rtl
          : TextDirection.ltr,
      textAlign: TextAlign.center,
      maxLines: maxLines,
    )..layout(maxWidth: maxWidth);
    final runs = painter.computeLineMetrics().length;
    final height = painter.height + extraPerBreak * (runs > 1 ? runs - 1 : 0);
    painter.dispose();
    return height;
  }

  Widget _buildLyricsContent(
    BuildContext context,
    ColorScheme scheme,
    TextTheme textTheme,
    Color fgBase,
    bool isTransparent,
    double fontSize,
    double progress,
    bool showThreeLines,
    double maxWidth,
    double maxHeight,
  ) {
    if (_title == null) {
      return Text(
        'Waiting for music...',
        style: textTheme.bodyMedium?.copyWith(
          color: fgBase.withValues(alpha: 0.7),
        ),
      );
    }

    if (_isFetching) {
      return const SizedBox(
        width: 22,
        height: 22,
        child: CircularProgressIndicator(strokeWidth: 2.5),
      );
    }

    final parsed = _parsedLyrics;
    if (parsed == null || parsed.lines.isEmpty) {
      return Text(
        'No synced lyrics for this track',
        textAlign: TextAlign.center,
        style: textTheme.bodySmall?.copyWith(
          color: fgBase.withValues(alpha: 0.7),
        ),
      );
    }

    final lines = parsed.lines;
    int displayIndex = _activeLineIndex;
    if (parsed.syncType == LyricsSyncType.plain) {
      displayIndex = (progress * (lines.length - 1)).round().clamp(
        0,
        lines.length - 1,
      );
    } else if (displayIndex < 0) {
      displayIndex = 0;
    }

    final isBeforeStart =
        parsed.syncType != LyricsSyncType.plain && _activeLineIndex < 0;

    final prevLine = (!isBeforeStart && displayIndex > 0)
        ? lines[displayIndex - 1]
        : null;
    final currentLine = lines[displayIndex];
    final nextLine = (displayIndex + 1 < lines.length)
        ? lines[displayIndex + 1]
        : null;

    final isRtl = RtlHelper.isRtl(currentLine.text);

    // A long line must never be cut off or turned into "…": the whole block
    // (previous + active + next) is measured against the window and the font
    // scaled down until it fits, so text wraps freely instead of clipping.
    final fitted = _fitLyricBlock(
      textTheme: textTheme,
      activeText: (isBeforeStart || currentLine.text.isEmpty)
          ? '•••'
          : currentLine.text,
      activeWordLine: (!isBeforeStart && currentLine.hasWords)
          ? currentLine
          : null,
      prevText: showThreeLines ? (prevLine?.text ?? '') : null,
      nextText: showThreeLines
          ? (isBeforeStart ? currentLine.text : (nextLine?.text ?? ''))
          : null,
      maxWidth: maxWidth,
      maxHeight: maxHeight,
      startSize: fontSize,
      isRtl: isRtl,
      showThreeLines: showThreeLines,
    );
    final activeSize = fitted.size;
    final subRuns = fitted.cap;

    Widget activeWidget;
    if (isBeforeStart) {
      activeWidget = Text(
        '•••',
        textAlign: TextAlign.center,
        style: textTheme.titleLarge?.copyWith(
          fontSize: activeSize,
          fontWeight: FontWeight.w800,
          color: scheme.primary.withValues(alpha: 0.8),
        ),
      );
    } else if (currentLine.hasWords) {
      activeWidget = _OverlayWordByWordLine(
        line: currentLine,
        live: _livePosition,
        fontSize: activeSize,
        isRtl: isRtl,
        inactiveColor: fgBase.withValues(alpha: 0.4),
        isTransparent: isTransparent,
      );
    } else {
      activeWidget = Wrap(
        alignment: WrapAlignment.center,
        children: [
          Text(
            currentLine.text.isEmpty ? '•••' : currentLine.text,
            textDirection: isRtl ? TextDirection.rtl : TextDirection.ltr,
            textAlign: TextAlign.center,
            softWrap: true,
            style: textTheme.titleLarge?.copyWith(
              fontFamily: isRtl ? 'Vazirmatn' : null,
              fontSize: activeSize,
              fontWeight: FontWeight.w800,
              color: scheme.primary,
              height: 1.25,
              shadows: [
                Shadow(
                  color: isTransparent
                      ? Colors.black87
                      : scheme.primary.withValues(alpha: 0.35),
                  blurRadius: isTransparent ? 10 : 12,
                  offset: isTransparent ? const Offset(0, 1.5) : Offset.zero,
                ),
              ],
            ),
          ),
        ],
      );
    }

    final activeKey = ValueKey(
      'overlay_3line_${isBeforeStart ? -1 : displayIndex}',
    );

    return AnimatedSwitcher(
      duration: const Duration(milliseconds: 360),
      switchInCurve: Curves.easeOutCubic,
      switchOutCurve: Curves.easeInCubic,
      layoutBuilder: (currentChild, previousChildren) {
        return Stack(
          alignment: Alignment.center,
          clipBehavior: Clip.hardEdge,
          children: [
            ...previousChildren,
            if (currentChild != null) currentChild,
          ],
        );
      },
      transitionBuilder: (child, animation) {
        final isIncoming = child.key == activeKey;
        final offsetTween = isIncoming
            ? Tween<Offset>(
                begin: Offset(0, 0.32 * _slideDirection),
                end: Offset.zero,
              )
            : Tween<Offset>(
                begin: Offset(0, -0.32 * _slideDirection),
                end: Offset.zero,
              );

        return FadeTransition(
          opacity: animation,
          child: SlideTransition(
            position: offsetTween.animate(animation),
            child: ScaleTransition(
              scale: Tween<double>(begin: 0.95, end: 1.0).animate(animation),
              child: child,
            ),
          ),
        );
      },
      child: KeyedSubtree(
        key: activeKey,
        child: SingleChildScrollView(
          physics: const NeverScrollableScrollPhysics(),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            mainAxisAlignment: MainAxisAlignment.center,
            children: [
              if (showThreeLines) ...[
                _buildSecondaryLine(
                  prevLine?.text ?? '',
                  textTheme,
                  fgBase,
                  isTransparent,
                  activeSize,
                  0.36,
                  subRuns,
                ),
                const SizedBox(height: 6),
              ],
              activeWidget,
              if (showThreeLines) ...[
                const SizedBox(height: 6),
                _buildSecondaryLine(
                  (isBeforeStart ? currentLine.text : nextLine?.text) ?? '',
                  textTheme,
                  fgBase,
                  isTransparent,
                  activeSize,
                  0.52,
                  subRuns,
                ),
              ],
            ],
          ),
        ),
      ),
    );
  }
}

class _MiniResizeChip extends StatelessWidget {
  final String label;
  final bool active;
  final VoidCallback onTap;

  const _MiniResizeChip({
    required this.label,
    this.active = false,
    required this.onTap,
  });

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    return GestureDetector(
      onTap: onTap,
      child: Container(
        padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 3),
        decoration: BoxDecoration(
          color: active
              ? scheme.primaryContainer
              : scheme.surfaceContainerHighest.withValues(alpha: 0.85),
          borderRadius: BorderRadius.circular(8),
        ),
        child: Text(
          label,
          style: Theme.of(context).textTheme.labelSmall?.copyWith(
            fontSize: 10.5,
            fontWeight: FontWeight.bold,
            color: active ? scheme.onPrimaryContainer : scheme.onSurfaceVariant,
          ),
        ),
      ),
    );
  }
}

class _OverlayWordByWordLine extends StatelessWidget {
  final LyricLine line;
  final ValueListenable<Duration> live;
  final double fontSize;
  final bool isRtl;
  final Color inactiveColor;
  final bool isTransparent;

  const _OverlayWordByWordLine({
    required this.line,
    required this.live,
    required this.fontSize,
    required this.isRtl,
    required this.inactiveColor,
    required this.isTransparent,
  });

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final baseStyle = Theme.of(context).textTheme.titleLarge?.copyWith(
      fontFamily: isRtl ? 'Vazirmatn' : null,
      fontSize: fontSize,
      fontWeight: FontWeight.w800,
      height: 1.25,
    );

    final words = line.words;
    return Directionality(
      textDirection: isRtl ? TextDirection.rtl : TextDirection.ltr,
      child: Wrap(
        alignment: WrapAlignment.center,
        spacing: 0,
        runSpacing: 4,
        children: [
          for (var i = 0; i < words.length; i++)
            _OverlayAnimatedWord(
              word: words[i],
              isLast: i == words.length - 1,
              live: live,
              baseStyle: baseStyle,
              activeColor: scheme.primary,
              inactiveColor: inactiveColor,
              isRtl: isRtl,
              isTransparent: isTransparent,
              fontSize: fontSize,
            ),
        ],
      ),
    );
  }
}

/// One word in the overlay's active lyric line. It listens to the shared
/// position notifier directly and only calls setState while the word is being
/// sung, so inactive and completed words cost nothing per tick. The fill edge
/// is feathered with a bright leading glint and the whole word drifts up very
/// slightly on a bell curve, giving the sweep a smooth, continuous motion
/// instead of switching styles at word boundaries.
class _OverlayAnimatedWord extends StatefulWidget {
  final LyricWord word;
  final bool isLast;
  final ValueListenable<Duration> live;
  final TextStyle? baseStyle;
  final Color activeColor;
  final Color inactiveColor;
  final bool isRtl;
  final bool isTransparent;
  final double fontSize;

  const _OverlayAnimatedWord({
    required this.word,
    required this.isLast,
    required this.live,
    required this.baseStyle,
    required this.activeColor,
    required this.inactiveColor,
    required this.isRtl,
    required this.isTransparent,
    required this.fontSize,
  });

  @override
  State<_OverlayAnimatedWord> createState() => _OverlayAnimatedWordState();
}

class _OverlayAnimatedWordState extends State<_OverlayAnimatedWord> {
  double _progress = 0.0;
  bool _isSinging = false;

  @override
  void initState() {
    super.initState();
    widget.live.addListener(_onPositionChanged);
    _progress = _computeProgress();
    _isSinging = _progress > 0.0 && _progress < 1.0;
  }

  @override
  void didUpdateWidget(covariant _OverlayAnimatedWord oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.live != widget.live) {
      oldWidget.live.removeListener(_onPositionChanged);
      widget.live.addListener(_onPositionChanged);
    }
    if (oldWidget.word != widget.word ||
        oldWidget.live != widget.live ||
        oldWidget.isLast != widget.isLast ||
        oldWidget.isTransparent != widget.isTransparent) {
      _progress = _computeProgress();
      _isSinging = _progress > 0.0 && _progress < 1.0;
    }
  }

  @override
  void dispose() {
    widget.live.removeListener(_onPositionChanged);
    super.dispose();
  }

  double _computeProgress() {
    final totalMs = (widget.word.endTime - widget.word.startTime).inMilliseconds
        .clamp(1, 60000);
    final elapsedMs =
        (widget.live.value - widget.word.startTime).inMilliseconds;
    return (elapsedMs / totalMs).clamp(0.0, 1.0);
  }

  void _onPositionChanged() {
    final progress = _computeProgress();
    final singing = progress > 0.0 && progress < 1.0;
    if (!singing && !_isSinging) return;
    setState(() {
      _progress = progress;
      _isSinging = singing;
    });
  }

  @override
  Widget build(BuildContext context) {
    final label = widget.isLast
        ? widget.word.text.trimRight()
        : (widget.word.text.endsWith(' ')
              ? widget.word.text
              : '${widget.word.text} ');
    if (label.isEmpty) return const SizedBox.shrink();

    final isTransparent = widget.isTransparent;
    final inactiveShadows = isTransparent
        ? const [
            Shadow(color: Colors.black87, blurRadius: 8, offset: Offset(0, 1)),
          ]
        : null;
    final activeShadows = [
      Shadow(
        color: isTransparent
            ? Colors.black87
            : widget.activeColor.withValues(alpha: 0.45),
        blurRadius: isTransparent ? 10 : 12,
        offset: isTransparent ? const Offset(0, 1.5) : Offset.zero,
      ),
    ];

    Widget styled(String text, {required bool active}) {
      return Text(
        text,
        style: widget.baseStyle?.copyWith(
          color: active ? widget.activeColor : widget.inactiveColor,
          shadows: active ? activeShadows : inactiveShadows,
        ),
      );
    }

    final progress = _progress;
    if (progress <= 0.0) return styled(label, active: false);
    if (progress >= 1.0) return styled(label, active: true);

    final wave = math.sin(progress * math.pi);
    final bell = wave * wave;
    final highlight = Color.lerp(
      widget.activeColor,
      Colors.white,
      (isTransparent ? 0.16 : 0.38) * wave,
    )!;
    final start = (progress - 0.14).clamp(0.0, 1.0);
    final end = (progress + 0.06).clamp(0.0, 1.0);

    final swept = ShaderMask(
      blendMode: BlendMode.srcIn,
      shaderCallback: (bounds) {
        return LinearGradient(
          begin: widget.isRtl ? Alignment.centerRight : Alignment.centerLeft,
          end: widget.isRtl ? Alignment.centerLeft : Alignment.centerRight,
          stops: [0.0, start, progress, end, 1.0],
          colors: [
            widget.activeColor,
            widget.activeColor,
            highlight,
            widget.inactiveColor,
            widget.inactiveColor,
          ],
        ).createShader(bounds);
      },
      child: styled(label, active: true),
    );

    return Transform.translate(
      offset: Offset(0, -widget.fontSize * 0.04 * bell),
      child: Transform.scale(
        scale: 1.0 + 0.025 * bell,
        alignment: Alignment.bottomCenter,
        child: swept,
      ),
    );
  }
}
