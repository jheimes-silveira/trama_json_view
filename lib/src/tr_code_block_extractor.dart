import 'dart:collection';

import 'package:flutter/foundation.dart';

/// Represents a copyable block of code extracted from a source snippet.
@immutable
final class TrCodeBlock {
  const TrCodeBlock({
    required this.startLine,
    required this.endLine,
    required this.text,
  });

  /// Zero-based index of the first line of the block.
  final int startLine;

  /// Zero-based index of the last line of the block (inclusive).
  final int endLine;

  /// Extracted and dedented block text ready to be copied.
  final String text;

  /// Whether this block spans multiple lines.
  bool get isMultiLine => endLine > startLine;

  @override
  bool operator ==(Object other) =>
      identical(this, other) ||
      (other is TrCodeBlock &&
          other.startLine == startLine &&
          other.endLine == endLine &&
          other.text == text);

  @override
  int get hashCode => Object.hash(startLine, endLine, text);

  @override
  String toString() =>
      'TrCodeBlock(startLine: $startLine, endLine: $endLine, text: ${text.length} chars)';
}

/// Pré-indexa um snippet de código uma única vez (normalização de quebras de
/// linha, offsets iniciais de cada linha e intervalo da linha mais longa) para
/// evitar `replaceAll`/`split` repetidos em eventos de hover e extração de
/// blocos.
final class TrCodeDocument {
  factory TrCodeDocument(String source) {
    final normalized = source.contains('\r')
        ? source.replaceAll('\r\n', '\n').replaceAll('\r', '\n')
        : source;

    // Indexação lazy: uma única passagem O(N) guardando apenas os offsets de
    // início de linha, sem alocar um objeto String por linha.
    final normalizedLength = normalized.length;
    final lineStarts = <int>[0];
    var lineStart = 0;
    var maxLineLength = 0;
    var longestLineStart = 0;
    var longestLineEnd = 0;

    for (var i = 0; i < normalizedLength; i++) {
      if (normalized.codeUnitAt(i) == _cuNewline) {
        final length = i - lineStart;
        if (length > maxLineLength) {
          maxLineLength = length;
          longestLineStart = lineStart;
          longestLineEnd = i;
        }
        lineStart = i + 1;
        lineStarts.add(lineStart);
      }
    }
    final lastLineLength = normalizedLength - lineStart;
    if (lastLineLength > maxLineLength) {
      maxLineLength = lastLineLength;
      longestLineStart = lineStart;
      longestLineEnd = normalizedLength;
    }

    return TrCodeDocument._(
      source: source,
      normalized: normalized,
      lineStarts: lineStarts,
      maxLineLength: maxLineLength,
      longestLineStart: longestLineStart,
      longestLineEnd: longestLineEnd,
    );
  }

  TrCodeDocument._({
    required this.source,
    required this.normalized,
    required this.lineStarts,
    required this.maxLineLength,
    required this.longestLineStart,
    required this.longestLineEnd,
  }) : _blockCache = LinkedHashMap<int, TrCodeBlock?>();

  static const int _maxBlockCacheEntries = 128;

  final String source;
  final String normalized;
  final List<int> lineStarts;
  final int maxLineLength;
  final int longestLineStart;
  final int longestLineEnd;

  List<String>? _lines;
  final LinkedHashMap<int, TrCodeBlock?> _blockCache;

  /// Linhas materializadas sob demanda (compatibilidade com a API anterior).
  List<String> get lines =>
      _lines ??= List<String>.generate(lineCount, lineAt, growable: false);

  /// Linha mais longa (fatiada sob demanda a partir do intervalo indexado).
  late final String longestLine =
      normalized.substring(longestLineStart, longestLineEnd);

  int get lineCount => lineStarts.length;

  /// Retorna a linha [index] (0-based) fatiando [normalized] sob demanda.
  String lineAt(int index) {
    final starts = lineStarts;
    RangeError.checkValidIndex(index, starts, 'index', starts.length);
    final start = starts[index];
    final end =
        index + 1 < starts.length ? starts[index + 1] - 1 : normalized.length;
    return normalized.substring(start, end);
  }

  /// Extracts the copyable code block starting at [lineIndex] (0-based)
  /// using the pre-indexed [normalized] and [lineStarts].
  TrCodeBlock? extractBlock(int lineIndex) {
    if (lineIndex < 0 || lineIndex >= lineCount) return null;

    // LRU hit: move a entrada para o fim (mais recente).
    if (_blockCache.containsKey(lineIndex)) {
      final cached = _blockCache.remove(lineIndex);
      _blockCache[lineIndex] = cached;
      return cached;
    }

    final block = _extractBlockUncached(lineIndex);
    if (_blockCache.length >= _maxBlockCacheEntries) {
      _blockCache.remove(_blockCache.keys.first);
    }
    _blockCache[lineIndex] = block;
    return block;
  }

  TrCodeBlock? _extractBlockUncached(int lineIndex) {
    final line = lineAt(lineIndex);
    final trimmed = line.trim();
    if (trimmed.isEmpty) return null;

    // Skip pure closing-delimiter lines like `),`, `],`, `}`, `};`.
    if (_isClosingOnly(trimmed)) return null;

    final lineStartOffset = lineStarts[lineIndex];
    final lineEndOffset = lineStartOffset + line.length;

    // Find the first unclosed opening delimiter on this line.
    final firstUnclosed = _findFirstUnclosedDelimiterOnLine(
      normalized,
      lineStartOffset,
      lineEndOffset,
    );

    if (firstUnclosed == null) {
      // Single-line expression/statement.
      final singleText = trimmed.endsWith(',')
          ? trimmed.substring(0, trimmed.length - 1).trimRight()
          : trimmed;
      if (singleText.isEmpty) return null;
      return TrCodeBlock(
        startLine: lineIndex,
        endLine: lineIndex,
        text: singleText,
      );
    }

    // Multi-line block: determine start offset on this line.
    final startOffset = _findValueStartOnLine(
      normalized,
      lineStartOffset,
      firstUnclosed.offset,
    );

    // Find matching closing delimiter in [normalized].
    final closeOffset = _findMatchingClose(
      normalized,
      firstUnclosed.offset,
      firstUnclosed.codeUnit,
    );
    if (closeOffset == null) {
      // Unbalanced code — fallback to trimmed line.
      return TrCodeBlock(
        startLine: lineIndex,
        endLine: lineIndex,
        text: trimmed,
      );
    }

    // Include chained calls on the closing line (e.g., `).copyWith(width: 1.5)`).
    final endOffset = _extendForChainedCallsOnSameLine(
      normalized,
      closeOffset + 1,
    );

    final raw = normalized.substring(startOffset, endOffset);
    final endLine = _lineForOffset(lineStarts, endOffset - 1);
    final baseIndent = _leadingSpaces(line);
    final dedented = _dedentBlock(raw, baseIndent);

    return TrCodeBlock(
      startLine: lineIndex,
      endLine: endLine,
      text: dedented,
    );
  }
}

/// Extracts the copyable code block starting at [lineIndex] (0-based).
///
/// - If the line opens an unclosed delimiter (`(`, `[`, `{`), extracts from
///   the value start (skipping a leading `key:` / named argument prefix if
///   present) through the matching closing delimiter (including chained
///   `.method(...)` calls on the closing line, excluding any trailing comma).
/// - If the line is a single-line statement/expression, extracts the trimmed
///   line (excluding a trailing comma).
/// - Returns `null` for blank lines or lines containing only closing
///   delimiters/punctuation (such as `),`, `],`, `}`).
TrCodeBlock? trExtractCodeBlock(String code, int lineIndex) {
  return TrCodeDocument(code).extractBlock(lineIndex);
}

// ASCII code units for delimiter scanning without allocating 1-char Strings.
const int _cuNewline = 0x0A; // \n
const int _cuTab = 0x09; // \t
const int _cuSpace = 0x20; // ' '
const int _cuDoubleQuote = 0x22; // "
const int _cuSingleQuote = 0x27; // '
const int _cuOpenParen = 0x28; // (
const int _cuCloseParen = 0x29; // )
const int _cuAsterisk = 0x2A; // *
const int _cuComma = 0x2C; // ,
const int _cuDot = 0x2E; // .
const int _cuSlash = 0x2F; // /
const int _cuColon = 0x3A; // :
const int _cuSemicolon = 0x3B; // ;
const int _cuOpenBracket = 0x5B; // [
const int _cuBackslash = 0x5C; // \
const int _cuCloseBracket = 0x5D; // ]
const int _cuOpenBrace = 0x7B; // {
const int _cuCloseBrace = 0x7D; // }

bool _isClosingOnly(String trimmed) {
  for (var i = 0; i < trimmed.length; i++) {
    final cu = trimmed.codeUnitAt(i);
    if (cu != _cuCloseParen &&
        cu != _cuCloseBracket &&
        cu != _cuCloseBrace &&
        cu != _cuComma &&
        cu != _cuSemicolon &&
        cu > _cuSpace) {
      return false;
    }
  }
  return true;
}

bool _isOpenCu(int cu) =>
    cu == _cuOpenParen || cu == _cuOpenBracket || cu == _cuOpenBrace;

bool _isCloseCu(int cu) =>
    cu == _cuCloseParen || cu == _cuCloseBracket || cu == _cuCloseBrace;

int _matchingCloseCu(int open) => switch (open) {
      _cuOpenParen => _cuCloseParen,
      _cuOpenBracket => _cuCloseBracket,
      _cuOpenBrace => _cuCloseBrace,
      _ => -1,
    };

({int codeUnit, int offset})? _findFirstUnclosedDelimiterOnLine(
  String text,
  int start,
  int end,
) {
  final stack = <({int codeUnit, int offset})>[];
  var i = start;
  while (i < end) {
    final cu = text.codeUnitAt(i);

    // Line comment.
    if (cu == _cuSlash && i + 1 < end && text.codeUnitAt(i + 1) == _cuSlash) {
      break;
    }
    // Block comment.
    if (cu == _cuSlash &&
        i + 1 < end &&
        text.codeUnitAt(i + 1) == _cuAsterisk) {
      final closeComment = text.indexOf('*/', i + 2);
      if (closeComment == -1 || closeComment >= end) break;
      i = closeComment + 2;
      continue;
    }
    // String literal.
    if (cu == _cuSingleQuote || cu == _cuDoubleQuote) {
      i = _skipString(text, i, end);
      continue;
    }

    if (_isOpenCu(cu)) {
      stack.add((codeUnit: cu, offset: i));
    } else if (_isCloseCu(cu)) {
      if (stack.isNotEmpty && _matchingCloseCu(stack.last.codeUnit) == cu) {
        stack.removeLast();
      }
    }
    i++;
  }
  return stack.isEmpty ? null : stack.first;
}

int _findValueStartOnLine(String text, int lineStart, int openOffset) {
  // Look for a top-level `:` between lineStart and openOffset (e.g. `children: [`).
  var depth = 0;
  var colonOffset = -1;
  var i = lineStart;
  while (i < openOffset) {
    final cu = text.codeUnitAt(i);
    if (cu == _cuSingleQuote || cu == _cuDoubleQuote) {
      i = _skipString(text, i, openOffset);
      continue;
    }
    if (_isOpenCu(cu)) {
      depth++;
    } else if (_isCloseCu(cu) && depth > 0) {
      depth--;
    } else if (cu == _cuColon && depth == 0) {
      colonOffset = i;
      break;
    }
    i++;
  }

  var cursor = colonOffset != -1 ? colonOffset + 1 : lineStart;
  while (cursor < openOffset) {
    final cu = text.codeUnitAt(cursor);
    if (cu != _cuSpace && cu != _cuTab) break;
    cursor++;
  }
  return cursor;
}

int? _findMatchingClose(String text, int openOffset, int openCodeUnit) {
  final stack = <int>[openCodeUnit];
  var i = openOffset + 1;
  final len = text.length;

  while (i < len) {
    final cu = text.codeUnitAt(i);

    // Line comment.
    if (cu == _cuSlash && i + 1 < len && text.codeUnitAt(i + 1) == _cuSlash) {
      final nl = text.indexOf('\n', i + 2);
      if (nl == -1) return null;
      i = nl + 1;
      continue;
    }
    // Block comment.
    if (cu == _cuSlash &&
        i + 1 < len &&
        text.codeUnitAt(i + 1) == _cuAsterisk) {
      final closeComment = text.indexOf('*/', i + 2);
      if (closeComment == -1) return null;
      i = closeComment + 2;
      continue;
    }
    // String literal.
    if (cu == _cuSingleQuote || cu == _cuDoubleQuote) {
      i = _skipString(text, i, len);
      continue;
    }

    if (_isOpenCu(cu)) {
      stack.add(cu);
    } else if (_isCloseCu(cu)) {
      if (stack.isNotEmpty && _matchingCloseCu(stack.last) == cu) {
        stack.removeLast();
        if (stack.isEmpty) {
          return i;
        }
      }
    }
    i++;
  }
  return null;
}

int _extendForChainedCallsOnSameLine(String text, int start) {
  final len = text.length;
  if (start >= len || text.codeUnitAt(start) != _cuDot) return start;

  var i = start;
  var depth = 0;
  while (i < len) {
    final cu = text.codeUnitAt(i);
    if (cu == _cuNewline) break;
    if (cu == _cuSingleQuote || cu == _cuDoubleQuote) {
      i = _skipString(text, i, len);
      continue;
    }
    if (_isOpenCu(cu)) {
      depth++;
    } else if (_isCloseCu(cu)) {
      if (depth == 0) break;
      depth--;
    } else if ((cu == _cuComma || cu == _cuSemicolon) && depth == 0) {
      break;
    }
    i++;
  }
  // Trim trailing spaces if any.
  while (i > start) {
    final prev = text.codeUnitAt(i - 1);
    if (prev != _cuSpace && prev != _cuTab) break;
    i--;
  }
  return i;
}

int _skipString(String text, int quoteStart, int limit) {
  final quote = text.codeUnitAt(quoteStart);
  var i = quoteStart + 1;
  while (i < limit) {
    final cu = text.codeUnitAt(i);
    if (cu == _cuBackslash) {
      i += 2;
      continue;
    }
    if (cu == quote) {
      return i + 1;
    }
    i++;
  }
  return limit;
}

int _lineForOffset(List<int> lineStarts, int offset) {
  var low = 0;
  var high = lineStarts.length - 1;
  while (low <= high) {
    final mid = (low + high) >> 1;
    if (lineStarts[mid] <= offset) {
      low = mid + 1;
    } else {
      high = mid - 1;
    }
  }
  return high.clamp(0, lineStarts.length - 1);
}

int _leadingSpaces(String line) {
  var count = 0;
  while (count < line.length && line.codeUnitAt(count) == _cuSpace) {
    count++;
  }
  return count;
}

String _dedentBlock(String raw, int baseIndent) {
  if (baseIndent <= 0) return raw;
  final lines = raw.split('\n');
  if (lines.length <= 1) return raw;

  final buffer = StringBuffer(lines.first);
  for (var i = 1; i < lines.length; i++) {
    buffer.write('\n');
    final line = lines[i];
    var strip = 0;
    while (strip < baseIndent &&
        strip < line.length &&
        line.codeUnitAt(strip) == _cuSpace) {
      strip++;
    }
    buffer.write(line.substring(strip));
  }
  return buffer.toString();
}
