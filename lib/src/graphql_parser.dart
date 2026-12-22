/// A selection read from GraphQL source.
sealed class Selection {
  const Selection(this.directives);

  final Set<String> directives;
}

class FieldNode extends Selection {
  const FieldNode(
    this.responseName,
    this.name,
    this.arguments,
    super.directives,
    this.selections,
  );

  /// The key in the response: the alias, or the name without one.
  final String responseName;
  final String name;
  final Map<String, String> arguments;

  /// Null for a field without a selection set.
  final List<Selection>? selections;
}

class SpreadNode extends Selection {
  const SpreadNode(this.name, super.directives);

  final String name;
}

class InlineNode extends Selection {
  const InlineNode(this.typeCondition, super.directives, this.selections);

  final String? typeCondition;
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

final _numberOrString = RegExp(
  r'-?(?:0|[1-9][0-9]*)(?:\.[0-9]+)?(?:[eE][+-]?[0-9]+)?(?![_0-9A-Za-z.])'
  r'|"""(?:\\"""|[^"\\]|\\(?!""")|"(?!""))*"""'
  r'|""(?!")'
  r'|"(?:[^"\\\n\r]|\\(?:["\\/bfnrt]|u[0-9A-Fa-f]{4}|u\{[0-9A-Fa-f]+\}))+"',
);

final _lineEnd = RegExp(r'[\n\r]');

final _punctuators = r'!$&()[]{}:=@|'.codeUnits.toSet();

final _wordStart = RegExp(r'[-_0-9A-Za-z"]');

bool _startsName(int unit) =>
    unit >= 0x61 && unit <= 0x7A ||
    unit >= 0x41 && unit <= 0x5A ||
    unit == 0x5F;

bool _continuesName(int unit) =>
    _startsName(unit) || unit >= 0x30 && unit <= 0x39;

bool _isName(String token) =>
    token.isNotEmpty && _startsName(token.codeUnitAt(0));

/// Reads [source] with [read]. A syntax error becomes an [ArgumentError] that
/// has the [label] and shows the line.
T readSource<T>(
  String source,
  String label,
  T Function(GraphQLParser parser) read,
) {
  try {
    return read(GraphQLParser(source));
  } on FormatException catch (error) {
    final before = source.substring(0, error.offset);
    final line =
        source.substring(before.lastIndexOf('\n') + 1).split('\n').first;
    throw ArgumentError.value(line.trim(), label, '${error.message}.');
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
    final isWord = token.startsWith(_wordStart);
    if (afterWord && (isWord || token == '...')) out.write(' ');
    out.write(token);
    afterWord = isWord;
  }

  return out.toString();
}

/// Reads the parts of GraphQL that this package writes or takes as source.
///
/// Throws a [FormatException] at the first thing a server would not parse.
class GraphQLParser {
  GraphQLParser(this._source) {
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
          final match = _numberOrString.matchAsPrefix(_source, offset);
          if (match == null) {
            throw FormatException('This is not valid GraphQL', _source, offset);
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

  /// Reads directives up to the end of the source.
  Set<String> readDirectives() {
    final directives = _readDirectives();
    _expectEnd();
    return directives;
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

  bool get _isDone => _index == _tokens.length;

  String get _next => _isDone ? '' : _tokens[_index];

  /// Fails at the next token.
  Never _fail(String message) => _isDone
      ? _failAtLast('$message, but the text ends')
      : throw FormatException(message, _source, _offsets[_index]);

  /// Fails at the token that was read last.
  Never _failAtLast(String message) => throw FormatException(
        message,
        _source,
        _index == 0 ? 0 : _offsets[_index - 1],
      );

  bool _take(String token) {
    if (_next != token) return false;

    _index++;
    return true;
  }

  void _expect(String token) {
    if (!_take(token)) _fail('Expected "$token"');
  }

  void _expectEnd() {
    if (!_isDone) _fail('Unexpected "$_next"');
  }

  String _readName() {
    final token = _next;
    if (!_isName(token)) _fail('Expected a name');

    _index++;
    return token;
  }

  Selection _readSelection() {
    if (!_take('...')) {
      final name = _readName();
      final fieldName = _take(':') ? _readName() : name;

      return FieldNode(
        name,
        fieldName,
        _readArguments(),
        _readDirectives(),
        _next == '{' ? _readSelectionSet() : null,
      );
    }

    if (_isName(_next) && _next != 'on') {
      final name = _readName();
      spreads.add(name);
      return SpreadNode(name, _readDirectives());
    }

    return InlineNode(
      _take('on') ? _readName() : null,
      _readDirectives(),
      _readSelectionSet(),
    );
  }

  List<Selection> _readSelectionSet() {
    _expect('{');
    if (_next == '}') _fail('A selection set cannot be empty');

    return [for (; !_take('}');) _readSelection()];
  }

  Map<String, String> _readArguments() {
    final arguments = <String, String>{};
    if (!_take('(')) return arguments;

    do {
      final name = _readName();
      if (arguments.containsKey(name)) {
        _failAtLast('The argument "$name" is given twice');
      }

      _expect(':');
      arguments[name] = _readValue().source;
    } while (!_take(')'));

    return arguments;
  }

  Set<String> _readDirectives() {
    final directives = <String>{};

    while (_take('@')) {
      final name = _readName();
      final isNew = directives.add(name);
      final arguments = _readArguments();

      if (name == 'include' || name == 'skip') {
        if (!isNew) _failAtLast('@$name can be used only once in one place');
        if (arguments.length != 1 || !arguments.containsKey('if')) {
          _failAtLast('@$name takes exactly one argument, "if"');
        }
      }
    }

    return directives;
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
      if (isConstant) _fail('A default value cannot use a variable');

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
          _failAtLast('The input field "$name" is given twice');
        }

        _expect(':');
        fields[name] = _readValue(isConstant: isConstant).source;
      }

      // The order of input fields has no meaning.
      final names = fields.keys.toList()..sort();
      final source = names.map((name) => '$name: ${fields[name]}').join(', ');
      return ValueNode(ValueKind.object, '{$source}');
    }

    final token = _next;
    final kind = switch (token) {
      'true' || 'false' => ValueKind.boolean,
      'null' => ValueKind.nullValue,
      _ when _isName(token) => ValueKind.enumValue,
      _ when token.startsWith('"') => ValueKind.string,
      _ when token.startsWith(RegExp('[-0-9]')) => ValueKind.number,
      _ => _fail('Expected a value'),
    };
    _index++;
    return ValueNode(kind, token);
  }
}
