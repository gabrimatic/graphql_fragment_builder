import 'graphql_parser.dart';

final _name = RegExp(r'^[_A-Za-z][_0-9A-Za-z]*$');
final _simpleType = RegExp(r'^[_A-Za-z][_0-9A-Za-z]*!?$');

void validateGraphQLName(String value, String label) {
  if (!_name.hasMatch(value)) {
    throw ArgumentError.value(value, label, 'Must be a valid GraphQL name.');
  }
}

/// Fragments have GraphQL names, except `on`, which starts a type condition.
void validateFragmentName(String value, String label) {
  validateGraphQLName(value, label);

  if (value == 'on') {
    throw ArgumentError.value(value, label, 'A fragment cannot be named "on".');
  }
}

void validateGraphQLType(String value, String label) {
  if (_simpleType.hasMatch(value)) return;

  try {
    // Written out again, a type with whitespace or a comment differs.
    if (GraphQLParser(value).readType() == value) return;
  } on FormatException {
    // Reported below.
  }

  throw ArgumentError.value(
    value,
    label,
    'Must be a valid GraphQL type, such as String, ID!, or [String!]!.',
  );
}

/// Checks that [value] is GraphQL source that [type] accepts.
void validateDefaultValue(String value, String? type, String label) {
  final ValueNode node;
  try {
    node = GraphQLParser(value).readConstantValue();
  } on FormatException catch (error) {
    throw ArgumentError.value(
      value,
      label,
      'Must be one GraphQL value, such as 10, "text", or ACTIVE. '
      '${error.message}.',
    );
  }

  if (type != null && !_accepts(type, node)) {
    final isBareText = node.kind == ValueKind.enumValue &&
        const ['String', 'ID'].any(type.contains);
    throw ArgumentError.value(
      value,
      label,
      'Is not a value of the type $type.'
      '${isBareText ? ' Text needs quotes of its own: \'"$value"\'.' : ''}',
    );
  }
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
    'Int' => isInteger,
    'Float' => value.kind == ValueKind.number,
    'String' => value.kind == ValueKind.string,
    'Boolean' => value.kind == ValueKind.boolean,
    'ID' => isInteger || value.kind == ValueKind.string,
    _ => true,
  };
}

String indentBlock(String value, String indent) => value
    .split('\n')
    .map((line) => line.isEmpty ? line : '$indent$line')
    .join('\n');
