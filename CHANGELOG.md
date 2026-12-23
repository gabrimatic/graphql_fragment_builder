## 1.4.0

Code for 1.3 keeps working, and valid documents come out the same, apart from the order named below. Only a class that implements `QueryParameter`, `GraphQLOperation`, or `GraphQLQueryBuilder` instead of extending it has to add the new member.

Added:

- `omitWhenNull` on `QueryParameter`. A null value then leaves the variable out of the request while the document stays the same, so the server uses the default value or treats the argument as not given.
- `jsonVariables` on `GraphQLOperation` and `GraphQLQueryBuilder`: the variables as `jsonEncode` accepts them, for clients that take document and variables separately.

Changed:

- Documents build about twice as fast as in 1.3 and faster than in 1.2. Only GraphQL source of your own is still read back, everything else is checked while it is written.
- Errors name the place, such as `booksByAuthor.reviews.rating`, or the line and column in a custom fragment.
- A variable inside an object's `toJson()` is defined at the place where it is first used. When the same variable also stands further down, the order of the variable definitions can change.
- The README and the docs now use `jsonEncode(query.toJson())`. `jsonEncode(query)` still works, but hides the reason when something is wrong.

Fixed:

- `variables` left out variables that a custom fragment lists for source this package cannot see, such as a fragment that your client adds. It no longer needs to build the document either.
- A variable inside the `toJson()` of an object in a literal was used without being defined.
- A subclass of `QuerySelection`, `FragmentSpread`, or `InlineFragment` did not bring the definitions of its `FragmentSpread.of`, and building took twice as long with every level of nested subclasses.
- A subclass of `GraphQLFragmentDefinition` that overrides `definition` can have directives with braces, a description, and variables in them.
- A subclass of `QueryParameter` that writes an enum value into its text could not be used twice with different values. A subclass that overrides `toMapEntry()` now decides about its value in `toJson()` too.
- Two arguments with the same text in different spellings, such as `"a"` and `"\u0061"`, counted as different.
- Using a variable twice with equal objects that have no `==`, or with the same default value in different spellings, threw an `ArgumentError`.
- An error inside your own `toJson()` could be reported as a missing `toJson()`.
- These were accepted and are refused now: an operation whose only custom fragment is empty, escapes that are not a character, and `Int` defaults outside 32 bits.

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
