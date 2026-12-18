import 'dart:convert';

import 'package:trama_json_view/src/tr_json_diagnostic.dart';

/// Tamanho mínimo de texto (em caracteres) a partir do qual o parsing é
/// despachado para o worker assíncrono ([TrJsonWorker]).
const int trJsonIsolateThreshold = 25000;

/// Resultado de [trParseJson]: valor decodificado (quando válido) e todos
/// os diagnósticos encontrados (vazio quando o documento é válido).
final class TrJsonParseResult {
  const TrJsonParseResult({this.value, required this.diagnostics});

  /// Valor decodificado; `null` quando inválido/vazio (ou JSON `null`).
  final Object? value;

  /// Problemas encontrados, ordenados por [TrJsonDiagnostic.offset].
  final List<TrJsonDiagnostic> diagnostics;

  bool get isValid => diagnostics.isEmpty;

  bool get isEmpty => diagnostics.any(
        (d) =>
            d.kind == TrJsonDiagnosticKind.syntax &&
            d.message.startsWith('Documento vazio'),
      );
}

/// Verifica se [text] contém apenas espaços em branco sem alocar substrings.
bool trJsonIsBlank(String text) {
  final len = text.length;
  for (var i = 0; i < len; i++) {
    if (text.codeUnitAt(i) > 0x20) return false;
  }
  return true;
}

/// Conta linhas de [text] sem alocar lista de substrings via `split('\n')`.
int trJsonCountLines(String text) {
  final len = text.length;
  var lines = 1;
  for (var i = 0; i < len; i++) {
    if (text.codeUnitAt(i) == 0x0A) lines++;
  }
  return lines;
}

/// Converte um deslocamento (base-0) em linha/coluna (base-1).
({int line, int column}) trJsonLineColumnAt(String text, int offset) {
  final clamped = offset.clamp(0, text.length);
  var line = 1;
  var lineStart = 0;
  for (var i = 0; i < clamped; i++) {
    if (text.codeUnitAt(i) == 0x0A) {
      line++;
      lineStart = i + 1;
    }
  }
  return (line: line, column: clamped - lineStart + 1);
}

TrJsonDiagnostic _diagnostic(
  String text,
  int offset,
  TrJsonDiagnosticKind kind,
  String message,
) {
  final position = trJsonLineColumnAt(text, offset);
  return TrJsonDiagnostic(
    message: message,
    line: position.line,
    column: position.column,
    offset: offset,
    kind: kind,
  );
}

/// Escaneia apenas os delimitadores `{`/`}` e `[`/`]`, ignorando strings.
///
/// Retorna **todos** os problemas de balanceamento (não apenas o primeiro),
/// ordenados por deslocamento. É propositalmente independente do
/// `FormatException.offset` do decodificador padrão.
List<TrJsonDiagnostic> trJsonBracketDiagnostics(String text) {
  final diagnostics = <TrJsonDiagnostic>[];
  final stack = <({int opener, int offset, int line, int column})>[];
  var inString = false;
  var escaped = false;
  var line = 1;
  var lineStart = 0;
  final len = text.length;

  for (var i = 0; i < len; i++) {
    final cu = text.codeUnitAt(i);
    if (cu == 0x0A) {
      line++;
      lineStart = i + 1;
      if (inString && escaped) escaped = false;
      continue;
    }
    if (inString) {
      if (escaped) {
        escaped = false;
      } else if (cu == 0x5C) {
        // '\'
        escaped = true;
      } else if (cu == 0x22) {
        // '"'
        inString = false;
      }
      continue;
    }
    switch (cu) {
      case 0x22: // '"'
        inString = true;
      case 0x7B: // '{'
      case 0x5B: // '['
        stack.add((
          opener: cu,
          offset: i,
          line: line,
          column: i - lineStart + 1,
        ));
      case 0x7D: // '}'
      case 0x5D: // ']'
        final ch = cu == 0x7D ? '}' : ']';
        final column = i - lineStart + 1;
        if (stack.isEmpty) {
          diagnostics.add(
            TrJsonDiagnostic(
              message: 'Delimitador de fechamento "$ch" sem abertura',
              line: line,
              column: column,
              offset: i,
              kind: TrJsonDiagnosticKind.unexpectedBracket,
            ),
          );
        } else {
          final top = stack.removeLast();
          final expectedCu = top.opener == 0x7B ? 0x7D : 0x5D;
          if (cu != expectedCu) {
            final openerCh = top.opener == 0x7B ? '{' : '[';
            final expectedCh = expectedCu == 0x7D ? '}' : ']';
            diagnostics.add(
              TrJsonDiagnostic(
                message: 'Esperado "$expectedCh" para "$openerCh" aberto '
                    'na posição ${top.offset + 1}, encontrado "$ch"',
                line: line,
                column: column,
                offset: i,
                kind: TrJsonDiagnosticKind.mismatchedBracket,
              ),
            );
          }
        }
    }
  }

  for (final open in stack) {
    final openerCh = open.opener == 0x7B ? '{' : '[';
    diagnostics.add(
      TrJsonDiagnostic(
        message: 'Delimitador "$openerCh" nunca foi fechado',
        line: open.line,
        column: open.column,
        offset: open.offset,
        kind: TrJsonDiagnosticKind.unclosedBracket,
      ),
    );
  }

  diagnostics.sort((a, b) => a.offset.compareTo(b.offset));
  return diagnostics;
}

/// Analisa [text] como JSON.
///
/// Decodifica diretamente com `jsonDecode` no caminho rápido (JSON válido).
/// Em caso de erro, escaneia os delimitadores para reportar todos os
/// problemas de balanceamento; se os delimitadores estiverem corretos,
/// reporta o erro de sintaxe com linha/coluna derivadas.
TrJsonParseResult trParseJson(String text) {
  if (trJsonIsBlank(text)) {
    return TrJsonParseResult(
      diagnostics: <TrJsonDiagnostic>[
        _diagnostic(text, 0, TrJsonDiagnosticKind.syntax, 'Documento vazio'),
      ],
    );
  }

  try {
    final value = jsonDecode(text);
    return TrJsonParseResult(
      value: value,
      diagnostics: const <TrJsonDiagnostic>[],
    );
  } on FormatException catch (error) {
    final bracketDiagnostics = trJsonBracketDiagnostics(text);
    if (bracketDiagnostics.isNotEmpty) {
      return TrJsonParseResult(diagnostics: bracketDiagnostics);
    }
    final offset = error.offset ?? _approxSyntaxOffset(text, error);
    final message = _cleanSyntaxMessage(error.message);
    return TrJsonParseResult(
      diagnostics: <TrJsonDiagnostic>[
        _diagnostic(text, offset, TrJsonDiagnosticKind.syntax, message),
      ],
    );
  } catch (error) {
    return TrJsonParseResult(
      diagnostics: <TrJsonDiagnostic>[
        _diagnostic(text, 0, TrJsonDiagnosticKind.syntax, '$error'),
      ],
    );
  }
}

String _cleanSyntaxMessage(String raw) {
  var message = raw.trim();
  // Remove o sufixo "at character N" que o parser padrão anexa.
  final marker = message.indexOf(' at character');
  if (marker >= 0) message = message.substring(0, marker).trim();
  if (message.isEmpty) return 'Erro de sintaxe JSON';
  return message;
}

/// Fallback quando o parser padrão não informa deslocamento (ex.: web):
/// tenta localizar o primeiro ponto estruturalmente impossível.
int _approxSyntaxOffset(String text, FormatException error) {
  // Heurística simples: primeira ocorrência de ",}", ",]" ou ":}" etc.
  const patterns = <String>[',}', ',]', ':}', ':]', '{,', '[,'];
  var best = text.length;
  for (final pattern in patterns) {
    final index = text.indexOf(pattern);
    if (index >= 0 && index + 1 < best) best = index + 1;
  }
  if (best < text.length) return best;
  return error.offset ?? 0;
}
