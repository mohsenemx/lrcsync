import 'dart:typed_data';

class TrackInfo {
  final String title;
  final String artist;
  final String album;
  final int? albumId;
  final Duration duration;
  final int positionMs;
  final bool isPlaying;
  final double playbackSpeed;
  final int timestampEpochMs;
  final String? filePath;
  final String? playerPackage;
  final Uint8List? artBytes;
  final bool hasLocalLrc;
  final String? localLrcType; // 'eLRC', 'LRC', or 'Plain'
  const TrackInfo({
    required this.title,
    required this.artist,
    required this.album,
    required this.duration,
    this.albumId,
    this.positionMs = 0,
    this.isPlaying = false,
    this.playbackSpeed = 1.0,
    this.timestampEpochMs = 0,
    this.filePath,
    this.playerPackage,
    this.artBytes,
    this.hasLocalLrc = false,
    this.localLrcType,
  });

  /// Stable key for the active track's identity, excluding playback fields
  /// (position, timestamp) that change on every state update.
  String get identityKey => [
    title,
    artist,
    album,
    albumId?.toString() ?? '',
    filePath ?? '',
    playerPackage ?? '',
  ].join('\u0000');

  /// Player packages that stream from remote services even when a matching
  /// local audio file happens to exist in MediaStore.
  static const List<String> _streamingPackageHints = [
    'spotify',
    'youtube',
    'telegram',
    'nekogram',
    'soundcloud',
    'apple.android.music',
    'deezer',
    'tidal',
    'amazon.mp3',
    'jiosaavn',
    'saavn',
    'gaana',
  ];

  bool get _isStreamingApp {
    final pkg = (playerPackage ?? '').toLowerCase();
    return pkg.isNotEmpty &&
        _streamingPackageHints.any((hint) => pkg.contains(hint));
  }

  /// True when the song is not in local MediaStore (e.g. Spotify, YT Music,
  /// Telegram), even if a same-title local track was matched for cover art.
  bool get isStreamingOrExternal =>
      _isStreamingApp || filePath == null || filePath!.isEmpty;

  /// Friendly display name of the source player app
  String get sourceAppName {
    final pkg = (playerPackage ?? '').toLowerCase();
    if (pkg.contains('spotify')) return 'Spotify';
    if (pkg.contains('youtube.music') ||
        pkg.contains('vanced.android.apps.youtube.music')) {
      return 'YouTube Music';
    }
    if (pkg.contains('youtube')) return 'YouTube';
    if (pkg.contains('telegram') ||
        pkg.contains('nekogram') ||
        pkg.contains('plus')) {
      return 'Telegram';
    }
    if (pkg.contains('soundcloud')) return 'SoundCloud';
    if (pkg.contains('apple.android.music')) return 'Apple Music';
    if (pkg.contains('deezer')) return 'Deezer';
    if (pkg.contains('tidal')) return 'Tidal';
    if (pkg.contains('musicolet')) return 'Musicolet';
    if (pkg.contains('poweramp')) return 'Poweramp';
    if (pkg.isNotEmpty) {
      final parts = pkg.split('.');
      final last = parts.last;
      return last[0].toUpperCase() + last.substring(1);
    }
    return isStreamingOrExternal ? 'Streaming App' : 'Local Player';
  }

  factory TrackInfo.fromMap(Map<dynamic, dynamic> map) {
    final durationMs = (map['durationMs'] as num?)?.toInt() ?? 0;
    final rawArtist = (map['artist'] as String?)?.trim() ?? '';
    final rawAlbum = (map['album'] as String?)?.trim() ?? '';

    return TrackInfo(
      title: (map['title'] as String?)?.trim().isNotEmpty == true
          ? (map['title'] as String).trim()
          : 'Unknown Title',
      artist: rawArtist.isNotEmpty && rawArtist != '<unknown>'
          ? rawArtist
          : 'Unknown Artist',
      album: rawAlbum.isNotEmpty && rawAlbum != '<unknown>'
          ? rawAlbum
          : 'Unknown Album',
      albumId: (map['albumId'] as num?)?.toInt(),
      duration: Duration(milliseconds: durationMs > 0 ? durationMs : 0),
      positionMs: (map['positionMs'] as num?)?.toInt() ?? 0,
      isPlaying: (map['isPlaying'] as bool?) ?? false,
      playbackSpeed: (map['playbackSpeed'] as num?)?.toDouble() ?? 1.0,
      timestampEpochMs:
          (map['timestampEpochMs'] as num?)?.toInt() ??
          DateTime.now().millisecondsSinceEpoch,
      filePath: map['filePath'] as String?,
      playerPackage: map['playerPackage'] as String?,
      artBytes: map['artBytes'] as Uint8List?,
      hasLocalLrc: (map['hasLocalLrc'] as bool?) ?? false,
      localLrcType: map['localLrcType'] as String?,
    );
  }

  Duration get estimatedLivePosition {
    if (!isPlaying || timestampEpochMs <= 0) {
      return Duration(
        milliseconds: positionMs.clamp(
          0,
          duration.inMilliseconds > 0 ? duration.inMilliseconds : 86400000,
        ),
      );
    }
    final elapsed = DateTime.now().millisecondsSinceEpoch - timestampEpochMs;
    final extrapolated = positionMs + (elapsed * playbackSpeed).round();
    final maxMs = duration.inMilliseconds > 0
        ? duration.inMilliseconds
        : 86400000;
    return Duration(milliseconds: extrapolated.clamp(0, maxMs));
  }

  TrackInfo copyWith({
    String? title,
    String? artist,
    String? album,
    int? positionMs,
    bool? isPlaying,
    int? timestampEpochMs,
    bool? hasLocalLrc,
    String? localLrcType,
  }) {
    return TrackInfo(
      title: title ?? this.title,
      artist: artist ?? this.artist,
      album: album ?? this.album,
      albumId: albumId,
      duration: duration,
      positionMs: positionMs ?? this.positionMs,
      isPlaying: isPlaying ?? this.isPlaying,
      playbackSpeed: playbackSpeed,
      timestampEpochMs: timestampEpochMs ?? this.timestampEpochMs,
      filePath: filePath,
      playerPackage: playerPackage,
      artBytes: artBytes,
      hasLocalLrc: hasLocalLrc ?? this.hasLocalLrc,
      localLrcType: localLrcType ?? this.localLrcType,
    );
  }

  String? get expectedLrcPath {
    if (filePath == null || filePath!.isEmpty) return null;
    final lastDot = filePath!.lastIndexOf('.');
    if (lastDot == -1) return '${filePath!}.lrc';
    return '${filePath!.substring(0, lastDot)}.lrc';
  }

  String get formattedDuration {
    final minutes = duration.inMinutes;
    final seconds = (duration.inSeconds % 60).toString().padLeft(2, '0');
    return '$minutes:$seconds';
  }
}
