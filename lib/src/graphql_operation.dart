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
///   body: jsonEncode(operation),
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

  /// The values of the variables that the document uses, as you gave them.
  Map<String, dynamic> get variables => resolve().variables;

  /// Builds the complete GraphQL document.
  ///
  /// Throws an [ArgumentError] when a server would refuse the document for a
  /// reason that is visible without its schema, and a [StateError] when a
  /// variable has no type.
  String buildDocument() => resolve().write();

  /// Builds the same document without the whitespace that GraphQL ignores.
  String buildCompactDocument() => compactSource(buildDocument());

  /// Returns the body of a GraphQL request over HTTP: `query`, and `variables`
  /// and `operationName` where the operation has them.
  ///
  /// `jsonEncode` calls this for you. The variables are a copy in which dates
  /// are ISO 8601 text in UTC and enum values are their names. Throws an
  /// [ArgumentError] with the place of the value when a variable cannot be
  /// sent, or when a required variable is null.
  Map<String, Object?> toJson() {
    final document = resolve();
    final variables = document.jsonVariables;

    return {
      'query': document.write(),
      if (variables.isNotEmpty) 'variables': variables,
      if (name != null) 'operationName': name,
    };
  }
}

/// Reads an operation. Not exported, as the result is internal.
extension ResolveOperation on GraphQLOperation {
  OperationDocument resolve({String indent = '  '}) => OperationDocument(
        type: type,
        name: name,
        directives: (
          source: directivesSource(directives),
          parameters:
              (SelectionReferences()..addDirectives(directives)).parameters,
        ),
        selections: selections,
        fragmentDefinitions: fragmentDefinitions,
        indent: indent,
      );
}
