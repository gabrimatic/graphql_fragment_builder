import 'graphql_parser.dart';

/// A fragment definition that an operation reaches.
class FragmentNode {
  const FragmentNode(this.typeCondition, this.selections, this.spreads);

  final String typeCondition;
  final List<Selection> selections;
  final Set<String> spreads;
}

/// The type a selection belongs to, and the type directly around it.
///
/// A type is its name where a type condition gives one. Without a schema, the
/// type of a field is unknown and gets an object of its own.
typedef _Scope = ({Object type, Object? outer});

typedef _FieldUse = ({FieldNode field, _Scope scope});

typedef _SelectionSet = ({List<Selection> selections, _Scope scope});

/// The rules of the GraphQL specification that need the whole operation but no
/// schema: fragment cycles, field merging, and the root of a subscription.
class SelectionRules {
  SelectionRules(this._fragments);

  final Map<String, FragmentNode> _fragments;

  /// A number for every selection set, to name the combinations below.
  final _ids = Map<List<Selection>, int>.identity();

  /// The combinations of selection sets that were already checked. Fragments
  /// that spread each other would otherwise repeat the same work without end.
  final _checked = <String>{};

  void check(List<Selection> root, {required bool isSubscription}) {
    _checkCycles();
    if (isSubscription) _checkSubscriptionRoot(root);

    _checkMerging({(selections: root, scope: _newScope())});
  }

  _Scope _newScope([Object? outer]) => (type: Object(), outer: outer);

  /// Section 5.5.2.2: a fragment cannot spread itself, directly or not.
  void _checkCycles() {
    final done = <String>{};
    final path = <String>[];

    void visit(String name) {
      if (done.contains(name)) return;

      if (path.contains(name)) {
        final cycle = [...path.skip(path.indexOf(name)), name].join(' > ');
        throw ArgumentError.value(
          cycle,
          'fragmentDefinitions',
          'A fragment cannot contain itself.',
        );
      }

      path.add(name);
      _fragments[name]?.spreads.forEach(visit);
      path.removeLast();
      done.add(name);
    }

    _fragments.keys.forEach(visit);
  }

  /// Section 5.2.4.1: a subscription has one root field, always.
  void _checkSubscriptionRoot(List<Selection> root) {
    final fields = <String, List<_FieldUse>>{};
    _collect((selections: root, scope: _newScope()), fields, {}, (selection) {
      for (final directive in const ['include', 'skip']) {
        if (selection.directives.contains(directive)) {
          throw ArgumentError.value(
            '@$directive',
            'subscription',
            'Is not allowed at the root of a subscription.',
          );
        }
      }
    });

    if (fields.length > 1) {
      throw ArgumentError.value(
        fields.keys.join(', '),
        'subscription',
        'A subscription must have exactly one root field.',
      );
    }

    final name = fields.values.firstOrNull?.first.field.name;
    if (name != null && name.startsWith('__')) {
      throw ArgumentError.value(
        name,
        'subscription',
        'Cannot be the root field of a subscription.',
      );
    }
  }

  /// Section 5.3.2: fields that end up under one response name have to be the
  /// same field with the same arguments.
  void _checkMerging(Set<_SelectionSet> sets) {
    // Whether a set is the wide or the narrow one is all that its scope adds.
    final keys = [
      for (final (:selections, :scope) in sets)
        '${_ids[selections] ??= _ids.length}${scope.outer == null ? '' : 'n'}',
    ]..sort();
    if (!_checked.add(keys.join(' '))) return;

    final fields = <String, List<_FieldUse>>{};
    final visited = <(String, _Scope)>{};
    for (final set in sets) {
      _collect(set, fields, visited);
    }

    for (final uses in fields.values) {
      for (var i = 0; i < uses.length; i++) {
        for (var j = i + 1; j < uses.length; j++) {
          _compare(uses[i], uses[j]);
        }
      }
      _checkChildren(uses);
    }
  }

  /// Adds the fields of [set] by response name, looking into its fragments.
  void _collect(
    _SelectionSet set,
    Map<String, List<_FieldUse>> into,
    Set<(String, _Scope)> visited, [
    void Function(Selection)? onSelection,
  ]) {
    final scope = set.scope;

    for (final selection in set.selections) {
      onSelection?.call(selection);

      switch (selection) {
        case FieldNode():
          (into[selection.responseName] ??= [])
              .add((field: selection, scope: scope));
        case InlineNode(:final typeCondition, :final selections):
          final inner =
              typeCondition == null ? scope : _narrow(scope, typeCondition);
          _collect(
            (selections: selections, scope: inner),
            into,
            visited,
            onSelection,
          );
        case SpreadNode(:final name):
          final fragment = _fragments[name];
          if (fragment == null) continue;

          final inner = _narrow(scope, fragment.typeCondition);
          if (visited.add((name, inner))) {
            _collect(
              (selections: fragment.selections, scope: inner),
              into,
              visited,
              onSelection,
            );
          }
      }
    }
  }

  _Scope _narrow(_Scope scope, String type) =>
      scope.type == type ? scope : (type: type, outer: scope.type);

  /// Whether one object can match both scopes for certain.
  ///
  /// `... on Dog` and `... on Cat` never meet, so they may differ. A type and
  /// the type directly around it always meet, or the document is invalid for
  /// another reason. What only the schema can decide is left to the server.
  bool _meet(_Scope a, _Scope b) =>
      a.type == b.type || a.type == b.outer || a.outer == b.type;

  void _compare(_FieldUse a, _FieldUse b) {
    final (first, second) = (a.field, b.field);
    final responseName = first.responseName;

    if ((first.selections == null) != (second.selections == null)) {
      throw ArgumentError.value(
        responseName,
        'selections',
        'Is selected both with and without fields of its own. '
            'Give one of them an alias.',
      );
    }

    if (!_meet(a.scope, b.scope)) return;

    if (first.name != second.name) {
      throw ArgumentError.value(
        responseName,
        'selections',
        'Stands for both "${first.name}" and "${second.name}". '
            'Give one of them another alias.',
      );
    }

    final sameArguments = first.arguments.length == second.arguments.length &&
        first.arguments.entries.every(
          (argument) => second.arguments[argument.key] == argument.value,
        );
    if (!sameArguments) {
      throw ArgumentError.value(
        responseName,
        'selections',
        'Is selected twice with different arguments. '
            'Give one of them an alias.',
      );
    }
  }

  /// Checks the selection sets under one response name against each other.
  void _checkChildren(List<_FieldUse> uses) {
    final byScope = <_Scope, Set<List<Selection>>>{};
    for (final (:field, :scope) in uses) {
      final selections = field.selections;
      if (selections != null) {
        (byScope[scope] ??= Set.identity()).add(selections);
      }
    }

    final scopes = byScope.keys.toList();
    for (var i = 0; i < scopes.length; i++) {
      final a = scopes[i];
      var isAlone = true;

      for (var j = 0; j < scopes.length; j++) {
        final b = scopes[j];
        if (i == j || !_meet(a, b)) continue;

        isAlone = false;
        if (j < i) continue;

        // A field of the same type has the same type. A narrower type may
        // narrow the type of the field too.
        final wide = _newScope();
        final narrow = _newScope(wide.type);
        final (first, second) = a.type == b.type
            ? (wide, wide)
            : a.outer == b.type
                ? (narrow, wide)
                : (wide, narrow);
        _checkMerging({
          for (final set in byScope[a]!) (selections: set, scope: first),
          for (final set in byScope[b]!) (selections: set, scope: second),
        });
      }

      if (isAlone) {
        final scope = _newScope();
        _checkMerging({
          for (final set in byScope[a]!) (selections: set, scope: scope),
        });
      }
    }
  }
}
