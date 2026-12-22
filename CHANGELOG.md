## 1.3.0

Everything written for 1.2 still compiles, and documents that were valid come out the same.

Added:

- `GraphQLOperation` for several root fields, a root alias, and directives on the operation.
- `toJson()` on `GraphQLOperation` and `GraphQLQueryBuilder`. `jsonEncode(operation)` is the body of the HTTP request. Dates, enum values, sets, and objects with a `toJson()` are converted, and an error names the place of a value that cannot be sent.
- `QueryParameter.literal` for values written into the document: text, numbers, enum values, lists, and input objects, with variables anywhere inside.
- `GraphQLEnum` for enum values that have another name than in Dart.
- `GraphQLDirective` on fields, fragment spreads, and inline fragments, with `GraphQLDirective.include` and `GraphQLDirective.skip`.
- `InlineFragment.untyped` for a group of fields under one directive.
- `FragmentSpread.of(definition)`, which brings its definition into the document. `definition.spread` does the same.
- `buildCompactDocument()` for a document without extra whitespace.

Changed:

- Builds now fail with an `ArgumentError` for documents that every server refuses: a fragment that contains itself, an argument given twice, two different fields under one response name, a default value that is not GraphQL or not of its type, a second root field or `__typename` in a subscription, an empty selection set, a fragment named `on`, and custom fragments with broken syntax or variables they do not list.
- Fragment definitions that the operation does not use are left out, together with their variables. Servers refuse a document with an unused fragment, so one shared list of definitions now works for every operation.
- The same definition can be listed twice. Two different ones with the same name still throw.

Fixed:

- Using the same variable twice with an equal list, set, or map as its value threw an `ArgumentError`.
- Using the same variable twice with the type `String!` in one place and `String` with `isRequired: true` in the other threw an `ArgumentError`.
- A comment in `defaultValue` swallowed the rest of the line.
- Deeply nested selections were copied again on every level. A document with 300 levels now builds in 1.6 ms instead of 52.6 ms.

## 1.2.1

- Restored the minimum Dart SDK to 3.5.1. The 3.8.0 floor in 1.2.0 came from dev-only tooling, not the library, which still runs on Dart 3.5.1. Generated GraphQL output and the public API are unchanged.
- Widened the `lints` and `test` dev dependency ranges so the package resolves on Dart 3.5.1 and on current SDKs.
- CI now checks the package on Dart 3.5.1 and the latest stable SDK.

## 1.2.0

- Raised the minimum Dart SDK to 3.8.0. Generated GraphQL output and the public API are unchanged.
- Updated the `test` dev dependency to 1.33 and adopted the current Dart formatter style.
- Tightened the library documentation and simplified `QueryParameter.hasDefinition`.
- Updated CI to `actions/checkout` 7 and `setup-dart` 1.8, with fatal analyzer infos, concurrency, and path filters.
- Grouped Dependabot updates into one monthly pull request per ecosystem.

## 1.1.0

- Added complete GraphQL operation document output with `buildDocument()`.
- Added `GraphQLOperationType` for query, mutation, and subscription documents.
- Added typed variable definitions through `QueryParameter.type` and `isRequired`.
- Added `QuerySelection` for aliases, field arguments, and nested selections.
- Added automatic variable collection across root arguments, nested selections, inline fragments, and named fragment definitions.
- Added `argumentName` so schema argument names can differ from local variable names.
- Added real named fragment support with `GraphQLFragmentDefinition` and `FragmentSpread`.
- Added `InlineFragment` for interface and union selections.
- Added scalar root field support for operation documents without nested selections.
- Added GraphQL variable type validation.
- Added duplicate variable detection to avoid silent variable-map overwrites.
- Expanded tests around nested variables, fragments, scalar roots, invalid types, and duplicate variables.
- Cleaned generated selection formatting.
- Added CI, contribution guidance, security guidance, and fuller tests.

## 1.0.0

- Initial version of the graphql_fragment_builder package
- Includes QueryFragment, QueryParameter, and GraphQLQueryBuilder classes
- Supports building GraphQL queries with fragments and parameters
