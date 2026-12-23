import 'graphql_parser.dart';

/// Throws the [message] of a problem that is not about one single value.
Never fail(String message) => throw ArgumentError(message);

void validateGraphQLName(String value, String label) {
  if (!isGraphQLName(value)) {
    throw ArgumentError.value(value, label, 'Must be a valid GraphQL name');
  }
}

/// Fragments have GraphQL names, except `on`, which starts a type condition.
void validateFragmentName(String value, String label) {
  validateGraphQLName(value, label);

  if (value == 'on') {
    fail('A fragment cannot be named "on", because GraphQL reserves the word.');
  }
}

void validateGraphQLType(String value, String label) {
  final end = value.length - (value.endsWith('!') ? 1 : 0);
  if (isGraphQLName(value.substring(0, end))) return;

  try {
    // Written out again, a type with whitespace or a comment differs.
    if (GraphQLParser(value).readType() == value) return;
  } on FormatException {
    // Reported below.
  }

  throw ArgumentError.value(
    value,
    label,
    'Must be a valid GraphQL type, such as String, ID!, or [String!]!',
  );
}

/// Returns [value], the default value of [variable], in one fixed spelling.
///
/// Throws an [ArgumentError] when it is not GraphQL or does not fit [type].
String readDefaultValue(String value, String variable, [String? type]) {
  final node = describeSyntaxError(
    'The default value of "$variable"',
    () => GraphQLParser(value).readConstantValue(),
  );

  if (type != null && !_accepts(type, node)) {
    final isBareText = node.kind == ValueKind.enumValue &&
        const ['String', 'ID'].any(type.contains);
    fail(
      'The default value of "$variable" does not fit the type $type: $value.'
      '${isBareText ? ' Text needs quotes of its own: \'"$value"\'.' : ''}',
    );
  }

  return node.source;
}

/// Whether [type] can take [value], as far as that is known without a schema.
bool _accepts(String type, ValueNode value) {
  if (type.endsWith('!')) {
    return value.kind != ValueKind.nullValue &&
        _accepts(type.substring(0, type.length - 1), value);
  }

  if (value.kind == ValueKind.nullValue) return true;

  if (type.startsWith('[')) {
    final itemType = type.substring(1, type.length - 1);
    return value.kind == ValueKind.list
        ? value.items.every((item) => _accepts(itemType, item))
        : _accepts(itemType, value);
  }

  final isInteger =
      value.kind == ValueKind.number && !value.source.contains(RegExp('[.eE]'));

  return switch (type) {
    'Int' => isInteger && _fitsInt(value.source),
    'Float' => value.kind == ValueKind.number,
    'String' => value.kind == ValueKind.string,
    'Boolean' => value.kind == ValueKind.boolean,
    'ID' => isInteger || value.kind == ValueKind.string,
    _ => true,
  };
}

/// GraphQL integers have 32 bits.
bool _fitsInt(String source) {
  final number = BigInt.parse(source);
  return number.bitLength < 32;
}

String indentBlock(String value, String indent) => value
    .split('\n')
    .map((line) => line.isEmpty ? line : '$indent$line')
    .join('\n');
