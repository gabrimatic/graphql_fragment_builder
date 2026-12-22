import 'graphql_parser.dart';
import 'graphql_value.dart';
import 'graphql_writer.dart';

/// One argument of a field or directive.
///
/// The default constructor sends the value as a GraphQL variable. Use
/// [QueryParameter.literal] to write the value into the document.
class QueryParameter<T> {
  /// The name of the parameter as it appears in the GraphQL query.
  ///
  /// By default this is used as both the GraphQL argument name and variable
  /// name. Set [argumentName] when the schema argument and variable should have
  /// different names.
  final String name;

  /// The value of the parameter.
  final T value;

  /// Optional GraphQL argument name.
  final String? argumentName;

  /// The GraphQL variable type, for example `String`, `Int`, or `ID`.
  ///
  /// A full document needs it for the variable definition.
  final String? type;

  /// Whether the GraphQL variable definition should be non-null.
  final bool isRequired;

  /// Optional raw GraphQL default value for the variable definition.
  ///
  /// This is GraphQL source: `defaultValue: '10'` produces `$limit: Int = 10`,
  /// and text needs its own quotes, as in `defaultValue: '"dart"'`.
  ///
  /// The server uses it only when the variable is not sent. [value] is always
  /// sent, also when it is null, so the default is for people who store the
  /// document and send their own variables.
  final String? defaultValue;

  /// Whether [value] is written into the document instead of sent as a
  /// variable.
  final bool isLiteral;

  /// Creates a new [QueryParameter] with the given [name] and [value].
  const QueryParameter(
    this.name,
    this.value, {
    this.argumentName,
    this.type,
    this.isRequired = false,
    this.defaultValue,
  }) : isLiteral = false;

  /// Creates an argument whose [value] is written into the document.
  ///
  /// ```dart
  /// const QueryParameter.literal('orderBy', GraphQLEnum('TITLE_ASC'))
  /// ```
  ///
  /// The value can be null, a bool, a number, a String, a DateTime, a Dart
  /// enum value, a [GraphQLEnum], a List, a Map for an input object, or an
  /// object with a `toJson()` method. Text is escaped.
  ///
  /// A variable can stand anywhere inside it:
  ///
  /// ```dart
  /// QueryParameter.literal('where', {
  ///   'status': const GraphQLEnum('ACTIVE'),
  ///   'authorId': QueryParameter('authorId', id, type: 'ID'),
  /// })
  /// ```
  const QueryParameter.literal(this.name, this.value)
      : argumentName = null,
        type = null,
        isRequired = false,
        defaultValue = null,
        isLiteral = true;

  /// Creates a map entry representation of this parameter.
  MapEntry<String, T> toMapEntry() => MapEntry(name, value);

  /// Returns the GraphQL argument form for this parameter.
  String get argument => isLiteral
      ? '$name: ${ValueEncoder().toSource(value, name)}'
      : '${argumentName ?? name}: \$$name';

  /// Whether this parameter can be emitted as a GraphQL variable definition.
  bool get hasDefinition => !isLiteral && _definitionType != null;

  /// Returns the GraphQL variable definition for this parameter.
  ///
  /// Throws a [StateError] when [type] is not set. This keeps the original
  /// lightweight query-building API usable while making full GraphQL operation
  /// documents explicit about variable types.
  String get definition {
    if (isLiteral) {
      throw StateError('"$name" is a literal argument and has no variable.');
    }

    final variableType = _definitionType;
    if (variableType == null) _throwMissingType();

    final defaultValue = this.defaultValue;
    if (defaultValue == null) {
      return '\$$name: $variableType';
    }

    // A comment would swallow whatever follows it on the line.
    return '\$$name: $variableType = ${withoutComments(defaultValue)}';
  }

  /// Validates this parameter's GraphQL-facing fields.
  void validate({bool requireType = false}) {
    validateGraphQLName(name, isLiteral ? 'argument name' : 'parameter name');
    if (isLiteral) return;

    final argumentName = this.argumentName;
    if (argumentName != null) {
      validateGraphQLName(argumentName, 'argument name');
    }

    final type = this.type;
    if (type == null || type.trim().isEmpty) {
      if (requireType) _throwMissingType();
      if (type != null) {
        throw ArgumentError.value(
          type,
          'type',
          'GraphQL variable type cannot be empty.',
        );
      }
    }

    final variableType = _definitionType;
    if (variableType != null) validateGraphQLType(variableType, 'type');
    final defaultValue = this.defaultValue;
    if (defaultValue != null) {
      if (defaultValue.trim().isEmpty) {
        throw ArgumentError.value(
          defaultValue,
          'defaultValue',
          'GraphQL variable default value cannot be empty.',
        );
      }

      validateDefaultValue(defaultValue, variableType, 'defaultValue of $name');
    }
  }

  Never _throwMissingType() => throw StateError(
        'Parameter "$name" needs a GraphQL type before it can be used in '
        'an operation document.',
      );

  String? get _definitionType {
    final variableType = type?.trim();
    if (variableType == null || variableType.isEmpty) {
      return null;
    }

    if (variableType.endsWith('!') || !isRequired) {
      return variableType;
    }

    return '$variableType!';
  }
}
