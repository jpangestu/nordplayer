import 'package:flutter/foundation.dart';
import 'package:flutter/painting.dart' show ImageProvider;
import 'package:path/path.dart' as p;

/// Playback repeat mode.
enum PlaybackRepeatMode { off, all, one }

/// Gapless playback policy across track boundaries.
enum AudioGaplessMode {
  /// Close and reopen the audio output between tracks.
  off,

  /// Keep output open in the first track's format, resampling subsequent tracks.
  yes,

  /// Prevent underruns while allowing format switches (recommended for mixed formats).
  weak,
}

/// ReplayGain loudness normalization mode.
enum AudioReplayGainMode { off, track, album }

/// High-level playback lifecycle state.
enum PlaybackStatus { idle, loading, buffering, playing, paused, completed, error }

/// Immutable audio track model decoupled from any concrete audio backend.
@immutable
final class const AudioTrack({
  /// Stable identifier for this track (defaults to normalized URI/path until a library DB exists).
  required final String id,

  /// File path or stream URI passed to the audio backend.
  required final String uri,

  /// Track title, if known.
  final String? title,

  /// Track artist, if known.
  final String? artist,

  /// Track album, if known.
  final String? album,

  /// Known track duration, if available.
  final Duration? duration,

  /// Resolved album artwork provider, if available.
  final ImageProvider? artwork,
}) {
  /// Creates an [AudioTrack] from a local filesystem [filePath].
  factory fromFilePath(
    String filePath, {
    String? id,
    String? title,
    String? artist,
    String? album,
    Duration? duration,
    ImageProvider? artwork,
  }) {
    final normalized = p.normalize(filePath);
    return AudioTrack(
      id: id ?? normalized,
      uri: normalized,
      title: title,
      artist: artist,
      album: album,
      duration: duration,
      artwork: artwork,
    );
  }

  /// Best-effort display title, falling back to the filename without extension.
  String get displayTitle {
    final t = title?.trim();
    if (t != null && t.isNotEmpty) return t;
    final base = p.basenameWithoutExtension(uri);
    return base.isNotEmpty ? base : uri;
  }

  /// Best-effort display artist, or empty string when unknown.
  String get displayArtist => artist?.trim() ?? '';

  /// Best-effort display album, or `null` when unknown.
  String? get displayAlbum {
    final a = album?.trim();
    return (a != null && a.isNotEmpty) ? a : null;
  }

  AudioTrack copyWith({
    String? id,
    String? uri,
    String? title,
    String? artist,
    String? album,
    Duration? duration,
    ImageProvider? artwork,
    bool clearArtwork = false,
  }) {
    return AudioTrack(
      id: id ?? this.id,
      uri: uri ?? this.uri,
      title: title ?? this.title,
      artist: artist ?? this.artist,
      album: album ?? this.album,
      duration: duration ?? this.duration,
      artwork: clearArtwork ? null : (artwork ?? this.artwork),
    );
  }

  @override
  bool operator ==(Object other) =>
      identical(this, other) ||
      other is AudioTrack &&
          runtimeType == other.runtimeType &&
          id == other.id &&
          uri == other.uri &&
          title == other.title &&
          artist == other.artist &&
          album == other.album &&
          duration == other.duration &&
          artwork == other.artwork;

  @override
  int get hashCode => Object.hash(id, uri, title, artist, album, duration, artwork);

  @override
  String toString() => 'AudioTrack(id: $id, title: $displayTitle, artist: $displayArtist)';
}

/// Tags and embedded artwork extracted by the audio backend from the currently loaded file.
@immutable
final class const TrackMetadataSnapshot({
  final String? sourceUri,
  final String? title,
  final String? artist,
  final String? album,
  final ImageProvider? artwork,
  final String fallbackTitle = '',
}) {
  static const TrackMetadataSnapshot empty = TrackMetadataSnapshot();

  @override
  bool operator ==(Object other) =>
      identical(this, other) ||
      other is TrackMetadataSnapshot &&
          runtimeType == other.runtimeType &&
          sourceUri == other.sourceUri &&
          title == other.title &&
          artist == other.artist &&
          album == other.album &&
          artwork == other.artwork &&
          fallbackTitle == other.fallbackTitle;

  @override
  int get hashCode => Object.hash(sourceUri, title, artist, album, artwork, fallbackTitle);
}

/// Snapshot of the active playback queue in current playback order.
@immutable
final class const PlaybackQueueSnapshot({
  required final List<AudioTrack> items,

  /// Index of the active track in [items], or `-1` when no track is active.
  required final int currentIndex,
}) {
  static const PlaybackQueueSnapshot empty = PlaybackQueueSnapshot(
    items: <AudioTrack>[],
    currentIndex: -1,
  );

  bool get isEmpty => items.isEmpty;
  bool get isNotEmpty => items.isNotEmpty;
  int get length => items.length;

  /// Currently active track, or `null` when empty or inactive.
  AudioTrack? get currentTrack =>
      currentIndex >= 0 && currentIndex < items.length ? items[currentIndex] : null;

  @override
  bool operator ==(Object other) =>
      identical(this, other) ||
      other is PlaybackQueueSnapshot &&
          runtimeType == other.runtimeType &&
          currentIndex == other.currentIndex &&
          listEquals(items, other.items);

  @override
  int get hashCode => Object.hash(currentIndex, Object.hashAll(items));
}

/// Audio output device descriptor.
@immutable
final class const AudioDeviceInfo({required final String name, required final String description}) {
  static const AudioDeviceInfo auto = AudioDeviceInfo(name: 'auto', description: 'Auto');

  @override
  bool operator ==(Object other) =>
      identical(this, other) ||
      other is AudioDeviceInfo && runtimeType == other.runtimeType && name == other.name;

  @override
  int get hashCode => name.hashCode;

  @override
  String toString() => 'AudioDeviceInfo($name, "$description")';
}

/// Domain error surfaced by the audio backend.
@immutable
final class const PlaybackError({
  required final String message,
  final int? code,
  final bool isFatal = false,
  final Object? cause,
}) {
  @override
  bool operator ==(Object other) =>
      identical(this, other) ||
      other is PlaybackError &&
          runtimeType == other.runtimeType &&
          message == other.message &&
          code == other.code &&
          isFatal == other.isFatal;

  @override
  int get hashCode => Object.hash(message, code, isFatal);

  @override
  String toString() => 'PlaybackError(message: $message, code: $code, isFatal: $isFatal)';
}

/// OS media-session commands forwarded from the backend to [PlaybackController].
sealed class const BackendMediaCommand();

final class const BackendMediaCommandNext() extends BackendMediaCommand;

final class const BackendMediaCommandPrevious() extends BackendMediaCommand;

final class const BackendMediaCommandStop() extends BackendMediaCommand;

final class const BackendMediaCommandLike() extends BackendMediaCommand;

// ====== Audio Backend Contract ===================================================================

/// Minimal, backend-agnostic audio playback contract.
///
/// Intentionally knows nothing about playlists, shuffle order, repeat-all, or UI. Any concrete
/// backend (e.g. `mpv_audio_kit`, `media_kit`, or a custom Rust engine) only needs to play a
/// single track and optionally preload the next track for gapless transitions.
abstract interface class AudioBackend {
  /// Initializes the audio engine and OS media session. Idempotent.
  Future<void> initialize();

  /// Tears down native resources and closes streams. Idempotent.
  Future<void> dispose();

  // ====== Track Loading & Gapless Lookahead ======================================================

  /// Loads [track] as the active track and optionally starts playback.
  Future<void> load(AudioTrack track, {bool play = true});

  /// Preloads [track] as the upcoming track for gapless transition, or clears any preloaded track
  /// when `null`. Must not interrupt playback of the currently active track.
  Future<void> preloadNext(AudioTrack? track);

  // ====== Transport ==============================================================================

  Future<void> play();
  Future<void> pause();
  Future<void> stop();
  Future<void> seek(Duration position);

  // ====== Audio Output & Basic Playback Options ==================================================

  Future<void> setVolume(double volume);
  Future<void> setMuted(bool muted);

  /// Enables or disables seamless looping of the currently loaded track (`PlaybackRepeatMode.one`).
  Future<void> setLoopSingle(bool enabled);
  Future<void> setGapless(AudioGaplessMode mode);
  Future<void> setReplayGain(AudioReplayGainMode mode);
  Future<void> setAudioDevice(String deviceName);
  Future<void> setMediaSessionFavorite(bool isFavorite);

  // ====== Streams ================================================================================

  Stream<Duration> get positionStream;
  Stream<Duration> get durationStream;
  Stream<Duration> get bufferedStream;

  /// Stable user-intent-to-play stream (does not flicker during seeks or buffering).
  Stream<bool> get playingStream;
  Stream<PlaybackStatus> get statusStream;
  Stream<double> get volumeStream;
  Stream<bool> get mutedStream;

  /// Emits when the backend seamlessly auto-advances from the active track to the preloaded track.
  Stream<AudioTrack> get autoAdvancedStream;

  /// Emits tags and embedded artwork extracted by the backend from the active track.
  Stream<TrackMetadataSnapshot> get trackMetadataStream;
  Stream<List<AudioDeviceInfo>> get audioDevicesStream;
  Stream<PlaybackError> get errorStream;
  Stream<BackendMediaCommand> get mediaCommandStream;
}
