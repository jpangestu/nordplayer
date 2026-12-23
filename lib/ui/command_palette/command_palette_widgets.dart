import 'package:lucide_icons_flutter/lucide_icons.dart';
import 'package:material_ui/material_ui.dart';
import 'package:nordplayer/core/commands/commands.dart';

// Shared height for the root search bar and standalone submenu header.
const double _headerHeight = 40.0;

/// Breadcrumb header shown above the search bar (or as a standalone title) in nested pages.
class const CommandPaletteBreadcrumb({
  super.key,
  required final String breadcrumb,
  required final VoidCallback onBack,
  final bool standalone = false,
}) extends StatelessWidget {
  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final colorScheme = theme.colorScheme;
    final textTheme = theme.textTheme;
    final row = Row(
      children: [
        InkWell(
          onTap: onBack,
          borderRadius: BorderRadius.circular(4),
          canRequestFocus: false,
          child: Padding(
            padding: const EdgeInsets.all(2),
            child: Icon(
              LucideIcons.arrowLeft,
              size: standalone ? 15 : 14,
              color: colorScheme.onSurfaceVariant,
            ),
          ),
        ),
        const SizedBox(width: 6),
        Expanded(
          child: Text(
            breadcrumb,
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
            style: (standalone ? textTheme.bodyMedium : textTheme.labelMedium)?.copyWith(
              fontWeight: FontWeight.w500,
              color: standalone ? colorScheme.onSurface : colorScheme.onSurfaceVariant,
            ),
          ),
        ),
      ],
    );

    if (standalone) {
      return SizedBox(
        height: _headerHeight,
        child: Padding(padding: const EdgeInsets.symmetric(horizontal: 12), child: row),
      );
    }
    return Padding(padding: const EdgeInsets.fromLTRB(12, 8, 12, 0), child: row);
  }
}

/// Top search field inside [CommandPalette].
class const CommandPaletteSearchInput({
  super.key,
  required final GlobalKey fieldKey,
  required final TextEditingController controller,
  required final FocusNode focusNode,
  required final String placeholder,
}) extends StatelessWidget {
  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final colorScheme = theme.colorScheme;
    final textTheme = theme.textTheme;
    return SizedBox(
      height: _headerHeight,
      child: Padding(
        padding: const EdgeInsets.symmetric(horizontal: 14),
        child: Row(
          children: [
            Icon(LucideIcons.search, size: 16, color: colorScheme.onSurfaceVariant),
            const SizedBox(width: 10),
            Expanded(
              child: TextField(
                key: fieldKey,
                controller: controller,
                focusNode: focusNode,
                onTapOutside: (_) {},
                style: textTheme.headlineSmall,
                decoration: InputDecoration(
                  isDense: true,
                  border: InputBorder.none,
                  contentPadding: EdgeInsets.zero,
                  hintText: placeholder,
                  hintStyle: textTheme.headlineSmall?.copyWith(
                    color: colorScheme.onSurfaceVariant.withValues(alpha: 0.65),
                  ),
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }
}

/// Inline validation message shown for out-of-range numeric palette queries.
class const CommandPaletteValidationBanner({super.key, required final String message})
    extends StatelessWidget {
  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final colorScheme = theme.colorScheme;
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 7),
      color: colorScheme.error.withValues(alpha: 0.10),
      child: Text(
        message,
        style: theme.textTheme.labelLarge?.copyWith(
          fontWeight: FontWeight.w400,
          color: colorScheme.error,
        ),
      ),
    );
  }
}

/// Interactive row representing a single [CommandSearchResult].
class const CommandPaletteRow({
  super.key,
  required final CommandSearchResult result,
  required final bool isHighlighted,
  required final bool isSelected,
  required final ValueChanged<Offset> onHover,
  required final VoidCallback onTap,
}) extends StatelessWidget {
  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final colorScheme = theme.colorScheme;
    final textTheme = theme.textTheme;
    final command = result.command;
    final hasSubPage =
        command.execution is CommandSubmenu || command.execution is CommandNumberInput;

    return MouseRegion(
      cursor: SystemMouseCursors.click,
      onHover: (event) => onHover(event.position),
      child: GestureDetector(
        behavior: HitTestBehavior.opaque,
        onTap: onTap,
        child: Container(
          margin: const EdgeInsets.symmetric(horizontal: 6, vertical: 1),
          padding: const EdgeInsets.symmetric(horizontal: 10),
          decoration: BoxDecoration(
            color: isHighlighted
                ? colorScheme.primaryContainer.withValues(alpha: 0.55)
                : Colors.transparent,
            borderRadius: BorderRadius.circular(6),
          ),
          child: Row(
            children: [
              Expanded(
                child: _buildHighlightedLabel(
                  command,
                  result.matchedIndices,
                  colorScheme,
                  textTheme,
                ),
              ),
              if (command.currentValue != null) ...[
                const SizedBox(width: 8),
                Container(
                  padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 2),
                  decoration: BoxDecoration(
                    color: colorScheme.surfaceContainerHigh.withValues(alpha: 0.8),
                    borderRadius: BorderRadius.circular(4),
                  ),
                  child: Text(
                    command.currentValue!,
                    style: TextStyle(
                      fontFamily: 'jetbrains_mono',
                      fontSize: 11,
                      color: colorScheme.onSurfaceVariant,
                    ),
                  ),
                ),
              ],
              if (command.shortcutLabel != null) ...[
                const SizedBox(width: 8),
                Text(
                  command.shortcutLabel!,
                  style: TextStyle(
                    fontFamily: 'jetbrains_mono',
                    fontSize: 11,
                    color: colorScheme.onSurfaceVariant.withValues(alpha: 0.7),
                  ),
                ),
              ],
              if (isSelected) ...[
                const SizedBox(width: 8),
                Icon(LucideIcons.check, size: 14, color: colorScheme.primary),
              ] else if (hasSubPage) ...[
                const SizedBox(width: 6),
                Icon(
                  LucideIcons.chevronRight,
                  size: 14,
                  color: colorScheme.onSurfaceVariant.withValues(alpha: 0.7),
                ),
              ],
            ],
          ),
        ),
      ),
    );
  }

  Widget _buildHighlightedLabel(
    PaletteCommand command,
    List<int> matchedIndices,
    ColorScheme colorScheme,
    TextTheme textTheme,
  ) {
    final fullLabel = command.fullLabel;
    if (fullLabel.isEmpty) return const SizedBox.shrink();

    final categoryEnd = command.category.isEmpty ? 0 : command.category.length + 2;
    final matchSet = matchedIndices.isEmpty ? null : matchedIndices.toSet();
    final spans = <TextSpan>[];

    var runStart = 0;
    bool isMatchAt(int i) => matchSet?.contains(i) ?? false;
    bool isCategoryAt(int i) => i < categoryEnd;

    TextStyle? styleFor(bool isMatch, bool isCategory) => textTheme.bodyMedium?.copyWith(
      fontWeight: isMatch ? FontWeight.w600 : FontWeight.w400,
      color: isMatch
          ? colorScheme.primary
          : (isCategory ? colorScheme.onSurfaceVariant : colorScheme.onSurface),
    );

    var prevMatch = isMatchAt(0);
    var prevCategory = isCategoryAt(0);

    for (var i = 1; i < fullLabel.length; i++) {
      final m = isMatchAt(i);
      final c = isCategoryAt(i);
      if (m != prevMatch || c != prevCategory) {
        spans.add(
          TextSpan(
            text: fullLabel.substring(runStart, i),
            style: styleFor(prevMatch, prevCategory),
          ),
        );
        runStart = i;
        prevMatch = m;
        prevCategory = c;
      }
    }
    spans.add(
      TextSpan(text: fullLabel.substring(runStart), style: styleFor(prevMatch, prevCategory)),
    );

    return Text.rich(TextSpan(children: spans), maxLines: 1, overflow: TextOverflow.ellipsis);
  }
}

/// Keyboard shortcut hints anchored to the bottom of [CommandPalette].
class const CommandPaletteFooter({super.key, required final bool isNested})
    extends StatelessWidget {
  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final colorScheme = theme.colorScheme;
    final hintStyle = theme.textTheme.bodySmall?.copyWith(
      color: colorScheme.onSurfaceVariant.withValues(alpha: 0.75),
    );
    return Center(
      child: Padding(
        padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 7),
        child: Wrap(
          spacing: 12,
          runSpacing: 4,
          children: [
            Row(
              mainAxisSize: .min,
              spacing: 4,
              children: [
                const _KeyCap(icon: LucideIcons.arrowUp),
                const _KeyCap(icon: LucideIcons.arrowDown),
                Text('Navigate', style: hintStyle),
              ],
            ),
            Row(
              mainAxisSize: .min,
              spacing: 4,
              children: [
                const _KeyCap(icon: LucideIcons.cornerDownLeft),
                Text('/', style: hintStyle),
                const _KeyCap(icon: LucideIcons.arrowRight),
                Text('Select', style: hintStyle),
              ],
            ),
            Row(
              mainAxisSize: .min,
              spacing: 4,
              children: [
                const _KeyCap(text: 'Space'),
                Text('Apply', style: hintStyle),
              ],
            ),
            if (isNested)
              Row(
                mainAxisSize: .min,
                spacing: 4,
                children: [
                  const _KeyCap(text: 'Esc'),
                  Text('/', style: hintStyle),
                  const _KeyCap(icon: LucideIcons.arrowLeft),
                  Text('Back', style: hintStyle),
                ],
              )
            else
              Row(
                mainAxisSize: .min,
                spacing: 4,
                children: [
                  const _KeyCap(text: 'Esc'),
                  Text('Close', style: hintStyle),
                ],
              ),
          ],
        ),
      ),
    );
  }
}

class const _KeyCap({final String? text, final IconData? icon}) extends StatelessWidget {
  @override
  Widget build(BuildContext context) {
    final colorScheme = Theme.of(context).colorScheme;
    return Container(
      height: 18,
      constraints: const BoxConstraints(minWidth: 18),
      padding: EdgeInsets.symmetric(horizontal: icon != null ? 3 : 5),
      alignment: Alignment.center,
      decoration: BoxDecoration(
        color: colorScheme.surfaceContainerHigh.withValues(alpha: 0.7),
        borderRadius: BorderRadius.circular(4),
        border: Border.all(color: colorScheme.outlineVariant.withValues(alpha: 0.55)),
      ),
      child: icon != null
          ? Icon(icon, size: 11, color: colorScheme.onSurfaceVariant)
          : Text(
              text!,
              style: TextStyle(
                fontFamily: 'jetbrains_mono',
                fontSize: 10,
                height: 1.0, // prevents font leading from shifting vertical centering
                fontWeight: FontWeight.w500,
                color: colorScheme.onSurfaceVariant,
              ),
            ),
    );
  }
}
