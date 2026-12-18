import 'dart:async';

import 'package:flutter/foundation.dart';

import 'package:trama_json_view/src/tr_json_diagnostic.dart';
import 'package:trama_json_view/src/tr_json_edit.dart';
import 'package:trama_json_view/src/tr_json_flat_tree.dart';
import 'package:trama_json_view/src/tr_json_parser.dart';
import 'package:trama_json_view/src/tr_json_path.dart';
import 'package:trama_json_view/src/tr_json_worker.dart';

/// Vista ativa do editor.
enum TrJsonViewMode { tree, text }

/// Canal interno leve para notificações granulares de subárvores da UI.
final class _TrSubChannel extends ChangeNotifier {
  void emit() => notifyListeners();
}

/// Controlador externo do `TrJsonView`.
///
/// Mantém texto, valor decodificado (última versão válida), diagnósticos,
/// modo, estado de expansão da árvore, busca e histórico (desfazer/refazer).
///
/// Expõe canais granulares ([toolbarListenable], [statusListenable],
/// [searchListenable], [bodyListenable], [treeListenable], [textListenable],
/// [selectedPathListenable], [queryLowerListenable]) para que apenas as
/// subárvores afetadas sejam reconstruídas a cada interação.
final class TrJsonViewController extends ChangeNotifier {
  TrJsonViewController({
    Object? json,
    String? text,
    this.mode = TrJsonViewMode.tree,
    this.indent = 2,
    this.initialExpandDepth = 1,
    this.isolateThreshold = trJsonIsolateThreshold,
  }) : assert(
          json == null || text == null,
          'Passe apenas um dos dois: json ou text',
        ) {
    if (text != null) {
      _applyText(text, recordHistory: false);
    } else if (json is String) {
      _applyText(json, recordHistory: false);
    } else if (json != null) {
      if (_isLikelySmallJson(json)) {
        _value = trJsonDeepClone(json);
        _desiredText = trJsonEncode(_value, indent: indent);
        _text = _desiredText;
        _isEmpty = trJsonIsBlank(_text);
        _diagnostics = const <TrJsonDiagnostic>[];
        _diagnosticsRevision++;
      } else {
        _applyJsonAsync(json, recordHistory: false, emitImmediate: false);
      }
    } else {
      _text = '';
      _desiredText = '';
      _isEmpty = true;
      _diagnostics = trParseJson('').diagnostics;
      _diagnosticsRevision++;
    }
    _recomputeMatches();
  }

  /// Modo inicial (árvore por padrão).
  TrJsonViewMode mode;

  /// Indentação usada ao formatar/encodar.
  final int indent;

  /// Profundidade inicial expandida na árvore (1 = raiz aberta).
  final int initialExpandDepth;

  /// Tamanho mínimo de texto (em caracteres) para despachar parsing,
  /// formatação, ordenação e busca para o [TrJsonWorker] persistente.
  final int isolateThreshold;

  // Canais granulares para reconstrução isolada na UI.
  final _TrSubChannel _toolbarChannel = _TrSubChannel();
  final _TrSubChannel _statusChannel = _TrSubChannel();
  final _TrSubChannel _searchChannel = _TrSubChannel();
  final _TrSubChannel _bodyChannel = _TrSubChannel();
  final _TrSubChannel _treeChannel = _TrSubChannel();
  final _TrSubChannel _textChannel = _TrSubChannel();
  final ValueNotifier<TrJsonPath?> _selectedPathNotifier =
      ValueNotifier<TrJsonPath?>(null);
  final ValueNotifier<String> _queryLowerNotifier = ValueNotifier<String>('');

  String _text = '';
  String _desiredText = '';
  bool _isEmpty = true;
  Object? _value;
  List<TrJsonDiagnostic> _diagnostics = const <TrJsonDiagnostic>[];
  int _valueRevision = 0;
  int _textRevision = 0;
  int _expansionRevision = 0;
  int _diagnosticsRevision = 0;

  bool _isProcessing = false;
  int _asyncGeneration = 0;
  int _searchGeneration = 0;
  bool _disposed = false;
  Timer? _searchDebounceTimer;
  static const int _searchDebounceThreshold = 4000;
  static const Duration _searchDebounceDuration = Duration(milliseconds: 130);

  // Caches derivados invalidados por revisão.
  int _cachedLineCountRevision = -1;
  int _cachedLineCount = 1;
  int _cachedLineStartsRevision = -1;
  List<int> _cachedLineStarts = const <int>[0];
  int _cachedNodeCountRevision = -1;
  int _cachedNodeCount = 0;
  int _cachedLowercaseRevision = -1;
  String _cachedLowercaseText = '';
  int _cachedErrorLinesRevision = -1;
  Set<int> _cachedErrorLines = const <int>{};
  int _cachedFlatValueRevision = -1;
  int _cachedFlatExpansionRevision = -1;
  TrJsonFlatTree _cachedFlatTree = TrJsonFlatTree.empty;

  final Set<String> _expanded = <String>{};
  final Set<String> _collapsed = <String>{};
  bool _expandAll = false;

  bool _searchOpen = false;
  String _query = '';
  List<int> _matchOffsets = const <int>[];
  int _matchIndex = -1;

  int? _selectedDiagnosticIndex;

  final List<String> _undoStack = <String>[];
  final List<String> _redoStack = <String>[];
  int _undoTotalChars = 0;
  static const int _maxHistory = 100;
  static const int _maxHistoryChars = 8 * 1024 * 1024;

  // --- Canais granulares de escuta ----------------------------------------

  Listenable get toolbarListenable => _toolbarChannel;
  Listenable get statusListenable => _statusChannel;
  Listenable get searchListenable => _searchChannel;
  Listenable get bodyListenable => _bodyChannel;
  Listenable get treeListenable => _treeChannel;
  Listenable get textListenable => _textChannel;
  ValueListenable<TrJsonPath?> get selectedPathListenable =>
      _selectedPathNotifier;
  ValueListenable<String> get queryLowerListenable => _queryLowerNotifier;

  // --- Estado público -----------------------------------------------------

  /// Texto bruto atual (pode ser inválido).
  String get text => _text;

  /// Último valor válido decodificado (ou o valor definido via [setJson]).
  Object? get value => _value;

  /// Diagnósticos do texto atual (vazio = válido).
  List<TrJsonDiagnostic> get diagnostics => _diagnostics;

  bool get isValid => _diagnostics.isEmpty && !_isEmpty;

  bool get isEmpty => _isEmpty;

  /// Indica se há parsing, formatação ou ordenação em andamento no worker.
  bool get isProcessing => _isProcessing;

  int get valueRevision => _valueRevision;
  int get textRevision => _textRevision;
  int get expansionRevision => _expansionRevision;

  /// Número de linhas do texto atual (com cache O(1) por [textRevision]).
  int get lineCount {
    if (_cachedLineCountRevision != _textRevision) {
      _cachedLineCount = trJsonCountLines(_text);
      _cachedLineCountRevision = _textRevision;
    }
    return _cachedLineCount;
  }

  /// Offsets de início de linha do texto atual (pré-computados no worker para
  /// documentos grandes, ou calculados sob demanda com cache O(1)).
  List<int> get lineStarts {
    if (_cachedLineStartsRevision != _textRevision) {
      _cachedLineStarts = trJsonComputeLineStarts(_text);
      _cachedLineStartsRevision = _textRevision;
      _cachedLineCount = _cachedLineStarts.length;
      _cachedLineCountRevision = _textRevision;
    }
    return _cachedLineStarts;
  }

  /// Número de nós do valor atual (com cache O(1) por [valueRevision]).
  int get nodeCount {
    if (_cachedNodeCountRevision != _valueRevision) {
      _cachedNodeCount = _value == null ? 0 : trJsonCountNodes(_value);
      _cachedNodeCountRevision = _valueRevision;
    }
    return _cachedNodeCount;
  }

  /// Conjunto cacheado de linhas com erro (O(1) entre rebuilds).
  Set<int> get errorLines {
    if (_cachedErrorLinesRevision != _diagnosticsRevision) {
      _cachedErrorLines = _diagnostics.isEmpty
          ? const <int>{}
          : _diagnostics.map((d) => d.line).toSet();
      _cachedErrorLinesRevision = _diagnosticsRevision;
    }
    return _cachedErrorLines;
  }

  /// Árvore achatada cacheada (invalidada apenas em mudanças de valor/expansão).
  TrJsonFlatTree get flatTree {
    if (_cachedFlatValueRevision != _valueRevision ||
        _cachedFlatExpansionRevision != _expansionRevision) {
      _cachedFlatTree = TrJsonFlatTree.build(
        rootValue: _value,
        expandAll: _expandAll,
        initialExpandDepth: initialExpandDepth,
        expandedKeys: _expanded,
        collapsedKeys: _collapsed,
      );
      _cachedFlatValueRevision = _valueRevision;
      _cachedFlatExpansionRevision = _expansionRevision;
    }
    return _cachedFlatTree;
  }

  bool get canUndo => _undoStack.isNotEmpty;
  bool get canRedo => _redoStack.isNotEmpty;

  bool get isSearchOpen => _searchOpen;
  String get query => _query;
  List<int> get matchOffsets => _matchOffsets;
  int get matchCount => _matchOffsets.length;
  int get currentMatchIndex => _matchIndex;

  /// Deslocamento do match atual, se houver.
  int? get currentMatchOffset =>
      (_matchIndex >= 0 && _matchIndex < _matchOffsets.length)
          ? _matchOffsets[_matchIndex]
          : null;

  int? get selectedDiagnosticIndex => _selectedDiagnosticIndex;
  TrJsonDiagnostic? get selectedDiagnostic {
    final index = _selectedDiagnosticIndex;
    if (index == null || index < 0 || index >= _diagnostics.length) {
      return null;
    }
    return _diagnostics[index];
  }

  TrJsonPath? get selectedPath => _selectedPathNotifier.value;

  void _emit({
    bool toolbar = false,
    bool status = false,
    bool search = false,
    bool body = false,
    bool tree = false,
    bool text = false,
  }) {
    if (_disposed) return;
    if (toolbar) _toolbarChannel.emit();
    if (status) _statusChannel.emit();
    if (search) _searchChannel.emit();
    if (body) _bodyChannel.emit();
    if (tree) _treeChannel.emit();
    if (text) _textChannel.emit();
    notifyListeners();
  }

  @override
  void dispose() {
    _disposed = true;
    _asyncGeneration++;
    _searchGeneration++;
    _searchDebounceTimer?.cancel();
    _searchDebounceTimer = null;
    _toolbarChannel.dispose();
    _statusChannel.dispose();
    _searchChannel.dispose();
    _bodyChannel.dispose();
    _treeChannel.dispose();
    _textChannel.dispose();
    _selectedPathNotifier.dispose();
    _queryLowerNotifier.dispose();
    super.dispose();
  }

  // --- Texto / valor -----------------------------------------------------

  void setText(String text, {bool recordHistory = true}) {
    if (text == _text) return;
    final wasEmpty = _isEmpty;
    if (recordHistory) _pushHistory(_text);
    _redoStack.clear();
    _applyText(text);
    _recomputeMatches();
    _emit(
      toolbar: true,
      status: true,
      search: _query.isNotEmpty,
      body: wasEmpty != _isEmpty,
      tree: !_isProcessing,
      text: true,
    );
  }

  /// Define o documento a partir de um valor já decodificado (ou texto JSON
  /// quando [json] é [String]).
  void setJson(Object? json) {
    if (json is String) {
      setText(json);
      return;
    }
    if (_isLikelySmallJson(json)) {
      _setClonedJson(trJsonDeepClone(json));
      return;
    }
    _applyJsonAsync(json, recordHistory: true, emitImmediate: true);
  }

  /// Verifica em tempo O(1) limitado (no máximo [maxNodes] nós visitados) se
  /// [json] é pequeno o suficiente para clonar/encodar sincronamente sem
  /// impactar o primeiro frame.
  static bool isLikelySmallJson(Object? json, {int maxNodes = 64}) =>
      _isLikelySmallJson(json, maxNodes: maxNodes);

  static bool _isLikelySmallJson(Object? json, {int maxNodes = 64}) {
    if (json == null || json is num || json is bool) return true;
    if (json is String) return json.length <= 2048;
    var visited = 0;
    final stack = <Object?>[json];
    while (stack.isNotEmpty) {
      final current = stack.removeLast();
      visited++;
      if (visited > maxNodes) return false;
      if (current is Map) {
        if (visited + current.length > maxNodes) return false;
        for (final v in current.values) {
          if (v is Map || v is List) {
            stack.add(v);
          } else {
            visited++;
            if (visited > maxNodes) return false;
          }
        }
      } else if (current is List) {
        if (visited + current.length > maxNodes) return false;
        for (final v in current) {
          if (v is Map || v is List) {
            stack.add(v);
          } else {
            visited++;
            if (visited > maxNodes) return false;
          }
        }
      }
    }
    return true;
  }

  void _applyJsonAsync(
    Object? json, {
    required bool recordHistory,
    required bool emitImmediate,
  }) {
    final wasEmpty = _isEmpty;
    if (recordHistory) _pushHistory(_text);
    _redoStack.clear();
    final gen = ++_asyncGeneration;
    _isProcessing = true;
    // Mantém o valor disponível imediatamente para renderização instantânea
    // da árvore no primeiro frame (sem deep-clone/encode síncrono).
    _value = json;
    _isEmpty = false;
    _diagnostics = const <TrJsonDiagnostic>[];
    _diagnosticsRevision++;
    _valueRevision++;

    if (emitImmediate) {
      _emit(
        toolbar: true,
        status: true,
        body: wasEmpty != _isEmpty,
        tree: true,
      );
    }

    TrJsonWorker.instance.prepareJson(json, indent: indent).then((out) {
      if (_disposed || gen != _asyncGeneration) return;
      _isProcessing = false;
      _value = out.value;
      _text = out.text;
      _desiredText = out.text;
      _isEmpty = trJsonIsBlank(out.text);
      _valueRevision++;
      _textRevision++;
      _cachedNodeCount = out.nodeCount;
      _cachedNodeCountRevision = _valueRevision;
      _cachedLineCount = out.lineCount;
      _cachedLineCountRevision = _textRevision;
      _cachedLineStarts = out.lineStarts;
      _cachedLineStartsRevision = _textRevision;
      _recomputeMatches();
      _emit(
        toolbar: true,
        status: true,
        search: _query.isNotEmpty,
        body: wasEmpty != _isEmpty,
        tree: true,
        text: true,
      );
    });
  }

  /// Alias de [setJson].
  void setValue(Object? value) => setJson(value);

  void _setClonedJson(Object? cloned) {
    final wasEmpty = _isEmpty;
    _pushHistory(_text);
    _redoStack.clear();
    final gen = ++_asyncGeneration;
    final isLargeDocument =
        _text.length >= isolateThreshold || !_isLikelySmallJson(cloned);
    if (isLargeDocument) {
      // Renderiza a nova árvore imediatamente e delega encode/contagens ao
      // worker, evitando trabalho síncrono em edições de documentos grandes.
      _isProcessing = true;
      _value = cloned;
      _isEmpty = false;
      _diagnostics = const <TrJsonDiagnostic>[];
      _diagnosticsRevision++;
      _valueRevision++;
      _emit(
        toolbar: true,
        status: true,
        body: wasEmpty != _isEmpty,
        tree: true,
      );

      TrJsonWorker.instance.prepareJson(cloned, indent: indent).then((out) {
        if (_disposed || gen != _asyncGeneration) return;
        _isProcessing = false;
        _value = out.value;
        _text = out.text;
        _desiredText = out.text;
        _isEmpty = trJsonIsBlank(out.text);
        _diagnostics = const <TrJsonDiagnostic>[];
        _diagnosticsRevision++;
        _valueRevision++;
        _textRevision++;
        _cachedNodeCount = out.nodeCount;
        _cachedNodeCountRevision = _valueRevision;
        _cachedLineCount = out.lineCount;
        _cachedLineCountRevision = _textRevision;
        _cachedLineStarts = out.lineStarts;
        _cachedLineStartsRevision = _textRevision;
        _recomputeMatches();
        _emit(
          toolbar: true,
          status: true,
          search: _query.isNotEmpty,
          body: wasEmpty != _isEmpty,
          tree: true,
          text: true,
        );
      });
      return;
    }

    _isProcessing = false;
    _value = cloned;
    _text = trJsonEncode(cloned, indent: indent);
    _desiredText = _text;
    _isEmpty = trJsonIsBlank(_text);
    _diagnostics = const <TrJsonDiagnostic>[];
    _diagnosticsRevision++;
    _valueRevision++;
    _textRevision++;
    _recomputeMatches();
    _emit(
      toolbar: true,
      status: true,
      search: _query.isNotEmpty,
      body: wasEmpty != _isEmpty,
      tree: true,
      text: true,
    );
  }

  void _applyText(String text, {bool recordHistory = true}) {
    _text = text;
    _isEmpty = trJsonIsBlank(text);
    _textRevision++;

    if (text.length >= isolateThreshold) {
      final gen = ++_asyncGeneration;
      _isProcessing = true;
      TrJsonWorker.instance
          .parse(text, isolateThreshold: isolateThreshold)
          .then((output) {
        if (_disposed || gen != _asyncGeneration) return;
        _isProcessing = false;
        _diagnostics = output.result.diagnostics;
        _diagnosticsRevision++;
        _cachedLineCount = output.lineCount;
        _cachedLineCountRevision = _textRevision;
        _cachedLineStarts = output.lineStarts;
        _cachedLineStartsRevision = _textRevision;
        if (output.result.isValid) {
          _value = output.result.value;
          _desiredText = text;
          _valueRevision++;
          _cachedNodeCount = output.nodeCount;
          _cachedNodeCountRevision = _valueRevision;
        }
        _emit(
          toolbar: true,
          status: true,
          tree: true,
          text: true,
        );
      });
      return;
    }

    _asyncGeneration++;
    _isProcessing = false;
    final result = trParseJson(text);
    _diagnostics = result.diagnostics;
    _diagnosticsRevision++;
    if (result.isValid) {
      _value = result.value;
      _desiredText = text;
      _valueRevision++;
    }
  }

  void _pushHistory(String text) {
    if (_undoStack.isNotEmpty && _undoStack.last == text) return;
    _undoStack.add(text);
    _undoTotalChars += text.length;
    while (_undoStack.length > _maxHistory ||
        (_undoStack.length > 1 && _undoTotalChars > _maxHistoryChars)) {
      final removed = _undoStack.removeAt(0);
      _undoTotalChars -= removed.length;
    }
  }

  void undo() {
    if (_undoStack.isEmpty) return;
    final wasEmpty = _isEmpty;
    _redoStack.add(_text);
    final previous = _undoStack.removeLast();
    _undoTotalChars -= previous.length;
    _applyText(previous, recordHistory: false);
    _recomputeMatches();
    _emit(
      toolbar: true,
      status: true,
      search: _query.isNotEmpty,
      body: wasEmpty != _isEmpty,
      tree: !_isProcessing,
      text: true,
    );
  }

  void redo() {
    if (_redoStack.isEmpty) return;
    final wasEmpty = _isEmpty;
    _pushHistory(_text);
    final next = _redoStack.removeLast();
    _applyText(next, recordHistory: false);
    _recomputeMatches();
    _emit(
      toolbar: true,
      status: true,
      search: _query.isNotEmpty,
      body: wasEmpty != _isEmpty,
      tree: !_isProcessing,
      text: true,
    );
  }

  // --- Formatação ---------------------------------------------------------

  /// Reencoda o valor válido com a indentação configurada.
  void format() {
    if (!isValid) return;
    _pushHistory(_text);
    _redoStack.clear();
    if (_text.length >= isolateThreshold) {
      final gen = ++_asyncGeneration;
      _isProcessing = true;
      _emit(toolbar: true, status: true);
      TrJsonWorker.instance.encode(_value, indent: indent).then((encoded) {
        if (_disposed || gen != _asyncGeneration) return;
        _isProcessing = false;
        _text = encoded;
        _desiredText = encoded;
        _isEmpty = trJsonIsBlank(encoded);
        _textRevision++;
        _recomputeMatches();
        _emit(
          toolbar: true,
          status: true,
          search: _query.isNotEmpty,
          text: true,
        );
      });
      return;
    }
    _text = trJsonEncode(_value, indent: indent);
    _desiredText = _text;
    _isEmpty = trJsonIsBlank(_text);
    _textRevision++;
    _recomputeMatches();
    _emit(
      toolbar: true,
      status: true,
      search: _query.isNotEmpty,
      text: true,
    );
  }

  /// Reencoda o valor válido de forma compacta (uma linha).
  void minify() {
    if (!isValid) return;
    _pushHistory(_text);
    _redoStack.clear();
    if (_text.length >= isolateThreshold) {
      final gen = ++_asyncGeneration;
      _isProcessing = true;
      _emit(toolbar: true, status: true);
      TrJsonWorker.instance.encode(_value, indent: 0).then((encoded) {
        if (_disposed || gen != _asyncGeneration) return;
        _isProcessing = false;
        _text = encoded;
        _desiredText = encoded;
        _isEmpty = trJsonIsBlank(encoded);
        _textRevision++;
        _recomputeMatches();
        _emit(
          toolbar: true,
          status: true,
          search: _query.isNotEmpty,
          text: true,
        );
      });
      return;
    }
    _text = trJsonEncode(_value, indent: 0);
    _desiredText = _text;
    _isEmpty = trJsonIsBlank(_text);
    _textRevision++;
    _recomputeMatches();
    _emit(
      toolbar: true,
      status: true,
      search: _query.isNotEmpty,
      text: true,
    );
  }

  /// Ordena as chaves de todos os objetos e reformata.
  void sortKeys() {
    if (!isValid) return;
    _pushHistory(_text);
    _redoStack.clear();
    if (_text.length >= isolateThreshold) {
      final gen = ++_asyncGeneration;
      _isProcessing = true;
      _emit(toolbar: true, status: true);
      TrJsonWorker.instance.sortAndEncode(_value, indent: indent).then((out) {
        if (_disposed || gen != _asyncGeneration) return;
        _isProcessing = false;
        _value = out.value;
        _text = out.text;
        _desiredText = out.text;
        _isEmpty = trJsonIsBlank(out.text);
        _valueRevision++;
        _textRevision++;
        _cachedLineCount = out.lineCount;
        _cachedLineCountRevision = _textRevision;
        _cachedLineStarts = out.lineStarts;
        _cachedLineStartsRevision = _textRevision;
        _recomputeMatches();
        _emit(
          toolbar: true,
          status: true,
          search: _query.isNotEmpty,
          tree: true,
          text: true,
        );
      });
      return;
    }
    _value = trJsonSortKeysDeep(_value);
    _text = trJsonEncode(_value, indent: indent);
    _desiredText = _text;
    _isEmpty = trJsonIsBlank(_text);
    _valueRevision++;
    _textRevision++;
    _recomputeMatches();
    _emit(
      toolbar: true,
      status: true,
      search: _query.isNotEmpty,
      tree: true,
      text: true,
    );
  }

  // --- Modo ---------------------------------------------------------------

  void setMode(TrJsonViewMode mode) {
    if (this.mode == mode) return;
    this.mode = mode;
    _emit(toolbar: true, body: true);
  }

  void toggleMode() {
    mode =
        mode == TrJsonViewMode.tree ? TrJsonViewMode.text : TrJsonViewMode.tree;
    _emit(toolbar: true, body: true);
  }

  // --- Expansão da árvore -------------------------------------------------

  bool isExpanded(TrJsonPath path) =>
      isExpandedKey(path.toJsonPath(), path.depth);

  /// Versão otimizada de [isExpanded] que recebe a chave canônica pré-calculada
  /// e a profundidade, evitando alocar `StringBuffer` em travessias grandes.
  bool isExpandedKey(String key, int depth) {
    if (_collapsed.contains(key)) return false;
    if (_expanded.contains(key)) return true;
    if (_expandAll) return true;
    return depth < initialExpandDepth;
  }

  void toggleExpanded(TrJsonPath path) {
    final key = path.toJsonPath();
    if (isExpandedKey(key, path.depth)) {
      _expanded.remove(key);
      _collapsed.add(key);
      _expandAll = false;
    } else {
      _collapsed.remove(key);
      _expanded.add(key);
    }
    _expansionRevision++;
    _emit(tree: true);
  }

  /// Alterna a expansão do nó em [index] da [flatTree] atual aplicando patch
  /// incremental (sem reconstruir a árvore inteira do zero).
  void toggleExpandedAt(int index) {
    final current = flatTree;
    if (index < 0 || index >= current.length) return;
    final node = current.nodes[index];
    if (!node.isContainer) return;

    final path = current.pathAt(index);
    final key = path.toJsonPath();
    if (node.expanded) {
      _expanded.remove(key);
      _collapsed.add(key);
      _expandAll = false;
    } else {
      _collapsed.remove(key);
      _expanded.add(key);
    }

    _expansionRevision++;
    _cachedFlatTree = current.toggleAt(
      index,
      expandAll: _expandAll,
      initialExpandDepth: initialExpandDepth,
      expandedKeys: _expanded,
      collapsedKeys: _collapsed,
    );
    _cachedFlatValueRevision = _valueRevision;
    _cachedFlatExpansionRevision = _expansionRevision;
    _emit(tree: true);
  }

  void expandAll() {
    _expandAll = true;
    _collapsed.clear();
    _expanded.clear();
    _expansionRevision++;
    _emit(tree: true);
  }

  void collapseAll() {
    _expandAll = false;
    _expanded.clear();
    _collapsed.clear();
    // Recolhe tudo inclusive a raiz: registra a raiz explicitamente.
    _collapsed.add(TrJsonPath.root.toJsonPath());
    _expansionRevision++;
    _emit(tree: true);
  }

  // --- Busca --------------------------------------------------------------

  void openSearch() {
    if (_searchOpen) return;
    _searchOpen = true;
    _emit(toolbar: true, search: true);
  }

  void closeSearch() {
    if (!_searchOpen && _query.isEmpty) return;
    _searchDebounceTimer?.cancel();
    _searchDebounceTimer = null;
    _searchOpen = false;
    _query = '';
    _searchGeneration++;
    _matchOffsets = const <int>[];
    _matchIndex = -1;
    _queryLowerNotifier.value = '';
    _cachedLowercaseText = '';
    _cachedLowercaseRevision = -1;
    _emit(toolbar: true, search: true);
  }

  void setQuery(String query) {
    if (_query == query) {
      // Se há um debounce pendente para o mesmo texto, aguarde o disparo.
      if (_searchDebounceTimer != null) return;
      _recomputeMatches();
      _emit(search: true);
      return;
    }
    _query = query;

    final shouldDebounce =
        query.isNotEmpty && _text.length >= _searchDebounceThreshold;

    if (shouldDebounce) {
      _searchDebounceTimer?.cancel();
      _searchDebounceTimer = Timer(_searchDebounceDuration, () {
        _searchDebounceTimer = null;
        if (_disposed) return;
        _queryLowerNotifier.value = _query.trim().toLowerCase();
        _recomputeMatches();
        _emit(search: true);
      });
      return;
    }

    _searchDebounceTimer?.cancel();
    _searchDebounceTimer = null;
    _queryLowerNotifier.value = query.trim().toLowerCase();
    _recomputeMatches();
    _emit(search: true);
  }

  void nextMatch() {
    if (_matchOffsets.isEmpty) return;
    _matchIndex = (_matchIndex + 1) % _matchOffsets.length;
    _emit(search: true);
  }

  void previousMatch() {
    if (_matchOffsets.isEmpty) return;
    _matchIndex = _matchIndex <= 0 ? _matchOffsets.length - 1 : _matchIndex - 1;
    _emit(search: true);
  }

  void _recomputeMatches() {
    if (_query.isEmpty) {
      _searchGeneration++;
      _matchOffsets = const <int>[];
      _matchIndex = -1;
      return;
    }

    if (_text.length >= isolateThreshold) {
      final gen = ++_searchGeneration;
      final snapshotText = _text;
      final snapshotQuery = _query;
      TrJsonWorker.instance
          .search(
        snapshotText,
        snapshotQuery,
        isolateThreshold: isolateThreshold,
      )
          .then((offsets) {
        if (_disposed || gen != _searchGeneration) return;
        _applyMatchOffsets(offsets);
        _emit(search: true);
      });
      return;
    }

    _searchGeneration++;
    if (_cachedLowercaseRevision != _textRevision) {
      _cachedLowercaseText = _text.toLowerCase();
      _cachedLowercaseRevision = _textRevision;
    }
    final offsets = trJsonSearchOffsets(
      _text,
      _query,
      precomputedLowercase: _cachedLowercaseText,
    );
    _applyMatchOffsets(offsets);
  }

  void _applyMatchOffsets(List<int> offsets) {
    _matchOffsets = offsets;
    if (offsets.isEmpty) {
      _matchIndex = -1;
    } else if (_matchIndex < 0 || _matchIndex >= offsets.length) {
      _matchIndex = 0;
    }
  }

  // --- Diagnósticos / seleção ---------------------------------------------

  /// Seleciona o diagnóstico [index] e muda para a vista de texto.
  void goToDiagnostic(int index) {
    if (index < 0 || index >= _diagnostics.length) return;
    final modeChanged = mode != TrJsonViewMode.text;
    _selectedDiagnosticIndex = index;
    mode = TrJsonViewMode.text;
    _emit(toolbar: modeChanged, body: modeChanged, text: true);
  }

  void selectPath(TrJsonPath? path) {
    if (_selectedPathNotifier.value == path) return;
    _selectedPathNotifier.value = path;
    // Notifica apenas listeners externos e o ValueListenable de seleção —
    // não reconstrói toolbar, barra de status, busca nem a lista inteira.
    notifyListeners();
  }

  // --- Edições programáticas por caminho -----------------------------------

  /// Reconstrói a raiz com structural sharing: clona apenas os contêineres
  /// ancestrais ao longo de [segments], aplicando [transformParent] ao
  /// contêiner pai do último segmento. Retorna `null` quando o caminho é
  /// inválido (ou quando a transformação não se aplica).
  Object? _rebuildAlongPath(
    Object? root,
    List<Object> segments,
    Object? Function(Object? parent, Object? lastSegment) transformParent,
  ) {
    if (segments.isEmpty) return null;
    final containers = <Object>[];
    Object? current = root;
    for (var i = 0; i < segments.length - 1; i++) {
      final segment = segments[i];
      if (segment is String && current is Map && current.containsKey(segment)) {
        containers.add(current);
        current = current[segment];
      } else if (segment is int &&
          current is List &&
          segment >= 0 &&
          segment < current.length) {
        containers.add(current);
        current = current[segment];
      } else {
        return null;
      }
    }

    final transformed = transformParent(current, segments.last);
    if (transformed == null) return null;

    Object? updated = transformed;
    for (var i = containers.length - 1; i >= 0; i--) {
      final container = containers[i];
      final segment = segments[i];
      if (container is Map) {
        final copy = <String, Object?>{};
        container.forEach((key, value) {
          copy['$key'] = value;
        });
        copy['$segment'] = updated;
        updated = copy;
      } else if (container is List) {
        final copy = List<Object?>.from(container);
        copy[segment as int] = updated;
        updated = copy;
      }
    }
    return updated;
  }

  void _replaceNodeAtPath(
    TrJsonPath path,
    Object? replacement, {
    bool cloneReplacement = true,
  }) {
    final current = _value;
    if (current == null && !path.isRoot) return;
    final leaf = cloneReplacement ? trJsonDeepClone(replacement) : replacement;
    Object? updated;
    if (path.isRoot) {
      updated = leaf;
    } else {
      updated = _rebuildAlongPath(current, path.segments, (parent, last) {
        if (parent is Map && last is String) {
          final copy = <String, Object?>{};
          parent.forEach((key, value) {
            copy['$key'] = value;
          });
          copy[last] = leaf;
          return copy;
        }
        if (parent is List &&
            last is int &&
            last >= 0 &&
            last < parent.length) {
          final copy = List<Object?>.from(parent);
          copy[last] = leaf;
          return copy;
        }
        return null;
      });
      if (updated == null) return;
    }
    _setClonedJson(updated);
  }

  /// Replace o nó em [path] por [newValue] (`null` torna o nó JSON `null`;
  /// para remover use [removeAt]).
  void updateValue(TrJsonPath path, Object? newValue) {
    _replaceNodeAtPath(path, newValue);
  }

  /// Renomeia a chave de um objeto preservando a posição.
  void renameKey(TrJsonPath path, String newKey) {
    if (path.isRoot || path.lastSegment is! String) return;
    final oldKey = path.lastSegment! as String;
    if (oldKey == newKey || newKey.isEmpty) return;
    final parent = path.parent.resolve(_value);
    if (parent is! Map) return;
    final rebuilt = <String, Object?>{};
    parent.forEach((key, value) {
      rebuilt['$key' == oldKey ? newKey : '$key'] = value;
    });
    _replaceNodeAtPath(path.parent, rebuilt, cloneReplacement: false);
  }

  /// Adiciona um item ao contêiner em [path]: nova chave em objetos,
  /// append em listas.
  void addChild(
    TrJsonPath path, {
    Object? value,
    String keyHint = 'novoValor',
  }) {
    final node = path.resolve(_value);
    if (node is Map) {
      final copy = <String, Object?>{};
      node.forEach((k, v) => copy['$k'] = v);
      var key = keyHint;
      var suffix = 2;
      while (copy.containsKey(key)) {
        key = '$key${suffix++}';
      }
      copy[key] = trJsonDeepClone(value);
      _replaceNodeAtPath(path, copy, cloneReplacement: false);
    } else if (node is List) {
      final copy = List<Object?>.from(node);
      copy.add(trJsonDeepClone(value));
      _replaceNodeAtPath(path, copy, cloneReplacement: false);
    }
  }

  /// Remove o nó em [path]. Remover a raiz limpa o documento.
  void removeAt(TrJsonPath path) {
    if (path.isRoot) {
      setText('');
      return;
    }
    final current = _value;
    if (current == null) return;
    final updated = _rebuildAlongPath(
      current,
      path.segments,
      (parent, last) {
        if (parent is Map && last is String && parent.containsKey(last)) {
          final copy = <String, Object?>{};
          parent.forEach((key, value) {
            if (key != last) copy['$key'] = value;
          });
          return copy;
        }
        if (parent is List &&
            last is int &&
            last >= 0 &&
            last < parent.length) {
          final copy = List<Object?>.from(parent);
          copy.removeAt(last);
          return copy;
        }
        return null;
      },
    );
    if (updated != null) _setClonedJson(updated);
  }

  /// Duplica o nó em [path] logo após o original.
  void duplicate(TrJsonPath path) {
    if (path.isRoot) return;
    final parentPath = path.parent;
    final parent = parentPath.resolve(_value);
    final last = path.lastSegment;
    if (parent is List && last is int && last >= 0 && last < parent.length) {
      final copy = List<Object?>.from(parent);
      // Structural sharing: o nó duplicado é tratado como imutável.
      copy.insert(last + 1, parent[last]);
      _replaceNodeAtPath(parentPath, copy, cloneReplacement: false);
    } else if (parent is Map && last is String) {
      if (!parent.containsKey(last)) return;
      final copy = <String, Object?>{};
      var candidate = '${last}_copia';
      var suffix = 2;
      while (parent.containsKey(candidate)) {
        candidate = '${last}_copia${suffix++}';
      }
      var inserted = false;
      parent.forEach((k, v) {
        copy['$k'] = v;
        if (k == last && !inserted) {
          copy[candidate] = v;
          inserted = true;
        }
      });
      _replaceNodeAtPath(parentPath, copy, cloneReplacement: false);
    }
  }

  void moveUp(TrJsonPath path) => _move(path, -1);
  void moveDown(TrJsonPath path) => _move(path, 1);

  void _move(TrJsonPath path, int delta) {
    if (path.isRoot) return;
    final parentPath = path.parent;
    final parent = parentPath.resolve(_value);
    final last = path.lastSegment;
    if (parent is List && last is int) {
      final target = last + delta;
      if (target < 0 || target >= parent.length) return;
      final copy = List<Object?>.from(parent);
      final item = copy.removeAt(last);
      copy.insert(target, item);
      _replaceNodeAtPath(parentPath, copy, cloneReplacement: false);
      _selectedPathNotifier.value = parentPath.child(target);
    } else if (parent is Map && last is String) {
      final entries = parent.entries.toList();
      final index = entries.indexWhere((e) => '${e.key}' == last);
      if (index < 0) return;
      final target = index + delta;
      if (target < 0 || target >= entries.length) return;
      final entry = entries.removeAt(index);
      entries.insert(target, entry);
      final copy = <String, Object?>{};
      for (final e in entries) {
        copy['${e.key}'] = e.value;
      }
      _replaceNodeAtPath(parentPath, copy, cloneReplacement: false);
      _selectedPathNotifier.value = parentPath.child('${entry.key}');
    }
  }

  /// Converte o tipo do nó em [path] para [type], preservando filhos quando
  /// possível (objeto/lista mantêm conteúdo apenas indo entre si).
  void changeType(TrJsonPath path, TrJsonNodeType type) {
    final current = path.resolve(_value);
    Object? replacement;
    if (type == TrJsonNodeType.object && current is Map) {
      replacement = current;
    } else if (type == TrJsonNodeType.array && current is List) {
      replacement = current;
    } else {
      replacement = trJsonDefaultFor(type);
    }
    _replaceNodeAtPath(path, replacement, cloneReplacement: false);
  }

  /// Texto desejado (último texto válido conhecido) — interno ao widget.
  String get desiredValidText => _desiredText;
}
