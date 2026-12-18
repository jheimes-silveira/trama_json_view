import 'dart:async';

import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';

import 'package:trama_json_view/src/tr_json_diagnostic.dart';
import 'package:trama_json_view/src/tr_json_view_controller.dart';
import 'package:trama_json_view/src/tr_json_view_labels.dart';
import 'package:trama_json_view/src/tr_json_view_style.dart';
import 'package:trama_json_view/src/tr_json_view_theme.dart';
import 'package:trama_json_view/src/widgets/tr_code_view.dart';
import 'package:trama_json_view/src/widgets/tr_json_status_bar.dart';
import 'package:trama_json_view/src/widgets/tr_json_text_view.dart';
import 'package:trama_json_view/src/widgets/tr_json_toolbar.dart';
import 'package:trama_json_view/src/widgets/tr_json_tree_view.dart';

export 'package:trama_json_view/src/tr_json_view_controller.dart'
    show TrJsonViewMode;

/// Editor JSON com vista em árvore e vista de texto.
///
/// Preenche o espaço que lhe é dado — envolva em `SizedBox`/`Expanded`:
///
/// ```dart
/// SizedBox(
///   height: 520,
///   child: TrJsonView(
///     json: '{"nome": "trama"}',
///     onChanged: (value) => debugPrint('$value'),
///   ),
/// )
/// ```
///
/// Passe `controller` **ou** `json` (nunca os dois). Texto inválido nunca
/// lança exceção: os problemas vão para [onErrorsChanged] e a árvore mostra
/// a última versão válida em somente leitura.
class TrJsonView extends StatefulWidget {
  const TrJsonView({
    super.key,
    this.json,
    this.controller,
    this.onChanged,
    this.onTextChanged,
    this.onErrorsChanged,
    this.mode,
    this.readOnly = false,
    this.showToolbar = true,
    this.showStatusBar = true,
    this.enableMoreOptions = true,
    this.showLineNumbers = true,
    this.wordWrap = false,
    this.indent = 2,
    this.initialExpandDepth = 1,
    this.theme,
    this.style,
    this.labels = const TrJsonViewLabels.ptBR(),
    this.toolbarActions,
    this.borderRadius,
    this.semanticsLabel = 'Editor JSON',
  })  : code = null,
        language = 'json',
        title = null,
        maxHeight = null,
        onCopied = null,
        enableBlockCopy = false,
        onBlockCopied = null,
        assert(
          json == null || controller == null,
          'Passe apenas um dos dois: json ou controller',
        );

  /// Exibe um bloco de código-fonte (ex.: Dart) somente leitura com destaque
  /// de sintaxe, numeração de linhas opcional e cópia exata do texto.
  const TrJsonView.code({
    super.key,
    required String this.code,
    this.language = 'dart',
    this.title,
    this.showToolbar = true,
    this.showLineNumbers = true,
    this.maxHeight,
    this.theme,
    this.style,
    this.labels = const TrJsonViewLabels.ptBR(),
    this.toolbarActions,
    this.borderRadius,
    this.semanticsLabel = 'Bloco de código',
    this.onCopied,
    this.enableBlockCopy = true,
    this.onBlockCopied,
  })  : json = null,
        controller = null,
        onChanged = null,
        onTextChanged = null,
        onErrorsChanged = null,
        mode = TrJsonViewMode.text,
        readOnly = true,
        showStatusBar = false,
        enableMoreOptions = false,
        wordWrap = false,
        indent = 2,
        initialExpandDepth = 1;

  /// Código-fonte exibido no modo [TrJsonView.code].
  final String? code;

  /// Linguagem do snippet exibido em [TrJsonView.code] (ex.: `'dart'`).
  final String language;

  /// Título opcional exibido na barra superior de [TrJsonView.code].
  final String? title;

  /// Altura máxima opcional do bloco de código em [TrJsonView.code].
  final double? maxHeight;

  /// Callback opcional acionado após copiar o código em [TrJsonView.code].
  final VoidCallback? onCopied;

  /// Habilita a cópia por bloco ao passar o mouse (web/desktop) ou tocar na
  /// linha (mobile) em [TrJsonView.code].
  final bool enableBlockCopy;

  /// Callback opcional acionado com o texto copiado ao copiar um bloco em
  /// [TrJsonView.code].
  final ValueChanged<String>? onBlockCopied;

  /// Documento inicial: [String] com o texto JSON ou valor já decodificado.
  final Object? json;

  /// Controlador externo (tem prioridade sobre [json]).
  final TrJsonViewController? controller;

  /// Chamado somente quando o documento está válido, com o valor decodificado.
  final ValueChanged<Object?>? onChanged;

  /// Chamado a cada mudança do texto bruto.
  final ValueChanged<String>? onTextChanged;

  /// Chamado quando o conjunto de diagnósticos muda (vazia = válido).
  final ValueChanged<List<TrJsonDiagnostic>>? onErrorsChanged;

  /// Modo inicial quando não há [controller] (árvore por padrão).
  final TrJsonViewMode? mode;

  final bool readOnly;
  final bool showToolbar;
  final bool showStatusBar;

  /// Mantido para paridade de API: reserva espaço para ações extras da barra.
  final bool enableMoreOptions;

  final bool showLineNumbers;

  /// Preferência de quebra de linha na vista de texto.
  final bool wordWrap;

  final int indent;
  final int initialExpandDepth;

  /// Tema do editor (sobrepõe a extensão registrada no `ThemeData`).
  final TrJsonViewTheme? theme;

  /// Estilo pontual (prioridade máxima sobre [theme]).
  final TrJsonViewStyle? style;

  final TrJsonViewLabels labels;

  /// Ações extras anexadas ao fim da barra de ferramentas.
  final List<Widget>? toolbarActions;

  final BorderRadiusGeometry? borderRadius;
  final String? semanticsLabel;

  @override
  State<TrJsonView> createState() => _TrJsonViewState();
}

class _TrJsonViewState extends State<TrJsonView> {
  static const int _debounceTextThreshold = 4000;
  static const int _virtualizedReadOnlyCharThreshold = 10000;
  static const int _virtualizedReadOnlyLineThreshold = 200;

  TrJsonViewController? _controller;
  bool _ownsController = false;

  final TextEditingController _textCtrl = TextEditingController();
  final TextEditingController _searchCtrl = TextEditingController();
  final FocusNode _searchFocus = FocusNode();

  bool _syncingText = false;
  int _syncedTextRevision = -1;
  int _lastTextRevision = -1;
  int _lastValueRevision = -1;
  List<TrJsonDiagnostic> _lastReportedDiagnostics = const <TrJsonDiagnostic>[];

  Timer? _textDebounce;

  bool get _isCodeMode => widget.code != null;

  @override
  void initState() {
    super.initState();
    if (!_isCodeMode) {
      _initJsonController();
    }
    _textCtrl.addListener(_onTextFieldChanged);
  }

  void _initJsonController() {
    final controller = widget.controller ??
        TrJsonViewController(
          json: widget.json,
          mode: widget.mode ?? TrJsonViewMode.tree,
          indent: widget.indent,
          initialExpandDepth: widget.initialExpandDepth,
        );
    _controller = controller;
    _ownsController = widget.controller == null;
    _syncedTextRevision = -1;
    // Carregamento lazy do TextEditingController: não popula _textCtrl no
    // initState quando o modo inicial é árvore (evita custo síncrono no 1º frame).
    if (controller.mode == TrJsonViewMode.text) {
      _syncTextControllerIfNeeded(controller);
    }
    _lastTextRevision = controller.textRevision;
    _lastValueRevision = controller.isValid ? controller.valueRevision : -1;
    _lastReportedDiagnostics = controller.diagnostics;
    controller.addListener(_onControllerChanged);
  }

  bool _usesVirtualizedReadOnlyText(TrJsonViewController controller) {
    if (!widget.readOnly) return false;
    return controller.text.length >= _virtualizedReadOnlyCharThreshold ||
        controller.lineCount >= _virtualizedReadOnlyLineThreshold;
  }

  void _syncTextControllerIfNeeded(TrJsonViewController controller) {
    if (_usesVirtualizedReadOnlyText(controller)) return;
    if (controller.textRevision == _syncedTextRevision) return;
    _syncedTextRevision = controller.textRevision;
    final newText = controller.text;
    if (_textCtrl.text == newText) return;
    _syncingText = true;
    final selection = _textCtrl.selection;
    _textCtrl.text = newText;
    _textCtrl.selection = selection.isValid
        ? TextSelection(
            baseOffset: selection.baseOffset.clamp(0, newText.length),
            extentOffset: selection.extentOffset.clamp(0, newText.length),
          )
        : TextSelection.collapsed(offset: newText.length);
    _syncingText = false;
  }

  void _disposeJsonController() {
    final controller = _controller;
    if (controller == null) return;
    controller.removeListener(_onControllerChanged);
    if (_ownsController) controller.dispose();
    _controller = null;
    _ownsController = false;
  }

  static bool _diagnosticsEqual(
    List<TrJsonDiagnostic> a,
    List<TrJsonDiagnostic> b,
  ) {
    if (identical(a, b)) return true;
    if (a.length != b.length) return false;
    for (var i = 0; i < a.length; i++) {
      if (a[i] != b[i]) return false;
    }
    return true;
  }

  void _onTextFieldChanged() {
    if (_syncingText) return;
    final controller = _controller;
    if (controller == null) return;
    final text = _textCtrl.text;
    if (text == controller.text) return;
    _textDebounce?.cancel();
    if (text.length >= _debounceTextThreshold) {
      _textDebounce = Timer(const Duration(milliseconds: 180), () {
        if (!mounted || _controller == null) return;
        final current = _textCtrl.text;
        if (current != _controller!.text) {
          _controller!.setText(current);
        }
      });
    } else {
      controller.setText(text);
    }
  }

  void _onControllerChanged() {
    final controller = _controller;
    if (controller == null) return;

    // Sincronização O(1) e lazy: só sincroniza _textCtrl quando o modo texto
    // está ativo (e não está em visualização virtualizada readOnly).
    if (controller.mode == TrJsonViewMode.text) {
      _syncTextControllerIfNeeded(controller);
    }

    if (_searchCtrl.text != controller.query) {
      _syncingText = true;
      _searchCtrl.text = controller.query;
      _syncingText = false;
    }

    if (controller.textRevision != _lastTextRevision) {
      _lastTextRevision = controller.textRevision;
      widget.onTextChanged?.call(controller.text);
    }
    if (controller.isValid && controller.valueRevision != _lastValueRevision) {
      _lastValueRevision = controller.valueRevision;
      widget.onChanged?.call(controller.value);
    }
    if (!_diagnosticsEqual(controller.diagnostics, _lastReportedDiagnostics)) {
      _lastReportedDiagnostics = controller.diagnostics;
      widget.onErrorsChanged?.call(
        List<TrJsonDiagnostic>.unmodifiable(controller.diagnostics),
      );
    }
    // Sem setState() global: cada subárvore escuta seu próprio canal granular.
  }

  @override
  void didUpdateWidget(TrJsonView oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (_isCodeMode) {
      if (_controller != null) _disposeJsonController();
      return;
    }
    if (_controller == null || oldWidget.controller != widget.controller) {
      _disposeJsonController();
      _initJsonController();
    } else if (_ownsController && widget.json != oldWidget.json) {
      final controller = _controller!;
      if (widget.json is String) {
        final incoming = widget.json! as String;
        if (incoming != controller.text &&
            incoming != controller.desiredValidText) {
          controller.setText(incoming);
        }
      } else {
        controller.setJson(widget.json);
      }
    }
  }

  @override
  void dispose() {
    _textDebounce?.cancel();
    _disposeJsonController();
    _textCtrl.dispose();
    _searchCtrl.dispose();
    _searchFocus.dispose();
    super.dispose();
  }

  void _openSearch() {
    _controller?.openSearch();
    _searchFocus.requestFocus();
  }

  @override
  Widget build(BuildContext context) {
    final theme = widget.theme ?? TrJsonViewTheme.of(context);
    final style = widget.style ?? theme.style;
    final labels = widget.labels;
    final radius = widget.borderRadius ?? style.radius;

    if (widget.code != null) {
      return TrCodeViewBody(
        code: widget.code!,
        language: widget.language,
        title: widget.title,
        showToolbar: widget.showToolbar,
        showLineNumbers: widget.showLineNumbers,
        maxHeight: widget.maxHeight,
        style: style,
        radius: radius,
        semanticsLabel: widget.semanticsLabel,
        toolbarActions: widget.toolbarActions,
        onCopied: widget.onCopied,
        enableBlockCopy: widget.enableBlockCopy,
        onBlockCopied: widget.onBlockCopied,
      );
    }

    final controller = _controller!;
    return Semantics(
      container: true,
      label: widget.semanticsLabel,
      child: CallbackShortcuts(
        bindings: <ShortcutActivator, VoidCallback>{
          const SingleActivator(LogicalKeyboardKey.keyF, control: true):
              _openSearch,
          const SingleActivator(LogicalKeyboardKey.keyF, meta: true):
              _openSearch,
          const SingleActivator(LogicalKeyboardKey.escape):
              controller.closeSearch,
          const SingleActivator(LogicalKeyboardKey.f3): controller.nextMatch,
          const SingleActivator(LogicalKeyboardKey.f3, shift: true):
              controller.previousMatch,
        },
        child: Container(
          clipBehavior: Clip.antiAlias,
          decoration: BoxDecoration(
            color: style.backgroundColor,
            borderRadius: radius,
            border: Border.all(
              color: style.borderColor,
              width: style.borderWidth,
            ),
          ),
          child: Material(
            type: MaterialType.transparency,
            child: Column(
              children: <Widget>[
                if (widget.showToolbar)
                  TrJsonToolbar(
                    controller: controller,
                    style: style,
                    labels: labels,
                    readOnly: widget.readOnly,
                    onOpenSearch: _openSearch,
                    toolbarActions: widget.toolbarActions,
                  ),
                TrJsonSearchBar(
                  controller: controller,
                  searchController: _searchCtrl,
                  searchFocus: _searchFocus,
                  style: style,
                  labels: labels,
                ),
                Expanded(
                  child: ListenableBuilder(
                    listenable: controller.bodyListenable,
                    builder: (context, _) {
                      if (controller.isEmpty) {
                        return Center(
                          child: Padding(
                            padding: const EdgeInsets.all(16),
                            child: Text(
                              labels.emptyDocument,
                              textAlign: TextAlign.center,
                              style: style.mutedTextColor == style.textColor
                                  ? style.baseTextStyle
                                  : style.baseTextStyle.copyWith(
                                      color: style.mutedTextColor,
                                    ),
                            ),
                          ),
                        );
                      }
                      if (controller.mode == TrJsonViewMode.text) {
                        _syncTextControllerIfNeeded(controller);
                        return TrJsonTextView(
                          controller: controller,
                          textController: _textCtrl,
                          style: style,
                          readOnly: widget.readOnly,
                          showLineNumbers: widget.showLineNumbers,
                        );
                      }
                      return TrJsonTreeView(
                        controller: controller,
                        style: style,
                        labels: labels,
                        readOnly: widget.readOnly,
                        indent: widget.indent,
                      );
                    },
                  ),
                ),
                if (widget.showStatusBar)
                  TrJsonStatusBar(
                    controller: controller,
                    style: style,
                    labels: labels,
                  ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}
