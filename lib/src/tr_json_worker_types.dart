import 'dart:typed_data';

import 'package:trama_json_view/src/tr_json_edit.dart';
import 'package:trama_json_view/src/tr_json_parser.dart';

/// Calcula os offsets de início de cada linha de [text] em uma única passagem
/// O(N) sem alocar substrings, retornando um [Int32List] compacto.
List<int> trJsonComputeLineStarts(String text) {
  final len = text.length;
  var lineCount = 1;
  for (var i = 0; i < len; i++) {
    if (text.codeUnitAt(i) == 0x0A) lineCount++;
  }
  final starts = Int32List(lineCount);
  starts[0] = 0;
  var cursor = 1;
  for (var i = 0; i < len; i++) {
    if (text.codeUnitAt(i) == 0x0A) {
      starts[cursor++] = i + 1;
    }
  }
  return starts;
}

/// Resultado completo do parsing em worker, incluindo métricas pré-calculadas
/// para evitar travessias adicionais na thread de UI.
final class TrJsonWorkerParseOutput {
  const TrJsonWorkerParseOutput({
    required this.result,
    required this.nodeCount,
    required this.lineCount,
    required this.lineStarts,
  });

  final TrJsonParseResult result;
  final int nodeCount;
  final int lineCount;
  final List<int> lineStarts;
}

/// Resultado da ordenação + serialização em worker.
final class TrJsonWorkerSortOutput {
  const TrJsonWorkerSortOutput({
    required this.value,
    required this.text,
    required this.lineCount,
    required this.lineStarts,
  });

  final Object? value;
  final String text;
  final int lineCount;
  final List<int> lineStarts;
}

/// Resultado da preparação assíncrona de um valor JSON (clone + encode +
/// contagem de nós e linhas) fora do primeiro frame.
final class TrJsonWorkerPrepareOutput {
  const TrJsonWorkerPrepareOutput({
    required this.value,
    required this.text,
    required this.nodeCount,
    required this.lineCount,
    required this.lineStarts,
  });

  final Object? value;
  final String text;
  final int nodeCount;
  final int lineCount;
  final List<int> lineStarts;
}

/// Executa parsing + contagem de nós e linhas em uma única passagem lógica.
TrJsonWorkerParseOutput trJsonWorkerParseSync(String text) {
  final result = trParseJson(text);
  final nodeCount = result.isValid && result.value != null
      ? trJsonCountNodes(result.value)
      : 0;
  final lineStarts = trJsonComputeLineStarts(text);
  return TrJsonWorkerParseOutput(
    result: result,
    nodeCount: nodeCount,
    lineCount: lineStarts.length,
    lineStarts: lineStarts,
  );
}

/// Executa serialização JSON.
String trJsonWorkerEncodeSync(
  Object? value, {
  int indent = 2,
  bool sortKeys = false,
}) {
  return trJsonEncode(value, indent: indent, sortKeys: sortKeys);
}

/// Executa ordenação profunda de chaves + serialização + contagem de linhas.
TrJsonWorkerSortOutput trJsonWorkerSortAndEncodeSync(
  Object? value, {
  int indent = 2,
}) {
  final sorted = trJsonSortKeysDeep(value);
  final text = trJsonEncode(sorted, indent: indent);
  final lineStarts = trJsonComputeLineStarts(text);
  return TrJsonWorkerSortOutput(
    value: sorted,
    text: text,
    lineCount: lineStarts.length,
    lineStarts: lineStarts,
  );
}

/// Executa clone profundo + serialização + contagem de nós e linhas.
TrJsonWorkerPrepareOutput trJsonWorkerPrepareSync(
  Object? value, {
  int indent = 2,
  bool clone = true,
}) {
  final prepared = clone ? trJsonDeepClone(value) : value;
  final text = trJsonEncode(prepared, indent: indent);
  final nodeCount = prepared == null ? 0 : trJsonCountNodes(prepared);
  final lineStarts = trJsonComputeLineStarts(text);
  return TrJsonWorkerPrepareOutput(
    value: prepared,
    text: text,
    nodeCount: nodeCount,
    lineCount: lineStarts.length,
    lineStarts: lineStarts,
  );
}

/// Busca case-insensitive retornando todos os offsets de ocorrência.
List<int> trJsonSearchOffsets(
  String text,
  String query, {
  String? precomputedLowercase,
}) {
  if (query.isEmpty || text.isEmpty) return const <int>[];
  final haystack = precomputedLowercase ?? text.toLowerCase();
  final needle = query.toLowerCase();
  final needleLen = needle.length;
  final offsets = <int>[];
  var start = 0;
  while (true) {
    final index = haystack.indexOf(needle, start);
    if (index < 0) break;
    offsets.add(index);
    start = index + needleLen;
  }
  return offsets;
}
