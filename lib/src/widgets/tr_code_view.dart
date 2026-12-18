import 'dart:collection';
import 'dart:math' as math;

import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';

import 'package:trama_json_view/src/tr_code_block_extractor.dart';
import 'package:trama_json_view/src/tr_json_view_style.dart';

/// Sinalizador direcionado por índice de linha (O(1) por transição de hover/clique).
final class _TrLineSignal {
  final Map<int, List<VoidCallback>> _listeners = <int, List<VoidCallback>>{};

  void addListener(int index, VoidCallback listener) {
    (_listeners[index] ??= <VoidCallback>[]).add(listener);
  }

  void removeListener(int index, VoidCallback listener) {
    final list = _listeners[index];
    if (list == null) return;
    list.remove(listener);
    if (list.isEmpty) _listeners.remove(index);
  }

  void notifyIndices(Iterable<int> indices) {
    for (final index in indices) {
      final list = _listeners[index];
      if (list == null) continue;
      for (var i = 0; i < list.length; i++) {
        list[i]();
      }
    }
  }

  Iterable<int> registeredInRange(int start, int end) sync* {
    if (_listeners.isEmpty) return;
    final rangeLen = end - start + 1;
    if (rangeLen <= _listeners.length) {
      for (var i = start; i <= end; i++) {
        if (_listeners.containsKey(i)) yield i;
      }
    } else {
      for (final index in _listeners.keys) {
        if (index >= start && index <= end) yield index;
      }
    }
  }

  void clear() => _listeners.clear();
}

@immutable
final class _CodeInteractionState {
  const _CodeInteractionState({
    this.hoveredLine,
    this.selectedLine,
    this.copiedBlockLine,
    this.activeBlock,
  });

  final int? hoveredLine;
  final int? selectedLine;
  final int? copiedBlockLine;
  final TrCodeBlock? activeBlock;

  int? get activeLine => hoveredLine ?? selectedLine;
  bool get showPillLabel => selectedLine != null && hoveredLine == null;
}

/// Visualizador de código-fonte de alta performance para `TrJsonView.code`.
///
/// Arquitetura de renderização:
/// - Usa [TrCodeDocument] pré-indexado (zero `replaceAll`/`split` em hover).
/// - Destaque de sintaxe preguiçoso por linha (só tokeniza linhas visíveis).
/// - Sem `IntrinsicWidth`: largura horizontal medida em O(1) via `TextPainter`
///   na linha mais longa.
/// - Virtualizado com `ListView.builder` (`itemExtent` fixo) sempre que houver
///   altura limitada (`maxHeight` ou constraints do pai).
/// - Hover, seleção e estado de cópia isolados em `ValueNotifier` com listeners
///   seletivos por linha: mover o mouse nunca reconstrói o documento inteiro.
final class TrCodeViewBody extends StatefulWidget {
  const TrCodeViewBody({
    super.key,
    required this.code,
    required this.language,
    required this.title,
    required this.showToolbar,
    required this.showLineNumbers,
    required this.maxHeight,
    required this.style,
    required this.radius,
    required this.semanticsLabel,
    required this.toolbarActions,
    required this.onCopied,
    required this.enableBlockCopy,
    required this.onBlockCopied,
  });

  final String code;
  final String language;
  final String? title;
  final bool showToolbar;
  final bool showLineNumbers;
  final double? maxHeight;
  final TrJsonViewStyle style;
  final BorderRadiusGeometry radius;
  final String? semanticsLabel;
  final List<Widget>? toolbarActions;
  final VoidCallback? onCopied;
  final bool enableBlockCopy;
  final ValueChanged<String>? onBlockCopied;

  @override
  State<TrCodeViewBody> createState() => _TrCodeViewBodyState();
}

class _TrCodeViewBodyState extends State<TrCodeViewBody> {
  static const double _lineHeightFactor = 1.5;
  static const double _verticalPadding = 14.0;
  static const double _copyButtonReserve = 164.0;
  static const int _virtualizationLineThreshold = 25;
  static const double _defaultVirtualizedMaxHeight = 480.0;
  static const int _maxSpanCacheEntries = 500;
  static const int _maxHighlightLineLength = 1000;

  static const Set<String> _dartKeywords = <String>{
    'import',
    'export',
    'part',
    'class',
    'enum',
    'final',
    'const',
    'var',
    'void',
    'return',
    'if',
    'else',
    'for',
    'in',
    'while',
    'switch',
    'case',
    'default',
    'true',
    'false',
    'null',
    'extends',
    'implements',
    'with',
    'required',
    'super',
    'this',
    'static',
    'async',
    'await',
    'new',
  };

  static final RegExp _dartTokenPattern = RegExp(
    r'//[^\n]*'
    r'|/\*[\s\S]*?\*/'
    r"|'(?:\\.|[^'\\])*'"
    r'|"(?:\\.|[^"\\])*"'
    r'|\b\d+(?:\.\d+)?\b'
    r'|\b[A-Z][A-Za-z0-9_]*\b'
    r'|\b[a-z_][A-Za-z0-9_]*\b',
  );

  final ValueNotifier<bool> _copiedNotifier = ValueNotifier<bool>(false);
  _CodeInteractionState _interactionState = const _CodeInteractionState();
  final _TrLineSignal _lineSignal = _TrLineSignal();

  final ScrollController _gutterScroll = ScrollController();
  final ScrollController _codeScroll = ScrollController();
  bool _syncingScroll = false;

  // Caches do documento e destaque preguiçoso por linha (LRU).
  late TrCodeDocument _doc;
  final LinkedHashMap<int, List<TextSpan>> _spanCache =
      LinkedHashMap<int, List<TextSpan>>();
  late double _measuredLongestLineWidth;
  late TextStyle _lineBaseStyle;
  late TextStyle _commentStyle;
  late TextStyle _keywordStyle;
  late TextStyle _gutterNormalStyle;
  late TextStyle _gutterActiveStyle;

  String? _cachedCode;
  String? _cachedLanguage;
  TrJsonViewStyle? _cachedStyle;

  bool get _isTouchPlatform =>
      defaultTargetPlatform == TargetPlatform.android ||
      defaultTargetPlatform == TargetPlatform.iOS;

  @override
  void initState() {
    super.initState();
    _ensureCache();
  }

  @override
  void didUpdateWidget(TrCodeViewBody oldWidget) {
    super.didUpdateWidget(oldWidget);
    _ensureCache();
  }

  @override
  void dispose() {
    _copiedNotifier.dispose();
    _lineSignal.clear();
    _gutterScroll.dispose();
    _codeScroll.dispose();
    super.dispose();
  }

  _CodeInteractionState _readInteraction() => _interactionState;

  void _updateInteraction(_CodeInteractionState next) {
    final prev = _interactionState;
    _interactionState = next;

    final affected = <int>{};
    if (prev.activeLine != next.activeLine) {
      if (prev.activeLine != null) affected.add(prev.activeLine!);
      if (next.activeLine != null) affected.add(next.activeLine!);
    }
    if (prev.copiedBlockLine != next.copiedBlockLine) {
      if (prev.copiedBlockLine != null) affected.add(prev.copiedBlockLine!);
      if (next.copiedBlockLine != null) affected.add(next.copiedBlockLine!);
    }
    if (prev.showPillLabel != next.showPillLabel && next.activeLine != null) {
      affected.add(next.activeLine!);
    }
    final prevBlock = prev.activeBlock;
    final nextBlock = next.activeBlock;
    if (prevBlock?.startLine != nextBlock?.startLine ||
        prevBlock?.endLine != nextBlock?.endLine) {
      if (prevBlock != null) {
        affected.addAll(
          _lineSignal.registeredInRange(prevBlock.startLine, prevBlock.endLine),
        );
      }
      if (nextBlock != null) {
        affected.addAll(
          _lineSignal.registeredInRange(nextBlock.startLine, nextBlock.endLine),
        );
      }
    }
    if (affected.isNotEmpty) {
      _lineSignal.notifyIndices(affected);
    }
  }

  void _ensureCache() {
    final codeChanged = _cachedCode != widget.code;
    final langChanged = _cachedLanguage != widget.language;
    final styleChanged = _cachedStyle != widget.style;
    if (!codeChanged && !langChanged && !styleChanged) return;

    final style = widget.style;
    if (codeChanged) {
      _doc = TrCodeDocument(widget.code);
      _updateInteraction(const _CodeInteractionState());
    }
    if (styleChanged || codeChanged) {
      _lineBaseStyle = style.baseTextStyle.copyWith(height: _lineHeightFactor);
      _commentStyle = style.baseTextStyle.copyWith(
        color: style.mutedTextColor,
        fontStyle: FontStyle.italic,
      );
      _keywordStyle = style.booleanTextStyle.copyWith(
        fontWeight: FontWeight.w600,
      );
      _gutterNormalStyle = style.baseTextStyle.copyWith(
        color: style.mutedTextColor,
        height: _lineHeightFactor,
      );
      _gutterActiveStyle = style.baseTextStyle.copyWith(
        color: style.textColor,
        height: _lineHeightFactor,
      );
      _measuredLongestLineWidth = _measureLineWidth(
        _doc.longestLine,
        _lineBaseStyle,
      );
    }
    _spanCache.clear();
    _cachedCode = widget.code;
    _cachedLanguage = widget.language;
    _cachedStyle = style;
  }

  static double _measureLineWidth(String line, TextStyle style) {
    if (line.isEmpty) return 0;
    // Evita TextPainter.layout() caro em strings muito longas no initState:
    // mede uma amostra fixa de fonte monoespaçada e extrapola em O(1).
    if (line.length > 160) {
      final samplePainter = TextPainter(
        text: TextSpan(text: 'MMMMMMMMMMMMMMMM', style: style),
        textDirection: TextDirection.ltr,
        maxLines: 1,
      )..layout();
      final charWidth = samplePainter.width / 16.0;
      samplePainter.dispose();
      return charWidth * line.length;
    }
    final painter = TextPainter(
      text: TextSpan(text: line, style: style),
      textDirection: TextDirection.ltr,
      maxLines: 1,
    )..layout();
    final width = painter.width;
    painter.dispose();
    return width;
  }

  List<TextSpan> _spansForLine(int index) {
    final cached = _spanCache.remove(index);
    if (cached != null) {
      _spanCache[index] = cached;
      return cached;
    }
    final line = _doc.lineAt(index);
    final spans = line.isEmpty
        ? const <TextSpan>[TextSpan(text: ' ')]
        : _highlightLine(line, widget.style);
    if (_spanCache.length >= _maxSpanCacheEntries) {
      _spanCache.remove(_spanCache.keys.first);
    }
    _spanCache[index] = spans;
    return spans;
  }

  List<TextSpan> _highlightLine(String source, TrJsonViewStyle style) {
    if (widget.language.toLowerCase() != 'dart' ||
        source.length > _maxHighlightLineLength) {
      return <TextSpan>[TextSpan(text: source, style: style.baseTextStyle)];
    }

    final spans = <TextSpan>[];
    var cursor = 0;

    for (final match in _dartTokenPattern.allMatches(source)) {
      if (match.start > cursor) {
        spans.add(
          TextSpan(
            text: source.substring(cursor, match.start),
            style: style.bracketTextStyle,
          ),
        );
      }

      final token = match.group(0)!;
      final firstCu = token.codeUnitAt(0);
      TextStyle tokenStyle;
      if (firstCu == 0x2F &&
          token.length > 1 &&
          (token.codeUnitAt(1) == 0x2F || token.codeUnitAt(1) == 0x2A)) {
        tokenStyle = _commentStyle;
      } else if (firstCu == 0x27 || firstCu == 0x22) {
        tokenStyle = style.stringTextStyle;
      } else if (firstCu >= 0x30 && firstCu <= 0x39) {
        tokenStyle = style.numberTextStyle;
      } else if (_dartKeywords.contains(token)) {
        tokenStyle = _keywordStyle;
      } else if (firstCu >= 0x41 && firstCu <= 0x5A) {
        tokenStyle = style.keyTextStyle;
      } else {
        tokenStyle = style.baseTextStyle;
      }

      spans.add(TextSpan(text: token, style: tokenStyle));
      cursor = match.end;
    }

    if (cursor < source.length) {
      spans.add(
        TextSpan(
          text: source.substring(cursor),
          style: style.bracketTextStyle,
        ),
      );
    }

    return spans;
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
      // Sincroniza no próximo frame se a lista ainda estiver montando.
    } finally {
      _syncingScroll = false;
    }
  }

  void _setHoveredLine(int? lineIndex) {
    if (!widget.enableBlockCopy) return;
    final current = _interactionState;
    if (current.hoveredLine == lineIndex) return;
    final nextActive = lineIndex ?? current.selectedLine;
    final nextBlock = nextActive != null ? _doc.extractBlock(nextActive) : null;
    _updateInteraction(
      _CodeInteractionState(
        hoveredLine: lineIndex,
        selectedLine: current.selectedLine,
        copiedBlockLine: current.copiedBlockLine,
        activeBlock: nextBlock,
      ),
    );
  }

  void _onLineTap(int lineIndex) {
    if (!widget.enableBlockCopy) return;
    final current = _interactionState;
    final block = _doc.extractBlock(lineIndex);
    final nextSelected =
        (block == null || current.selectedLine == lineIndex) ? null : lineIndex;
    final nextActive = current.hoveredLine ?? nextSelected;
    final nextBlock = nextActive == lineIndex
        ? block
        : (nextActive != null ? _doc.extractBlock(nextActive) : null);
    _updateInteraction(
      _CodeInteractionState(
        hoveredLine: current.hoveredLine,
        selectedLine: nextSelected,
        copiedBlockLine: current.copiedBlockLine,
        activeBlock: nextBlock,
      ),
    );
  }

  Future<void> _copyCode() async {
    await Clipboard.setData(ClipboardData(text: widget.code));
    widget.onCopied?.call();
    if (!mounted) return;
    _copiedNotifier.value = true;
    Future<void>.delayed(const Duration(seconds: 2), () {
      if (mounted) _copiedNotifier.value = false;
    });
  }

  Future<void> _copyBlock(int lineIndex, TrCodeBlock block) async {
    await Clipboard.setData(ClipboardData(text: block.text));
    widget.onBlockCopied?.call(block.text);
    if (!mounted) return;
    final current = _interactionState;
    _updateInteraction(
      _CodeInteractionState(
        hoveredLine: current.hoveredLine,
        selectedLine: current.selectedLine,
        copiedBlockLine: lineIndex,
        activeBlock: current.activeBlock,
      ),
    );
    Future<void>.delayed(const Duration(milliseconds: 1500), () {
      if (!mounted) return;
      final latest = _interactionState;
      if (latest.copiedBlockLine == lineIndex) {
        final clearSelected =
            _isTouchPlatform && latest.selectedLine == lineIndex;
        final nextSelected = clearSelected ? null : latest.selectedLine;
        final nextActive = latest.hoveredLine ?? nextSelected;
        _updateInteraction(
          _CodeInteractionState(
            hoveredLine: latest.hoveredLine,
            selectedLine: nextSelected,
            copiedBlockLine: null,
            activeBlock:
                nextActive != null ? _doc.extractBlock(nextActive) : null,
          ),
        );
      }
    });
  }

  @override
  Widget build(BuildContext context) {
    _ensureCache();
    final style = widget.style;
    final lineCount = _doc.lineCount;
    final lineNumberWidth = (lineCount.toString().length * 9.0) + 16.0;
    final fontSize = style.baseTextStyle.fontSize ?? style.fontSize;
    final lineHeight = fontSize * _lineHeightFactor;
    final lineStrut = StrutStyle(
      fontSize: fontSize,
      height: _lineHeightFactor,
      forceStrutHeight: true,
    );
    final totalContentHeight =
        (lineCount * lineHeight) + (_verticalPadding * 2);

    Widget codeBody = MouseRegion(
      onExit: (_) => _setHoveredLine(null),
      child: LayoutBuilder(
        builder: (context, constraints) {
          final double? boundedLimit;
          if (widget.maxHeight != null && constraints.hasBoundedHeight) {
            boundedLimit = math.min(widget.maxHeight!, constraints.maxHeight);
          } else if (widget.maxHeight != null) {
            boundedLimit = widget.maxHeight;
          } else if (constraints.hasBoundedHeight) {
            boundedLimit = constraints.maxHeight;
          } else if (lineCount > _virtualizationLineThreshold) {
            // Virtualização obrigatória para blocos grandes mesmo sem
            // maxHeight (ex.: dentro de SingleChildScrollView).
            boundedLimit = _defaultVirtualizedMaxHeight;
          } else {
            boundedLimit = null;
          }

          final gutterAreaWidth =
              widget.showLineNumbers ? (lineNumberWidth + 14.0) : 0.0;
          final availableCodeWidth = constraints.hasBoundedWidth
              ? math.max(
                  0.0,
                  constraints.maxWidth - 28.0 - gutterAreaWidth,
                )
              : 0.0;
          final contentWidth = math.max(
            availableCodeWidth,
            _measuredLongestLineWidth + _copyButtonReserve,
          );

          // Caminho virtualizado (ListView.builder) quando há altura limitada.
          if (boundedLimit != null) {
            final viewportHeight = math.min(totalContentHeight, boundedLimit);
            final needsScroll = totalContentHeight > viewportHeight + 0.5;
            final scrollPhysics =
                needsScroll ? null : const NeverScrollableScrollPhysics();

            return SizedBox(
              height: viewportHeight,
              child: Padding(
                padding: const EdgeInsets.symmetric(horizontal: 14),
                child: Row(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: <Widget>[
                    if (widget.showLineNumbers) ...<Widget>[
                      RepaintBoundary(
                        child: SizedBox(
                          width: lineNumberWidth,
                          child: ExcludeSemantics(
                            child:
                                NotificationListener<ScrollUpdateNotification>(
                              onNotification: (n) {
                                _syncScroll(
                                  _gutterScroll,
                                  _codeScroll,
                                  n.metrics.pixels,
                                );
                                return false;
                              },
                              child: ListView.builder(
                                controller: _gutterScroll,
                                physics: scrollPhysics,
                                padding: const EdgeInsets.symmetric(
                                  vertical: _verticalPadding,
                                ),
                                itemCount: lineCount,
                                itemExtent: lineHeight,
                                addAutomaticKeepAlives: false,
                                addRepaintBoundaries: false,
                                itemBuilder: (context, i) => _TrCodeGutterLine(
                                  lineIndex: i,
                                  lineHeight: lineHeight,
                                  lineStrut: lineStrut,
                                  normalStyle: _gutterNormalStyle,
                                  activeStyle: _gutterActiveStyle,
                                  hoverColor: style.hoverColor,
                                  enableBlockCopy: widget.enableBlockCopy,
                                  lineSignal: _lineSignal,
                                  readInteraction: _readInteraction,
                                  onHoverEnter: _setHoveredLine,
                                  onTap: _onLineTap,
                                ),
                              ),
                            ),
                          ),
                        ),
                      ),
                      const SizedBox(width: 14),
                    ],
                    Expanded(
                      child: RepaintBoundary(
                        child: SingleChildScrollView(
                          scrollDirection: Axis.horizontal,
                          child: SizedBox(
                            width: contentWidth,
                            height: viewportHeight,
                            child: SelectionArea(
                              child: NotificationListener<
                                  ScrollUpdateNotification>(
                                onNotification: (n) {
                                  _syncScroll(
                                    _codeScroll,
                                    _gutterScroll,
                                    n.metrics.pixels,
                                  );
                                  return false;
                                },
                                child: ListView.builder(
                                  controller: _codeScroll,
                                  physics: scrollPhysics,
                                  padding: const EdgeInsets.symmetric(
                                    vertical: _verticalPadding,
                                  ),
                                  itemCount: lineCount,
                                  itemExtent: lineHeight,
                                  addAutomaticKeepAlives: false,
                                  addRepaintBoundaries: true,
                                  itemBuilder: (context, i) => _TrCodeLineRow(
                                    lineIndex: i,
                                    lineHeight: lineHeight,
                                    lineStrut: lineStrut,
                                    baseStyle: _lineBaseStyle,
                                    spans: _spansForLine(i),
                                    style: style,
                                    enableBlockCopy: widget.enableBlockCopy,
                                    lineSignal: _lineSignal,
                                    readInteraction: _readInteraction,
                                    onHoverEnter: _setHoveredLine,
                                    onTap: _onLineTap,
                                    onCopyBlock: _copyBlock,
                                  ),
                                ),
                              ),
                            ),
                          ),
                        ),
                      ),
                    ),
                  ],
                ),
              ),
            );
          }

          // Caminho em altura ilimitada (ex.: dentro de SingleChildScrollView):
          // sem IntrinsicWidth e com hover isolado via ValueNotifier por linha.
          return Padding(
            padding: const EdgeInsets.all(_verticalPadding),
            child: Row(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: <Widget>[
                if (widget.showLineNumbers) ...<Widget>[
                  RepaintBoundary(
                    child: SizedBox(
                      width: lineNumberWidth,
                      child: ExcludeSemantics(
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.end,
                          children: <Widget>[
                            for (var i = 0; i < lineCount; i++)
                              _TrCodeGutterLine(
                                lineIndex: i,
                                lineHeight: lineHeight,
                                lineStrut: lineStrut,
                                normalStyle: _gutterNormalStyle,
                                activeStyle: _gutterActiveStyle,
                                hoverColor: style.hoverColor,
                                enableBlockCopy: widget.enableBlockCopy,
                                lineSignal: _lineSignal,
                                readInteraction: _readInteraction,
                                onHoverEnter: _setHoveredLine,
                                onTap: _onLineTap,
                              ),
                          ],
                        ),
                      ),
                    ),
                  ),
                  const SizedBox(width: 14),
                ],
                Expanded(
                  child: RepaintBoundary(
                    child: SingleChildScrollView(
                      scrollDirection: Axis.horizontal,
                      child: SelectionArea(
                        child: SizedBox(
                          width: contentWidth,
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.stretch,
                            children: <Widget>[
                              for (var i = 0; i < lineCount; i++)
                                _TrCodeLineRow(
                                  lineIndex: i,
                                  lineHeight: lineHeight,
                                  lineStrut: lineStrut,
                                  baseStyle: _lineBaseStyle,
                                  spans: _spansForLine(i),
                                  style: style,
                                  enableBlockCopy: widget.enableBlockCopy,
                                  lineSignal: _lineSignal,
                                  readInteraction: _readInteraction,
                                  onHoverEnter: _setHoveredLine,
                                  onTap: _onLineTap,
                                  onCopyBlock: _copyBlock,
                                ),
                            ],
                          ),
                        ),
                      ),
                    ),
                  ),
                ),
              ],
            ),
          );
        },
      ),
    );

    return Semantics(
      container: true,
      label: widget.semanticsLabel,
      child: Container(
        width: double.infinity,
        clipBehavior: Clip.antiAlias,
        decoration: BoxDecoration(
          color: style.backgroundColor,
          borderRadius: widget.radius,
          border: Border.all(
            color: style.borderColor,
            width: style.borderWidth,
          ),
        ),
        child: LayoutBuilder(
          builder: (context, constraints) {
            final boundedHeight = constraints.hasBoundedHeight &&
                constraints.maxHeight < double.infinity;
            return Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: <Widget>[
                if (widget.showToolbar) _buildToolbar(style),
                if (boundedHeight) Flexible(child: codeBody) else codeBody,
              ],
            );
          },
        ),
      ),
    );
  }

  Widget _buildToolbar(TrJsonViewStyle style) {
    return RepaintBoundary(
      child: Container(
        padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
        decoration: BoxDecoration(
          color: style.toolbarColor,
          border: Border(
            bottom: BorderSide(
              color: style.borderColor,
              width: style.borderWidth,
            ),
          ),
        ),
        child: Row(
          children: <Widget>[
            Expanded(
              child: Text(
                widget.title ?? widget.language.toUpperCase(),
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: style.toolbarTextStyle.copyWith(
                  color: style.textColor,
                  fontWeight: FontWeight.w600,
                ),
              ),
            ),
            if (widget.title != null) ...<Widget>[
              const SizedBox(width: 8),
              Container(
                padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 2),
                decoration: BoxDecoration(
                  color: style.surfaceColor,
                  borderRadius: BorderRadius.circular(4),
                ),
                child: Text(
                  widget.language.toUpperCase(),
                  style: style.statusTextStyle,
                ),
              ),
            ],
            if (widget.toolbarActions != null) ...widget.toolbarActions!,
            const SizedBox(width: 8),
            ValueListenableBuilder<bool>(
              valueListenable: _copiedNotifier,
              builder: (context, copied, _) {
                final color = copied ? style.stringColor : style.mutedTextColor;
                return Material(
                  type: MaterialType.transparency,
                  child: InkWell(
                    onTap: _copyCode,
                    borderRadius: BorderRadius.circular(6),
                    child: Padding(
                      padding: const EdgeInsets.symmetric(
                        horizontal: 8,
                        vertical: 4,
                      ),
                      child: Row(
                        mainAxisSize: MainAxisSize.min,
                        children: <Widget>[
                          Icon(
                            copied ? Icons.check : Icons.copy_rounded,
                            size: 15,
                            color: color,
                          ),
                          const SizedBox(width: 4),
                          Text(
                            copied ? 'Copiado!' : 'Copiar',
                            style: style.statusTextStyle.copyWith(color: color),
                          ),
                        ],
                      ),
                    ),
                  ),
                );
              },
            ),
          ],
        ),
      ),
    );
  }
}

/// Linha individual do gutter com escuta seletiva (só reconstrói quando
/// entra ou sai do bloco/linha ativa).
final class _TrCodeGutterLine extends StatefulWidget {
  const _TrCodeGutterLine({
    required this.lineIndex,
    required this.lineHeight,
    required this.lineStrut,
    required this.normalStyle,
    required this.activeStyle,
    required this.hoverColor,
    required this.enableBlockCopy,
    required this.lineSignal,
    required this.readInteraction,
    required this.onHoverEnter,
    required this.onTap,
  });

  final int lineIndex;
  final double lineHeight;
  final StrutStyle lineStrut;
  final TextStyle normalStyle;
  final TextStyle activeStyle;
  final Color hoverColor;
  final bool enableBlockCopy;
  final _TrLineSignal lineSignal;
  final _CodeInteractionState Function() readInteraction;
  final ValueChanged<int> onHoverEnter;
  final ValueChanged<int> onTap;

  @override
  State<_TrCodeGutterLine> createState() => _TrCodeGutterLineState();
}

class _TrCodeGutterLineState extends State<_TrCodeGutterLine> {
  late bool _isActive;
  late bool _inBlock;

  @override
  void initState() {
    super.initState();
    _sync();
    widget.lineSignal.addListener(widget.lineIndex, _onChanged);
  }

  @override
  void didUpdateWidget(_TrCodeGutterLine oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.lineSignal != widget.lineSignal ||
        oldWidget.lineIndex != widget.lineIndex) {
      oldWidget.lineSignal.removeListener(oldWidget.lineIndex, _onChanged);
      widget.lineSignal.addListener(widget.lineIndex, _onChanged);
    }
    _sync();
  }

  @override
  void dispose() {
    widget.lineSignal.removeListener(widget.lineIndex, _onChanged);
    super.dispose();
  }

  void _sync() {
    final s = widget.readInteraction();
    final i = widget.lineIndex;
    final block = s.activeBlock;
    _isActive = s.activeLine == i && block != null;
    _inBlock = block != null && i >= block.startLine && i <= block.endLine;
  }

  void _onChanged() {
    if (!mounted) return;
    final s = widget.readInteraction();
    final i = widget.lineIndex;
    final block = s.activeBlock;
    final nextActive = s.activeLine == i && block != null;
    final nextInBlock =
        block != null && i >= block.startLine && i <= block.endLine;
    if (nextActive != _isActive || nextInBlock != _inBlock) {
      setState(() {
        _isActive = nextActive;
        _inBlock = nextInBlock;
      });
    }
  }

  @override
  Widget build(BuildContext context) {
    final Color bg;
    if (_isActive) {
      bg = widget.hoverColor;
    } else if (_inBlock) {
      bg = widget.hoverColor.withValues(alpha: 0.45);
    } else {
      bg = Colors.transparent;
    }

    return MouseRegion(
      onEnter: widget.enableBlockCopy
          ? (_) => widget.onHoverEnter(widget.lineIndex)
          : null,
      child: GestureDetector(
        behavior: HitTestBehavior.translucent,
        onTap: widget.enableBlockCopy
            ? () => widget.onTap(widget.lineIndex)
            : null,
        child: ColoredBox(
          color: bg,
          child: SizedBox(
            height: widget.lineHeight,
            child: Align(
              alignment: Alignment.centerRight,
              child: Text(
                '${widget.lineIndex + 1}',
                strutStyle: widget.lineStrut,
                style: _isActive ? widget.activeStyle : widget.normalStyle,
              ),
            ),
          ),
        ),
      ),
    );
  }
}

/// Linha de código com escuta seletiva: mantém o `Text.rich` estável e só
/// atualiza fundo/botão de cópia quando esta linha específica muda de estado.
final class _TrCodeLineRow extends StatefulWidget {
  const _TrCodeLineRow({
    required this.lineIndex,
    required this.lineHeight,
    required this.lineStrut,
    required this.baseStyle,
    required this.spans,
    required this.style,
    required this.enableBlockCopy,
    required this.lineSignal,
    required this.readInteraction,
    required this.onHoverEnter,
    required this.onTap,
    required this.onCopyBlock,
  });

  final int lineIndex;
  final double lineHeight;
  final StrutStyle lineStrut;
  final TextStyle baseStyle;
  final List<TextSpan> spans;
  final TrJsonViewStyle style;
  final bool enableBlockCopy;
  final _TrLineSignal lineSignal;
  final _CodeInteractionState Function() readInteraction;
  final ValueChanged<int> onHoverEnter;
  final ValueChanged<int> onTap;
  final Future<void> Function(int lineIndex, TrCodeBlock block) onCopyBlock;

  @override
  State<_TrCodeLineRow> createState() => _TrCodeLineRowState();
}

class _TrCodeLineRowState extends State<_TrCodeLineRow> {
  late bool _isActiveLine;
  late bool _inBlock;
  late bool _isCopied;
  late bool _showPillLabel;
  TrCodeBlock? _activeBlock;

  @override
  void initState() {
    super.initState();
    _sync();
    widget.lineSignal.addListener(widget.lineIndex, _onChanged);
  }

  @override
  void didUpdateWidget(_TrCodeLineRow oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.lineSignal != widget.lineSignal ||
        oldWidget.lineIndex != widget.lineIndex) {
      oldWidget.lineSignal.removeListener(oldWidget.lineIndex, _onChanged);
      widget.lineSignal.addListener(widget.lineIndex, _onChanged);
    }
    _sync();
  }

  @override
  void dispose() {
    widget.lineSignal.removeListener(widget.lineIndex, _onChanged);
    super.dispose();
  }

  void _sync() {
    final s = widget.readInteraction();
    final i = widget.lineIndex;
    final block = s.activeBlock;
    _isActiveLine = s.activeLine == i && block != null;
    _inBlock = block != null && i >= block.startLine && i <= block.endLine;
    _isCopied = _isActiveLine && s.copiedBlockLine == i;
    _showPillLabel = _isActiveLine && s.showPillLabel;
    _activeBlock = _isActiveLine ? block : null;
  }

  void _onChanged() {
    if (!mounted) return;
    final s = widget.readInteraction();
    final i = widget.lineIndex;
    final block = s.activeBlock;
    final nextActive = s.activeLine == i && block != null;
    final nextInBlock =
        block != null && i >= block.startLine && i <= block.endLine;
    final nextCopied = nextActive && s.copiedBlockLine == i;
    final nextShowPill = nextActive && s.showPillLabel;
    final nextBlock = nextActive ? block : null;

    if (nextActive != _isActiveLine ||
        nextInBlock != _inBlock ||
        nextCopied != _isCopied ||
        nextShowPill != _showPillLabel ||
        nextBlock != _activeBlock) {
      setState(() {
        _isActiveLine = nextActive;
        _inBlock = nextInBlock;
        _isCopied = nextCopied;
        _showPillLabel = nextShowPill;
        _activeBlock = nextBlock;
      });
    }
  }

  @override
  Widget build(BuildContext context) {
    final style = widget.style;
    final Color bg;
    if (_isActiveLine) {
      bg = style.hoverColor;
    } else if (_inBlock) {
      bg = style.hoverColor.withValues(alpha: 0.45);
    } else {
      bg = Colors.transparent;
    }

    return MouseRegion(
      onEnter: widget.enableBlockCopy
          ? (_) => widget.onHoverEnter(widget.lineIndex)
          : null,
      child: GestureDetector(
        behavior: HitTestBehavior.translucent,
        onTap: widget.enableBlockCopy
            ? () => widget.onTap(widget.lineIndex)
            : null,
        child: ColoredBox(
          color: bg,
          child: SizedBox(
            height: widget.lineHeight,
            child: Align(
              alignment: Alignment.centerLeft,
              child: Padding(
                padding: const EdgeInsets.only(right: 8),
                child: Row(
                  mainAxisSize: MainAxisSize.min,
                  crossAxisAlignment: CrossAxisAlignment.center,
                  children: <Widget>[
                    Flexible(
                      child: Text.rich(
                        TextSpan(
                          style: widget.baseStyle,
                          children: widget.spans,
                        ),
                        strutStyle: widget.lineStrut,
                        softWrap: false,
                        maxLines: 1,
                        overflow: TextOverflow.clip,
                      ),
                    ),
                    if (_isActiveLine && _activeBlock != null) ...<Widget>[
                      const SizedBox(width: 16),
                      SelectionContainer.disabled(
                        child: _BlockCopyButton(
                          lineIndex: widget.lineIndex,
                          block: _activeBlock!,
                          style: style,
                          isCopied: _isCopied,
                          showLabel: _showPillLabel,
                          onTap: () => widget.onCopyBlock(
                            widget.lineIndex,
                            _activeBlock!,
                          ),
                        ),
                      ),
                    ],
                  ],
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }
}

final class _BlockCopyButton extends StatelessWidget {
  const _BlockCopyButton({
    required this.lineIndex,
    required this.block,
    required this.style,
    required this.isCopied,
    required this.showLabel,
    required this.onTap,
  });

  final int lineIndex;
  final TrCodeBlock block;
  final TrJsonViewStyle style;
  final bool isCopied;
  final bool showLabel;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final tooltip = isCopied
        ? 'Copiado!'
        : (block.isMultiLine ? 'Copiar bloco' : 'Copiar linha');
    final foreground = isCopied ? style.stringColor : style.mutedTextColor;

    return Tooltip(
      message: tooltip,
      child: Material(
        color: style.toolbarColor,
        elevation: 1,
        borderRadius: BorderRadius.circular(6),
        child: InkWell(
          key: ValueKey<String>('tr_code_block_copy_$lineIndex'),
          onTap: onTap,
          borderRadius: BorderRadius.circular(6),
          child: Container(
            padding: EdgeInsets.symmetric(
              horizontal: showLabel ? 8 : 5,
              vertical: showLabel ? 4 : 3,
            ),
            decoration: BoxDecoration(
              borderRadius: BorderRadius.circular(6),
              border: Border.all(
                color: isCopied ? style.stringColor : style.borderColor,
                width: style.borderWidth,
              ),
            ),
            child: Row(
              mainAxisSize: MainAxisSize.min,
              children: <Widget>[
                Icon(
                  isCopied ? Icons.check_rounded : Icons.copy_rounded,
                  size: 13,
                  color: foreground,
                ),
                if (showLabel) ...<Widget>[
                  const SizedBox(width: 4),
                  Text(
                    isCopied
                        ? 'Copiado!'
                        : (block.isMultiLine ? 'Copiar bloco' : 'Copiar linha'),
                    style: style.statusTextStyle.copyWith(
                      color: foreground,
                      fontWeight: FontWeight.w500,
                    ),
                  ),
                ],
              ],
            ),
          ),
        ),
      ),
    );
  }
}
