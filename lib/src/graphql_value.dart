import 'graphql_enum.dart';
import 'graphql_writer.dart';
import 'query_parameter.dart';

/// Turns Dart values into GraphQL source or into JSON.
///
/// Every error names the place of the value, such as `filter.range.from`.
class ValueEncoder {
  final _open = Set<Object>.identity();

  /// Returns [value] as GraphQL source.
  String toSource(Object? value, String path) {
    final simple = _simplify(value, path);

    return switch (simple) {
      String() => _quote(simple, path),
      GraphQLEnum() => simple.source,
      QueryParameter() => _variable(simple),
      List() => _inside(value!, path, () {
          final items = [
            for (final (index, item) in simple.indexed)
              toSource(item, '$path[$index]'),
          ];
          return '[${items.join(', ')}]';
        }),
      Map() => _inside(value!, path, () {
          final fields = <String>[];
          simple.forEach((key, item) {
            final name = _key(key, path);
            validateGraphQLName(name, '$path field');
            fields.add('$name: ${toSource(item, '$path.$name')}');
          });
          return '{${fields.join(', ')}}';
        }),
      _ => '$simple',
    };
  }

  /// Returns the variables inside the literal [value], in reading order.
  Iterable<QueryParameter> variablesIn(Object? value, String path) sync* {
    final simple = _simplify(value, path);

    switch (simple) {
      case QueryParameter(isLiteral: true):
        yield* variablesIn(simple.value, simple.name);
      case QueryParameter():
        yield simple;
      case List():
        yield* _inside(value!, path, () {
          return [
            for (final (index, item) in simple.indexed)
              ...variablesIn(item, '$path[$index]'),
          ];
        });
      case Map():
        yield* _inside(value!, path, () {
          return [
            for (final MapEntry(:key, value: item) in simple.entries)
              ...variablesIn(item, '$path.$key'),
          ];
        });
    }
  }

  /// Returns a copy of [value] that `jsonEncode` accepts.
  Object? toJson(Object? value, String path) {
    final simple = _simplify(value, path);

    return switch (simple) {
      GraphQLEnum() => simple.toJson(),
      QueryParameter() => fail(
          'The value of a variable cannot contain the variable '
          '"${simple.name}", but $path does. Use QueryParameter.literal for '
          'the outer value.',
        ),
      List() => _inside(value!, path, () {
          return [
            for (final (index, item) in simple.indexed)
              toJson(item, '$path[$index]'),
          ];
        }),
      Map() => _inside(value!, path, () {
          return {
            for (final MapEntry(:key, value: item) in simple.entries)
              _key(key, path): toJson(item, '$path.$key'),
          };
        }),
      _ => simple,
    };
  }

  /// Returns null, a bool, a finite number, a String, a List, a Map, a
  /// [GraphQLEnum] or a [QueryParameter].
  Object? _simplify(Object? value, String path) {
    switch (value) {
      case double() when !value.isFinite:
        throw ArgumentError.value(value, path, 'GraphQL has no such number');
      case null || bool() || num() || String() || List() || Map():
      case GraphQLEnum() || QueryParameter():
        return value;
      case DateTime():
        // Local times have no offset in their text, so a server could not tell
        // which moment is meant.
        return value.toUtc().toIso8601String();
      case Iterable():
        return value.toList();
    }

    final dynamic encode;
    try {
      // ignore: avoid_dynamic_calls
      encode = (value as dynamic).toJson;
    } on NoSuchMethodError {
      if (value is Enum) return GraphQLEnum(value.name);

      throw ArgumentError.value(
        value,
        path,
        'Must be a String, a number, a bool, a DateTime, an enum value, a List '
        'or a Map, or have a toJson() method',
      );
    }

    final json = _callToJson(encode, value, path);
    if (value is Enum && json is String) return GraphQLEnum(json);
    return _inside(value, path, () => _simplify(json, path));
  }

  Object? _callToJson(dynamic encode, Object value, String path) {
    // An error that comes out of the method is a bug the caller has to see.
    if (encode is Object? Function()) return encode();

    // A generic method also works without arguments. Its type says so only for
    // one bound at a time, so it is tried.
    try {
      // ignore: avoid_dynamic_calls
      return encode() as Object?;
    } on NoSuchMethodError {
      throw ArgumentError.value(
        value,
        path,
        'Must have a toJson() method that works without arguments',
      );
    }
  }

  T _inside<T>(Object value, String path, T Function() read) {
    if (!_open.add(value)) {
      fail('$path contains itself.');
    }

    try {
      return read();
    } finally {
      _open.remove(value);
    }
  }

  String _key(Object? key, String path) => key is String
      ? key
      : throw ArgumentError.value(key, path, 'Every map key must be a String');

  String _variable(QueryParameter parameter) {
    if (parameter.isLiteral) return toSource(parameter.value, parameter.name);

    parameter.validate();
    return '\$${parameter.name}';
  }

  String _quote(String value, String path) {
    final out = StringBuffer('"');

    for (final rune in value.runes) {
      switch (rune) {
        case 0x22:
          out.write(r'\"');
        case 0x5C:
          out.write(r'\\');
        case 0x0A:
          out.write(r'\n');
        case 0x0D:
          out.write(r'\r');
        case 0x09:
          out.write(r'\t');
        case < 0x20 || >= 0x7F && <= 0x9F:
          out.write('\\u${rune.toRadixString(16).padLeft(4, '0')}');
        case >= 0xD800 && <= 0xDFFF:
          throw ArgumentError.value(
            value,
            path,
            'Contains half a character, which no server can read',
          );
        default:
          out.writeCharCode(rune);
      }
    }

    out.write('"');
    return out.toString();
  }
}
