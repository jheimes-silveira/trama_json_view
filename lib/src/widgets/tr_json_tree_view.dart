import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';

import 'package:trama_json_view/src/tr_json_edit.dart';
import 'package:trama_json_view/src/tr_json_flat_tree.dart';
import 'package:trama_json_view/src/tr_json_parser.dart';
import 'package:trama_json_view/src/tr_json_path.dart';
import 'package:trama_json_view/src/tr_json_view_controller.dart';
import 'package:trama_json_view/src/tr_json_view_labels.dart';
import 'package:trama_json_view/src/tr_json_view_style.dart';
import 'package:trama_json_view/src/tr_json_worker.dart';

/// Vista em árvore virtualizada de alta performance.
///
/// - Usa [TrJsonFlatTree] (zero alocações de `TrJsonPath` no flatten).
/// - `ListView.builder` com `itemExtent` fixo e `addAutomaticKeepAlives: false`.
/// - Seleção, hover e busca são isolados por linha via listeners seletivos:
///   mover o mouse ou clicar em um nó reconstrói apenas as 2 linhas afetadas.
/// - Botões de ação só são montados na linha em hover/seleção, reduzindo a
///   árvore de widgets por linha visível em ~10x durante o scroll.
final class TrJsonTreeView extends StatefulWidget {
  const TrJsonTreeView({
    super.key,
    required this.controller,
    required this.style,
    required this.labels,
    required this.readOnly,
    required this.indent,
  });

  final TrJsonViewController controller;
  final TrJsonViewStyle style;
  final TrJsonViewLabels labels;
  final bool readOnly;
  final int indent;

  @override
  State<TrJsonTreeView> createState() => _TrJsonTreeViewState();
}

/// Sinalizador direcionado por índice de linha (O(1) por transição de hover).
final class _TrTreeRowSignal {
  final Map<int, VoidCallback> _listeners = <int, VoidCallback>{};

  void addListener(int index, VoidCallback listener) {
    _listeners[index] = listener;
  }

  void removeListener(int index, VoidCallback listener) {
    if (_listeners[index] == listener) {
      _listeners.remove(index);
    }
  }

  void notifyIndex(int? index) {
    if (index == null) return;
    _listeners[index]?.call();
  }

  void clear() => _listeners.clear();
}

class _TrJsonTreeViewState extends State<TrJsonTreeView> {
  int? _hoveredIndex;
  final _TrTreeRowSignal _hoverSignal = _TrTreeRowSignal();
  final _TrTreeRowSignal _selectionEditSignal = _TrTreeRowSignal();
  TrJsonFlatTree? _trackedFlatTree;
  int? _selectedIndex;
  int? _editingIndex;
  TrJsonPath? _editingPath;
  int? _pendingSelectedIndex;
  final TextEditingController _editCtrl = TextEditingController();

  @override
  void initState() {
    super.initState();
    widget.controller.selectedPathListenable
        .addListener(_onSelectedPathChanged);
  }

  void _setHoveredIndex(int? next) {
    if (_hoveredIndex == next) return;
    final prev = _hoveredIndex;
    _hoveredIndex = next;
    _hoverSignal.notifyIndex(prev);
    _hoverSignal.notifyIndex(next);
  }

  int? _readHoveredIndex() => _hoveredIndex;
  int? _readSelectedIndex() => _selectedIndex;
  int? _readEditingIndex() => _editingIndex;

  int? _findPathIndex(TrJsonFlatTree flatTree, TrJsonPath? path) {
    return flatTree.findPathIndex(path);
  }

  void _syncTrackedFlatTree(TrJsonFlatTree flatTree) {
    if (identical(_trackedFlatTree, flatTree)) return;
    _trackedFlatTree = flatTree;
    _selectedIndex = _findPathIndex(flatTree, widget.controller.selectedPath);
    if (_editingPath != null) {
      _editingIndex = _findPathIndex(flatTree, _editingPath);
      if (_editingIndex == null) _editingPath = null;
    } else {
      _editingIndex = null;
    }
  }

  void _onSelectedPathChanged() {
    final flatTree = widget.controller.flatTree;
    if (!identical(flatTree, _trackedFlatTree)) {
      // A árvore achatada mudou; o rebuild completo ressincroniza as linhas.
      return;
    }
    final prev = _selectedIndex;
    final path = widget.controller.selectedPath;
    final hint = _pendingSelectedIndex;
    final next = (hint != null &&
            hint >= 0 &&
            hint < flatTree.length &&
            flatTree.matchesPath(hint, path))
        ? hint
        : _findPathIndex(flatTree, path);
    if (prev == next) return;
    _selectedIndex = next;
    _selectionEditSignal.notifyIndex(prev);
    if (next != prev) _selectionEditSignal.notifyIndex(next);
  }

  void _selectPath(TrJsonPath path, int index) {
    _pendingSelectedIndex = index;
    widget.controller.selectPath(path);
    _pendingSelectedIndex = null;
  }

  @override
  void didUpdateWidget(TrJsonTreeView oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.controller != widget.controller) {
      oldWidget.controller.selectedPathListenable
          .removeListener(_onSelectedPathChanged);
      widget.controller.selectedPathListenable
          .addListener(_onSelectedPathChanged);
      _setHoveredIndex(null);
      _editingPath = null;
      _editingIndex = null;
      _trackedFlatTree = null;
      _selectedIndex = null;
    }
  }

  @override
  void dispose() {
    widget.controller.selectedPathListenable
        .removeListener(_onSelectedPathChanged);
    _hoverSignal.clear();
    _selectionEditSignal.clear();
    _editCtrl.dispose();
    super.dispose();
  }

  void _startEdit(TrJsonPath path, Object? value, int index) {
    _editCtrl.text = value is String ? value : trJsonEncode(value, indent: 0);
    final prev = _editingIndex;
    _editingPath = path;
    _editingIndex = index;
    if (prev != index) _selectionEditSignal.notifyIndex(prev);
    _selectionEditSignal.notifyIndex(index);
  }

  void _commitEdit(TrJsonPath path, Object? currentValue, int index) {
    final raw = _editCtrl.text;
    Object? newValue;
    if (currentValue is String) {
      newValue = raw;
    } else {
      final result = trParseJson(raw.isEmpty ? 'null' : raw);
      if (!result.isValid) return;
      newValue = result.value;
    }
    final prev = _editingIndex;
    _editingPath = null;
    _editingIndex = null;
    if (prev != null) _selectionEditSignal.notifyIndex(prev);
    widget.controller.updateValue(path, newValue);
  }

  @override
  Widget build(BuildContext context) {
    final style = widget.style;
    final labels = widget.labels;
    final badgeStyle = style.statusTextStyle.copyWith(fontSize: 10);
    final badgeDecoration = BoxDecoration(
      color: style.surfaceColor,
      borderRadius: BorderRadius.circular(4),
    );
    final bannerTextStyle = style.statusTextStyle.copyWith(
      color: style.textColor,
    );

    return RepaintBoundary(
      child: ListenableBuilder(
        listenable: widget.controller.treeListenable,
        builder: (context, _) {
          final value = widget.controller.value;
          final showBanner = !widget.controller.isValid && value != null;
          final flatTree = widget.controller.flatTree;
          _syncTrackedFlatTree(flatTree);

          return Column(
            children: <Widget>[
              if (showBanner)
                Container(
                  width: double.infinity,
                  padding: const EdgeInsets.symmetric(
                    horizontal: 12,
                    vertical: 8,
                  ),
                  color: style.matchColor,
                  child: Row(
                    children: <Widget>[
                      Icon(
                        Icons.warning_amber_outlined,
                        size: 16,
                        color: style.errorColor,
                      ),
                      const SizedBox(width: 8),
                      Expanded(
                        child: Text(
                          labels.lastValidDocument,
                          maxLines: 2,
                          overflow: TextOverflow.ellipsis,
                          style: bannerTextStyle,
                        ),
                      ),
                    ],
                  ),
                ),
              Expanded(
                child: flatTree.isEmpty
                    ? Center(
                        child: Text(
                          labels.emptyDocument,
                          style: style.baseTextStyle,
                        ),
                      )
                    : MouseRegion(
                        onExit: (_) => _setHoveredIndex(null),
                        child: ListView.builder(
                          padding: const EdgeInsets.symmetric(vertical: 6),
                          itemCount: flatTree.length,
                          itemExtent: style.rowHeight,
                          addAutomaticKeepAlives: false,
                          addRepaintBoundaries: true,
                          itemBuilder: (context, index) => _TrTreeRow(
                            flatTree: flatTree,
                            index: index,
                            controller: widget.controller,
                            hoverSignal: _hoverSignal,
                            readHoveredIndex: _readHoveredIndex,
                            onHoverEnter: _setHoveredIndex,
                            selectionEditSignal: _selectionEditSignal,
                            readSelectedIndex: _readSelectedIndex,
                            readEditingIndex: _readEditingIndex,
                            onSelect: _selectPath,
                            editCtrl: _editCtrl,
                            style: style,
                            badgeStyle: badgeStyle,
                            badgeDecoration: badgeDecoration,
                            labels: labels,
                            readOnly: widget.readOnly,
                            indent: widget.indent,
                            onStartEdit: _startEdit,
                            onCommitEdit: _commitEdit,
                          ),
                        ),
                      ),
              ),
            ],
          );
        },
      ),
    );
  }
}

final class _TrTreeRow extends StatefulWidget {
  const _TrTreeRow({
    required this.flatTree,
    required this.index,
    required this.controller,
    required this.hoverSignal,
    required this.readHoveredIndex,
    required this.onHoverEnter,
    required this.selectionEditSignal,
    required this.readSelectedIndex,
    required this.readEditingIndex,
    required this.onSelect,
    required this.editCtrl,
    required this.style,
    required this.badgeStyle,
    required this.badgeDecoration,
    required this.labels,
    required this.readOnly,
    required this.indent,
    required this.onStartEdit,
    required this.onCommitEdit,
  });

  final TrJsonFlatTree flatTree;
  final int index;
  final TrJsonViewController controller;
  final _TrTreeRowSignal hoverSignal;
  final int? Function() readHoveredIndex;
  final ValueChanged<int> onHoverEnter;
  final _TrTreeRowSignal selectionEditSignal;
  final int? Function() readSelectedIndex;
  final int? Function() readEditingIndex;
  final void Function(TrJsonPath path, int index) onSelect;
  final TextEditingController editCtrl;
  final TrJsonViewStyle style;
  final TextStyle badgeStyle;
  final BoxDecoration badgeDecoration;
  final TrJsonViewLabels labels;
  final bool readOnly;
  final int indent;
  final void Function(TrJsonPath path, Object? value, int index) onStartEdit;
  final void Function(TrJsonPath path, Object? currentValue, int index)
      onCommitEdit;

  @override
  State<_TrTreeRow> createState() => _TrTreeRowState();
}

class _TrTreeRowState extends State<_TrTreeRow> {
  late bool _hovered;
  late bool _selected;
  late bool _matched;
  late bool _editing;

  @override
  void initState() {
    super.initState();
    _syncFlags();
    _attach(widget);
  }

  @override
  void didUpdateWidget(_TrTreeRow oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.controller != widget.controller ||
        oldWidget.hoverSignal != widget.hoverSignal ||
        oldWidget.selectionEditSignal != widget.selectionEditSignal ||
        oldWidget.index != widget.index) {
      _detach(oldWidget);
      _attach(widget);
    }
    _syncFlags();
  }

  @override
  void dispose() {
    _detach(widget);
    super.dispose();
  }

  void _attach(_TrTreeRow w) {
    w.hoverSignal.addListener(w.index, _onHoverSignal);
    w.selectionEditSignal.addListener(w.index, _onSelectionEditSignal);
    w.controller.queryLowerListenable.addListener(_onQuerySignal);
  }

  void _detach(_TrTreeRow w) {
    w.hoverSignal.removeListener(w.index, _onHoverSignal);
    w.selectionEditSignal.removeListener(w.index, _onSelectionEditSignal);
    w.controller.queryLowerListenable.removeListener(_onQuerySignal);
  }

  void _syncFlags() {
    final flatTree = widget.flatTree;
    final idx = widget.index;
    _hovered = widget.readHoveredIndex() == idx;
    _selected = widget.readSelectedIndex() == idx;
    _editing = widget.readEditingIndex() == idx;
    _matched = _computeMatched(
      flatTree.nodes[idx],
      widget.controller.queryLowerListenable.value,
    );
  }

  void _onHoverSignal() {
    if (!mounted) return;
    final nextHovered = widget.readHoveredIndex() == widget.index;
    if (nextHovered != _hovered) {
      setState(() => _hovered = nextHovered);
    }
  }

  void _onSelectionEditSignal() {
    if (!mounted) return;
    final idx = widget.index;
    final nextSelected = widget.readSelectedIndex() == idx;
    final nextEditing = widget.readEditingIndex() == idx;
    if (nextSelected != _selected || nextEditing != _editing) {
      setState(() {
        _selected = nextSelected;
        _editing = nextEditing;
      });
    }
  }

  void _onQuerySignal() {
    if (!mounted) return;
    final flatTree = widget.flatTree;
    final idx = widget.index;
    if (idx >= flatTree.length) return;
    final nextMatched = _computeMatched(
      flatTree.nodes[idx],
      widget.controller.queryLowerListenable.value,
    );
    if (nextMatched != _matched) {
      setState(() => _matched = nextMatched);
    }
  }

  static const int _maxPreviewStringLength = 256;

  static bool _computeMatched(TrJsonFlatNode node, String queryLower) {
    if (queryLower.isEmpty) return false;
    final seg = node.segment;
    if (seg != null && '$seg'.toLowerCase().contains(queryLower)) {
      return true;
    }
    final value = node.value;
    if (value is String) {
      final sample = value.length > 4096 ? value.substring(0, 4096) : value;
      return sample.toLowerCase().contains(queryLower);
    }
    if (value is Map) {
      return 'objeto ${value.length}'.contains(queryLower);
    }
    if (value is List) {
      return 'lista ${value.length}'.contains(queryLower);
    }
    return '$value'.toLowerCase().contains(queryLower);
  }

  static TextStyle _styleForType(TrJsonNodeType type, TrJsonViewStyle style) {
    return switch (type) {
      TrJsonNodeType.string => style.stringTextStyle,
      TrJsonNodeType.number => style.numberTextStyle,
      TrJsonNodeType.boolean => style.booleanTextStyle,
      TrJsonNodeType.nullValue => style.nullTextStyle,
      TrJsonNodeType.object || TrJsonNodeType.array => style.bracketTextStyle,
    };
  }

  static String _typeLabel(TrJsonNodeType type) {
    return switch (type) {
      TrJsonNodeType.object => 'objeto',
      TrJsonNodeType.array => 'lista',
      TrJsonNodeType.string => 'texto',
      TrJsonNodeType.number => 'número',
      TrJsonNodeType.boolean => 'booleano',
      TrJsonNodeType.nullValue => 'nulo',
    };
  }

  @override
  Widget build(BuildContext context) {
    final node = widget.flatTree.nodes[widget.index];
    final style = widget.style;
    final labels = widget.labels;
    final value = node.value;
    final isContainer = node.isContainer;
    final typeLabel = _typeLabel(node.nodeType);

    final String keyText;
    if (node.segment == null) {
      keyText = r'$ ';
    } else if (node.segment is int) {
      keyText = '[${node.segment}]: ';
    } else {
      keyText = '"${node.segment}": ';
    }

    final String preview;
    if (value is Map) {
      final len = value.length;
      preview = '$typeLabel • $len ${len == 1 ? 'item' : 'itens'}';
    } else if (value is List) {
      final len = value.length;
      preview = '$typeLabel • $len ${len == 1 ? 'item' : 'itens'}';
    } else if (value is String) {
      preview = value.length > _maxPreviewStringLength
          ? '"${value.substring(0, _maxPreviewStringLength)}…"'
          : '"$value"';
    } else {
      preview = '$value';
    }

    final Color background;
    if (_selected) {
      background = style.selectedColor;
    } else if (_matched) {
      background = style.matchColor;
    } else if (_hovered) {
      background = style.hoverColor;
    } else {
      background = Colors.transparent;
    }

    final showActions =
        !widget.readOnly && !_editing && (_hovered || _selected);

    return MouseRegion(
      onEnter: (_) => widget.onHoverEnter(widget.index),
      child: Semantics(
        button: true,
        label: '${node.segment ?? 'raiz'}: $preview',
        selected: _selected,
        child: GestureDetector(
          behavior: HitTestBehavior.opaque,
          onTap: () => widget.onSelect(
            widget.flatTree.pathAt(widget.index),
            widget.index,
          ),
          onDoubleTap: (!widget.readOnly && !_editing)
              ? () => widget.onStartEdit(
                    widget.flatTree.pathAt(widget.index),
                    value,
                    widget.index,
                  )
              : null,
          child: ColoredBox(
            color: background,
            child: Padding(
              padding: EdgeInsets.only(
                left: 6 + node.depth * style.indentWidth,
                right: 4,
              ),
              child: Row(
                children: <Widget>[
                  if (isContainer)
                    _TrLiteChevron(
                      expanded: node.expanded,
                      color: style.mutedTextColor,
                      onTap: () =>
                          widget.controller.toggleExpandedAt(widget.index),
                    )
                  else
                    const SizedBox(width: 28),
                  Flexible(
                    child: _editing
                        ? SizedBox(
                            height: style.rowHeight - 4,
                            child: TextField(
                              controller: widget.editCtrl,
                              autofocus: true,
                              style: style.baseTextStyle,
                              decoration: const InputDecoration(
                                isDense: true,
                                border: OutlineInputBorder(),
                                contentPadding: EdgeInsets.symmetric(
                                  horizontal: 6,
                                  vertical: 2,
                                ),
                              ),
                              onSubmitted: (_) => widget.onCommitEdit(
                                widget.flatTree.pathAt(widget.index),
                                value,
                                widget.index,
                              ),
                            ),
                          )
                        : RichText(
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            text: TextSpan(
                              children: <InlineSpan>[
                                TextSpan(
                                  text: keyText,
                                  style: node.isRoot
                                      ? style.bracketTextStyle
                                      : style.keyTextStyle,
                                ),
                                TextSpan(
                                  text: preview,
                                  style: _styleForType(node.nodeType, style),
                                ),
                              ],
                            ),
                          ),
                  ),
                  const SizedBox(width: 6),
                  DecoratedBox(
                    decoration: widget.badgeDecoration,
                    child: Padding(
                      padding: const EdgeInsets.symmetric(
                        horizontal: 6,
                        vertical: 1,
                      ),
                      child: Text(typeLabel, style: widget.badgeStyle),
                    ),
                  ),
                  if (showActions) ...<Widget>[
                    if (isContainer)
                      _TrLiteActionIcon(
                        tooltip: labels.addChild,
                        icon: Icons.add,
                        color: style.mutedTextColor,
                        onTap: () => widget.controller.addChild(
                          widget.flatTree.pathAt(widget.index),
                        ),
                      )
                    else
                      _TrLiteActionIcon(
                        tooltip: labels.editValue,
                        icon: Icons.edit_outlined,
                        color: style.mutedTextColor,
                        onTap: () => widget.onStartEdit(
                          widget.flatTree.pathAt(widget.index),
                          value,
                          widget.index,
                        ),
                      ),
                    if (!node.isRoot)
                      _TrLiteActionIcon(
                        tooltip: labels.duplicate,
                        icon: Icons.copy_outlined,
                        color: style.mutedTextColor,
                        onTap: () => widget.controller.duplicate(
                          widget.flatTree.pathAt(widget.index),
                        ),
                      ),
                    _TrLiteActionIcon(
                      tooltip: labels.copyValue,
                      icon: Icons.content_copy,
                      color: style.mutedTextColor,
                      onTap: () {
                        if (TrJsonViewController.isLikelySmallJson(value)) {
                          Clipboard.setData(
                            ClipboardData(
                              text: trJsonEncode(value, indent: widget.indent),
                            ),
                          );
                        } else {
                          TrJsonWorker.instance
                              .encode(value, indent: widget.indent)
                              .then((encoded) {
                            Clipboard.setData(ClipboardData(text: encoded));
                          });
                        }
                      },
                    ),
                    if (!node.isRoot)
                      _TrLiteActionIcon(
                        tooltip: labels.remove,
                        icon: Icons.delete_outline,
                        color: style.mutedTextColor,
                        onTap: () => widget.controller.removeAt(
                          widget.flatTree.pathAt(widget.index),
                        ),
                      ),
                  ],
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }
}

/// Chevron ultra-leve sem `FocusNode`, `Material` ou `ButtonStyleButton`.
final class _TrLiteChevron extends StatelessWidget {
  const _TrLiteChevron({
    required this.expanded,
    required this.color,
    required this.onTap,
  });

  final bool expanded;
  final Color color;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    return GestureDetector(
      behavior: HitTestBehavior.opaque,
      onTap: onTap,
      child: SizedBox(
        width: 28,
        height: 28,
        child: Icon(
          expanded ? Icons.expand_more : Icons.chevron_right,
          size: 18,
          color: color,
        ),
      ),
    );
  }
}

/// Ação compacta de linha sem o custo de `IconButton`/`FocusNode`.
final class _TrLiteActionIcon extends StatelessWidget {
  const _TrLiteActionIcon({
    required this.tooltip,
    required this.icon,
    required this.color,
    required this.onTap,
  });

  final String tooltip;
  final IconData icon;
  final Color color;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    return Tooltip(
      message: tooltip,
      child: GestureDetector(
        behavior: HitTestBehavior.opaque,
        onTap: onTap,
        child: SizedBox(
          width: 26,
          height: 26,
          child: Icon(icon, size: 16, color: color),
        ),
      ),
    );
  }
}
