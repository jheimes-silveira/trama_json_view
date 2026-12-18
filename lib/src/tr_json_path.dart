/// Caminho imutável de um nó dentro de um documento JSON.
///
/// Os segmentos são [String] (chaves de objeto) ou [int] (índices de lista).
/// A forma canônica textual usa `$` como raiz:
///
/// ```dart
/// TrJsonPath.parse('\$.user.tags[0]');
/// TrJsonPath.root.child('user').child('tags').child(0);
/// ```
final class TrJsonPath {
  const TrJsonPath(this.segments);

  /// Interpreta textos como `$.a.b[0]`, `a.b[0]` ou `$a[0].b`.
  factory TrJsonPath.parse(String text) {
    final segments = <Object>[];
    var i = text.startsWith('\$') ? 1 : 0;
    final buffer = StringBuffer();

    void flush() {
      if (buffer.isNotEmpty) {
        segments.add(buffer.toString());
        buffer.clear();
      }
    }

    while (i < text.length) {
      final ch = text[i];
      if (ch == '.') {
        flush();
        i++;
      } else if (ch == '[') {
        flush();
        final close = text.indexOf(']', i);
        if (close < 0) break;
        final inside = text.substring(i + 1, close).trim();
        final index = int.tryParse(inside);
        if (index != null) {
          segments.add(index);
        } else if (inside.isNotEmpty) {
          segments.add(inside.replaceAll('\'', '').replaceAll('"', ''));
        }
        i = close + 1;
      } else {
        buffer.write(ch);
        i++;
      }
    }
    flush();
    return TrJsonPath(List<Object>.unmodifiable(segments));
  }

  /// Caminho da raiz do documento (`$`).
  static const TrJsonPath root = TrJsonPath(<Object>[]);

  /// Segmentos do caminho (chaves ou índices), da raiz até o nó.
  final List<Object> segments;

  int get depth => segments.length;

  bool get isRoot => segments.isEmpty;

  Object? get lastSegment => segments.isEmpty ? null : segments.last;

  TrJsonPath get parent => segments.isEmpty
      ? this
      : TrJsonPath(
          List<Object>.unmodifiable(segments.sublist(0, segments.length - 1)),
        );

  TrJsonPath child(Object segment) =>
      TrJsonPath(List<Object>.unmodifiable(<Object>[...segments, segment]));

  /// Resolve este caminho dentro de [value]; `null` se não existir.
  Object? resolve(Object? value) {
    Object? current = value;
    for (final segment in segments) {
      if (segment is String) {
        if (current is Map && current.containsKey(segment)) {
          current = current[segment];
        } else {
          return null;
        }
      } else if (segment is int) {
        if (current is List && segment >= 0 && segment < current.length) {
          current = current[segment];
        } else {
          return null;
        }
      } else {
        return null;
      }
    }
    return current;
  }

  bool isPrefixOf(TrJsonPath other) {
    if (depth > other.depth) return false;
    for (var i = 0; i < depth; i++) {
      if (segments[i] != other.segments[i]) return false;
    }
    return true;
  }

  /// Renderiza como `$.chave[0].outra`.
  String toJsonPath() {
    final buffer = StringBuffer('\$');
    for (final segment in segments) {
      if (segment is int) {
        buffer.write('[$segment]');
      } else {
        buffer.write('.$segment');
      }
    }
    return buffer.toString();
  }

  @override
  String toString() => toJsonPath();

  @override
  bool operator ==(Object other) =>
      identical(this, other) ||
      (other is TrJsonPath && _listEquals(other.segments, segments));

  @override
  int get hashCode => Object.hashAll(segments);

  static bool _listEquals(List<Object> a, List<Object> b) {
    if (a.length != b.length) return false;
    for (var i = 0; i < a.length; i++) {
      if (a[i] != b[i]) return false;
    }
    return true;
  }
}

/// Utilitário interno de igualdade de listas usado por [TrJsonPath].
bool trJsonListEquals<T>(List<T> a, List<T> b) {
  if (identical(a, b)) return true;
  if (a.length != b.length) return false;
  for (var i = 0; i < a.length; i++) {
    if (a[i] != b[i]) return false;
  }
  return true;
}

/// Atalhos de coleção usados pelos helpers de edição JSON.
final class TrJsonCollections {
  const TrJsonCollections._();

  /// Cópia profunda mutável de um valor JSON-like.
  static Object? deepClone(Object? value) {
    if (value is Map) {
      // Map literal preserva ordem de inserção (LinkedHashMap).
      final copy = <String, Object?>{};
      value.forEach((key, entryValue) {
        copy['$key'] = deepClone(entryValue);
      });
      return copy;
    }
    if (value is List) {
      return value.map(deepClone).toList();
    }
    return value;
  }
}
