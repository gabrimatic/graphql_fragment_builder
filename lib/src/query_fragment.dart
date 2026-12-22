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
  void _write(StringBuffer out, String indent) {
    validateGraphQLName(name, 'selection name');

    final alias = this.alias;
    if (alias != null) {
      validateGraphQLName(alias, 'selection alias');
      out.write('$alias: ');
    }

    out
      ..write(name)
      ..write(_argumentsSource(parameters))
      ..write(directivesSource(directives));

    if (fields.isNotEmpty || fragments.isNotEmpty) {
      _writeSelectionSet(out, indent, fields, fragments);
    }
  }

  @override
  void _collect(SelectionReferences into) {
    into.parameters.addAll(parameters);
    into.addDirectives(directives);
    into.addSelections(fragments);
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
  void _write(StringBuffer out, String indent) {
    validateFragmentName(name, 'fragment spread name');
    out
      ..write('...$name')
      ..write(directivesSource(directives));
  }

  @override
  void _collect(SelectionReferences into) {
    into.spreads.add(this);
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
  void _write(StringBuffer out, String indent) {
    out.write('...');
    if (_isTyped) {
      validateGraphQLName(typeCondition, 'inline fragment type condition');
      out.write(' on $typeCondition');
    }

    out.write(directivesSource(directives));
    _writeSelectionSet(out, indent, fields, fragments);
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
    validateFragmentName(name, 'fragment definition name');
    validateGraphQLName(typeCondition, 'fragment type condition');

    final out = StringBuffer('fragment $name on $typeCondition');
    _writeSelectionSet(out, '', fields, fragments);
    return out.toString();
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
    validateGraphQLName(objectName, 'fragment object name');

    final out = StringBuffer(objectName);
    _writeSelectionSet(out, '', fields, const []);
    return out.toString();
  }
}

/// What a tree of selections refers to, collected in one walk.
class SelectionReferences {
  final parameters = <QueryParameter>[];
  final spreads = <FragmentSpread>[];
  final _customFragmentNames = <String>{};

  Set<String> get fragmentNames => {
        for (final spread in spreads) spread.name,
        ..._customFragmentNames,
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
        parameters.addAll(selection.referencedParameters);
        _customFragmentNames.addAll(selection.referencedFragmentNames);
      }
    }
  }
}

/// Writes [selections] below each other, each on a line of its own.
void writeSelections(
  StringBuffer out,
  String indent,
  List<QueryFragment> selections,
) {
  for (final selection in selections) {
    if (_isBuiltIn(selection)) {
      out.write(indent);
      (selection as _WritableFragment)._write(out, indent);
    } else {
      final source = selection.fragment;
      readSource(
        source,
        '${selection.runtimeType}.fragment',
        (parser) => parser.readSelections(),
      );
      out.write(indentBlock(source, indent));
    }
    out.writeln();
  }
}

/// Returns [directives] with a leading space each.
String directivesSource(List<GraphQLDirective> directives) {
  if (directives.isEmpty) return '';

  return directives.map((directive) {
    validateGraphQLName(directive.name, 'directive name');
    return ' @${directive.name}${_argumentsSource(directive.arguments)}';
  }).join();
}

/// Writes straight into the output of the parent, so that a nested selection
/// is not copied and indented again on every level.
mixin _WritableFragment on QueryFragment {
  void _write(StringBuffer out, String indent);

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
    final out = StringBuffer();
    _write(out, '');
    return out.toString();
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

void _writeSelectionSet(
  StringBuffer out,
  String indent,
  List<String> fields,
  List<QueryFragment> fragments,
) {
  if (fields.isEmpty && fragments.isEmpty) {
    throw ArgumentError.value(
      out.toString().split('\n').last.trim(),
      'fields',
      'A GraphQL selection must include at least one field or fragment.',
    );
  }

  final innerIndent = '$indent  ';
  out.writeln(' {');

  for (final field in fields) {
    validateGraphQLName(field, 'field name');
    out.writeln('$innerIndent$field');
  }

  writeSelections(out, innerIndent, fragments);
  out.write('$indent}');
}

String _argumentsSource(List<QueryParameter> parameters) {
  if (parameters.isEmpty) return '';

  return '(${parameters.map((parameter) {
    parameter.validate();
    return parameter.argument;
  }).join(', ')})';
}
