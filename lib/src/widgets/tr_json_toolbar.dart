import 'package:material_ui/material_ui.dart';

import 'package:trama_json_view/src/tr_json_view_controller.dart';
import 'package:trama_json_view/src/tr_json_view_labels.dart';
import 'package:trama_json_view/src/tr_json_view_style.dart';

/// Barra de ferramentas isolada com [RepaintBoundary] e escuta granular em
/// [TrJsonViewController.toolbarListenable].
final class TrJsonToolbar extends StatelessWidget {
  const TrJsonToolbar({
    super.key,
    required this.controller,
    required this.style,
    required this.labels,
    required this.readOnly,
    required this.onOpenSearch,
    this.toolbarActions,
  });

  final TrJsonViewController controller;
  final TrJsonViewStyle style;
  final TrJsonViewLabels labels;
  final bool readOnly;
  final VoidCallback onOpenSearch;
  final List<Widget>? toolbarActions;

  @override
  Widget build(BuildContext context) {
    return RepaintBoundary(
      child: ListenableBuilder(
        listenable: controller.toolbarListenable,
        builder: (context, _) {
          final mode = controller.mode;
          final editable = !readOnly && !controller.isProcessing;
          final valid = controller.isValid;
          return Container(
            decoration: BoxDecoration(
              color: style.toolbarColor,
              border: Border(
                bottom: BorderSide(
                  color: style.borderColor,
                  width: style.borderWidth,
                ),
              ),
            ),
            child: SingleChildScrollView(
              scrollDirection: Axis.horizontal,
              child: Row(
                children: <Widget>[
                  const SizedBox(width: 6),
                  _ToolbarButton(
                    tooltip: labels.treeView,
                    icon: Icons.account_tree_outlined,
                    style: style,
                    selected: mode == TrJsonViewMode.tree,
                    onPressed: () => controller.setMode(TrJsonViewMode.tree),
                  ),
                  _ToolbarButton(
                    tooltip: labels.textView,
                    icon: Icons.code,
                    style: style,
                    selected: mode == TrJsonViewMode.text,
                    onPressed: () => controller.setMode(TrJsonViewMode.text),
                  ),
                  _ToolbarDivider(color: style.borderColor),
                  _ToolbarButton(
                    tooltip: labels.format,
                    icon: Icons.format_align_left,
                    style: style,
                    onPressed: editable && valid ? controller.format : null,
                  ),
                  _ToolbarButton(
                    tooltip: labels.minify,
                    icon: Icons.compress,
                    style: style,
                    onPressed: editable && valid ? controller.minify : null,
                  ),
                  _ToolbarButton(
                    tooltip: labels.sortKeys,
                    icon: Icons.sort_by_alpha,
                    style: style,
                    onPressed: editable && valid ? controller.sortKeys : null,
                  ),
                  _ToolbarDivider(color: style.borderColor),
                  _ToolbarButton(
                    tooltip: labels.expandAll,
                    icon: Icons.unfold_more,
                    style: style,
                    onPressed: mode == TrJsonViewMode.tree
                        ? controller.expandAll
                        : null,
                  ),
                  _ToolbarButton(
                    tooltip: labels.collapseAll,
                    icon: Icons.unfold_less,
                    style: style,
                    onPressed: mode == TrJsonViewMode.tree
                        ? controller.collapseAll
                        : null,
                  ),
                  _ToolbarDivider(color: style.borderColor),
                  _ToolbarButton(
                    tooltip: labels.undo,
                    icon: Icons.undo,
                    style: style,
                    onPressed:
                        editable && controller.canUndo ? controller.undo : null,
                  ),
                  _ToolbarButton(
                    tooltip: labels.redo,
                    icon: Icons.redo,
                    style: style,
                    onPressed:
                        editable && controller.canRedo ? controller.redo : null,
                  ),
                  _ToolbarButton(
                    tooltip: labels.searchHint,
                    icon: Icons.search,
                    style: style,
                    selected: controller.isSearchOpen,
                    onPressed: onOpenSearch,
                  ),
                  if (toolbarActions != null) ...toolbarActions!,
                  const SizedBox(width: 6),
                ],
              ),
            ),
          );
        },
      ),
    );
  }
}

/// Barra de busca isolada com [RepaintBoundary] e escuta granular em
/// [TrJsonViewController.searchListenable].
final class TrJsonSearchBar extends StatelessWidget {
  const TrJsonSearchBar({
    super.key,
    required this.controller,
    required this.searchController,
    required this.searchFocus,
    required this.style,
    required this.labels,
  });

  final TrJsonViewController controller;
  final TextEditingController searchController;
  final FocusNode searchFocus;
  final TrJsonViewStyle style;
  final TrJsonViewLabels labels;

  @override
  Widget build(BuildContext context) {
    return RepaintBoundary(
      child: ListenableBuilder(
        listenable: controller.searchListenable,
        builder: (context, _) {
          if (!controller.isSearchOpen) return const SizedBox.shrink();
          final count = controller.matchCount;
          final label =
              count == 0 ? '0/0' : '${controller.currentMatchIndex + 1}/$count';
          return Container(
            padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 6),
            decoration: BoxDecoration(
              color: style.surfaceColor,
              border: Border(
                bottom: BorderSide(
                  color: style.borderColor,
                  width: style.borderWidth,
                ),
              ),
            ),
            child: Row(
              children: <Widget>[
                const Icon(Icons.search, size: 18),
                const SizedBox(width: 8),
                Expanded(
                  child: SizedBox(
                    height: 34,
                    child: TextField(
                      controller: searchController,
                      focusNode: searchFocus,
                      style: style.baseTextStyle,
                      decoration: InputDecoration(
                        hintText: labels.searchHint,
                        isDense: true,
                        border: InputBorder.none,
                        contentPadding: const EdgeInsets.symmetric(
                          horizontal: 4,
                          vertical: 8,
                        ),
                      ),
                      onChanged: controller.setQuery,
                      onSubmitted: (_) => controller.nextMatch(),
                    ),
                  ),
                ),
                Text(label, style: style.statusTextStyle),
                const SizedBox(width: 4),
                _ToolbarButton(
                  tooltip: labels.previousMatch,
                  icon: Icons.keyboard_arrow_up,
                  style: style,
                  onPressed: count > 0 ? controller.previousMatch : null,
                ),
                _ToolbarButton(
                  tooltip: labels.nextMatch,
                  icon: Icons.keyboard_arrow_down,
                  style: style,
                  onPressed: count > 0 ? controller.nextMatch : null,
                ),
                _ToolbarButton(
                  tooltip: labels.closeSearch,
                  icon: Icons.close,
                  style: style,
                  onPressed: controller.closeSearch,
                ),
              ],
            ),
          );
        },
      ),
    );
  }
}

final class _ToolbarButton extends StatelessWidget {
  const _ToolbarButton({
    required this.tooltip,
    required this.icon,
    required this.style,
    this.onPressed,
    this.selected = false,
  });

  final String tooltip;
  final IconData icon;
  final TrJsonViewStyle style;
  final VoidCallback? onPressed;
  final bool selected;

  @override
  Widget build(BuildContext context) {
    return Tooltip(
      message: tooltip,
      child: Semantics(
        button: true,
        label: tooltip,
        selected: selected,
        child: IconButton(
          icon: Icon(icon, size: 18),
          color: selected ? style.accentColor : style.mutedTextColor,
          hoverColor: style.hoverColor,
          constraints: const BoxConstraints.tightFor(width: 34, height: 34),
          padding: EdgeInsets.zero,
          visualDensity: VisualDensity.compact,
          style: IconButton.styleFrom(
            tapTargetSize: MaterialTapTargetSize.shrinkWrap,
          ),
          onPressed: onPressed,
        ),
      ),
    );
  }
}

final class _ToolbarDivider extends StatelessWidget {
  const _ToolbarDivider({required this.color});

  final Color color;

  @override
  Widget build(BuildContext context) {
    return Container(
      width: 1,
      height: 22,
      margin: const EdgeInsets.symmetric(horizontal: 6),
      color: color,
    );
  }
}
