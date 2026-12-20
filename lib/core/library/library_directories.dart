import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:nordplayer/config/app_config.dart';
import 'package:path/path.dart' as p;

/// Provides the [LibraryDirectoriesController] bound to [AppConfig.library].
final Provider<LibraryDirectoriesController> libraryDirectoriesProvider =
    Provider<LibraryDirectoriesController>((ref) {
      return LibraryDirectoriesController(ref.read(appConfigProvider).library);
    });

/// Manages tracked and ignored library directories in [LibraryConfig].
final class LibraryDirectoriesController(
  final LibraryConfig _libraryConfig, {
  p.Context? pathContext,
}) {
  final p.Context _path = pathContext ?? p.context;

  /// Adds a single tracked directory; see [addDirectories] for normalization and overlap rules.
  AddDirectoryResult addDirectory(String path) => addDirectories([path]).first;

  /// Adds multiple tracked directories, committing at most one write per config list.
  List<AddDirectoryResult> addDirectories(Iterable<String> paths) {
    if (paths.isEmpty) return const [];

    final newDirs = List<String>.of(_libraryConfig.directories.value);
    final newIgnoredDirs = List<String>.of(_libraryConfig.ignoredDirectories.value);
    var dirsChanged = false;
    var ignoredDirsChanged = false;
    final results = <AddDirectoryResult>[];

    for (final path in paths) {
      final normalized = normalizeDirectoryPath(path, pathContext: _path);
      if (normalized.isEmpty) {
        results.add(const AddDirectoryInvalid());
        continue;
      }

      // Check ignored directories first so blocked paths do not mutate either list.
      var exactIgnoredIndex = -1;
      String? ignoredParent;
      for (var i = 0; i < newIgnoredDirs.length; i++) {
        final ignored = newIgnoredDirs[i];
        if (_path.equals(ignored, normalized)) {
          exactIgnoredIndex = i;
        } else if (_path.isWithin(ignored, normalized)) {
          ignoredParent = ignored;
          break;
        }
      }
      if (ignoredParent != null) {
        results.add(AddDirectoryBlockedByIgnored(ignoredParent: ignoredParent));
        continue;
      }

      final wasExactIgnored = exactIgnoredIndex != -1;
      if (wasExactIgnored) {
        newIgnoredDirs.removeAt(exactIgnoredIndex);
        ignoredDirsChanged = true;
      }

      // Check if already tracked or already covered by a parent tracked directory.
      var isTracked = false;
      String? coveringParent;
      for (final dir in newDirs) {
        if (_path.equals(dir, normalized)) {
          isTracked = true;
          break;
        }
        if (_path.isWithin(dir, normalized)) {
          coveringParent = dir;
          break;
        }
      }

      if (isTracked) {
        results.add(
          wasExactIgnored ? const AddDirectoryUnignored() : const AddDirectoryAlreadyTracked(),
        );
        continue;
      }
      if (coveringParent != null) {
        results.add(
          wasExactIgnored
              ? const AddDirectoryUnignored()
              : AddDirectoryAlreadyCovered(parent: coveringParent),
        );
        continue;
      }

      // Add the directory, replacing any child directories the target path now covers.
      final replaced = <String>[];
      newDirs.removeWhere((dir) {
        if (_path.isWithin(normalized, dir)) {
          replaced.add(dir);
          return true;
        }
        return false;
      });
      newDirs.add(normalized);
      dirsChanged = true;
      results.add(AddDirectoryAdded(replacedDirectories: replaced));
    }

    if (ignoredDirsChanged) {
      _libraryConfig.ignoredDirectories.value = newIgnoredDirs;
    }
    if (dirsChanged) {
      _libraryConfig.directories.value = newDirs;
    }
    return results;
  }

  /// Removes a tracked directory and prunes ignored subfolders left outside any remaining root.
  bool removeDirectory(String path) {
    final normalized = normalizeDirectoryPath(path, pathContext: _path);
    if (normalized.isEmpty) return false;

    final currentDirs = _libraryConfig.directories.value;
    final newDirs = [
      for (final dir in currentDirs)
        if (!_path.equals(dir, normalized)) dir,
    ];
    if (newDirs.length == currentDirs.length) return false;

    _libraryConfig.directories.value = newDirs;

    final currentIgnoredDirs = _libraryConfig.ignoredDirectories.value;
    final newIgnoredDirs = <String>[];
    for (final ignored in currentIgnoredDirs) {
      final underRemoved = _path.equals(ignored, normalized) || _path.isWithin(normalized, ignored);
      final stillTracked = newDirs.any((dir) => _path.isWithin(dir, ignored));
      if (!underRemoved || stillTracked) {
        newIgnoredDirs.add(ignored);
      }
    }
    if (newIgnoredDirs.length != currentIgnoredDirs.length) {
      _libraryConfig.ignoredDirectories.value = newIgnoredDirs;
    }

    return true;
  }

  /// Ignores a single subfolder inside a tracked directory; see [addIgnoredDirectories].
  AddIgnoredDirectoryResult addIgnoredDirectory(String path) => addIgnoredDirectories([path]).first;

  /// Ignores subfolders inside tracked directories, committing at most one config write.
  List<AddIgnoredDirectoryResult> addIgnoredDirectories(Iterable<String> paths) {
    if (paths.isEmpty) return const [];

    final currentDirs = _libraryConfig.directories.value;
    final newIgnoredDirs = List<String>.of(_libraryConfig.ignoredDirectories.value);
    var ignoredDirsChanged = false;
    final results = <AddIgnoredDirectoryResult>[];

    for (final path in paths) {
      final normalized = normalizeDirectoryPath(path, pathContext: _path);
      if (normalized.isEmpty) {
        results.add(const AddIgnoredDirectoryInvalid());
        continue;
      }

      String? matchingRoot;
      for (final dir in currentDirs) {
        if (_path.equals(dir, normalized)) {
          matchingRoot = dir;
          break;
        }
      }
      if (matchingRoot != null) {
        results.add(AddIgnoredDirectoryMatchesTrackedRoot(trackedRoot: matchingRoot));
        continue;
      }
      if (!currentDirs.any((dir) => _path.isWithin(dir, normalized))) {
        results.add(const AddIgnoredDirectoryNotInTrackedLibrary());
        continue;
      }

      var alreadyIgnored = false;
      String? coveringParent;
      for (final ignored in newIgnoredDirs) {
        if (_path.equals(ignored, normalized)) {
          alreadyIgnored = true;
          break;
        }
        if (_path.isWithin(ignored, normalized)) {
          coveringParent = ignored;
          break;
        }
      }
      if (alreadyIgnored) {
        results.add(const AddIgnoredDirectoryAlreadyIgnored());
        continue;
      }
      if (coveringParent != null) {
        results.add(AddIgnoredDirectoryAlreadyCovered(parent: coveringParent));
        continue;
      }

      final replaced = <String>[];
      newIgnoredDirs.removeWhere((ignored) {
        if (_path.isWithin(normalized, ignored)) {
          replaced.add(ignored);
          return true;
        }
        return false;
      });
      newIgnoredDirs.add(normalized);
      ignoredDirsChanged = true;
      results.add(AddIgnoredDirectoryAdded(replacedDirectories: replaced));
    }

    if (ignoredDirsChanged) {
      _libraryConfig.ignoredDirectories.value = newIgnoredDirs;
    }
    return results;
  }

  /// Removes a directory from the ignored list, returning `false` if it was not present.
  bool removeIgnoredDirectory(String path) {
    final normalized = normalizeDirectoryPath(path, pathContext: _path);
    if (normalized.isEmpty) return false;

    final currentIgnoredDirs = _libraryConfig.ignoredDirectories.value;
    final newIgnoredDirs = [
      for (final ignored in currentIgnoredDirs)
        if (!_path.equals(ignored, normalized)) ignored,
    ];
    if (newIgnoredDirs.length == currentIgnoredDirs.length) return false;

    _libraryConfig.ignoredDirectories.value = newIgnoredDirs;
    return true;
  }
}

/// Normalizes a directory path for storage and display.
///
/// Returns an empty string when [raw] is empty or whitespace-only.
String normalizeDirectoryPath(String raw, {p.Context? pathContext}) {
  final trimmed = raw.trim();
  if (trimmed.isEmpty) return '';
  return (pathContext ?? p.context).normalize(trimmed);
}

/// Returns a canonical lookup key for [raw] (case-insensitive on Windows, exact on POSIX).
///
/// Returns an empty string when [raw] is empty or whitespace-only.
String canonicalPathKey(String raw, {p.Context? pathContext}) {
  final ctx = pathContext ?? p.context;
  final normalized = normalizeDirectoryPath(raw, pathContext: ctx);
  if (normalized.isEmpty) return '';
  return ctx.canonicalize(normalized);
}

// ====== Mutation Results =========================================================================

sealed class const AddDirectoryResult();

final class const AddDirectoryInvalid() extends AddDirectoryResult;

final class const AddDirectoryAdded({final List<String> replacedDirectories = const []})
    extends AddDirectoryResult;

final class const AddDirectoryUnignored() extends AddDirectoryResult;

final class const AddDirectoryAlreadyTracked() extends AddDirectoryResult;

final class const AddDirectoryAlreadyCovered({required final String parent})
    extends AddDirectoryResult;

final class const AddDirectoryBlockedByIgnored({required final String ignoredParent})
    extends AddDirectoryResult;

sealed class const AddIgnoredDirectoryResult();

final class const AddIgnoredDirectoryInvalid() extends AddIgnoredDirectoryResult;

final class const AddIgnoredDirectoryAdded({final List<String> replacedDirectories = const []})
    extends AddIgnoredDirectoryResult;

final class const AddIgnoredDirectoryAlreadyIgnored() extends AddIgnoredDirectoryResult;

final class const AddIgnoredDirectoryAlreadyCovered({required final String parent})
    extends AddIgnoredDirectoryResult;

final class const AddIgnoredDirectoryNotInTrackedLibrary() extends AddIgnoredDirectoryResult;

final class const AddIgnoredDirectoryMatchesTrackedRoot({required final String trackedRoot})
    extends AddIgnoredDirectoryResult;
