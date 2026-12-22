/// Supported GraphQL operation types.
enum GraphQLOperationType {
  /// A GraphQL query operation.
  query,

  /// A GraphQL mutation operation.
  mutation,

  /// A GraphQL subscription operation.
  subscription;

  /// The GraphQL keyword for this operation type.
  String get keyword => name;
}
