import 'graphql_operation.dart';
import 'graphql_operation_type.dart';
import 'operation_document.dart';
import 'query_fragment.dart';
import 'query_parameter.dart';

/// Builds GraphQL root selections and full operation documents.
///
/// It describes an operation with one root field. Use [GraphQLOperation] for
/// several root fields, a root alias, or directives on the operation.
class GraphQLQueryBuilder {
  /// The root field name of the GraphQL operation.
  final String name;

  /// Optional GraphQL operation name.
  final String? operationName;

  /// The GraphQL operation type.
  final GraphQLOperationType operationType;

  /// Arguments on the root field, as GraphQL variables or as literal values.
  final List<QueryParameter> parameters;

  /// Selections under the root field.
  final List<QueryFragment> fragments;

  /// Named fragment definitions for full operation documents.
  ///
  /// The document gets those the operation uses. A definition that comes with
  /// its spread, as in [FragmentSpread.of], does not have to be listed.
  final List<GraphQLFragmentDefinition> fragmentDefinitions;

  /// Creates a new [GraphQLQueryBuilder].
  const GraphQLQueryBuilder({
    required this.name,
    this.operationName,
    this.operationType = GraphQLOperationType.query,
    this.parameters = const [],
    this.fragments = const [],
    this.fragmentDefinitions = const [],
  });

  /// The values of the variables in the operation tree, as you gave them.
  ///
  /// A variable can be used in several places when its value and type are the
  /// same everywhere.
  Map<String, dynamic> get variables => _operation.variables;

  /// The same values as `jsonEncode` accepts them.
  ///
  /// See [GraphQLOperation.jsonVariables].
  Map<String, Object?> get jsonVariables => _operation.jsonVariables;

  /// Builds the root field selection.
  ///
  /// Use [buildDocument] when you need a complete `query`, `mutation`, or
  /// `subscription` operation.
  String buildQuery() => OperationDocument(
        type: operationType,
        name: operationName,
        directives: const [],
        selections: _operation.selections,
        fragmentDefinitions: fragmentDefinitions,
      ).buildSelections();

  /// Builds a complete GraphQL operation document.
  ///
  /// Every referenced [QueryParameter] needs a GraphQL type before it can be
  /// emitted as a variable definition. Throws a [StateError] when one has none,
  /// and an [ArgumentError] when a server would refuse the document for a
  /// reason that is visible without its schema.
  String buildDocument() => _operation.buildDocument();

  /// Builds the same document without the whitespace that GraphQL ignores.
  String buildCompactDocument() => _operation.buildCompactDocument();

  /// Returns the body of a GraphQL request over HTTP.
  ///
  /// Write `jsonEncode(query.toJson())`. See [GraphQLOperation.toJson].
  Map<String, Object?> toJson() => _operation.toJson();

  GraphQLOperation get _operation => GraphQLOperation(
        name: operationName,
        type: operationType,
        selections: [
          QuerySelection(
            name: name,
            parameters: parameters,
            fragments: fragments,
          ),
        ],
        fragmentDefinitions: fragmentDefinitions,
      );
}
