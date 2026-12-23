# GraphQL Fragment Builder

[![pub package](https://img.shields.io/pub/v/graphql_fragment_builder.svg)](https://pub.dev/packages/graphql_fragment_builder)
[![CI](https://github.com/gabrimatic/graphql_fragment_builder/actions/workflows/dart.yml/badge.svg)](https://github.com/gabrimatic/graphql_fragment_builder/actions/workflows/dart.yml)
[![License: MIT](https://img.shields.io/badge/license-MIT-blue.svg)](https://github.com/gabrimatic/graphql_fragment_builder/blob/master/LICENSE)

**Build GraphQL queries from Dart objects instead of strings, and find mistakes before you send them.**

You describe the query, and the package gives you the document, the variables, and the request body for any HTTP client. It has no dependencies and needs no schema and no code generation.

<p align="center">
  <img src="https://github.com/gabrimatic/graphql_fragment_builder/raw/master/assets/hero.png" width="860" alt="A query described in Dart, the GraphQL document and variables it produces, and an error that names two fields with the same alias">
</p>

[Quick start](#quick-start) · [Operations](#operations) · [Arguments](#arguments) · [Selection sets](#selection-sets) · [Directives](#directives) · [Validation](#validation)

## Quick start

Requirements: **Dart >= 3.5.1**.

```sh
dart pub add graphql_fragment_builder
```

Describe a query and send it:

```dart
import 'dart:convert';

import 'package:graphql_fragment_builder/graphql_fragment_builder.dart';
import 'package:http/http.dart' as http;

const bookFields = GraphQLFragmentDefinition(
  name: 'BookFields',
  typeCondition: 'Book',
  fields: ['id', 'title', 'publicationYear'],
);

const query = GraphQLQueryBuilder(
  name: 'booksByAuthor',
  operationName: 'BooksByAuthor',
  parameters: [
    QueryParameter('authorName', 'Jane Austen', type: 'String', isRequired: true),
    QueryParameter('bookLimit', 5, argumentName: 'limit', type: 'Int'),
  ],
  fragments: [
    FragmentSpread.of(bookFields),
    QuerySelection(
      name: 'reviews',
      parameters: [
        QueryParameter('reviewLimit', 3, argumentName: 'limit', type: 'Int'),
      ],
      fields: ['rating', 'body'],
    ),
  ],
);

final response = await http.post(
  Uri.parse('https://example.com/graphql'),
  headers: {'Content-Type': 'application/json'},
  body: jsonEncode(query.toJson()),
);
```

Write `query.toJson()`, not only `jsonEncode(query)`. Both give the same text, but `jsonEncode` replaces every error with "Converting object to an encodable object failed".

`query.buildDocument()` is this document:

```graphql
query BooksByAuthor($authorName: String!, $bookLimit: Int, $reviewLimit: Int) {
  booksByAuthor(authorName: $authorName, limit: $bookLimit) {
    ...BookFields
    reviews(limit: $reviewLimit) {
      rating
      body
    }
  }
}

fragment BookFields on Book {
  id
  title
  publicationYear
}
```

`query.variables` is this map:

```dart
{authorName: Jane Austen, bookLimit: 5, reviewLimit: 3}
```

## What it builds

`GraphQLQueryBuilder` describes an operation with one root field. `GraphQLOperation` describes one with as many as you need. Both have the same output:

| Member | Output | Use it when |
| --- | --- | --- |
| `toJson()` | The request body: document, variables, and operation name | You send the request with an HTTP client |
| `buildDocument()` | A full `query`, `mutation`, or `subscription` document | Your GraphQL client takes a document |
| `buildCompactDocument()` | The same document without extra whitespace | You send it in a URL or store it |
| `jsonVariables` | The variables, ready for `jsonEncode` | Your GraphQL client takes document and variables separately |
| `variables` | The variables as you gave them | Your GraphQL client converts values itself or uploads files |
| `buildQuery()` | One root field selection, on `GraphQLQueryBuilder` only | Your client writes the operation around it |

## Operations

Use `GraphQLOperation` for several root fields, a root alias, or a directive on the operation:

```dart
final home = GraphQLOperation(
  name: 'Home',
  selections: [
    const QuerySelection(name: 'viewer', fields: ['name']),
    QuerySelection(
      name: 'books',
      alias: 'newBooks',
      parameters: [QueryParameter('count', count, argumentName: 'first', type: 'Int')],
      fields: const ['id', 'title'],
    ),
  ],
);
```

Set the type for mutations and subscriptions: `type` on `GraphQLOperation`, `operationType` on `GraphQLQueryBuilder`.

```dart
final mutation = GraphQLQueryBuilder(
  name: 'updateBook',
  operationType: GraphQLOperationType.mutation,
  operationName: 'UpdateBook',
  parameters: [
    const QueryParameter('id', 'book-1', type: 'ID', isRequired: true),
    QueryParameter('title', newTitle, type: 'String', omitWhenNull: true),
  ],
  fragments: const [
    QuerySelection(name: 'book', fields: ['id', 'title']),
  ],
);
```

A subscription has exactly one root field. `include` and `skip` are refused on it, as the current specification says, although graphql-js 16 still accepts them there.

## Arguments

An argument is a variable or a literal.

**Variables** keep the document the same while the values change. `name` is the variable name and, by default, the argument name. Use `argumentName` when they differ:

```dart
QueryParameter('reviewLimit', 3, argumentName: 'limit', type: 'Int') // limit: $reviewLimit
```

A full document needs the `type` of every variable. You can use one variable in several places, as long as value and type are the same everywhere.

A null value is sent as null. With `omitWhenNull: true` it is not sent at all, and the document stays the same. The server then uses the default value, or treats the argument as not given. In most updates, null clears a field and no value leaves it alone.

**Literals** are written into the document. Text is escaped, a map is an input object, and a variable can stand anywhere inside:

```dart
QueryParameter.literal('where', {
  'status': const GraphQLEnum('ACTIVE'),
  'tags': ['new', 'dart'],
  'authorId': QueryParameter('authorId', authorId, type: 'ID'),
})
```

```graphql
where: {status: ACTIVE, tags: ["new", "dart"], authorId: $authorId}
```

Literals, `jsonVariables`, and `toJson()` accept null, `bool`, numbers, `String`, `DateTime` (sent as ISO 8601 in UTC), Dart enum values (sent by name), `GraphQLEnum`, lists, sets, maps, and objects with a `toJson()`.

`defaultValue` is GraphQL source, so text needs its own quotes: `defaultValue: '"dart"'`. A server uses it only when the variable is not sent, so combine it with `omitWhenNull`.

## Selection sets

Use `QuerySelection` when a field needs arguments, an alias, directives, or nested selections:

```dart
const QuerySelection(
  name: 'author',
  alias: 'primaryAuthor',
  fields: ['name'],
);
```

Use `InlineFragment` for interfaces and unions:

```dart
const InlineFragment(
  typeCondition: 'Book',
  fields: ['title'],
);
```

Use `GraphQLFragmentDefinition` for fields you select in several places. `FragmentSpread.of(bookFields)` spreads it and brings the definition into the document, also from inside other fragments.

You can still spread by name with `FragmentSpread('BookFields')` and list the definitions in `fragmentDefinitions`. The document gets only those it uses, so one shared list works for every operation.

## Directives

`include` and `skip` take a variable name and its value. The document stays the same for both values:

```dart
QuerySelection(
  name: 'reviews',
  directives: [GraphQLDirective.include('withReviews', showReviews)],
  fields: const ['rating'],
)
```

```graphql
reviews @include(if: $withReviews) {
  rating
}
```

Use `InlineFragment.untyped` to put several fields under one directive, and `GraphQLDirective('name', arguments: [...])` for the directives of your server or client. Fields, fragment spreads, inline fragments, and `GraphQLOperation` take directives.

## Your own fragments

Mix in `SimpleQueryFragment` when you only need a named object and scalar fields:

```dart
class BookDetailsFragment extends QueryFragment with SimpleQueryFragment {
  @override
  String get objectName => 'book';

  @override
  List<String> get fields => ['id', 'title', 'publishedAt'];
}
```

Or extend `QueryFragment` and return the GraphQL source yourself. List the variables it uses in `referencedParameters`.

## Validation

`buildDocument()`, `buildCompactDocument()`, and `toJson()` check the document before they return it. They refuse:

- Names, types, and default values that are not valid GraphQL, and default values that do not fit `Int`, `Float`, `String`, `Boolean`, or `ID`
- Selections without a field
- Fragments that are missing, contain themselves, or share a name with a different one
- Arguments given twice, and two different fields or different arguments under one response name
- Variables without a type, with two different values, or used in your own fragment without being listed
- Subscriptions with more than one root field
- Broken syntax in your own fragments

The errors say what is wrong and where:

```text
"booksByAuthor.name" stands for both "title" and "subtitle". Give one of them another alias.
The custom fragment at "booksByAuthor.reviews" is not valid GraphQL: expected a name, found "}" at line 2, column 5.
```

A variable without a type throws a `StateError`, everything else an `ArgumentError`. `jsonVariables` and `toJson()` also refuse values that JSON cannot carry and a required variable that is null.

The rest needs the schema and is for the server to say: whether a field, type, or argument exists, whether a value fits your own types, and conflicts that depend on the type of a field.

## Links

[Example](https://github.com/gabrimatic/graphql_fragment_builder/tree/master/example) · [API reference](https://pub.dev/documentation/graphql_fragment_builder/latest/) · [Changelog](https://pub.dev/packages/graphql_fragment_builder/changelog) · [Contributing](https://github.com/gabrimatic/graphql_fragment_builder/blob/master/CONTRIBUTING.md) · [Issues](https://github.com/gabrimatic/graphql_fragment_builder/issues)

Created by [Soroush Yousefpour](https://gabrimatic.info)
