import 'package:trama_json_view/src/tr_json_edit.dart';
import 'package:trama_json_view/src/tr_json_path.dart';

/// Nó achatado leve da árvore JSON.
///
/// Armazena apenas [parentIndex] e [segment] em vez de alocar um [TrJsonPath]
/// e uma cópia imutável da lista de segmentos para cada nó durante a travessia.
final class TrJsonFlatNode {
  const TrJsonFlatNode({
    required this.parentIndex,
    required this.segment,
    required this.value,
    required this.depth,
    required this.expanded,
    required this.nodeType,
  });

  /// Índice do pai em [TrJsonFlatTree.nodes], ou `-1` para a raiz.
  final int parentIndex;

  /// Chave (`String`) ou índice (`int`) no pai, ou `null` para a raiz.
  final Object? segment;

  /// Valor decodificado do nó.
  final Object? value;

  /// Profundidade na árvore (`0` = raiz).
  final int depth;

  /// Se este nó contêiner está expandido.
  final bool expanded;

  /// Tipo estrutural pré-classificado.
  final TrJsonNodeType nodeType;

  bool get isRoot => parentIndex < 0;

  bool get isContainer =>
      nodeType == TrJsonNodeType.object || nodeType == TrJsonNodeType.array;

  TrJsonFlatNode copyWith({int? parentIndex, bool? expanded}) {
    return TrJsonFlatNode(
      parentIndex: parentIndex ?? this.parentIndex,
      segment: segment,
      value: value,
      depth: depth,
      expanded: expanded ?? this.expanded,
      nodeType: nodeType,
    );
  }
}

final class _FlatFrame {
  _FlatFrame({
    required this.parentIndex,
    required this.segment,
    required this.value,
    required this.depth,
    this.parentKey,
  });

  final int parentIndex;
  final Object? segment;
  final Object? value;
  final int depth;
  final String? parentKey;
}

/// Representação achatada e otimizada da árvore JSON visível.
///
/// - Travessia **iterativa** (pilha explícita): suporta aninhamento profundo
///   (5.000+ níveis) sem risco de `StackOverflowError`.
/// - Materializa [TrJsonPath] sob demanda (`O(depth)`) apenas quando o usuário
///   interage com uma linha, e permite comparação de seleção (`matchesPath`) com
///   **zero alocações** na heap.
/// - Suporta patch incremental em [toggleAt] ao expandir/recolher um nó sem
///   re-percorrer a árvore inteira.
final class TrJsonFlatTree {
  const TrJsonFlatTree._(this.nodes);

  /// Constrói a árvore achatada em passagem única iterativa com caminho rápido
  /// sem concatenação de strings quando não há overrides manuais de expansão.
  factory TrJsonFlatTree.build({
    required Object? rootValue,
    required bool expandAll,
    required int initialExpandDepth,
    required Set<String> expandedKeys,
    required Set<String> collapsedKeys,
  }) {
    if (rootValue == null) return empty;
    final nodes = <TrJsonFlatNode>[];
    final hasOverrides = expandedKeys.isNotEmpty || collapsedKeys.isNotEmpty;

    _appendSubtreeIterative(
      nodes: nodes,
      startParentIndex: -1,
      startSegment: null,
      startValue: rootValue,
      startDepth: 0,
      startParentKey: hasOverrides ? r'$' : null,
      expandAll: expandAll,
      initialExpandDepth: initialExpandDepth,
      expandedKeys: expandedKeys,
      collapsedKeys: collapsedKeys,
      hasOverrides: hasOverrides,
    );

    return TrJsonFlatTree._(nodes);
  }

  static void _appendSubtreeIterative({
    required List<TrJsonFlatNode> nodes,
    required int startParentIndex,
    required Object? startSegment,
    required Object? startValue,
    required int startDepth,
    required String? startParentKey,
    required bool expandAll,
    required int initialExpandDepth,
    required Set<String> expandedKeys,
    required Set<String> collapsedKeys,
    required bool hasOverrides,
    bool? forceRootExpanded,
  }) {
    final stack = <_FlatFrame>[
      _FlatFrame(
        parentIndex: startParentIndex,
        segment: startSegment,
        value: startValue,
        depth: startDepth,
        parentKey: startParentKey,
      ),
    ];

    var isFirst = true;
    while (stack.isNotEmpty) {
      final frame = stack.removeLast();
      final nodeValue = frame.value;
      final type = trJsonNodeTypeOf(nodeValue);
      final isContainer =
          type == TrJsonNodeType.object || type == TrJsonNodeType.array;
      final depth = frame.depth;

      String? pathKey;
      final bool expanded;
      if (!isContainer) {
        expanded = false;
      } else if (isFirst && forceRootExpanded != null) {
        expanded = forceRootExpanded;
        if (hasOverrides) {
          pathKey = frame.parentIndex < 0
              ? r'$'
              : (frame.segment is int
                  ? '${frame.parentKey}[${frame.segment}]'
                  : '${frame.parentKey}.${frame.segment}');
        }
      } else if (!hasOverrides) {
        expanded = expandAll || depth < initialExpandDepth;
      } else {
        pathKey = frame.parentIndex < 0
            ? r'$'
            : (frame.segment is int
                ? '${frame.parentKey}[${frame.segment}]'
                : '${frame.parentKey}.${frame.segment}');
        if (collapsedKeys.contains(pathKey)) {
          expanded = false;
        } else if (expandedKeys.contains(pathKey)) {
          expanded = true;
        } else {
          expanded = expandAll || depth < initialExpandDepth;
        }
      }
      isFirst = false;

      final myIndex = nodes.length;
      nodes.add(
        TrJsonFlatNode(
          parentIndex: frame.parentIndex,
          segment: frame.segment,
          value: nodeValue,
          depth: depth,
          expanded: expanded,
          nodeType: type,
        ),
      );

      if (!expanded) continue;
      final nextDepth = depth + 1;
      if (type == TrJsonNodeType.object) {
        final map = nodeValue! as Map;
        if (map.isEmpty) continue;
        // Empilha em ordem reversa para manter a ordem original de inserção.
        final keys = map.keys.toList(growable: false);
        for (var i = keys.length - 1; i >= 0; i--) {
          final key = keys[i];
          stack.add(
            _FlatFrame(
              parentIndex: myIndex,
              segment: key is String ? key : '$key',
              value: map[key],
              depth: nextDepth,
              parentKey: pathKey,
            ),
          );
        }
      } else {
        final list = nodeValue! as List;
        for (var i = list.length - 1; i >= 0; i--) {
          stack.add(
            _FlatFrame(
              parentIndex: myIndex,
              segment: i,
              value: list[i],
              depth: nextDepth,
              parentKey: pathKey,
            ),
          );
        }
      }
    }
  }

  static const TrJsonFlatTree empty = TrJsonFlatTree._(<TrJsonFlatNode>[]);

  /// Lista linear de nós visíveis (pronta para `ListView.builder`).
  final List<TrJsonFlatNode> nodes;

  int get length => nodes.length;
  bool get isEmpty => nodes.isEmpty;
  bool get isNotEmpty => nodes.isNotEmpty;

  /// Aplica patch incremental expandindo ou recolhendo o nó em [index] sem
  /// reconstruir a árvore inteira do zero.
  TrJsonFlatTree toggleAt(
    int index, {
    required bool expandAll,
    required int initialExpandDepth,
    required Set<String> expandedKeys,
    required Set<String> collapsedKeys,
  }) {
    if (index < 0 || index >= nodes.length) return this;
    final target = nodes[index];
    if (!target.isContainer) return this;

    if (target.expanded) {
      // Recolher: encontra o fim da subárvore de [index].
      var end = index + 1;
      final targetDepth = target.depth;
      while (end < nodes.length && nodes[end].depth > targetDepth) {
        end++;
      }
      final removedCount = end - (index + 1);
      final next = List<TrJsonFlatNode>.filled(
        nodes.length - removedCount,
        target,
      );
      for (var i = 0; i < index; i++) {
        next[i] = nodes[i];
      }
      next[index] = target.copyWith(expanded: false);
      for (var i = end; i < nodes.length; i++) {
        final n = nodes[i];
        final adjustedParent =
            n.parentIndex >= end ? n.parentIndex - removedCount : n.parentIndex;
        next[i - removedCount] = adjustedParent == n.parentIndex
            ? n
            : n.copyWith(parentIndex: adjustedParent);
      }
      return TrJsonFlatTree._(next);
    }

    // Expandir: constrói apenas a subárvore do nó em [index].
    final hasOverrides = expandedKeys.isNotEmpty || collapsedKeys.isNotEmpty;
    final subtree = <TrJsonFlatNode>[];
    final parentPathKey = hasOverrides
        ? (target.isRoot ? r'$' : pathAt(target.parentIndex).toJsonPath())
        : null;

    _appendSubtreeIterative(
      nodes: subtree,
      startParentIndex: target.parentIndex,
      startSegment: target.segment,
      startValue: target.value,
      startDepth: target.depth,
      startParentKey: parentPathKey,
      expandAll: expandAll,
      initialExpandDepth: initialExpandDepth,
      expandedKeys: expandedKeys,
      collapsedKeys: collapsedKeys,
      hasOverrides: hasOverrides,
      forceRootExpanded: true,
    );

    final insertedCount = subtree.length - 1;
    final next = List<TrJsonFlatNode>.filled(
      nodes.length + insertedCount,
      target,
    );
    for (var i = 0; i < index; i++) {
      next[i] = nodes[i];
    }
    // Primeiro item da subárvore substitui [index] com expanded: true.
    next[index] = subtree[0];
    // Filhos da subárvore têm parentIndex relativo a 0 -> deslocar por [index].
    for (var i = 1; i < subtree.length; i++) {
      final n = subtree[i];
      next[index + i] = n.copyWith(parentIndex: n.parentIndex + index);
    }
    // Nós posteriores têm parentIndex > index deslocado por [insertedCount].
    for (var i = index + 1; i < nodes.length; i++) {
      final n = nodes[i];
      final adjustedParent =
          n.parentIndex > index ? n.parentIndex + insertedCount : n.parentIndex;
      next[i + insertedCount] = adjustedParent == n.parentIndex
          ? n
          : n.copyWith(parentIndex: adjustedParent);
    }
    return TrJsonFlatTree._(next);
  }

  /// Materializa o [TrJsonPath] para o nó em [index] sob demanda.
  TrJsonPath pathAt(int index) {
    final node = nodes[index];
    if (node.depth == 0) return TrJsonPath.root;
    final segments = List<Object>.filled(node.depth, 0);
    var cursor = index;
    for (var d = node.depth - 1; d >= 0; d--) {
      final current = nodes[cursor];
      segments[d] = current.segment!;
      cursor = current.parentIndex;
    }
    return TrJsonPath(List<Object>.unmodifiable(segments));
  }

  /// Verifica se o nó em [index] corresponde a [path] sem alocar objetos.
  bool matchesPath(int index, TrJsonPath? path) {
    if (path == null) return false;
    final node = nodes[index];
    final segments = path.segments;
    if (node.depth != segments.length) return false;
    var cursor = index;
    for (var d = segments.length - 1; d >= 0; d--) {
      final current = nodes[cursor];
      if (current.segment != segments[d]) return false;
      cursor = current.parentIndex;
    }
    return cursor == 0;
  }

  /// Localiza o índice de [path] descendo por `parentIndex` e `depth`
  /// (evita caminhar até a raiz em cada nó comparado).
  int? findPathIndex(TrJsonPath? path) {
    if (path == null || nodes.isEmpty) return null;
    final segments = path.segments;
    if (segments.isEmpty) return 0;

    var parentIdx = 0;
    var cursor = 1;
    final len = nodes.length;
    for (var depth = 1; depth <= segments.length; depth++) {
      final targetSeg = segments[depth - 1];
      var found = -1;
      while (cursor < len) {
        final node = nodes[cursor];
        if (node.depth < depth) break;
        if (node.depth == depth &&
            node.parentIndex == parentIdx &&
            node.segment == targetSeg) {
          found = cursor;
          break;
        }
        cursor++;
      }
      if (found < 0) return null;
      parentIdx = found;
      cursor = found + 1;
    }
    return parentIdx;
  }
}
