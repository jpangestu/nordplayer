import 'dart:convert';
import 'dart:io';

import 'package:haudiotagger/haudiotagger.dart';
import 'package:nordplayer/core/audio/audio.dart';
import 'package:nordplayer/core/lyrics/lyrics_models.dart';
import 'package:nordplayer/core/lyrics/parser/lrc_parser.dart';
import 'package:nordplayer/core/lyrics/parser/lyricsfile_parser.dart';
import 'package:nordplayer/core/lyrics/parser/ttml_parser.dart';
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

/// Reads local `.ttml`, `.lyricsfile.yaml`, and `.lrc` files stored alongside audio tracks.
///
/// Prefers higher sync granularity (`word > line > plain`) and explicit instrumental markers.
/// Ties between word-synced formats prefer `.ttml`, then `.lyricsfile.yaml`, then `.lrc`.
final class const LocalFileLyricsSource() implements LyricsSource {
  static const List<(String, LyricsDocument Function(String, {String? source}))> _formats = [
    ('.ttml', parseTtmlLyrics),
    ('.lyricsfile.yaml', parseLyricsfile),
    ('.lrc', parseLyrics),
  ];

  @override
  String get name => 'Local file';

  @override
  Future<LyricsDocument?> fetch(AudioTrack track) async {
    final filePath = resolveLocalFilePath(track.uri);
    if (filePath == null) return null;

    LyricsDocument? bestFallback;
    for (final (ext, parse) in _formats) {
      final doc = await _readLocalFile(p.setExtension(filePath, ext), parse, source: 'Local $ext');
      if (doc == null) continue;
      if (doc.syncType == LyricsSyncType.word || doc.isInstrumental) return doc;
      if (bestFallback == null || doc.syncType.index > bestFallback.syncType.index) {
        bestFallback = doc;
      }
    }
    return bestFallback;
  }

  /// Returns all valid local sidecar lyrics files found alongside [track], in priority order.
  Future<List<LyricsDocument>> fetchAll(AudioTrack track) async {
    final filePath = resolveLocalFilePath(track.uri);
    if (filePath == null) return const [];

    final results = <LyricsDocument>[];
    for (final (ext, parse) in _formats) {
      final doc = await _readLocalFile(
        p.setExtension(filePath, ext),
        parse,
        source: 'Local $ext',
      );
      if (doc != null) results.add(doc);
    }
    return results;
  }

  Future<LyricsDocument?> _readLocalFile(
    String path,
    LyricsDocument Function(String raw, {String? source}) parse, {
    required String source,
  }) async {
    final file = File(path);
    try {
      if (!await file.exists()) return null;
      final bytes = await file.readAsBytes();
      if (bytes.isEmpty) return null;
      final raw = const Utf8Decoder(allowMalformed: true).convert(bytes);
      final doc = parse(raw, source: source);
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
    final filePath = resolveLocalFilePath(track.uri);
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

/// Resolves a local file path from a raw path or `file://` URI, returning `null` for remote URIs.
String? resolveLocalFilePath(String uri) {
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
