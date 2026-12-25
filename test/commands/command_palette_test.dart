import 'package:flutter/services.dart' show LogicalKeyboardKey;
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:lucide_icons_flutter/lucide_icons.dart';
import 'package:material_ui/material_ui.dart';
import 'package:nordplayer/core/commands/commands.dart';
import 'package:nordplayer/core/config/config.dart';
import 'package:nordplayer/ui/command_palette/command_palette.dart';
import 'package:nordplayer/ui/command_palette/command_palette_host.dart';
import 'package:nordplayer/ui/command_palette/command_palette_widgets.dart';
import 'package:typed_config/typed_config.dart';

PaletteCommand _testCommand(
  String id,
  String category,
  String title, {
  List<String> keywords = const [],
}) {
  return PaletteCommand(
    id: id,
    category: category,
    title: title,
    keywords: keywords,
    execution: CommandAction(onRun: () {}),
  );
}

Future<void> _sendCtrlShiftP(WidgetTester tester) async {
  await tester.sendKeyDownEvent(LogicalKeyboardKey.controlLeft);
  await tester.sendKeyDownEvent(LogicalKeyboardKey.shiftLeft);
  await tester.sendKeyDownEvent(LogicalKeyboardKey.keyP);
  await tester.sendKeyUpEvent(LogicalKeyboardKey.keyP);
  await tester.sendKeyUpEvent(LogicalKeyboardKey.shiftLeft);
  await tester.sendKeyUpEvent(LogicalKeyboardKey.controlLeft);
  await tester.pumpAndSettle();
}

Future<void> _sendCtrlKey(WidgetTester tester, LogicalKeyboardKey key) async {
  await tester.sendKeyDownEvent(LogicalKeyboardKey.controlLeft);
  await tester.sendKeyDownEvent(key);
  await tester.sendKeyUpEvent(key);
  await tester.sendKeyUpEvent(LogicalKeyboardKey.controlLeft);
  await tester.pump();
}

void main() {
  group('filterAndRankCommands', () {
    final commands = [
      _testCommand('theme.mode', 'Theme', 'Set Theme Mode'),
      _testCommand(
        'theme.dynamic.variant',
        'Theme',
        'Set Dynamic Scheme Style',
        keywords: const ['material you', 'tonal spot'],
      ),
      _testCommand(
        'backdrop.windowsStyle',
        'Backdrop',
        'Set Windows Platform Style',
        keywords: const ['acrylic', 'mica'],
      ),
      _testCommand('surface.opacityMid', 'Surface', 'Set Mid Elevation Opacity'),
    ];

    test('puts MRU commands first on empty query', () {
      final results = filterAndRankCommands(
        commands,
        '',
        recentCommandIds: const ['surface.opacityMid', 'theme.dynamic.variant'],
      );
      expect(results.map((r) => r.command.id).toList(), [
        'surface.opacityMid',
        'theme.dynamic.variant',
        'theme.mode',
        'backdrop.windowsStyle',
      ]);
      expect(results.every((r) => r.matchedIndices.isEmpty), isTrue);
    });

    test('matches word boundaries in fullLabel and returns valid matched indices', () {
      final results = filterAndRankCommands(commands, 'dyn sty');
      expect(results, isNotEmpty);
      expect(results.first.command.id, 'theme.dynamic.variant');

      final label = results.first.command.fullLabel.toLowerCase();
      final matchedChars = [for (final i in results.first.matchedIndices) label[i]].join();
      expect(matchedChars, 'dynsty');
    });

    test('falls back to keyword matching with empty label indices', () {
      final micaResults = filterAndRankCommands(commands, 'mica');
      expect(micaResults.map((r) => r.command.id), ['backdrop.windowsStyle']);
      expect(micaResults.first.matchedIndices, isEmpty);

      final materialResults = filterAndRankCommands(commands, 'material you');
      expect(materialResults.map((r) => r.command.id), ['theme.dynamic.variant']);
    });
  });

  group('CommandPaletteHost & CommandPalette', () {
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

    Widget buildApp() {
      return ProviderScope(
        overrides: [appConfigProvider.overrideWithValue(appConfig)],
        child: MaterialApp(
          builder: (_, child) => CommandPaletteHost(child: child ?? const SizedBox.shrink()),
          home: const Scaffold(body: SizedBox.expand()),
        ),
      );
    }

    testWidgets('Ctrl+Shift+P toggles palette and Escape closes it', (tester) async {
      await tester.pumpWidget(buildApp());
      expect(find.byType(CommandPalette), findsNothing);

      await _sendCtrlShiftP(tester);
      expect(find.byType(CommandPalette), findsOneWidget);

      await tester.sendKeyEvent(LogicalKeyboardKey.escape);
      await tester.pumpAndSettle();
      expect(find.byType(CommandPalette), findsNothing);

      await _sendCtrlShiftP(tester);
      expect(find.byType(CommandPalette), findsOneWidget);

      await _sendCtrlShiftP(tester);
      expect(find.byType(CommandPalette), findsNothing);
    });

    testWidgets('executes direct action, submenu picker, Backspace pop, and numeric prompt', (
      tester,
    ) async {
      await tester.pumpWidget(buildApp());

      // 1. Toggle Dynamic Theme via search + Enter.
      await _sendCtrlShiftP(tester);
      await tester.enterText(find.byType(TextField), 'toggle dynamic');
      await tester.pump();
      await tester.sendKeyEvent(LogicalKeyboardKey.enter);
      await tester.pumpAndSettle();

      expect(appConfig.dynamicColorTheme.enabled.value, isTrue);
      expect(find.byType(CommandPalette), findsNothing);

      // 2. Drill into Color Theme, pop with Backspace on empty query, then select Graphite.
      await _sendCtrlShiftP(tester);
      await tester.enterText(find.byType(TextField), 'color theme');
      await tester.pump();
      await tester.sendKeyEvent(LogicalKeyboardKey.enter);
      await tester.pump();
      expect(find.text('Theme: Color Theme'), findsOneWidget);
      expect(find.byType(TextField), findsOneWidget);

      await tester.sendKeyEvent(LogicalKeyboardKey.backspace);
      await tester.pump();
      expect(find.text('Type a command or search…'), findsOneWidget);

      await tester.enterText(find.byType(TextField), 'color theme');
      await tester.pump();
      await tester.sendKeyEvent(LogicalKeyboardKey.enter);
      await tester.pump();
      await tester.sendKeyEvent(LogicalKeyboardKey.arrowDown);
      await tester.pump();
      await tester.sendKeyEvent(LogicalKeyboardKey.enter);
      await tester.pumpAndSettle();

      expect(appConfig.colorTheme.value, 'graphite');
      expect(find.byType(CommandPalette), findsNothing);

      // 3. Drill into Mid Elevation Opacity and submit numeric input "55" -> 0.55.
      await _sendCtrlShiftP(tester);
      await tester.enterText(find.byType(TextField), 'mid elevation');
      await tester.pump();
      await tester.sendKeyEvent(LogicalKeyboardKey.enter);
      await tester.pump();
      await tester.enterText(find.byType(TextField), '55');
      await tester.pump();
      await tester.sendKeyEvent(LogicalKeyboardKey.enter);
      await tester.pumpAndSettle();

      expect(appConfig.surface.opacityMid.value, closeTo(0.55, 0.001));
    });

    testWidgets('live-previews enum and numeric changes after debounce and reverts on cancel', (
      tester,
    ) async {
      await tester.pumpWidget(buildApp());

      // 1. Live-preview Color Theme via ArrowDown, keep checkmark anchored, revert on Escape.
      await _sendCtrlShiftP(tester);
      await tester.enterText(find.byType(TextField), 'color theme');
      await tester.pump();
      await tester.sendKeyEvent(LogicalKeyboardKey.enter);
      await tester.pump();

      expect(appConfig.colorTheme.value, 'nord');
      await tester.sendKeyEvent(LogicalKeyboardKey.arrowDown);
      await tester.pump(const Duration(milliseconds: 90));
      expect(appConfig.colorTheme.value, 'graphite');
      expect(find.byIcon(LucideIcons.check), findsOneWidget);

      await tester.sendKeyEvent(LogicalKeyboardKey.escape);
      await tester.pump();
      expect(appConfig.colorTheme.value, 'nord');

      // Re-enter submenu, preview Graphite, then toggle palette closed via Ctrl+Shift+P -> reverts.
      await tester.enterText(find.byType(TextField), 'color theme');
      await tester.pump();
      await tester.sendKeyEvent(LogicalKeyboardKey.enter);
      await tester.pump();
      await tester.sendKeyEvent(LogicalKeyboardKey.arrowDown);
      await tester.pump(const Duration(milliseconds: 90));
      expect(appConfig.colorTheme.value, 'graphite');

      await _sendCtrlShiftP(tester);
      expect(appConfig.colorTheme.value, 'nord');

      // 2. Live-preview Mid Elevation Opacity when typing, revert when cleared, commit on Enter.
      await _sendCtrlShiftP(tester);
      await tester.enterText(find.byType(TextField), 'mid elevation');
      await tester.pump();
      await tester.sendKeyEvent(LogicalKeyboardKey.enter);
      await tester.pump();

      expect(appConfig.surface.opacityMid.value, closeTo(0.4, 0.001));
      await tester.enterText(find.byType(TextField), '75');
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 90));
      expect(appConfig.surface.opacityMid.value, closeTo(0.75, 0.001));

      await tester.enterText(find.byType(TextField), '');
      await tester.pump();
      expect(appConfig.surface.opacityMid.value, closeTo(0.4, 0.001));

      await tester.enterText(find.byType(TextField), '65');
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 90));
      await tester.sendKeyEvent(LogicalKeyboardKey.enter);
      await tester.pumpAndSettle();
      expect(appConfig.surface.opacityMid.value, closeTo(0.65, 0.001));
    });

    testWidgets(
      'keeps search focus across ArrowDown and submenus and supports ArrowRight/ArrowLeft',
      (tester) async {
        await tester.pumpWidget(buildApp());

        await _sendCtrlShiftP(tester);
        expect(find.byType(CommandPalette), findsOneWidget);

        // Pressing ArrowDown immediately after open must keep the search input focused for typing.
        await tester.sendKeyEvent(LogicalKeyboardKey.arrowDown);
        await tester.pump();
        expect(tester.testTextInput.isVisible, isTrue);
        expect(FocusManager.instance.primaryFocus?.debugLabel, 'CommandPaletteSearch');

        tester.testTextInput.enterText('theme mode');
        await tester.pump();
        expect(tester.widget<TextField>(find.byType(TextField)).controller?.text, 'theme mode');

        // Enter non-searchable submenu with ArrowRight at end of text.
        await tester.sendKeyEvent(LogicalKeyboardKey.arrowRight);
        await tester.pump();

        expect(find.text('Theme: Mode'), findsOneWidget);
        expect(find.byType(TextField), findsNothing);

        // Preview Light via ArrowDown, then pop back to root with ArrowLeft and revert preview.
        await tester.sendKeyEvent(LogicalKeyboardKey.arrowDown);
        await tester.pump(const Duration(milliseconds: 90));
        expect(appConfig.themeMode.value, ThemeMode.light);

        await tester.sendKeyEvent(LogicalKeyboardKey.arrowLeft);
        await tester.pump();

        expect(find.text('Type a command or search…'), findsOneWidget);
        expect(appConfig.themeMode.value, ThemeMode.system);
        expect(tester.testTextInput.isVisible, isTrue);
        expect(FocusManager.instance.primaryFocus?.debugLabel, 'CommandPaletteSearch');

        // Enter searchable submenu with ArrowRight and verify typing + mid-word caret editing.
        tester.testTextInput.enterText('color theme');
        await tester.pump();
        await tester.sendKeyEvent(LogicalKeyboardKey.arrowRight);
        await tester.pump();

        expect(find.text('Theme: Color Theme'), findsOneWidget);
        expect(tester.testTextInput.isVisible, isTrue);
        expect(FocusManager.instance.primaryFocus?.debugLabel, 'CommandPaletteSearch');

        tester.testTextInput.enterText('grap');
        await tester.pump();
        expect(find.textContaining('Graphite', findRichText: true), findsOneWidget);

        tester.testTextInput.updateEditingValue(
          const TextEditingValue(text: 'grap', selection: TextSelection.collapsed(offset: 2)),
        );
        await tester.pump();

        await tester.sendKeyEvent(LogicalKeyboardKey.arrowLeft);
        await tester.pump();
        expect(find.text('Theme: Color Theme'), findsOneWidget);

        await tester.sendKeyEvent(LogicalKeyboardKey.arrowRight);
        await tester.pump();
        expect(find.text('Theme: Color Theme'), findsOneWidget);
        expect(find.byType(CommandPalette), findsOneWidget);

        await tester.sendKeyEvent(LogicalKeyboardKey.escape);
        await tester.pump();
        expect(find.text('Type a command or search…'), findsOneWidget);
        expect(tester.testTextInput.isVisible, isTrue);

        // ArrowLeft at root must not close the palette.
        await tester.sendKeyEvent(LogicalKeyboardKey.arrowLeft);
        await tester.pump();
        expect(find.byType(CommandPalette), findsOneWidget);

        // Re-enter with ArrowRight; ArrowRight does not select a leaf action, Enter commits it.
        tester.testTextInput.enterText('color theme');
        await tester.pump();
        await tester.sendKeyEvent(LogicalKeyboardKey.arrowRight);
        await tester.pump();
        await tester.sendKeyEvent(LogicalKeyboardKey.arrowDown);
        await tester.pump();
        await tester.sendKeyEvent(LogicalKeyboardKey.arrowRight);
        await tester.pump();

        expect(find.byType(CommandPalette), findsOneWidget);
        expect(find.text('Theme: Color Theme'), findsOneWidget);

        await tester.sendKeyEvent(LogicalKeyboardKey.enter);
        await tester.pumpAndSettle();

        expect(appConfig.colorTheme.value, 'graphite');
        expect(find.byType(CommandPalette), findsNothing);
      },
    );

    testWidgets('Ctrl+Enter and Ctrl+Space select without closing and re-baseline live preview', (
      tester,
    ) async {
      await tester.pumpWidget(buildApp());

      // 1. Submenu Ctrl+Enter commits entry without closing and updates preview baseline.
      await _sendCtrlShiftP(tester);
      await tester.enterText(find.byType(TextField), 'color theme');
      await tester.pump();
      await tester.sendKeyEvent(LogicalKeyboardKey.enter);
      await tester.pump();

      await tester.sendKeyEvent(LogicalKeyboardKey.arrowDown);
      await tester.pump();
      await _sendCtrlKey(tester, LogicalKeyboardKey.enter);

      expect(appConfig.colorTheme.value, 'graphite');
      expect(find.byType(CommandPalette), findsOneWidget);
      expect(find.text('Theme: Color Theme'), findsOneWidget);
      expect(find.byType(TextField), findsOneWidget);

      // Highlight next item (Nord), let preview run, then Escape -> reverts to Graphite.
      await tester.sendKeyEvent(LogicalKeyboardKey.arrowDown);
      await tester.pump(const Duration(milliseconds: 90));
      expect(appConfig.colorTheme.value, 'nord');

      await tester.sendKeyEvent(LogicalKeyboardKey.escape);
      await tester.pump();
      expect(appConfig.colorTheme.value, 'graphite');
      expect(find.text('Type a command or search…'), findsOneWidget);

      // 2. Numeric input Ctrl+Enter applies valid typed number without closing.
      await tester.enterText(find.byType(TextField), 'mid elevation');
      await tester.pump();
      await tester.sendKeyEvent(LogicalKeyboardKey.enter);
      await tester.pump();
      await tester.enterText(find.byType(TextField), '75');
      await tester.pump();
      await _sendCtrlKey(tester, LogicalKeyboardKey.enter);

      expect(appConfig.surface.opacityMid.value, closeTo(0.75, 0.001));
      expect(find.byType(CommandPalette), findsOneWidget);
      expect(tester.widget<TextField>(find.byType(TextField)).controller?.text, '75');

      await tester.sendKeyEvent(LogicalKeyboardKey.escape);
      await tester.pump();
      expect(appConfig.surface.opacityMid.value, closeTo(0.75, 0.001));
      expect(find.text('Type a command or search…'), findsOneWidget);

      // MRU history refreshes immediately on returning to root without closing the palette.
      final rootRows = tester
          .widgetList<CommandPaletteRow>(find.byType(CommandPaletteRow))
          .toList();
      expect(rootRows.take(2).map((r) => r.result.command.id), [
        'surface.opacityMid',
        'theme.color',
      ]);

      // 3. Root Ctrl+Enter on empty query toggles action without closing; Enter closes.
      for (var i = 0; i < 40; i++) {
        final isTargetHighlighted = tester
            .widgetList<CommandPaletteRow>(find.byType(CommandPaletteRow))
            .any((r) => r.result.command.id == 'theme.dynamicTheme.toggle' && r.isHighlighted);
        if (isTargetHighlighted) break;
        await tester.sendKeyEvent(LogicalKeyboardKey.arrowDown);
        await tester.pump();
      }
      await _sendCtrlKey(tester, LogicalKeyboardKey.enter);

      expect(appConfig.dynamicColorTheme.enabled.value, isTrue);
      expect(find.byType(CommandPalette), findsOneWidget);

      await _sendCtrlKey(tester, LogicalKeyboardKey.space);

      expect(appConfig.dynamicColorTheme.enabled.value, isFalse);
      expect(find.byType(CommandPalette), findsOneWidget);

      await tester.sendKeyEvent(LogicalKeyboardKey.enter);
      await tester.pumpAndSettle();

      expect(appConfig.dynamicColorTheme.enabled.value, isTrue);
      expect(find.byType(CommandPalette), findsNothing);
    });
  });
}
