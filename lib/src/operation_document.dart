import 'graphql_operation_type.dart';
import 'graphql_parser.dart';
import 'graphql_value.dart';
import 'graphql_writer.dart';
import 'query_fragment.dart';
import 'query_parameter.dart';
import 'selection_rules.dart';

/// One operation with everything it needs: its text, the fragment definitions
/// it reaches, and the variables it uses.
class OperationDocument {
  OperationDocument({
    required this.type,
    required this.name,
    required this.directives,
    required List<QueryFragment> selections,
    required List<GraphQLFragmentDefinition> fragmentDefinitions,
    String indent = '  ',
  }) {
    final name = this.name;
    if (name != null) validateGraphQLName(name, 'operation name');

    // The listed definitions first, because they keep their order.
    fragmentDefinitions.forEach(_define);
    for (final definition in fragmentDefinitions) {
      _defineSpreads(
          SelectionReferences()..addSelections(definition.fragments));
    }

    if (selections.isEmpty) {
      throw ArgumentError(
        'An operation must select at least one field.',
        'selections',
      );
    }

    final references = SelectionReferences()..addSelections(selections);
    _defineSpreads(references);

    final out = StringBuffer();
    writeSelections(out, indent, selections);
    body = out.toString();

    final (parser, rootSelections) = _parse(body, 'selections');
    _selections = rootSelections;
    _usedVariables.addAll(parser.variables);
    _readDirectives();
    _readFragments(parser.spreads);

    final variables = _VariableRegistry()
      ..addAll(references.parameters)
      ..addAll(directives.parameters);
    for (final name in _definitions.keys.where(_fragments.containsKey)) {
      for (final definition in _definitions[name]!) {
        variables.addAll(definition.referencedParameters);
      }
    }
    // Servers reject a document that defines a variable without using it.
    variables._parameters
        .removeWhere((name, _) => !_usedVariables.contains(name));
    parameters = variables._parameters.values.toList();
  }

  final GraphQLOperationType type;
  final String? name;

  /// The operation directives as source, and their arguments.
  final ({String source, List<QueryParameter> parameters}) directives;

  /// The text of the root selections.
  late final String body;

  /// The variables in use, each once.
  late final List<QueryParameter> parameters;

  late final List<Selection> _selections;

  /// Every known definition by name. Several with one name are all equal.
  final _definitions = <String, List<GraphQLFragmentDefinition>>{};

  /// The definitions the operation reaches, in the order they were reached.
  final _fragments = <String, FragmentNode>{};
  final _definitionSources = <String, String>{};
  final _missingFragments = <String>{};
  final _usedVariables = <String>{};

  /// Checks what a server would refuse in the selections and fragments.
  void checkSelections() => SelectionRules(_fragments).check(
        _selections,
        isSubscription: type == GraphQLOperationType.subscription,
      );

  /// Returns the complete document.
  String write() {
    if (_missingFragments.isNotEmpty) {
      throw ArgumentError.value(
        _missingFragments.join(', '),
        'fragmentDefinitions',
        'Every fragment spread in a document needs a matching definition.',
      );
    }

    final undefined = _usedVariables
        .difference({for (final parameter in parameters) parameter.name});
    if (undefined.isNotEmpty) {
      throw ArgumentError.value(
        undefined.join(', '),
        'parameters',
        'The document uses these variables, but no QueryParameter defines '
            'them. A custom fragment lists its own in referencedParameters.',
      );
    }

    for (final parameter in parameters) {
      parameter.validate(requireType: true);
    }

    checkSelections();

    final out = StringBuffer(type.keyword);
    if (name != null) out.write(' $name');
    if (parameters.isNotEmpty) {
      out.write('(${parameters.map((p) => p.definition).join(', ')})');
    }

    out
      ..write(directives.source)
      ..writeln(' {')
      ..write(body)
      ..write('}');

    for (final name in _definitions.keys) {
      final source = _definitionSources[name];
      if (source != null) out.write('\n\n$source');
    }

    return out.toString();
  }

  Map<String, dynamic> get variables =>
      Map.fromEntries(parameters.map((parameter) => parameter.toMapEntry()));

  /// Returns the variables as a copy that `jsonEncode` accepts.
  Map<String, Object?> get jsonVariables => {
        for (final parameter in parameters)
          parameter.name: _jsonVariable(parameter),
      };

  Object? _jsonVariable(QueryParameter parameter) {
    final path = 'variables.${parameter.name}';

    if (parameter.value == null && _isNonNull(parameter)) {
      throw ArgumentError.value(
        null,
        path,
        'A required variable needs a value.',
      );
    }

    return ValueEncoder().toJson(parameter.value, path);
  }

  /// Adds [definition] and returns whether it was unknown.
  bool _define(GraphQLFragmentDefinition definition) {
    validateFragmentName(definition.name, 'fragment definition name');

    final known = _definitions[definition.name] ??= [];
    if (known.any((other) => identical(other, definition))) return false;

    if (known.isNotEmpty && known.first.definition != definition.definition) {
      throw ArgumentError.value(
        definition.name,
        'fragmentDefinitions',
        'Two different fragments have this name.',
      );
    }

    known.add(definition);
    return true;
  }

  /// Adds the definitions that come with the spreads in [references].
  void _defineSpreads(SelectionReferences references) {
    for (final spread in references.spreads) {
      final definition = spread.definition;
      if (definition != null && _define(definition)) {
        _defineSpreads(
            SelectionReferences()..addSelections(definition.fragments));
      }
    }
  }

  void _readDirectives() {
    if (directives.source.isEmpty) return;

    final (parser, names) = readSource(
      directives.source,
      'directives',
      (parser) => (parser, parser.readDirectives()),
    );
    _usedVariables.addAll(parser.variables);

    for (final name in const ['include', 'skip']) {
      if (names.contains(name)) {
        throw ArgumentError.value(
          name,
          'directives',
          'Works on fields and fragments, not on an operation.',
        );
      }
    }
  }

  void _readFragments(Set<String> names) {
    final pending = names.toList();

    while (pending.isNotEmpty) {
      final name = pending.removeLast();
      if (_fragments.containsKey(name)) continue;

      final definition = _definitions[name]?.first;
      if (definition == null) {
        _missingFragments.add(name);
        continue;
      }

      final source = definition.definition;
      final start = source.indexOf('{') + 1;
      final (parser, selections) =
          _parse(source.substring(start, source.length - 1), 'fragment $name');

      _definitionSources[name] = source;
      _usedVariables.addAll(parser.variables);
      _fragments[name] = FragmentNode(
        definition.typeCondition,
        selections,
        parser.spreads,
      );
      pending.addAll(parser.spreads);
    }
  }

  (GraphQLParser, List<Selection>) _parse(String source, String label) =>
      readSource(
        source,
        label,
        (parser) => (parser, parser.readSelections()),
      );
}

bool _isNonNull(QueryParameter parameter) =>
    parameter.isRequired || (parameter.type?.trim().endsWith('!') ?? false);

class _VariableRegistry {
  final _parameters = <String, QueryParameter>{};

  void addAll(Iterable<QueryParameter> parameters) => parameters.forEach(_add);

  void _add(QueryParameter parameter) {
    if (parameter.isLiteral) return _addNested(parameter.value);

    parameter.validate();

    final current = _parameters[parameter.name];
    _parameters[parameter.name] =
        current == null ? parameter : _merge(current, parameter);
  }

  /// Finds the variables inside a literal value.
  void _addNested(Object? value) {
    switch (value) {
      case QueryParameter():
        _add(value);
      case Map():
        value.values.forEach(_addNested);
      case Iterable():
        value.forEach(_addNested);
    }
  }

  QueryParameter _merge(QueryParameter current, QueryParameter incoming) {
    if (!_sameValue(current.value, incoming.value)) {
      throw ArgumentError.value(
        incoming.name,
        'parameters',
        'Duplicate GraphQL variables must use the same value.',
      );
    }

    // `String!` and `String` with isRequired describe the same variable.
    final type = _mergeOptional(
      'type',
      _nullableType(current.type),
      _nullableType(incoming.type),
      incoming.name,
    );
    final defaultValue = _mergeOptional(
      'defaultValue',
      current.defaultValue,
      incoming.defaultValue,
      incoming.name,
    );

    return QueryParameter(
      current.name,
      current.value,
      argumentName: current.argumentName ?? incoming.argumentName,
      type: type,
      isRequired: _isNonNull(current) || _isNonNull(incoming),
      defaultValue: defaultValue,
    );
  }

  String? _nullableType(String? type) {
    final trimmed = type?.trim();
    return trimmed != null && trimmed.endsWith('!')
        ? trimmed.substring(0, trimmed.length - 1)
        : trimmed;
  }

  // Lists and maps have no value equality in Dart.
  bool _sameValue(Object? a, Object? b) {
    if (identical(a, b)) return true;
    if (a is Iterable && b is Iterable) {
      final (first, second) = (a.toList(), b.toList());
      return first.length == second.length &&
          first.indexed.every((item) => _sameValue(item.$2, second[item.$1]));
    }
    if (a is Map && b is Map) {
      return a.length == b.length &&
          a.keys
              .every((key) => b.containsKey(key) && _sameValue(a[key], b[key]));
    }
    return a == b;
  }

  String? _mergeOptional(
    String field,
    String? current,
    String? incoming,
    String name,
  ) {
    final currentValue = current?.trim();
    final incomingValue = incoming?.trim();

    if (currentValue == null || currentValue.isEmpty) {
      return incomingValue;
    }

    if (incomingValue == null || incomingValue.isEmpty) {
      return currentValue;
    }

    if (currentValue != incomingValue) {
      throw ArgumentError.value(
        name,
        'parameters',
        'Duplicate GraphQL variable "$name" has conflicting $field values.',
      );
    }

    return currentValue;
  }
}
