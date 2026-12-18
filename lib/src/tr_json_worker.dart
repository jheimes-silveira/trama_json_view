import 'package:trama_json_view/src/tr_json_parser.dart';
import 'package:trama_json_view/src/tr_json_worker_web.dart'
    if (dart.library.isolate) 'package:trama_json_view/src/tr_json_worker_io.dart';

export 'tr_json_worker_types.dart';
export 'tr_json_worker_web.dart'
    if (dart.library.isolate) 'tr_json_worker_io.dart';

/// Versão assíncrona de [trParseJson] que despacha documentos grandes
/// (`text.length >= isolateThreshold`) para o [TrJsonWorker] persistente.
Future<TrJsonParseResult> trParseJsonAsync(
  String text, {
  int isolateThreshold = trJsonIsolateThreshold,
}) async {
  final output = await TrJsonWorker.instance.parse(
    text,
    isolateThreshold: isolateThreshold,
  );
  return output.result;
}

/// Versão assíncrona de `trJsonEncode` executada no [TrJsonWorker] persistente.
Future<String> trJsonEncodeAsync(
  Object? value, {
  int indent = 2,
  bool sortKeys = false,
}) {
  return TrJsonWorker.instance.encode(
    value,
    indent: indent,
    sortKeys: sortKeys,
  );
}

/// Ordena chaves recursivamente e encoda no [TrJsonWorker] persistente.
Future<({Object? value, String text})> trJsonSortAndEncodeAsync(
  Object? value, {
  int indent = 2,
}) async {
  final output = await TrJsonWorker.instance.sortAndEncode(
    value,
    indent: indent,
  );
  return (value: output.value, text: output.text);
}

/// Busca case-insensitive assíncrona executada no [TrJsonWorker] persistente
/// para documentos grandes.
Future<List<int>> trJsonSearchOffsetsAsync(
  String text,
  String query, {
  int isolateThreshold = trJsonIsolateThreshold,
  String? precomputedLowercase,
}) {
  return TrJsonWorker.instance.search(
    text,
    query,
    isolateThreshold: isolateThreshold,
    precomputedLowercase: precomputedLowercase,
  );
}
