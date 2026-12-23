import 'dart:convert';

/// A selection, as the rules of the specification see it.
sealed class Selection {
  const Selection(this.condition);

  /// `include` or `skip` when the selection has one of these directives.
  final String? condition;
}

class FieldNode extends Selection {
  const FieldNode(
    this.responseName,
    this.name, {
    this.argumentsSource = '',
    this.selections,
    String? condition,
  }) : super(condition);

  /// The key in the response: the alias, or the name without one.
  final String responseName;
  final String name;

  /// The arguments with their parentheses, or nothing.
  final String argumentsSource;

  /// Null for a field without a selection set.
  final SelectionSetNode? selections;

  /// The arguments by name, each in one fixed spelling.
  Map<String, String> get arguments => argumentsSource.isEmpty
      ? const {}
      : GraphQLParser(argumentsSource)._readArguments('this field');
}

class SpreadNode extends Selection {
  const SpreadNode(this.name, super.condition);

  final String name;
}

class InlineNode extends Selection {
  const InlineNode(this.typeCondition, this.selections, super.condition);

  final String? typeCondition;
  final SelectionSetNode selections;
}

class SelectionSetNode {
  const SelectionSetNode(this.fields, this.selections);

  /// The names of fields without anything else to them.
  final List<String> fields;
  final List<Selection> selections;
}

enum ValueKind { number, string, boolean, nullValue, enumValue, list, object }

class ValueNode {
  const ValueNode(this.kind, this.source, [this.items = const []]);

  final ValueKind kind;

  /// The value in one fixed spelling, so that equal values compare equal.
  final String source;
  final List<ValueNode> items;
}

bool isGraphQLName(String value) {
  if (value.isEmpty || !_startsName(value.codeUnitAt(0))) return false;

  for (var i = 1; i < value.length; i++) {
    if (!_continuesName(value.codeUnitAt(i))) return false;
  }

  return true;
}

bool _startsName(int unit) =>
    unit >= 0x61 && unit <= 0x7A ||
    unit >= 0x41 && unit <= 0x5A ||
    unit == 0x5F;

bool _isDigit(int unit) => unit >= 0x30 && unit <= 0x39;

bool _continuesName(int unit) => _startsName(unit) || _isDigit(unit);

final _number = RegExp(
  r'-?(?:0|[1-9][0-9]*)(?:\.[0-9]+)?(?:[eE][+-]?[0-9]+)?(?![_0-9A-Za-z.])',
);

final _blockString = RegExp(r'"""(?:\\"""|[^"\\]|\\(?!""")|"(?!""))*"""');

final _escape = RegExp(
  r'\\(?:(["\\/bfnrt])|u([0-9A-Fa-f]{4})|u\{([0-9A-Fa-f]+)\})',
);

/// A surrogate without its partner. No encoding can carry it.
final _halfCharacter = RegExp(r'[\uD800-\uDFFF]', unicode: true);

final _lineEnd = RegExp(r'\r\n|[\n\r]');

final _punctuators = r'!$&()[]{}:=@|'.codeUnits.toSet();

/// What an error shows of source that is not a token.
final _unreadable = RegExp(r'[^\s,()\[\]{}:]+|.', dotAll: true);

/// Runs [read] and describes a syntax error with its place in the source.
T describeSyntaxError<T>(String subject, T Function() read) {
  try {
    return read();
  } on FormatException catch (error) {
    final before =
        (error.source as String).substring(0, error.offset).split(_lineEnd);
    throw ArgumentError(
      '$subject is not valid GraphQL: ${error.message} at line '
      '${before.length}, column ${before.last.length + 1}.',
    );
  }
}

/// Returns [source] without comments, and as it is when it has none.
String withoutComments(String source) =>
    GraphQLParser(source)._hasComments ? compactSource(source) : source;

/// Removes the whitespace, commas and comments that GraphQL ignores.
String compactSource(String source) {
  final out = StringBuffer();
  var afterWord = false;

  for (final token in GraphQLParser(source)._tokens) {
    final isWord =
        !_punctuators.contains(token.codeUnitAt(0)) && token != '...';
    if (afterWord && (isWord || token == '...')) out.write(' ');
    out.write(token);
    afterWord = isWord;
  }

  return out.toString();
}

/// Reads the parts of GraphQL that this package takes as source.
///
/// Throws a [FormatException] at the first thing a server would refuse.
class GraphQLParser {
  GraphQLParser(this._source) {
    final half = _source.indexOf(_halfCharacter);
    if (half >= 0) throw FormatException('half a character', _source, half);

    var offset = 0;

    while (offset < _source.length) {
      final unit = _source.codeUnitAt(offset);
      final int end;

      switch (unit) {
        case 0x20 || 0x09 || 0x0A || 0x0D || 0x2C || 0xFEFF:
          offset++;
          continue;
        case 0x23: // A comment runs to the end of the line.
          _hasComments = true;
          final next = _source.indexOf(_lineEnd, offset);
          offset = next < 0 ? _source.length : next;
          continue;
        case 0x22:
          end = _endOfString(offset);
        case _ when _startsName(unit):
          var next = offset + 1;
          while (next < _source.length &&
              _continuesName(_source.codeUnitAt(next))) {
            next++;
          }
          end = next;
        case _ when _punctuators.contains(unit):
          end = offset + 1;
        case _ when _source.startsWith('...', offset):
          end = offset + 3;
        case _:
          final match = _number.matchAsPrefix(_source, offset);
          if (match == null) {
            final text = _unreadable.matchAsPrefix(_source, offset)![0]!;
            throw FormatException('unexpected "$text"', _source, offset);
          }
          end = match.end;
      }

      _tokens.add(_source.substring(offset, end));
      _offsets.add(offset);
      offset = end;
    }
  }

  final String _source;
  final _tokens = <String>[];
  final _offsets = <int>[];
  bool _hasComments = false;
  int _index = 0;

  /// The variables used in the source that was read.
  final variables = <String>{};

  /// The fragments spread in the source that was read.
  final spreads = <String>{};

  /// Reads selections up to the end of the source.
  List<Selection> readSelections() => [for (; !_isDone;) _readSelection()];

  /// Reads one fragment definition, with the parts that only other tools write:
  /// a description and directives.
  ({String name, String typeCondition, SelectionSetNode selections})
      readDefinition() {
    if (_next.startsWith('"')) _index++;
    if (!_take('fragment')) _expected('"fragment"');

    final name = _readName();
    if (!_take('on')) _expected('"on"');

    final typeCondition = _readName();
    final condition = _readDirectives('fragment $name');
    if (condition != null) {
      _failAtLast('@$condition does not work on a fragment definition');
    }

    final selections = _readSelectionSet();
    _expectEnd();
    return (name: name, typeCondition: typeCondition, selections: selections);
  }

  /// Reads arguments in their parentheses and returns their names.
  Iterable<String> readArgumentNames(String owner) {
    final arguments = _readArguments('"$owner"');
    _expectEnd();
    return arguments.keys;
  }

  /// Reads one type, such as `[ID!]!`.
  String readType() {
    final type = _readType();
    _expectEnd();
    return type;
  }

  /// Reads one value without variables, as a default value has to be.
  ValueNode readConstantValue() {
    final value = _readValue(isConstant: true);
    _expectEnd();
    return value;
  }

  /// Returns the end of the string at [start] after checking its escapes.
  int _endOfString(int start) {
    if (_source.startsWith('"""', start)) {
      return _blockString.matchAsPrefix(_source, start)?.end ??
          (throw FormatException('text without an end', _source, start));
    }

    var offset = start + 1;
    while (offset < _source.length) {
      switch (_source.codeUnitAt(offset)) {
        case 0x22:
          return offset + 1;
        case 0x0A || 0x0D:
          throw FormatException('text without an end', _source, start);
        case 0x5C:
          offset = _endOfEscape(offset);
        default:
          offset++;
      }
    }

    throw FormatException('text without an end', _source, start);
  }

  int _endOfEscape(int offset) {
    final escape = _escape.matchAsPrefix(_source, offset);
    if (escape == null) {
      final end = (offset + 2).clamp(0, _source.length);
      final text = _source.substring(offset, end);
      throw FormatException('unknown escape $text', _source, offset);
    }

    final code = int.tryParse(escape[2] ?? escape[3] ?? '0', radix: 16);
    if (code != null && code < 0xD800 ||
        code != null && code > 0xDFFF && code <= 0x10FFFF) {
      return escape.end;
    }

    // Two escapes of four digits may stand for one character.
    if (escape[2] != null && code! < 0xDC00) {
      final low = _escape.matchAsPrefix(_source, escape.end)?[2];
      if (low != null && _isLowSurrogate(int.parse(low, radix: 16))) {
        return escape.end + 6;
      }
    }

    throw FormatException(
      'the escape ${escape[0]} is not a character',
      _source,
      offset,
    );
  }

  bool get _isDone => _index == _tokens.length;

  String get _next => _isDone ? '' : _tokens[_index];

  /// Fails at the next token.
  Never _expected(String what) => throw FormatException(
        'expected $what, found ${_isDone ? 'the end' : '"$_next"'}',
        _source,
        _isDone ? _source.length : _offsets[_index],
      );

  /// Fails at the token that was read last.
  Never _failAtLast(String message) =>
      throw FormatException(message, _source, _offsets[_index - 1]);

  bool _take(String token) {
    if (_next != token) return false;

    _index++;
    return true;
  }

  void _expect(String token) {
    if (!_take(token)) _expected('"$token"');
  }

  void _expectEnd() {
    if (!_isDone) _expected('the end');
  }

  bool get _isAtName => !_isDone && _startsName(_next.codeUnitAt(0));

  String _readName() {
    if (!_isAtName) _expected('a name');

    return _tokens[_index++];
  }

  Selection _readSelection() {
    if (!_take('...')) {
      final responseName = _readName();
      final name = _take(':') ? _readName() : responseName;

      final start = _isDone ? _source.length : _offsets[_index];
      final hasArguments = _next == '(';
      if (hasArguments) _readArguments('"$name"');
      final end = hasArguments ? _offsets[_index - 1] + 1 : start;

      return FieldNode(
        responseName,
        name,
        argumentsSource: _source.substring(start, end),
        condition: _readDirectives('"$name"'),
        selections: _next == '{' ? _readSelectionSet() : null,
      );
    }

    if (_isAtName && _next != 'on') {
      final name = _readName();
      spreads.add(name);
      return SpreadNode(name, _readDirectives('"...$name"'));
    }

    final type = _take('on') ? _readName() : null;
    final condition =
        _readDirectives(type == null ? '"..."' : '"... on $type"');
    return InlineNode(type, _readSelectionSet(), condition);
  }

  SelectionSetNode _readSelectionSet() {
    _expect('{');
    if (_next == '}') _expected('a field or a fragment');

    return SelectionSetNode(
      const [],
      [for (; !_take('}');) _readSelection()],
    );
  }

  Map<String, String> _readArguments(String place) {
    final arguments = <String, String>{};
    _expect('(');

    do {
      final name = _readName();
      if (arguments.containsKey(name)) {
        _failAtLast('$place gets the argument "$name" twice');
      }

      _expect(':');
      arguments[name] = _readValue().source;
    } while (!_take(')'));

    return arguments;
  }

  String? _readDirectives(String place) {
    String? condition;
    Set<String>? names;

    while (_take('@')) {
      final name = _readName();
      final isNew = (names ??= {}).add(name);
      final arguments = _next == '(' ? _readArguments('@$name') : const {};

      if (name == 'include' || name == 'skip') {
        if (!isNew) _failAtLast('$place has @$name twice');
        if (arguments.length != 1 || !arguments.containsKey('if')) {
          _failAtLast('@$name takes exactly one argument, "if"');
        }
        condition ??= name;
      }
    }

    return condition;
  }

  String _readType() {
    final String type;
    if (_take('[')) {
      type = '[${_readType()}]';
      _expect(']');
    } else {
      type = _readName();
    }

    return _take('!') ? '$type!' : type;
  }

  ValueNode _readValue({bool isConstant = false}) {
    if (_take(r'$')) {
      if (isConstant) _failAtLast('a default value cannot use a variable');

      final name = _readName();
      variables.add(name);
      return ValueNode(ValueKind.enumValue, '\$$name');
    }

    if (_take('[')) {
      final items = [
        for (; !_take(']');) _readValue(isConstant: isConstant),
      ];
      final source = items.map((item) => item.source).join(', ');
      return ValueNode(ValueKind.list, '[$source]', items);
    }

    if (_take('{')) {
      final fields = <String, String>{};

      while (!_take('}')) {
        final name = _readName();
        if (fields.containsKey(name)) {
          _failAtLast('the input field "$name" is given twice');
        }

        _expect(':');
        fields[name] = _readValue(isConstant: isConstant).source;
      }

      // The order of input fields has no meaning.
      final names = fields.keys.toList()..sort();
      final source = names.map((name) => '$name: ${fields[name]}').join(', ');
      return ValueNode(ValueKind.object, '{$source}');
    }

    if (_isAtName) {
      final name = _readName();
      return ValueNode(
        switch (name) {
          'true' || 'false' => ValueKind.boolean,
          'null' => ValueKind.nullValue,
          _ => ValueKind.enumValue,
        },
        name,
      );
    }

    final first = _isDone ? 0 : _next.codeUnitAt(0);
    if (first == 0x22) {
      return ValueNode(ValueKind.string, _plainString(_tokens[_index++]));
    }
    if (first == 0x2D || _isDigit(first)) {
      return ValueNode(ValueKind.number, _tokens[_index++]);
    }

    _expected('a value');
  }
}

bool _isLowSurrogate(int unit) => unit >= 0xDC00 && unit <= 0xDFFF;

/// Returns the string [token] in the spelling that all equal strings share.
///
/// Block strings keep their mark, because servers do not take a block string
/// and a quoted string for the same argument.
String _plainString(String token) {
  if (token.startsWith('"""')) {
    final text =
        token.substring(3, token.length - 3).replaceAll(r'\"""', '"""');
    return '"""${jsonEncode(_blockStringValue(text))}';
  }

  return jsonEncode(
    token.substring(1, token.length - 1).replaceAllMapped(_escape, (escape) {
      final code = escape[2] ?? escape[3];
      if (code != null) return String.fromCharCode(int.parse(code, radix: 16));

      return switch (escape[1]!) {
        'b' => '\b',
        'f' => '\f',
        'n' => '\n',
        'r' => '\r',
        't' => '\t',
        final character => character,
      };
    }),
  );
}

/// The `BlockStringValue` of the specification: without the indentation that
/// all lines share, and without empty lines at the start and the end.
String _blockStringValue(String text) {
  final lines = text.split(_lineEnd);
  bool isBlank(String line) => line.trimLeftBlank().isEmpty;

  int? indent;
  for (final line in lines.skip(1)) {
    if (isBlank(line)) continue;

    final width = line.length - line.trimLeftBlank().length;
    if (indent == null || width < indent) indent = width;
  }

  final value = [
    lines.first,
    for (final line in lines.skip(1))
      line.length < (indent ?? 0) ? '' : line.substring(indent ?? 0),
  ];
  while (value.isNotEmpty && isBlank(value.first)) {
    value.removeAt(0);
  }
  while (value.isNotEmpty && isBlank(value.last)) {
    value.removeLast();
  }

  return value.join('\n');
}

extension on String {
  /// GraphQL counts only spaces and tabs as indentation.
  String trimLeftBlank() => replaceFirst(RegExp(r'^[ \t]+'), '');
}
