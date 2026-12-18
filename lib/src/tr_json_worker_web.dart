import 'dart:async';

import 'package:flutter/foundation.dart';
import 'package:trama_json_view/src/tr_json_parser.dart';
import 'package:trama_json_view/src/tr_json_worker_types.dart';

/// Implementação Web do [TrJsonWorker] (sem `dart:isolate`), cedendo o turno
/// do event loop em operações pesadas para não travar a renderização de frames.
final class TrJsonWorker {
  TrJsonWorker._();

  static final TrJsonWorker instance = TrJsonWorker._();

  bool get isActive => false;

  Future<TrJsonWorkerParseOutput> parse(
    String text, {
    int isolateThreshold = trJsonIsolateThreshold,
  }) {
    if (text.length < isolateThreshold) {
      return SynchronousFuture<TrJsonWorkerParseOutput>(
        trJsonWorkerParseSync(text),
      );
    }
    return Future<TrJsonWorkerParseOutput>.delayed(
      Duration.zero,
      () => trJsonWorkerParseSync(text),
    );
  }

  Future<String> encode(
    Object? value, {
    int indent = 2,
    bool sortKeys = false,
  }) {
    return Future<String>.delayed(
      Duration.zero,
      () => trJsonWorkerEncodeSync(value, indent: indent, sortKeys: sortKeys),
    );
  }

  Future<TrJsonWorkerSortOutput> sortAndEncode(
    Object? value, {
    int indent = 2,
  }) {
    return Future<TrJsonWorkerSortOutput>.delayed(
      Duration.zero,
      () => trJsonWorkerSortAndEncodeSync(value, indent: indent),
    );
  }

  /// Prepara (clona, serializa e conta nós/linhas) cedendo o event loop
  /// para que o primeiro frame pinte antes do trabalho pesado.
  Future<TrJsonWorkerPrepareOutput> prepareJson(
    Object? value, {
    int indent = 2,
  }) {
    return Future<TrJsonWorkerPrepareOutput>.delayed(
      Duration.zero,
      () => trJsonWorkerPrepareSync(value, indent: indent),
    );
  }

  Future<List<int>> search(
    String text,
    String query, {
    int isolateThreshold = trJsonIsolateThreshold,
    String? precomputedLowercase,
  }) {
    if (query.isEmpty || text.isEmpty) {
      return SynchronousFuture<List<int>>(const <int>[]);
    }
    if (precomputedLowercase != null || text.length < isolateThreshold) {
      return SynchronousFuture<List<int>>(
        trJsonSearchOffsets(
          text,
          query,
          precomputedLowercase: precomputedLowercase,
        ),
      );
    }
    return Future<List<int>>.delayed(
      Duration.zero,
      () => trJsonSearchOffsets(text, query),
    );
  }

  Future<void> shutdown() async {}
}
