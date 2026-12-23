import 'graphql_directive.dart';
import 'graphql_operation_type.dart';
import 'graphql_value.dart';
import 'graphql_writer.dart';
import 'query_fragment.dart';
import 'query_parameter.dart';
import 'selection_rules.dart';

/// One operation with everything it refers to: the fragment definitions it
/// reaches and the variables of both.
///
/// Creating it follows the references. Only [build] and [buildSelections] write
/// and check the text.
class OperationDocument {
  OperationDocument({
    required this.type,
    required this.name,
    required this.directives,
    required this.selections,
    required List<GraphQLFragmentDefinition> fragmentDefinitions,
  }) {
    final name = this.name;
    if (name != null) validateGraphQLName(name, 'operation name');
    if (selections.isEmpty) {
      fail('An operation must select at least one field.');
    }

    // The listed definitions first, because they keep their order.
    fragmentDefinitions.forEach(_define);
    for (final definition in fragmentDefinitions) {
      _defineAll(_references(definition).definitions);
    }

    final root = SelectionReferences()..addSelections(selections);
    _defineAll(root.definitions);
    _reach(root);

    _variables.addAll(root);
    _variables.addAll(SelectionReferences()..addDirectives(directives));
    for (final MapEntry(key: name, value: definitions)
        in _definitions.entries) {
      if (!_spreads.containsKey(name)) continue;

      for (final definition in definitions) {
        _variables.addAll(_references(definition));
      }
    }
  }

  final GraphQLOperationType type;
  final String? name;
  final List<GraphQLDirective> directives;
  final List<QueryFragment> selections;

  /// Every known definition by name. Several with one name are all equal.
  final _definitions = <String, List<GraphQLFragmentDefinition>>{};

  /// What each definition refers to.
  final _definitionReferences =
      Map<GraphQLFragmentDefinition, SelectionReferences>.identity();

  /// The custom fragments in reach, read once each.
  final _custom = Map<QueryFragment, CustomFragment>.identity();

  /// The definitions the operation reaches, with the fragments they spread.
  final _spreads = <String, Set<String>>{};
  final _missing = <String>{};
  final _variables = _VariableRegistry();

  /// Writes the root selections alone.
  String buildSelections() {
    final writer = SelectionWriter(_custom);
    final nodes = _writeRoot(writer, '');
    _check(nodes, {
      for (final name in _spreads.keys)
        name: _writeDefinition(SelectionWriter(_custom), name),
    });

    final text = writer.out.toString();
    return text.substring(0, text.length - 1);
  }

  /// Writes the complete document.
  String build() {
    if (_missing.isNotEmpty) {
      final names = _missing.map((name) => '"$name"').join(', ');
      fail(
        'The document spreads $names without a definition. Add it to '
        'fragmentDefinitions, or spread it with FragmentSpread.of.',
      );
    }

    final writer = SelectionWriter(_custom);
    final out = writer.out..write(type.keyword);
    if (name != null) {
      out
        ..write(' ')
        ..write(name);
    }

    var separator = '(';
    for (final parameter in _declaredParameters) {
      parameter.validate(requireType: true);
      out
        ..write(separator)
        ..write(parameter.definition);
      separator = ', ';
    }
    if (separator != '(') out.write(')');

    final condition = writer.writeDirectives(directives, 'the operation');
    if (condition != null) {
      fail('@$condition works on fields and fragments, not on an operation.');
    }

    out.write(' {\n');
    final root = _writeRoot(writer, '  ');
    out.write('}');

    final fragments = <String, FragmentNode>{};
    for (final name in _definitions.keys) {
      if (!_spreads.containsKey(name)) continue;

      out.write('\n\n');
      fragments[name] = _writeDefinition(writer, name);
    }

    _check(root, fragments);
    return out.toString();
  }

  /// The values of all variables in reach, as they were given.
  Map<String, dynamic> get variables => Map.fromEntries(
        _variables.all.where(_isSent).map((variable) => variable.toMapEntry()),
      );

  /// The values of all variables in reach, as `jsonEncode` accepts them.
  Map<String, Object?> get jsonVariables => _toJson(_variables.all);

  /// The values of the variables that the document declares.
  Map<String, Object?> get declaredJsonVariables =>
      _toJson(_declaredParameters);

  Map<String, Object?> _toJson(Iterable<QueryParameter> parameters) => {
        for (final parameter in parameters)
          if (_isSent(parameter)) parameter.name: _jsonValue(parameter),
      };

  Object? _jsonValue(QueryParameter parameter) {
    final json =
        ValueEncoder().toJson(parameter.value, 'variables.${parameter.name}');
    if (json == null && _isNonNull(parameter)) _failRequired(parameter);

    return json;
  }

  /// Whether the request has a value for [parameter].
  bool _isSent(QueryParameter parameter) {
    if (!parameter.omitWhenNull || parameter.value != null) return true;
    if (_isNonNull(parameter) && parameter.defaultValue == null) {
      _failRequired(parameter);
    }

    return false;
  }

  Never _failRequired(QueryParameter parameter) => fail(
        'The variable "${parameter.name}" is required, but its value is null.',
      );

  /// The variables that the text uses. Servers refuse a document that declares
  /// others, and a custom fragment may list more than it uses.
  Iterable<QueryParameter> get _declaredParameters {
    if (_custom.isEmpty) return _variables.all;

    final used = {..._variables.builtInNames};
    for (final custom in _custom.values) {
      for (final name in custom.variables) {
        if (!_variables.contains(name)) {
          fail(
            'A custom fragment uses the variable "$name" without listing it in '
            'its referencedParameters.',
          );
        }
        used.add(name);
      }
    }

    return _variables.all.where((variable) => used.contains(variable.name));
  }

  List<Selection> _writeRoot(SelectionWriter writer, String indent) {
    final nodes = writer.write(indent, selections);
    if (nodes.isEmpty) fail('An operation must select at least one field.');

    return nodes;
  }

  FragmentNode _writeDefinition(SelectionWriter writer, String name) {
    final definition = _definitions[name]!.first;
    return FragmentNode(
      definition.typeCondition,
      writer.writeDefinition(definition),
      _spreads[name]!,
    );
  }

  void _check(List<Selection> root, Map<String, FragmentNode> fragments) =>
      SelectionRules(fragments).check(
        SelectionSetNode(const [], root),
        isSubscription: type == GraphQLOperationType.subscription,
      );

  SelectionReferences _references(GraphQLFragmentDefinition definition) =>
      _definitionReferences[definition] ??=
          SelectionReferences('fragment ${definition.name}')
            ..addSelections(definition.fragments);

  /// Adds [definition] and returns whether it was unknown.
  bool _define(GraphQLFragmentDefinition definition) {
    validateFragmentName(definition.name, 'fragment definition name');

    final known = _definitions[definition.name] ??= [];
    if (known.any((other) => identical(other, definition))) return false;

    if (known.isNotEmpty && known.first.definition != definition.definition) {
      fail('Two different fragments have the name "${definition.name}".');
    }

    known.add(definition);
    return true;
  }

  void _defineAll(List<GraphQLFragmentDefinition> definitions) {
    for (final definition in definitions) {
      if (_define(definition)) _defineAll(_references(definition).definitions);
    }
  }

  /// Follows the spreads in [references] and returns their names.
  Set<String> _reach(SelectionReferences references) {
    var names = references.spreads;

    references.customFragments.forEach((fragment, path) {
      final custom =
          _custom[fragment] ??= CustomFragment(fragment.fragment, path);
      if (custom.spreads.isNotEmpty) names = {...names, ...custom.spreads};
    });

    for (final name in names) {
      if (_spreads.containsKey(name)) continue;

      final definitions = _definitions[name];
      if (definitions == null) {
        _missing.add(name);
        continue;
      }

      _spreads[name] = const {};
      _spreads[name] = _reach(_references(definitions.first));
    }

    return names;
  }
}

bool _isNonNull(QueryParameter parameter) =>
    parameter.isRequired || (parameter.type?.trim().endsWith('!') ?? false);

/// The variables of an operation, each once.
class _VariableRegistry {
  final _parameters = <String, QueryParameter>{};

  /// The variables that this package writes itself, so that they are in use.
  final builtInNames = <String>{};

  Iterable<QueryParameter> get all => _parameters.values;

  bool contains(String name) => _parameters.containsKey(name);

  void addAll(SelectionReferences references) {
    final listed = references.listedParameters;

    for (final parameter in references.parameters) {
      final isBuiltIn = listed.isEmpty || !listed.contains(parameter);

      if (parameter.isLiteral) {
        ValueEncoder()
            .variablesIn(parameter.value, parameter.name)
            .forEach((variable) => _add(variable, isBuiltIn: isBuiltIn));
      } else {
        _add(parameter, isBuiltIn: isBuiltIn);
      }
    }
  }

  void _add(QueryParameter parameter, {required bool isBuiltIn}) {
    parameter.validate();
    if (isBuiltIn) builtInNames.add(parameter.name);

    final current = _parameters[parameter.name];
    _parameters[parameter.name] =
        current == null ? parameter : _merge(current, parameter);
  }

  QueryParameter _merge(QueryParameter current, QueryParameter incoming) {
    if (identical(current, incoming)) return current;

    final name = current.name;
    if (!_sameValue(current.value, incoming.value)) {
      fail('The variable "$name" is used with two different values.');
    }

    // `String!` and `String` with isRequired describe the same variable.
    final type = _nullableType(current.type) ?? _nullableType(incoming.type);
    final incomingType = _nullableType(incoming.type) ?? type;
    if (type != incomingType) {
      fail(
        'The variable "$name" is used with two different types, $type and '
        '$incomingType.',
      );
    }

    final defaultValue = current.defaultValue ?? incoming.defaultValue;
    final incomingDefault = incoming.defaultValue ?? defaultValue;
    if (defaultValue != incomingDefault &&
        readDefaultValue(defaultValue!, name) !=
            readDefaultValue(incomingDefault!, name)) {
      fail(
        'The variable "$name" is used with two different default values, '
        '$defaultValue and $incomingDefault.',
      );
    }

    return QueryParameter(
      name,
      current.value,
      argumentName: current.argumentName ?? incoming.argumentName,
      type: type,
      isRequired: _isNonNull(current) || _isNonNull(incoming),
      defaultValue: defaultValue,
      omitWhenNull: current.omitWhenNull || incoming.omitWhenNull,
    )..validate();
  }

  String? _nullableType(String? type) {
    final trimmed = type?.trim();
    return trimmed != null && trimmed.endsWith('!')
        ? trimmed.substring(0, trimmed.length - 1)
        : trimmed;
  }

  /// Whether both values are the same for the server.
  bool _sameValue(Object? a, Object? b) {
    if (identical(a, b) || a == b) return true;

    // Lists, maps and many classes have no value equality in Dart.
    try {
      return _sameJson(
        ValueEncoder().toJson(a, 'value'),
        ValueEncoder().toJson(b, 'value'),
      );
    } on ArgumentError {
      return false;
    }
  }

  bool _sameJson(Object? a, Object? b) {
    if (a is List && b is List) {
      return a.length == b.length &&
          a.indexed.every((item) => _sameJson(item.$2, b[item.$1]));
    }
    if (a is Map && b is Map) {
      return a.length == b.length &&
          a.keys
              .every((key) => b.containsKey(key) && _sameJson(a[key], b[key]));
    }
    return a == b;
  }
}
