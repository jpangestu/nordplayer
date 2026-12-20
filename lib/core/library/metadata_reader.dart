import 'dart:io';
import 'dart:typed_data';

import 'package:flutter/foundation.dart' show immutable;
import 'package:haudiotagger/haudiotagger.dart';
import 'package:nordplayer/core/library/library_scanner.dart';
import 'package:path/path.dart' as p;

/// Normalized metadata tags and optional embedded artwork extracted from an audio file.
@immutable
final class const ParsedTrackTags({
  final String? title,
  final String? artist,
  final String? album,
  final String? albumArtist,
  final int? trackNumber,
  final int? trackTotal,
  final int? discNumber,
  final int? discTotal,
  final int? year,
  final int durationMs = 0,
  final String? genre,
  final Uint8List? artworkBytes,
  final String? artworkMimeType,
});

/// Abstraction over audio tag extraction so [LibraryIndexer] stays testable without native I/O.
abstract interface class TagReader {
  /// Reads tags from [filePath], returning `null` if the file has no tags or cannot be parsed.
  Future<ParsedTrackTags?> readTags(String filePath);
}

/// Default [TagReader] backed by `haudiotagger` (Rust `lofty`).
final class const HaudiotaggerTagReader() implements TagReader {
  @override
  Future<ParsedTrackTags?> readTags(String filePath) async {
    try {
      final tag = await Haudiotagger.read(filePath);
      if (tag == null) return null;

      final picture = _selectPreferredPicture(tag.pictures);

      return ParsedTrackTags(
        title: tag.title,
        artist: tag.trackArtist,
        album: tag.album,
        albumArtist: tag.albumArtist,
        trackNumber: tag.trackNumber,
        trackTotal: tag.trackTotal,
        discNumber: tag.discNumber,
        discTotal: tag.discTotal,
        year: tag.year,
        durationMs: (tag.duration ?? 0) * 1000,
        genre: tag.genre,
        artworkBytes: picture?.bytes,
        artworkMimeType: switch (picture?.mimeType) {
          MimeType.png => 'image/png',
          MimeType.jpeg => 'image/jpeg',
          MimeType.gif => 'image/gif',
          MimeType.bmp => 'image/bmp',
          MimeType.tiff => 'image/tiff',
          null => null,
        },
      );
    } on Object {
      return null;
    }
  }
}

Picture? _selectPreferredPicture(List<Picture> pictures) {
  Picture? fallback;
  for (final picture in pictures) {
    if (picture.bytes.isEmpty) continue;
    if (picture.pictureType == PictureType.coverFront) return picture;
    fallback ??= picture;
  }
  return fallback;
}

// ====== Artist Parsing ===========================================================================

/// Compiles a case-insensitive regex for splitting multi-artist tags using [delimiters].
///
/// Longer delimiters match first and alphanumeric delimiters require word boundaries so tokens
/// like `ft` never split inside words such as `"Shift"` or `"After"`.
RegExp? buildArtistSeparatorRegex(List<String> delimiters) {
  final cleaned = [
    for (final d in delimiters)
      if (d.trim().isNotEmpty) d.trim(),
  ]..sort((a, b) => b.length.compareTo(a.length));
  if (cleaned.isEmpty) return null;

  final startsWithWordChar = RegExp(r'^\w');
  final endsWithWordChar = RegExp(r'\w$');
  final parts = <String>[];

  for (final delimiter in cleaned) {
    var part = RegExp.escape(delimiter);
    if (startsWithWordChar.hasMatch(delimiter)) part = '\\b$part';
    if (endsWithWordChar.hasMatch(delimiter)) part = '$part\\b';
    parts.add(part);
  }

  return RegExp('\\s*(?:${parts.join('|')})\\s*', caseSensitive: false);
}

/// Splits [rawArtist] into deduplicated display names while preserving billing order.
///
/// Entries matching [exclusions] (lowercased, trimmed) are kept intact.
List<String> splitArtists(
  String? rawArtist, {
  RegExp? separator,
  Set<String> exclusions = const {},
}) {
  final trimmed = rawArtist?.trim() ?? '';
  if (trimmed.isEmpty) return const ['Unknown Artist'];

  if (exclusions.contains(trimmed.toLowerCase())) {
    return [trimmed];
  }

  final rawParts = separator != null ? trimmed.split(separator) : [trimmed];
  final seen = <String>{};
  final names = <String>[];
  for (final part in rawParts) {
    final name = part.trim();
    if (name.isEmpty) continue;
    if (seen.add(name.toLowerCase())) {
      names.add(name);
    }
  }
  return names.isEmpty ? const ['Unknown Artist'] : names;
}

/// Returns whether [albumArtist] represents a compilation or multi-artist release.
bool isCompilationAlbumArtist(
  String albumArtist, {
  RegExp? separator,
  Set<String> exclusions = const {},
}) {
  final trimmed = albumArtist.trim();
  final lower = trimmed.toLowerCase();
  if (lower == 'various artists' || lower == 'various' || lower == 'soundtrack') {
    return true;
  }
  if (exclusions.contains(lower)) {
    return false;
  }
  return separator != null && separator.hasMatch(trimmed);
}

// ====== Artwork Cache ============================================================================

/// Writes embedded artwork bytes to [cacheDir] under a content-hashed filename and returns it.
///
/// Skips writing when an identical file already exists on disk. Returns `null` on empty input
/// or filesystem errors.
Future<String?> saveArtworkToCache(Directory cacheDir, Uint8List bytes, {String? mimeType}) async {
  if (bytes.isEmpty) return null;

  final ext = switch (mimeType?.toLowerCase()) {
    'image/png' => '.png',
    'image/webp' => '.webp',
    'image/gif' => '.gif',
    'image/bmp' => '.bmp',
    'image/tiff' => '.tiff',
    _ => '.jpg',
  };
  final fileName = '${hashBytesHex64(bytes)}_${bytes.length}$ext';
  final file = File(p.join(cacheDir.path, fileName));

  try {
    if (!await cacheDir.exists()) {
      await cacheDir.create(recursive: true);
    }
    if (!await file.exists()) {
      await file.writeAsBytes(bytes, flush: true);
    }
    return fileName;
  } on FileSystemException {
    return null;
  }
}
