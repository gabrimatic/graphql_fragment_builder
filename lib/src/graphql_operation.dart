import 'graphql_directive.dart';
import 'graphql_operation_type.dart';
import 'graphql_parser.dart';
import 'operation_document.dart';
import 'query_fragment.dart';

/// A GraphQL operation with any number of root fields.
///
/// ```dart
/// final operation = GraphQLOperation(
///   name: 'Home',
///   selections: [
///     const QuerySelection(name: 'viewer', fields: ['name']),
///     QuerySelection(
///       name: 'books',
///       alias: 'newBooks',
///       parameters: [QueryParameter('count', 10, argumentName: 'first', type: 'Int')],
///       fields: const ['id', 'title'],
///     ),
///   ],
/// );
///
/// await http.post(
///   endpoint,
///   headers: {'Content-Type': 'application/json'},
///   body: jsonEncode(operation.toJson()),
/// );
/// ```
///
/// [GraphQLQueryBuilder] is the shorter form for a single root field.
class GraphQLOperation {
  /// The operation name. Servers use it in their logs and error reports.
  final String? name;

  /// The GraphQL operation type.
  final GraphQLOperationType type;

  /// The root fields. A subscription must have exactly one.
  final List<QueryFragment> selections;

  /// Definitions for the named fragments in [selections].
  ///
  /// The document gets those the operation uses. You can pass one shared list
  /// to every operation. A definition that comes with its spread, as in
  /// [FragmentSpread.of], does not have to be listed.
  final List<GraphQLFragmentDefinition> fragmentDefinitions;

  /// Directives on the operation itself.
  final List<GraphQLDirective> directives;

  /// Creates an operation.
  const GraphQLOperation({
    this.name,
    this.type = GraphQLOperationType.query,
    required this.selections,
    this.fragmentDefinitions = const [],
    this.directives = const [],
  });

  /// The values of the variables in this operation and in the fragments it
  /// reaches, as you gave them.
  ///
  /// Use it for clients that convert values themselves or upload files, and
  /// [jsonVariables] for all others.
  Map<String, dynamic> get variables => _document.variables;

  /// The same values as `jsonEncode` accepts them.
  ///
  /// Dates are ISO 8601 text in UTC, enum values are their names, and objects
  /// are what their `toJson()` returns. Throws an [ArgumentError] with the place
  /// of a value that cannot be sent, or when a required variable is null.
  Map<String, Object?> get jsonVariables => _document.jsonVariables;

  /// Builds the complete GraphQL document.
  ///
  /// Throws an [ArgumentError] when a server would refuse the document for a
  /// reason that is visible without its schema, and a [StateError] when a
  /// variable has no type.
  String buildDocument() => _document.build().text;

  /// Builds the same document without the whitespace that GraphQL ignores.
  String buildCompactDocument() => compactSource(buildDocument());

  /// Returns the body of a GraphQL request over HTTP: `query`, and `variables`
  /// and `operationName` where the operation has them.
  ///
  /// Write `jsonEncode(operation.toJson())`. The shorter `jsonEncode(operation)`
  /// gives the same text, but `jsonEncode` replaces every error with "Converting
  /// object to an encodable object failed".
  ///
  /// Throws what [buildDocument] and [jsonVariables] throw.
  Map<String, Object?> toJson() {
    final document = _document;
    final (:text, variables: declared) = document.build();
    final variables = document.toJson(declared);

    return {
      'query': text,
      if (variables.isNotEmpty) 'variables': variables,
      if (name != null) 'operationName': name,
    };
  }

  OperationDocument get _document => OperationDocument(
        type: type,
        name: name,
        directives: directives,
        selections: selections,
        fragmentDefinitions: fragmentDefinitions,
      );
}
