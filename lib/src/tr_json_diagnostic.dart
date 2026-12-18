/// Tipo de problema encontrado ao analisar um documento JSON.
enum TrJsonDiagnosticKind {
  /// Um delimitador de abertura (`{` ou `[`) nunca foi fechado.
  unclosedBracket,

  /// Um delimitador de fechamento (`}` ou `]`) apareceu sem abertura.
  unexpectedBracket,

  /// Um delimitador de fechamento não corresponde à abertura mais recente.
  mismatchedBracket,

  /// Erro de sintaxe do JSON (valor inválido, vírgula, dois-pontos etc.).
  syntax,
}

/// Diagnóstico preciso de um problema em um documento JSON.
///
/// [line] e [column] são base-1; [offset] é o índice (base-0) no texto.
final class TrJsonDiagnostic {
  const TrJsonDiagnostic({
    required this.message,
    required this.line,
    required this.column,
    required this.offset,
    required this.kind,
  });

  /// Mensagem legível do problema.
  final String message;

  /// Linha (base-1) onde o problema ocorre.
  final int line;

  /// Coluna (base-1) onde o problema ocorre.
  final int column;

  /// Deslocamento (base-0) no texto bruto.
  final int offset;

  /// Tipo do problema.
  final TrJsonDiagnosticKind kind;

  bool get isBracketError => kind != TrJsonDiagnosticKind.syntax;

  @override
  bool operator ==(Object other) =>
      identical(this, other) ||
      (other is TrJsonDiagnostic &&
          other.message == message &&
          other.line == line &&
          other.column == column &&
          other.offset == offset &&
          other.kind == kind);

  @override
  int get hashCode => Object.hash(message, line, column, offset, kind);

  @override
  String toString() =>
      'TrJsonDiagnostic($kind, linha $line, coluna $column, offset $offset: $message)';
}
