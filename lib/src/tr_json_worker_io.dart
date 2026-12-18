import 'dart:async';
import 'dart:isolate';

import 'package:flutter/foundation.dart';
import 'package:trama_json_view/src/tr_json_parser.dart';
import 'package:trama_json_view/src/tr_json_worker_types.dart';

const int _opParse = 0;
const int _opEncode = 1;
const int _opSortAndEncode = 2;
const int _opSearch = 3;
const int _opPrepareJson = 4;

/// Worker persistente baseado em um único [Isolate] sob demanda (IO/VM).
///
/// Diferente de `compute()`, que cria e destrói um Isolate a cada chamada
/// (~15-40ms de overhead por invocação), este worker mantém um Isolate
/// reutilizável inicializado de forma preguiçosa na primeira tarefa pesada,
/// reduzindo o custo de despacho para sub-milissegundos.
final class TrJsonWorker {
  TrJsonWorker._();

  /// Instância singleton global do worker.
  static final TrJsonWorker instance = TrJsonWorker._();

  Isolate? _isolate;
  ReceivePort? _receivePort;
  StreamSubscription<dynamic>? _subscription;
  SendPort? _sendPort;
  Future<SendPort>? _spawning;

  int _nextRequestId = 0;
  final Map<int, Completer<Object?>> _pending = <int, Completer<Object?>>{};

  /// Indica se o Isolate persistente já está ativo.
  bool get isActive => _sendPort != null;

  Future<SendPort> _ensureSendPort() {
    final existing = _sendPort;
    if (existing != null) return SynchronousFuture<SendPort>(existing);
    final inFlight = _spawning;
    if (inFlight != null) return inFlight;

    // Executa o spawn na root Zone para não interferir com FakeAsync em testes.
    final future = Zone.root.run(_spawnIsolate);
    _spawning = future;
    return future;
  }

  Future<SendPort> _spawnIsolate() async {
    final receivePort = ReceivePort();
    _receivePort = receivePort;
    final handshake = Completer<SendPort>();

    _subscription = receivePort.listen((dynamic message) {
      if (message is SendPort) {
        _sendPort = message;
        if (!handshake.isCompleted) {
          handshake.complete(message);
        }
        return;
      }
      if (message is List<Object?> && message.length == 3) {
        final id = message[0]! as int;
        final isError = message[1]! as bool;
        final payload = message[2];
        final completer = _pending.remove(id);
        if (completer == null || completer.isCompleted) return;
        if (isError) {
          completer.completeError(
            StateError('TrJsonWorker error: $payload'),
          );
        } else {
          completer.complete(payload);
        }
      }
    });

    try {
      _isolate = await Isolate.spawn<SendPort>(
        _workerEntryPoint,
        receivePort.sendPort,
        debugName: 'trama_json_view_worker',
      );
      final port = await handshake.future;
      _spawning = null;
      return port;
    } catch (error, stack) {
      _spawning = null;
      await shutdown();
      Error.throwWithStackTrace(error, stack);
    }
  }

  Future<T> _dispatch<T>(int op, Object? payload) async {
    final port = await _ensureSendPort();
    final id = ++_nextRequestId;
    final completer = Completer<Object?>();
    _pending[id] = completer;
    port.send(<Object?>[id, op, payload]);
    final result = await completer.future;
    return result as T;
  }

  /// Faz parsing + contagem de nós/linhas. Usa o Isolate quando
  /// `text.length >= isolateThreshold`.
  Future<TrJsonWorkerParseOutput> parse(
    String text, {
    int isolateThreshold = trJsonIsolateThreshold,
  }) {
    if (text.length < isolateThreshold) {
      return SynchronousFuture<TrJsonWorkerParseOutput>(
        trJsonWorkerParseSync(text),
      );
    }
    return _dispatch<TrJsonWorkerParseOutput>(_opParse, text);
  }

  /// Serializa [value] no Isolate persistente.
  Future<String> encode(
    Object? value, {
    int indent = 2,
    bool sortKeys = false,
  }) {
    return _dispatch<String>(
      _opEncode,
      <Object?>[value, indent, sortKeys],
    );
  }

  /// Ordena chaves profundamente e serializa no Isolate persistente.
  Future<TrJsonWorkerSortOutput> sortAndEncode(
    Object? value, {
    int indent = 2,
  }) {
    return _dispatch<TrJsonWorkerSortOutput>(
      _opSortAndEncode,
      <Object?>[value, indent],
    );
  }

  /// Prepara (clona, serializa e conta nós/linhas) um valor JSON no Isolate
  /// persistente fora da thread de UI.
  Future<TrJsonWorkerPrepareOutput> prepareJson(
    Object? value, {
    int indent = 2,
  }) {
    return _dispatch<TrJsonWorkerPrepareOutput>(
      _opPrepareJson,
      <Object?>[value, indent],
    );
  }

  /// Busca ocorrências case-insensitive; despacha para Isolate em textos grandes.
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
    return _dispatch<List<int>>(_opSearch, <Object?>[text, query]);
  }

  /// Encerra o Isolate persistente e libera recursos (útil em testes/teardown).
  Future<void> shutdown() async {
    _sendPort = null;
    _spawning = null;
    final sub = _subscription;
    _subscription = null;
    await sub?.cancel();
    _receivePort?.close();
    _receivePort = null;
    _isolate?.kill(priority: Isolate.immediate);
    _isolate = null;

    if (_pending.isNotEmpty) {
      final pendingCopy = _pending.values.toList();
      _pending.clear();
      for (final completer in pendingCopy) {
        if (!completer.isCompleted) {
          completer.completeError(
            StateError('TrJsonWorker foi encerrado antes da resposta.'),
          );
        }
      }
    }
  }
}

void _workerEntryPoint(SendPort hostPort) {
  final workerPort = ReceivePort();
  hostPort.send(workerPort.sendPort);

  workerPort.listen((dynamic message) {
    if (message is! List<Object?> || message.length != 3) return;
    final id = message[0]! as int;
    final op = message[1]! as int;
    final payload = message[2];

    try {
      Object? result;
      switch (op) {
        case _opParse:
          result = trJsonWorkerParseSync(payload! as String);
        case _opEncode:
          final args = payload! as List<Object?>;
          result = trJsonWorkerEncodeSync(
            args[0],
            indent: args[1]! as int,
            sortKeys: args[2]! as bool,
          );
        case _opSortAndEncode:
          final args = payload! as List<Object?>;
          result = trJsonWorkerSortAndEncodeSync(
            args[0],
            indent: args[1]! as int,
          );
        case _opSearch:
          final args = payload! as List<Object?>;
          result = trJsonSearchOffsets(
            args[0]! as String,
            args[1]! as String,
          );
        case _opPrepareJson:
          final args = payload! as List<Object?>;
          result = trJsonWorkerPrepareSync(
            args[0],
            indent: args[1]! as int,
            // A fronteira do Isolate já garante cópia isolada do grafo.
            clone: false,
          );
        default:
          throw UnsupportedError('Operação desconhecida: $op');
      }
      hostPort.send(<Object?>[id, false, result]);
    } catch (error) {
      hostPort.send(<Object?>[id, true, '$error']);
    }
  });
}
