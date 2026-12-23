import 'graphql_writer.dart';

/// A GraphQL enum value, such as `SCIENCE_FICTION`.
///
/// Use it when the GraphQL name differs from the name of your Dart enum value,
/// or when there is no Dart enum. A Dart enum value is sent under its own name,
/// or under what its `toJson()` returns.
class GraphQLEnum {
  /// The name of the value in the schema.
  final String name;

  /// Creates an enum value with the [name] it has in the schema.
  const GraphQLEnum(this.name);

  /// Returns the GraphQL source of this value.
  ///
  /// Throws an [ArgumentError] when [name] is not a valid enum value.
  String get source {
    validateGraphQLName(name, 'enum value');

    if (name == 'true' || name == 'false' || name == 'null') {
      fail(
          '"$name" cannot be an enum value, because GraphQL reserves the word.');
    }

    return name;
  }

  /// Returns [name], which is how JSON variables carry enum values.
  String toJson() => name;

  @override
  bool operator ==(Object other) => other is GraphQLEnum && other.name == name;

  @override
  int get hashCode => name.hashCode;

  @override
  String toString() => name;
}
