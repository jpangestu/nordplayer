import 'package:flutter_test/flutter_test.dart';
import 'package:nordplayer/core/config/config.dart';
import 'package:nordplayer/core/library/library.dart';
import 'package:path/path.dart' as p;
import 'package:typed_config/typed_config.dart';

void main() {
  late AppConfig appConfig;

  setUp(() {
    appConfig = TypedConfig.inMemory(
      create: AppConfig.new,
      saveDefaultValues: false,
      schemaVersion: AppConfig.schemaVersion,
    );
  });

  tearDown(() {
    appConfig.dispose();
  });

  group('normalizeDirectoryPath', () {
    test('handles empty input, trailing separators, and filesystem roots', () {
      expect(normalizeDirectoryPath('', pathContext: p.windows), '');
      expect(normalizeDirectoryPath('   \t ', pathContext: p.windows), '');
      expect(normalizeDirectoryPath('', pathContext: p.posix), '');
      expect(normalizeDirectoryPath(r'  C:\Music\  ', pathContext: p.windows), r'C:\Music');
      expect(normalizeDirectoryPath(r'C:\', pathContext: p.windows), r'C:\');
      expect(
        normalizeDirectoryPath('  /home/user/music/  ', pathContext: p.posix),
        '/home/user/music',
      );
      expect(normalizeDirectoryPath('/', pathContext: p.posix), '/');
    });
  });

  group('LibraryDirectoriesController (Windows)', () {
    late LibraryDirectoriesController controller;

    setUp(() {
      controller = LibraryDirectoriesController(appConfig.library, pathContext: p.windows);
    });

    test('rejects empty and whitespace paths', () {
      expect(controller.addDirectory(''), isA<AddDirectoryInvalid>());
      expect(controller.addDirectory('   '), isA<AddDirectoryInvalid>());
      expect(appConfig.library.directories.value, isEmpty);
    });

    test('adds normalized directory and deduplicates by case and trailing slash', () {
      final first = controller.addDirectory(r'C:\Music\');
      expect(first, isA<AddDirectoryAdded>());
      expect((first as AddDirectoryAdded).replacedDirectories, isEmpty);
      expect(appConfig.library.directories.value, [r'C:\Music']);

      final dup = controller.addDirectory(r'c:\music');
      expect(dup, isA<AddDirectoryAlreadyTracked>());
      expect(appConfig.library.directories.value, [r'C:\Music']);
    });

    test('does not treat sibling prefix as subdirectory', () {
      controller.addDirectory(r'C:\Music');
      final sibling = controller.addDirectory(r'C:\Music2');
      expect(sibling, isA<AddDirectoryAdded>());
      expect(appConfig.library.directories.value, [r'C:\Music', r'C:\Music2']);
    });

    test('rejects child of an already-tracked directory', () {
      controller.addDirectory(r'C:\Music');
      final result = controller.addDirectory(r'c:\music\Rock');
      expect(result, isA<AddDirectoryAlreadyCovered>());
      expect((result as AddDirectoryAlreadyCovered).parent, r'C:\Music');
      expect(appConfig.library.directories.value, [r'C:\Music']);
    });

    test('replaces narrower child directories when adding parent', () {
      controller.addDirectory(r'C:\Music\Rock');
      controller.addDirectory(r'C:\Music\Jazz');
      controller.addDirectory(r'D:\Archive');

      final result = controller.addDirectory(r'C:\Music\');
      expect(result, isA<AddDirectoryAdded>());
      expect((result as AddDirectoryAdded).replacedDirectories, [
        r'C:\Music\Rock',
        r'C:\Music\Jazz',
      ]);
      expect(appConfig.library.directories.value, [r'D:\Archive', r'C:\Music']);
    });

    test('unignores exact ignored directory without duplicating under tracked parent', () {
      controller.addDirectory(r'C:\Music');
      controller.addIgnoredDirectory(r'C:\Music\Podcasts');

      final result = controller.addDirectory(r'c:\music\podcasts\');
      expect(result, isA<AddDirectoryUnignored>());
      expect(appConfig.library.ignoredDirectories.value, isEmpty);
      expect(appConfig.library.directories.value, [r'C:\Music']);
    });

    test('blocks adding subfolder inside an ignored directory without mutating config', () {
      controller.addDirectory(r'C:\Music');
      controller.addIgnoredDirectory(r'C:\Music\Podcasts');

      final result = controller.addDirectory(r'C:\Music\Podcasts\2026');
      expect(result, isA<AddDirectoryBlockedByIgnored>());
      expect((result as AddDirectoryBlockedByIgnored).ignoredParent, r'C:\Music\Podcasts');
      expect(appConfig.library.directories.value, [r'C:\Music']);
      expect(appConfig.library.ignoredDirectories.value, [r'C:\Music\Podcasts']);
    });

    test('removeDirectory prunes nested ignored directories for removed root only', () {
      controller.addDirectory(r'C:\Music');
      controller.addDirectory(r'D:\Other');
      controller.addIgnoredDirectory(r'C:\Music\Podcasts');
      controller.addIgnoredDirectory(r'D:\Other\Temp');

      expect(controller.removeDirectory(r'C:\Missing'), isFalse);
      expect(controller.removeDirectory(r'c:\music\'), isTrue);
      expect(appConfig.library.directories.value, [r'D:\Other']);
      expect(appConfig.library.ignoredDirectories.value, [r'D:\Other\Temp']);
    });

    test('addIgnoredDirectory enforces tracking rules and collapses children', () {
      expect(controller.addIgnoredDirectory(''), isA<AddIgnoredDirectoryInvalid>());
      expect(
        controller.addIgnoredDirectory(r'C:\Outside'),
        isA<AddIgnoredDirectoryNotInTrackedLibrary>(),
      );

      controller.addDirectory(r'C:\Music');
      final matchesRoot = controller.addIgnoredDirectory(r'c:\music\');
      expect(matchesRoot, isA<AddIgnoredDirectoryMatchesTrackedRoot>());
      expect((matchesRoot as AddIgnoredDirectoryMatchesTrackedRoot).trackedRoot, r'C:\Music');

      final added1 = controller.addIgnoredDirectory(r'C:\Music\Archive\2025');
      expect(added1, isA<AddIgnoredDirectoryAdded>());
      expect(
        controller.addIgnoredDirectory(r'c:\music\archive\2025\'),
        isA<AddIgnoredDirectoryAlreadyIgnored>(),
      );
      final covered = controller.addIgnoredDirectory(r'C:\Music\Archive\2025\Live');
      expect(covered, isA<AddIgnoredDirectoryAlreadyCovered>());
      expect((covered as AddIgnoredDirectoryAlreadyCovered).parent, r'C:\Music\Archive\2025');

      final collapsed = controller.addIgnoredDirectory(r'C:\Music\Archive');
      expect(collapsed, isA<AddIgnoredDirectoryAdded>());
      expect((collapsed as AddIgnoredDirectoryAdded).replacedDirectories, [
        r'C:\Music\Archive\2025',
      ]);
      expect(appConfig.library.ignoredDirectories.value, [r'C:\Music\Archive']);
    });

    test('removeIgnoredDirectory removes matching entry case-insensitively', () {
      controller.addDirectory(r'C:\Music');
      controller.addIgnoredDirectory(r'C:\Music\Podcasts');

      expect(controller.removeIgnoredDirectory(r'C:\Music\Other'), isFalse);
      expect(controller.removeIgnoredDirectory(r'c:\music\podcasts\'), isTrue);
      expect(appConfig.library.ignoredDirectories.value, isEmpty);
    });
  });

  group('LibraryDirectoriesController (POSIX)', () {
    late LibraryDirectoriesController controller;

    setUp(() {
      controller = LibraryDirectoriesController(appConfig.library, pathContext: p.posix);
    });

    test('treats differently cased paths as distinct', () {
      expect(controller.addDirectory('/Music'), isA<AddDirectoryAdded>());
      expect(controller.addDirectory('/music'), isA<AddDirectoryAdded>());
      expect(appConfig.library.directories.value, ['/Music', '/music']);

      expect(controller.removeDirectory('/Music'), isTrue);
      expect(appConfig.library.directories.value, ['/music']);
    });

    test('normalizes trailing slash and handles nested ignores case-sensitively', () {
      controller.addDirectory('/home/user/Music/');
      controller.addIgnoredDirectory('/home/user/Music/Podcasts');

      expect(
        controller.addDirectory('/home/user/Music/podcasts'),
        isA<AddDirectoryAlreadyCovered>(),
      );
      expect(controller.addDirectory('/home/user/Music/Podcasts'), isA<AddDirectoryUnignored>());
      expect(appConfig.library.ignoredDirectories.value, isEmpty);
    });
  });

  group('LibraryDirectoriesController batch operations', () {
    late LibraryDirectoriesController controller;

    setUp(() {
      controller = LibraryDirectoriesController(appConfig.library, pathContext: p.windows);
    });

    test('returns empty list and emits no changes for empty iterable', () async {
      var dirEvents = 0;
      var ignoredEvents = 0;
      final dirSub = appConfig.library.directories.changes.listen((_) => dirEvents++);
      final ignoredSub = appConfig.library.ignoredDirectories.changes.listen(
        (_) => ignoredEvents++,
      );
      addTearDown(dirSub.cancel);
      addTearDown(ignoredSub.cancel);

      expect(controller.addDirectories(const []), isEmpty);
      expect(controller.addIgnoredDirectories(const []), isEmpty);
      await pumpEventQueue();

      expect(dirEvents, 0);
      expect(ignoredEvents, 0);
    });

    test('addDirectories handles parent and child in both orders within one batch', () {
      final childFirst = controller.addDirectories([r'C:\Music\Rock', r'C:\Music']);
      expect(childFirst[0], isA<AddDirectoryAdded>());
      expect(childFirst[1], isA<AddDirectoryAdded>());
      expect((childFirst[1] as AddDirectoryAdded).replacedDirectories, [r'C:\Music\Rock']);
      expect(appConfig.library.directories.value, [r'C:\Music']);

      appConfig.library.directories.value = const [];

      final parentFirst = controller.addDirectories([r'C:\Music', r'C:\Music\Rock']);
      expect(parentFirst[0], isA<AddDirectoryAdded>());
      expect(parentFirst[1], isA<AddDirectoryAlreadyCovered>());
      expect((parentFirst[1] as AddDirectoryAlreadyCovered).parent, r'C:\Music');
      expect(appConfig.library.directories.value, [r'C:\Music']);
    });

    test('addDirectories commits at most one emission per list for mixed results', () async {
      controller.addDirectory(r'C:\Music');
      controller.addIgnoredDirectory(r'C:\Music\Podcasts');
      controller.addIgnoredDirectory(r'C:\Music\Archive');
      await pumpEventQueue();

      var dirEvents = 0;
      var ignoredEvents = 0;
      final dirSub = appConfig.library.directories.changes.listen((_) => dirEvents++);
      final ignoredSub = appConfig.library.ignoredDirectories.changes.listen(
        (_) => ignoredEvents++,
      );
      addTearDown(dirSub.cancel);
      addTearDown(ignoredSub.cancel);

      final results = controller.addDirectories([
        r'C:\Music\Podcasts',
        r'C:\Music\Archive\2025',
        r'D:\Vinyl',
        r'E:\Lossless',
      ]);
      await pumpEventQueue();

      expect(results[0], isA<AddDirectoryUnignored>());
      expect(results[1], isA<AddDirectoryBlockedByIgnored>());
      expect(results[2], isA<AddDirectoryAdded>());
      expect(results[3], isA<AddDirectoryAdded>());
      expect(appConfig.library.ignoredDirectories.value, [r'C:\Music\Archive']);
      expect(appConfig.library.directories.value, [r'C:\Music', r'D:\Vinyl', r'E:\Lossless']);
      expect(ignoredEvents, 1);
      expect(dirEvents, 1);
    });

    test('addIgnoredDirectories emits once and collapses parent/child in one batch', () async {
      controller.addDirectory(r'C:\Music');
      await pumpEventQueue();

      var ignoredEvents = 0;
      final ignoredSub = appConfig.library.ignoredDirectories.changes.listen(
        (_) => ignoredEvents++,
      );
      addTearDown(ignoredSub.cancel);

      final results = controller.addIgnoredDirectories([
        r'C:\Music\Archive\2025',
        r'C:\Music\Archive',
        r'C:\Music\Podcasts',
        r'C:\Outside',
      ]);
      await pumpEventQueue();

      expect(results[0], isA<AddIgnoredDirectoryAdded>());
      expect(results[1], isA<AddIgnoredDirectoryAdded>());
      expect((results[1] as AddIgnoredDirectoryAdded).replacedDirectories, [
        r'C:\Music\Archive\2025',
      ]);
      expect(results[2], isA<AddIgnoredDirectoryAdded>());
      expect(results[3], isA<AddIgnoredDirectoryNotInTrackedLibrary>());
      expect(appConfig.library.ignoredDirectories.value, [
        r'C:\Music\Archive',
        r'C:\Music\Podcasts',
      ]);
      expect(ignoredEvents, 1);
    });
  });
}
