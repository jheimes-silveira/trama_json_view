import 'dart:convert';

import 'package:trama_json_view/src/tr_json_path.dart';

/// Tipo estrutural de um nó JSON.
enum TrJsonNodeType { object, array, string, number, boolean, nullValue }

/// Classifica um valor decodificado JSON-like.
TrJsonNodeType trJsonNodeTypeOf(Object? value) {
  if (value is Map) return TrJsonNodeType.object;
  if (value is List) return TrJsonNodeType.array;
  if (value is String) return TrJsonNodeType.string;
  if (value is bool) return TrJsonNodeType.boolean;
  if (value is num) return TrJsonNodeType.number;
  return TrJsonNodeType.nullValue;
}

/// Rótulo curto do tipo de um nó (badge da vista em árvore).
String trJsonNodeTypeLabel(Object? value) {
  return switch (trJsonNodeTypeOf(value)) {
    TrJsonNodeType.object => 'objeto',
    TrJsonNodeType.array => 'lista',
    TrJsonNodeType.string => 'texto',
    TrJsonNodeType.number => 'número',
    TrJsonNodeType.boolean => 'booleano',
    TrJsonNodeType.nullValue => 'nulo',
  };
}

/// Valor padrão de um nó recém-criado ou convertido.
Object? trJsonDefaultFor(TrJsonNodeType type) {
  return switch (type) {
    TrJsonNodeType.object => <String, Object?>{},
    TrJsonNodeType.array => <Object?>[],
    TrJsonNodeType.string => '',
    TrJsonNodeType.number => 0,
    TrJsonNodeType.boolean => false,
    TrJsonNodeType.nullValue => null,
  };
}

/// Cópia profunda mutável de um valor JSON-like (ver [TrJsonCollections]).
Object? trJsonDeepClone(Object? value) => TrJsonCollections.deepClone(value);

/// Retorna uma cópia com as chaves de todos os objetos ordenadas
/// recursivamente. Arrays mantêm a ordem dos elementos.
Object? trJsonSortKeysDeep(Object? value) {
  if (value is Map) {
    final keys = value.keys.map((key) => '$key').toList()..sort();
    final sorted = <String, Object?>{};
    for (final key in keys) {
      sorted[key] = trJsonSortKeysDeep(value[key]);
    }
    return sorted;
  }
  if (value is List) {
    return value.map(trJsonSortKeysDeep).toList();
  }
  return value;
}

/// Encoda [value] como texto JSON.
///
/// Com [indent] > 0, formata com indentação; com 0, produz texto compacto.
/// Com [sortKeys], ordena as chaves recursivamente antes de encodar.
String trJsonEncode(Object? value, {int indent = 2, bool sortKeys = false}) {
  final prepared = sortKeys ? trJsonSortKeysDeep(value) : value;
  if (indent <= 0) return jsonEncode(prepared);
  final encoder = JsonEncoder.withIndent(' ' * indent);
  return encoder.convert(prepared);
}

/// Conta nós (folhas + contêineres) de um documento — útil para status.
///
/// Implementação iterativa com pilha explícita para suportar documentos com
/// aninhamento profundo sem risco de `StackOverflowError`.
int trJsonCountNodes(Object? value) {
  var count = 0;
  final stack = <Object?>[value];
  while (stack.isNotEmpty) {
    final current = stack.removeLast();
    count++;
    if (current is Map) {
      for (final entry in current.values) {
        stack.add(entry);
      }
    } else if (current is List) {
      for (final item in current) {
        stack.add(item);
      }
    }
  }
  return count;
}
