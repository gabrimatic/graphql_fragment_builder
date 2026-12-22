import 'query_parameter.dart';

/// A directive on a field, a fragment, or an operation.
class GraphQLDirective {
  /// The directive name, without the leading `@`.
  final String name;

  final List<QueryParameter> _arguments;
  final String? _variable;
  final bool? _value;

  /// Creates a directive that your server or client supports.
  ///
  /// ```dart
  /// const GraphQLDirective(
  ///   'cached',
  ///   arguments: [QueryParameter.literal('ttl', 60)],
  /// )
  /// ```
  const GraphQLDirective(
    this.name, {
    List<QueryParameter> arguments = const [],
  })  : _arguments = arguments,
        _variable = null,
        _value = null;

  /// Fetches the selection only when [value] is true.
  ///
  /// [value] is sent as the `Boolean!` variable [variable], so the document
  /// stays the same for both cases. Use the same name for every selection that
  /// belongs together.
  const GraphQLDirective.include(String variable, bool value)
      : this._condition('include', variable, value);

  /// Leaves the selection out when [value] is true.
  ///
  /// [value] is sent as the `Boolean!` variable [variable].
  const GraphQLDirective.skip(String variable, bool value)
      : this._condition('skip', variable, value);

  const GraphQLDirective._condition(this.name, this._variable, this._value)
      : _arguments = const [];

  /// The directive arguments.
  List<QueryParameter> get arguments {
    final variable = _variable;
    if (variable == null) return _arguments;

    return [
      QueryParameter(
        variable,
        _value,
        argumentName: 'if',
        type: 'Boolean',
        isRequired: true,
      ),
    ];
  }
}
