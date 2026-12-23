import 'graphql_directive.dart';
import 'graphql_parser.dart';
import 'graphql_writer.dart';
import 'query_parameter.dart';

/// Represents a selection inside a GraphQL operation.
///
/// Extend it to write a selection of your own. [fragment] is the only member
/// you have to provide.
abstract class QueryFragment {
  /// Lets subclasses be const.
  const QueryFragment();

  /// Returns the GraphQL selection string.
  String get fragment;

  /// Variables referenced by this selection and its children.
  List<QueryParameter> get referencedParameters => const [];

  /// Named fragment spreads referenced by this selection and its children.
  ///
  /// Documents read the spreads from [fragment] itself, so this is here for
  /// your own use.
  Set<String> get referencedFragmentNames => const {};
}

/// Represents a selectable GraphQL field.
///
/// Use this when a field needs arguments, an alias, directives, or nested
/// selections.
class QuerySelection extends QueryFragment with _WritableFragment {
  /// The field name as it appears in the GraphQL schema.
  final String name;

  /// Optional alias for this field.
  final String? alias;

  /// Field arguments, as GraphQL variables or as literal values.
  final List<QueryParameter> parameters;

  /// Directives on this field.
  final List<GraphQLDirective> directives;

  /// Scalar fields selected under this field.
  final List<String> fields;

  /// Nested selections under this field.
  final List<QueryFragment> fragments;

  /// Creates a reusable GraphQL field selection.
  const QuerySelection({
    required this.name,
    this.alias,
    this.parameters = const [],
    this.directives = const [],
    this.fields = const [],
    this.fragments = const [],
  });

  @override
  Selection _write(SelectionWriter into, String indent) {
    final name = this.name;
    final alias = this.alias;
    validateGraphQLName(name, 'selection name');
    if (alias != null) {
      validateGraphQLName(alias, 'selection alias');
      into.out.write('$alias: ');
    }
    into.out.write(name);

    return FieldNode(
      alias ?? name,
      name,
      argumentsSource: into.writeArguments(parameters, name),
      condition: into.writeDirectives(directives, name),
      selections: fields.isEmpty && fragments.isEmpty
          ? null
          : into.writeSelectionSet(indent, name, fields, fragments),
    );
  }

  @override
  void _collect(SelectionReferences into) {
    into.parameters.addAll(parameters);
    into.addDirectives(directives);
    if (fragments.isNotEmpty) {
      into._path.add(alias ?? name);
      into.addSelections(fragments);
      into._path.removeLast();
    }
  }
}

/// A reference to a named GraphQL fragment definition.
class FragmentSpread extends QueryFragment with _WritableFragment {
  final String? _name;

  /// The definition this spread brings along, if it has one.
  final GraphQLFragmentDefinition? definition;

  /// Directives on this spread.
  final List<GraphQLDirective> directives;

  /// Creates a named fragment spread.
  ///
  /// The document needs a definition with this [name] in its
  /// `fragmentDefinitions`.
  const FragmentSpread(String name, {this.directives = const []})
      : _name = name,
        definition = null;

  /// Creates a spread that brings its [definition] into the document.
  ///
  /// The definition does not have to be listed in `fragmentDefinitions`.
  const FragmentSpread.of(
    GraphQLFragmentDefinition this.definition, {
    this.directives = const [],
  }) : _name = null;

  /// The fragment name, without the leading `...`.
  String get name => _name ?? definition!.name;

  @override
  Selection _write(SelectionWriter into, String indent) {
    final name = this.name;
    validateFragmentName(name, 'fragment spread name');
    into.out.write('...$name');

    return SpreadNode(name, into.writeDirectives(directives, '...$name'));
  }

  @override
  void _collect(SelectionReferences into) {
    final definition = this.definition;
    into.spreads.add(name);
    if (definition != null) into.definitions.add(definition);
    into.addDirectives(directives);
  }
}

/// A GraphQL inline fragment, usually used for interfaces and unions.
class InlineFragment extends QueryFragment with _WritableFragment {
  /// The GraphQL type condition. Empty for [InlineFragment.untyped].
  final String typeCondition;

  final bool _isTyped;

  /// Directives on this fragment.
  final List<GraphQLDirective> directives;

  /// Scalar fields selected by the inline fragment.
  final List<String> fields;

  /// Nested selections inside the inline fragment.
  final List<QueryFragment> fragments;

  /// Creates an inline fragment.
  const InlineFragment({
    required this.typeCondition,
    this.directives = const [],
    this.fields = const [],
    this.fragments = const [],
  }) : _isTyped = true;

  /// Creates an inline fragment without a type condition.
  ///
  /// It groups selections of the type around it, so that one directive applies
  /// to all of them.
  const InlineFragment.untyped({
    this.directives = const [],
    this.fields = const [],
    this.fragments = const [],
  })  : typeCondition = '',
        _isTyped = false;

  @override
  Selection _write(SelectionWriter into, String indent) {
    if (_isTyped) {
      validateGraphQLName(typeCondition, 'inline fragment type condition');
    }

    final source = _isTyped ? '... on $typeCondition' : '...';
    into.out.write(source);
    final condition = into.writeDirectives(directives, source);

    return InlineNode(
      _isTyped ? typeCondition : null,
      into.writeSelectionSet(indent, source, fields, fragments),
      condition,
    );
  }

  @override
  void _collect(SelectionReferences into) {
    into.addDirectives(directives);
    into.addSelections(fragments);
  }
}

/// A reusable named GraphQL fragment definition.
class GraphQLFragmentDefinition {
  /// The fragment name.
  final String name;

  /// The GraphQL type condition.
  final String typeCondition;

  /// Scalar fields selected by the fragment.
  final List<String> fields;

  /// Nested selections inside the fragment.
  final List<QueryFragment> fragments;

  /// Creates a named GraphQL fragment definition.
  const GraphQLFragmentDefinition({
    required this.name,
    required this.typeCondition,
    this.fields = const [],
    this.fragments = const [],
  });

  /// A spread that brings this definition into the document.
  FragmentSpread get spread => FragmentSpread.of(this);

  /// Variables referenced by this definition and its children.
  List<QueryParameter> get referencedParameters =>
      (SelectionReferences()..addSelections(fragments)).parameters;

  /// Named fragment spreads referenced by this definition and its children.
  Set<String> get referencedFragmentNames =>
      (SelectionReferences()..addSelections(fragments)).fragmentNames;

  /// Returns the GraphQL fragment definition.
  String get definition {
    final writer = SelectionWriter()..writeDefinition(this);
    return writer.out.toString();
  }
}

/// A mixin to easily create simple object selections.
mixin SimpleQueryFragment on QueryFragment {
  /// The fields to be included in the selection.
  List<String> get fields;

  /// The name of the selected object.
  String get objectName;

  @override
  String get fragment {
    final name = objectName;
    validateGraphQLName(name, 'fragment object name');

    final writer = SelectionWriter()..out.write(name);
    writer.writeSelectionSet('', name, fields, const []);
    return writer.out.toString();
  }
}

/// The source of a custom fragment, read once.
class CustomFragment {
  CustomFragment(this.source, [String path = '']) {
    describeSyntaxError(
      path.isEmpty ? 'A custom fragment' : 'The custom fragment at "$path"',
      () {
        final parser = GraphQLParser(source);
        selections = parser.readSelections();
        variables = parser.variables;
        spreads = parser.spreads;
      },
    );
  }

  final String source;
  late final List<Selection> selections;
  late final Set<String> variables;
  late final Set<String> spreads;
}

/// What a tree of selections refers to, collected in one walk.
class SelectionReferences {
  /// [root] is the name for the place where the walk starts.
  SelectionReferences([String? root]) : _path = [if (root != null) root];

  final List<String> _path;

  /// The arguments in the order of the document.
  final parameters = <QueryParameter>[];

  /// Those of [parameters] that a custom fragment lists.
  final listedParameters = Set<QueryParameter>.identity();
  final spreads = <String>{};

  /// The definitions that come with a spread.
  final definitions = <GraphQLFragmentDefinition>[];

  /// The custom fragments and where they are.
  final customFragments = Map<QueryFragment, String>.identity();

  Set<String> get fragmentNames => {
        ...spreads,
        for (final fragment in customFragments.keys)
          ...fragment.referencedFragmentNames,
      };

  void addDirectives(List<GraphQLDirective> directives) {
    for (final directive in directives) {
      parameters.addAll(directive.arguments);
    }
  }

  void addSelections(List<QueryFragment> selections) {
    for (final selection in selections) {
      if (_isBuiltIn(selection)) {
        (selection as _WritableFragment)._collect(this);
      } else {
        final listed = selection.referencedParameters;
        parameters.addAll(listed);
        listedParameters.addAll(listed);
        customFragments[selection] ??= _path.join('.');

        // A subclass of a built-in selection still brings its definitions.
        if (selection is _WritableFragment) {
          final inner = SelectionReferences();
          selection._collect(inner);
          definitions.addAll(inner.definitions);
        }
      }
    }
  }
}

/// Writes selections and returns what it wrote as nodes, so that only custom
/// fragments have to be read back.
class SelectionWriter {
  /// [custom] has the custom fragments that were already read.
  SelectionWriter([Map<QueryFragment, CustomFragment>? custom])
      : _custom = custom ?? Map.identity();

  final Map<QueryFragment, CustomFragment> _custom;
  final out = StringBuffer();

  SelectionSetNode writeDefinition(GraphQLFragmentDefinition definition) {
    final GraphQLFragmentDefinition(:name, :typeCondition) = definition;
    validateFragmentName(name, 'fragment definition name');
    validateGraphQLName(typeCondition, 'fragment type condition');

    final source = 'fragment $name on $typeCondition';
    out.write(source);
    return writeSelectionSet(
      '',
      source,
      definition.fields,
      definition.fragments,
    );
  }

  /// Writes the braces after [owner] and what is between them.
  SelectionSetNode writeSelectionSet(
    String indent,
    String owner,
    List<String> fields,
    List<QueryFragment> fragments,
  ) {
    final innerIndent = '$indent  ';
    out.write(' {\n');

    for (final field in fields) {
      validateGraphQLName(field, 'field name');
      out
        ..write(innerIndent)
        ..write(field)
        ..write('\n');
    }

    final selections =
        fragments.isEmpty ? const <Selection>[] : write(innerIndent, fragments);
    if (fields.isEmpty && selections.isEmpty) {
      fail('"$owner" selects nothing. Add at least one field or fragment.');
    }

    out
      ..write(indent)
      ..write('}');
    return SelectionSetNode(fields, selections);
  }

  /// Writes [fragments] below each other, each on a line of its own.
  List<Selection> write(String indent, List<QueryFragment> fragments) {
    final selections = <Selection>[];

    for (final fragment in fragments) {
      if (_isBuiltIn(fragment)) {
        out.write(indent);
        selections.add((fragment as _WritableFragment)._write(this, indent));
      } else {
        final custom = _custom[fragment] ??= CustomFragment(fragment.fragment);
        out.write(indentBlock(custom.source, indent));
        selections.addAll(custom.selections);
      }
      out.write('\n');
    }

    return selections;
  }

  /// Writes the arguments of [owner] and returns their source.
  String writeArguments(List<QueryParameter> parameters, String owner) {
    if (parameters.isEmpty) return '';

    final source = StringBuffer('(');
    for (var i = 0; i < parameters.length; i++) {
      final parameter = parameters[i]..validate();
      final name = _argumentName(parameter);
      for (var j = 0; j < i; j++) {
        if (_argumentName(parameters[j]) == name) {
          fail('"$owner" gets the argument "$name" twice.');
        }
      }

      if (i > 0) source.write(', ');
      source.write(parameter.argument);
    }
    source.write(')');

    final text = source.toString();
    out.write(text);
    return text;
  }

  /// Writes the directives of [owner] and returns whether one of them is
  /// `include` or `skip`.
  String? writeDirectives(List<GraphQLDirective> directives, String owner) {
    if (directives.isEmpty) return null;

    String? condition;
    final names = <String>{};
    for (final directive in directives) {
      final name = directive.name;
      validateGraphQLName(name, 'directive name');
      out.write(' @$name');

      final arguments = directive.arguments;
      writeArguments(arguments, '@$name');

      final isNew = names.add(name);
      if (name == 'include' || name == 'skip') {
        if (!isNew) fail('"$owner" has @$name twice.');
        if (arguments.length != 1 || _argumentName(arguments.first) != 'if') {
          fail('@$name takes exactly one argument, "if".');
        }
        condition ??= name;
      }
    }

    return condition;
  }

  String _argumentName(QueryParameter parameter) =>
      parameter.argumentName ?? parameter.name;
}

/// Writes straight into the output of the parent, so that a nested selection
/// is not copied and indented again on every level.
mixin _WritableFragment on QueryFragment {
  Selection _write(SelectionWriter into, String indent);

  void _collect(SelectionReferences into);

  @override
  List<QueryParameter> get referencedParameters {
    final references = SelectionReferences();
    _collect(references);
    return references.parameters;
  }

  @override
  Set<String> get referencedFragmentNames {
    final references = SelectionReferences();
    _collect(references);
    return references.fragmentNames;
  }

  @override
  String get fragment {
    final writer = SelectionWriter();
    _write(writer, '');
    return writer.out.toString();
  }
}

/// Whether [fragment] can skip its public getters. A subclass may override
/// them, so it is read through them like any custom fragment.
bool _isBuiltIn(QueryFragment fragment) {
  final type = fragment.runtimeType;
  return type == QuerySelection ||
      type == FragmentSpread ||
      type == InlineFragment;
}
