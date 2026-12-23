import 'dart:convert';

import 'package:graphql_fragment_builder/graphql_fragment_builder.dart';

const bookFields = GraphQLFragmentDefinition(
  name: 'BookFields',
  typeCondition: 'Book',
  fields: ['id', 'title', 'publicationYear', 'genre'],
);

void main() {
  // One root field, with values sent as variables.
  const booksByAuthor = GraphQLQueryBuilder(
    name: 'booksByAuthor',
    operationName: 'BooksByAuthor',
    parameters: [
      QueryParameter(
        'authorName',
        'Jane Austen',
        type: 'String',
        isRequired: true,
      ),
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

  print('Document:');
  print(booksByAuthor.buildDocument());
  print('\nVariables:');
  print('${booksByAuthor.variables}');

  // Several root fields, a literal filter and an optional part.
  final home = GraphQLOperation(
    name: 'Home',
    selections: [
      const QuerySelection(name: 'viewer', fields: ['name']),
      QuerySelection(
        name: 'books',
        alias: 'newBooks',
        parameters: [
          QueryParameter.literal('filter', {
            'genre': const GraphQLEnum('FICTION'),
            'publishedAfter': QueryParameter(
              'since',
              DateTime.utc(2026),
              type: 'DateTime',
            ),
          }),
        ],
        fragments: const [
          FragmentSpread.of(bookFields),
          QuerySelection(
            name: 'reviews',
            directives: [GraphQLDirective.include('withReviews', false)],
            fields: ['rating'],
          ),
        ],
      ),
    ],
  );

  print('\nRequest body:');
  print(const JsonEncoder.withIndent('  ').convert(home.toJson()));
  print('\nCompact document:');
  print(home.buildCompactDocument());
}
