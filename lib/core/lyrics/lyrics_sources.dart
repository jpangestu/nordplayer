import 'dart:convert';
import 'dart:io';

import 'package:haudiotagger/haudiotagger.dart';
import 'package:nordplayer/core/audio/audio.dart';
import 'package:nordplayer/core/lyrics/lrc_parser.dart';
import 'package:nordplayer/core/lyrics/lyrics_models.dart';
import 'package:nordplayer/core/lyrics/ttml_parser.dart';
import 'package:path/path.dart' as p;

final RegExp _remoteSchemeRegex = RegExp(r'^[a-zA-Z][a-zA-Z0-9+.-]+://');

const List<String> _customLyricsTagKeys = ['syncedlyrics', 'lyrics', 'unsyncedlyrics'];

/// Abstraction over a single lyrics provider (local files, embedded tags, or online APIs).
abstract interface class LyricsSource {
  /// Human-readable source identifier surfaced on [LyricsDocument.source].
  String get name;

  /// Attempts to fetch and parse lyrics for [track], returning `null` if unavailable.
  Future<LyricsDocument?> fetch(AudioTrack track);
}

/// Reads local `.ttml` and `.lrc` files stored alongside local audio tracks.
///
/// Prefers higher sync granularity (`word > line > plain`).
final class const LocalFileLyricsSource() implements LyricsSource {
  @override
  String get name => 'Local file';

  @override
  Future<LyricsDocument?> fetch(AudioTrack track) async {
    final filePath = _resolveLocalFilePath(track.uri);
    if (filePath == null) return null;

    final ttmlDoc = await _readLocalFile(
      p.setExtension(filePath, '.ttml'),
      (raw) => parseTtmlLyrics(raw, source: 'Local .ttml'),
    );
    if (ttmlDoc != null && ttmlDoc.syncType == LyricsSyncType.word) return ttmlDoc;

    final lrcDoc = await _readLocalFile(
      p.setExtension(filePath, '.lrc'),
      (raw) => parseLyrics(raw, source: 'Local .lrc'),
    );
    if (ttmlDoc == null) return lrcDoc;
    if (lrcDoc == null) return ttmlDoc;
    return lrcDoc.syncType.index > ttmlDoc.syncType.index ? lrcDoc : ttmlDoc;
  }

  Future<LyricsDocument?> _readLocalFile(
    String path,
    LyricsDocument Function(String raw) parse,
  ) async {
    final file = File(path);
    try {
      if (!await file.exists()) return null;
      final bytes = await file.readAsBytes();
      if (bytes.isEmpty) return null;
      final raw = const Utf8Decoder(allowMalformed: true).convert(bytes);
      final doc = parse(raw);
      return doc.isEmpty ? null : doc;
    } on Object {
      return null;
    }
  }
}

/// Reads embedded lyrics tags from local audio files via `haudiotagger`.
final class const EmbeddedTagLyricsSource() implements LyricsSource {
  @override
  String get name => 'Embedded tag';

  @override
  Future<LyricsDocument?> fetch(AudioTrack track) async {
    final filePath = _resolveLocalFilePath(track.uri);
    if (filePath == null) return null;

    try {
      if (!await File(filePath).exists()) return null;
    } on Object {
      return null;
    }

    String? raw;
    try {
      raw = await Haudiotagger.readField(filePath, TagField.lyrics);
    } on Object {
      // Container may lack standard lyrics field; fall through to custom tag lookup.
    }

    if (raw == null || raw.trim().isEmpty) {
      try {
        final customTags = await Haudiotagger.getCustomTags(filePath);
        final lower = {
          for (final entry in customTags.entries) entry.key.toLowerCase(): entry.value,
        };
        for (final key in _customLyricsTagKeys) {
          final value = lower[key];
          if (value != null && value.trim().isNotEmpty) {
            raw = value;
            break;
          }
        }
      } on Object {
        return null;
      }
    }

    if (raw == null || raw.trim().isEmpty) return null;
    final doc = parseLyrics(raw, source: name);
    return doc.isEmpty ? null : doc;
  }
}

String? _resolveLocalFilePath(String uri) {
  if (uri.isEmpty) return null;
  if (uri.startsWith('file://')) {
    final parsed = Uri.tryParse(uri);
    if (parsed == null) return null;
    try {
      return p.normalize(parsed.toFilePath());
    } on UnsupportedError {
      return null;
    }
  }
  if (_remoteSchemeRegex.hasMatch(uri)) return null;
  return p.normalize(uri);
}
