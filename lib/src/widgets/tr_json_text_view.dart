import 'package:material_ui/material_ui.dart';

import 'package:trama_json_view/src/tr_json_view_controller.dart';
import 'package:trama_json_view/src/tr_json_view_style.dart';

/// Vista de texto JSON com gutter sincronizado e virtualizado.
///
/// - `RepaintBoundary` isola gutter e `TextField` em camadas separadas.
/// - Estilos de texto pré-calculados fora do `itemBuilder`.
/// - Escuta granular em [TrJsonViewController.textListenable].
final class TrJsonTextView extends StatefulWidget {
  const TrJsonTextView({
    super.key,
    required this.controller,
    required this.textController,
    required this.style,
    required this.readOnly,
    required this.showLineNumbers,
  });

  final TrJsonViewController controller;
  final TextEditingController textController;
  final TrJsonViewStyle style;
  final bool readOnly;
  final bool showLineNumbers;

  @override
  State<TrJsonTextView> createState() => _TrJsonTextViewState();
}

class _TrJsonTextViewState extends State<TrJsonTextView> {
  static const int _virtualizedReadOnlyCharThreshold = 10000;
  static const int _virtualizedReadOnlyLineThreshold = 200;

  final ScrollController _textScroll = ScrollController();
  final ScrollController _gutterScroll = ScrollController();
  bool _syncingScroll = false;

  String _lineAt(String text, List<int> lineStarts, int index) {
    final start = lineStarts[index];
    var end =
        index + 1 < lineStarts.length ? lineStarts[index + 1] - 1 : text.length;
    if (end > start && text.codeUnitAt(end - 1) == 0x0D) {
      end--;
    }
    if (end <= start) return '';
    return text.substring(start, end);
  }

  @override
  void dispose() {
    _textScroll.dispose();
    _gutterScroll.dispose();
    super.dispose();
  }

  void _syncScroll(ScrollController from, ScrollController to, double pixels) {
    if (_syncingScroll || !to.hasClients || !from.hasClients) return;
    final current = to.position.pixels;
    if ((current - pixels).abs() < 0.5) return;
    _syncingScroll = true;
    try {
      to.jumpTo(
        pixels.clamp(to.position.minScrollExtent, to.position.maxScrollExtent),
      );
    } catch (_) {
      // Gutter/texto ainda montando — sincroniza no próximo frame.
    } finally {
      _syncingScroll = false;
    }
  }

  @override
  Widget build(BuildContext context) {
    final style = widget.style;
    final lineHeight = style.fontSize * 1.45;
    final normalLineStyle = style.baseTextStyle.copyWith(
      color: style.mutedTextColor,
      fontWeight: FontWeight.w400,
    );
    final errorLineStyle = style.baseTextStyle.copyWith(
      color: style.errorColor,
      fontWeight: FontWeight.w700,
    );
    final editorTextStyle = style.baseTextStyle.copyWith(height: 1.45);

    return Row(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: <Widget>[
        if (widget.showLineNumbers)
          RepaintBoundary(
            child: Container(
              width: 52,
              decoration: BoxDecoration(
                color: style.surfaceColor,
                border: Border(
                  right: BorderSide(
                    color: style.borderColor,
                    width: style.borderWidth,
                  ),
                ),
              ),
              child: ListenableBuilder(
                listenable: widget.controller.textListenable,
                builder: (context, _) {
                  final lines = widget.controller.lineCount;
                  final errorLines = widget.controller.errorLines;
                  final selectedLine =
                      widget.controller.selectedDiagnostic?.line;
                  return ExcludeSemantics(
                    child: NotificationListener<ScrollUpdateNotification>(
                      onNotification: (notification) {
                        _syncScroll(
                          _gutterScroll,
                          _textScroll,
                          notification.metrics.pixels,
                        );
                        return false;
                      },
                      child: ListView.builder(
                        controller: _gutterScroll,
                        padding: const EdgeInsets.symmetric(vertical: 10),
                        itemCount: lines,
                        itemExtent: lineHeight,
                        addAutomaticKeepAlives: false,
                        addRepaintBoundaries: false,
                        itemBuilder: (context, index) {
                          final lineNumber = index + 1;
                          final hasError = errorLines.contains(lineNumber);
                          final selected = selectedLine == lineNumber;
                          return ColoredBox(
                            color: selected
                                ? style.matchColor
                                : Colors.transparent,
                            child: Padding(
                              padding: const EdgeInsets.only(right: 8),
                              child: Row(
                                mainAxisAlignment: MainAxisAlignment.end,
                                children: <Widget>[
                                  if (hasError)
                                    Icon(
                                      Icons.error,
                                      size: 10,
                                      color: style.errorColor,
                                    ),
                                  const SizedBox(width: 2),
                                  Flexible(
                                    child: Text(
                                      '$lineNumber',
                                      maxLines: 1,
                                      overflow: TextOverflow.ellipsis,
                                      style: hasError
                                          ? errorLineStyle
                                          : normalLineStyle,
                                    ),
                                  ),
                                ],
                              ),
                            ),
                          );
                        },
                      ),
                    ),
                  );
                },
              ),
            ),
          ),
        Expanded(
          child: RepaintBoundary(
            child: ListenableBuilder(
              listenable: widget.controller.textListenable,
              builder: (context, _) {
                final text = widget.controller.text;
                final useVirtualizedReadOnly = widget.readOnly &&
                    (text.length >= _virtualizedReadOnlyCharThreshold ||
                        widget.controller.lineCount >=
                            _virtualizedReadOnlyLineThreshold);

                if (useVirtualizedReadOnly) {
                  final lineStarts = widget.controller.lineStarts;
                  final lineCount = lineStarts.length;
                  return SelectionArea(
                    child: NotificationListener<ScrollUpdateNotification>(
                      onNotification: (notification) {
                        _syncScroll(
                          _textScroll,
                          _gutterScroll,
                          notification.metrics.pixels,
                        );
                        return false;
                      },
                      child: ListView.builder(
                        controller: _textScroll,
                        padding: const EdgeInsets.symmetric(
                          horizontal: 10,
                          vertical: 10,
                        ),
                        itemCount: lineCount,
                        itemExtent: lineHeight,
                        addAutomaticKeepAlives: false,
                        addRepaintBoundaries: false,
                        itemBuilder: (context, index) {
                          return Align(
                            alignment: Alignment.centerLeft,
                            child: Text(
                              _lineAt(text, lineStarts, index),
                              maxLines: 1,
                              softWrap: false,
                              overflow: TextOverflow.clip,
                              style: editorTextStyle,
                            ),
                          );
                        },
                      ),
                    ),
                  );
                }

                return NotificationListener<ScrollUpdateNotification>(
                  onNotification: (notification) {
                    _syncScroll(
                      _textScroll,
                      _gutterScroll,
                      notification.metrics.pixels,
                    );
                    return false;
                  },
                  child: TextField(
                    controller: widget.textController,
                    scrollController: _textScroll,
                    readOnly: widget.readOnly,
                    expands: true,
                    maxLines: null,
                    minLines: null,
                    keyboardType: TextInputType.multiline,
                    textAlignVertical: TextAlignVertical.top,
                    style: editorTextStyle,
                    cursorColor: style.accentColor,
                    decoration: const InputDecoration(
                      border: InputBorder.none,
                      filled: false,
                      contentPadding: EdgeInsets.symmetric(
                        horizontal: 10,
                        vertical: 10,
                      ),
                    ),
                  ),
                );
              },
            ),
          ),
        ),
      ],
    );
  }
}
