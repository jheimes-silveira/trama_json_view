import 'package:flutter/foundation.dart';

/// Todos os textos exibidos pelo `TrJsonView`.
///
/// O padrão é pt-BR. Substitua por parâmetro do widget ou use
/// [TrJsonViewLabels.english] para inglês.
@immutable
final class TrJsonViewLabels {
  const TrJsonViewLabels({
    required this.treeView,
    required this.textView,
    required this.format,
    required this.minify,
    required this.sortKeys,
    required this.expandAll,
    required this.collapseAll,
    required this.searchHint,
    required this.previousMatch,
    required this.nextMatch,
    required this.closeSearch,
    required this.valid,
    required this.invalid,
    required this.copyPath,
    required this.copyValue,
    required this.addChild,
    required this.duplicate,
    required this.remove,
    required this.editValue,
    required this.undo,
    required this.redo,
    required this.emptyDocument,
    required this.lastValidDocument,
    required this.addKeyHint,
  });

  /// Textos padrão em português brasileiro.
  const TrJsonViewLabels.ptBR()
      : treeView = 'Árvore',
        textView = 'Texto',
        format = 'Formatar',
        minify = 'Minificar',
        sortKeys = 'Ordenar chaves',
        expandAll = 'Expandir tudo',
        collapseAll = 'Recolher tudo',
        searchHint = 'Buscar no JSON…',
        previousMatch = 'Anterior',
        nextMatch = 'Próximo',
        closeSearch = 'Fechar busca',
        valid = 'Válido',
        invalid = 'Inválido',
        copyPath = 'Copiar caminho',
        copyValue = 'Copiar valor',
        addChild = 'Adicionar item',
        duplicate = 'Duplicar',
        remove = 'Remover',
        editValue = 'Editar valor',
        undo = 'Desfazer',
        redo = 'Refazer',
        emptyDocument = 'Documento vazio — digite um JSON na vista de texto.',
        lastValidDocument =
            'Mostrando a última versão válida (somente leitura) enquanto o texto está inválido.',
        addKeyHint = 'nova chave';

  /// Variante de textos em inglês.
  const TrJsonViewLabels.english()
      : treeView = 'Tree',
        textView = 'Text',
        format = 'Format',
        minify = 'Minify',
        sortKeys = 'Sort keys',
        expandAll = 'Expand all',
        collapseAll = 'Collapse all',
        searchHint = 'Search JSON…',
        previousMatch = 'Previous',
        nextMatch = 'Next',
        closeSearch = 'Close search',
        valid = 'Valid',
        invalid = 'Invalid',
        copyPath = 'Copy path',
        copyValue = 'Copy value',
        addChild = 'Add item',
        duplicate = 'Duplicate',
        remove = 'Remove',
        editValue = 'Edit value',
        undo = 'Undo',
        redo = 'Redo',
        emptyDocument = 'Empty document — type JSON in the text view.',
        lastValidDocument =
            'Showing the last valid version (read-only) while the text is invalid.',
        addKeyHint = 'new key';

  final String treeView;
  final String textView;
  final String format;
  final String minify;
  final String sortKeys;
  final String expandAll;
  final String collapseAll;
  final String searchHint;
  final String previousMatch;
  final String nextMatch;
  final String closeSearch;
  final String valid;
  final String invalid;
  final String copyPath;
  final String copyValue;
  final String addChild;
  final String duplicate;
  final String remove;
  final String editValue;
  final String undo;
  final String redo;
  final String emptyDocument;
  final String lastValidDocument;
  final String addKeyHint;

  TrJsonViewLabels copyWith({
    String? treeView,
    String? textView,
    String? format,
    String? minify,
    String? sortKeys,
    String? expandAll,
    String? collapseAll,
    String? searchHint,
    String? previousMatch,
    String? nextMatch,
    String? closeSearch,
    String? valid,
    String? invalid,
    String? copyPath,
    String? copyValue,
    String? addChild,
    String? duplicate,
    String? remove,
    String? editValue,
    String? undo,
    String? redo,
    String? emptyDocument,
    String? lastValidDocument,
    String? addKeyHint,
  }) {
    return TrJsonViewLabels(
      treeView: treeView ?? this.treeView,
      textView: textView ?? this.textView,
      format: format ?? this.format,
      minify: minify ?? this.minify,
      sortKeys: sortKeys ?? this.sortKeys,
      expandAll: expandAll ?? this.expandAll,
      collapseAll: collapseAll ?? this.collapseAll,
      searchHint: searchHint ?? this.searchHint,
      previousMatch: previousMatch ?? this.previousMatch,
      nextMatch: nextMatch ?? this.nextMatch,
      closeSearch: closeSearch ?? this.closeSearch,
      valid: valid ?? this.valid,
      invalid: invalid ?? this.invalid,
      copyPath: copyPath ?? this.copyPath,
      copyValue: copyValue ?? this.copyValue,
      addChild: addChild ?? this.addChild,
      duplicate: duplicate ?? this.duplicate,
      remove: remove ?? this.remove,
      editValue: editValue ?? this.editValue,
      undo: undo ?? this.undo,
      redo: redo ?? this.redo,
      emptyDocument: emptyDocument ?? this.emptyDocument,
      lastValidDocument: lastValidDocument ?? this.lastValidDocument,
      addKeyHint: addKeyHint ?? this.addKeyHint,
    );
  }

  @override
  bool operator ==(Object other) =>
      identical(this, other) ||
      (other is TrJsonViewLabels &&
          other.treeView == treeView &&
          other.textView == textView &&
          other.format == format &&
          other.minify == minify &&
          other.sortKeys == sortKeys &&
          other.expandAll == expandAll &&
          other.collapseAll == collapseAll &&
          other.searchHint == searchHint &&
          other.previousMatch == previousMatch &&
          other.nextMatch == nextMatch &&
          other.closeSearch == closeSearch &&
          other.valid == valid &&
          other.invalid == invalid &&
          other.copyPath == copyPath &&
          other.copyValue == copyValue &&
          other.addChild == addChild &&
          other.duplicate == duplicate &&
          other.remove == remove &&
          other.editValue == editValue &&
          other.undo == undo &&
          other.redo == redo &&
          other.emptyDocument == emptyDocument &&
          other.lastValidDocument == lastValidDocument &&
          other.addKeyHint == addKeyHint);

  @override
  int get hashCode => Object.hashAll(<Object?>[
        treeView,
        textView,
        format,
        minify,
        sortKeys,
        expandAll,
        collapseAll,
        searchHint,
        previousMatch,
        nextMatch,
        closeSearch,
        valid,
        invalid,
        copyPath,
        copyValue,
        addChild,
        duplicate,
        remove,
        editValue,
        undo,
        redo,
        emptyDocument,
        lastValidDocument,
        addKeyHint,
      ]);
}
