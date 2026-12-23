import 'graphql_parser.dart';
import 'graphql_writer.dart';

export 'graphql_parser.dart' show Selection, SelectionSetNode;

/// A fragment definition that an operation reaches.
class FragmentNode {
  const FragmentNode(this.typeCondition, this.selections, this.spreads);

  final String typeCondition;
  final SelectionSetNode selections;
  final Set<String> spreads;
}

/// The type a selection belongs to, and the type directly around it.
///
/// A type is its name where a type condition gives one. Without a schema, the
/// type of a field is unknown and gets an object of its own.
typedef _Scope = ({Object type, Object? outer});

typedef _FieldUse = ({FieldNode field, _Scope scope});

typedef _ScopedSet = ({SelectionSetNode set, _Scope scope});

/// The rules of the GraphQL specification that need the whole operation but no
/// schema: fragment cycles, field merging, and the root of a subscription.
class SelectionRules {
  SelectionRules(this._fragments);

  final Map<String, FragmentNode> _fragments;

  /// The response names down to the selection set that is being checked.
  final _path = <String>[];

  /// A number for every selection set, to name the combinations below.
  final _ids = Map<SelectionSetNode, int>.identity();

  /// The combinations of selection sets that were already checked. Fragments
  /// that spread each other would otherwise repeat the same work without end.
  final _checked = <String>{};

  void check(SelectionSetNode root, {required bool isSubscription}) {
    if (_fragments.isNotEmpty) _checkCycles();
    if (isSubscription) _checkSubscriptionRoot(root);

    _checkAlone(root);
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
        fail('The fragment "$name" contains itself: $cycle.');
      }

      path.add(name);
      _fragments[name]?.spreads.forEach(visit);
      path.removeLast();
      done.add(name);
    }

    _fragments.keys.forEach(visit);
  }

  /// Section 5.2.4.1: a subscription has one root field, always.
  void _checkSubscriptionRoot(SelectionSetNode root) {
    final fields = <String, List<_FieldUse>>{};
    _collect((set: root, scope: _newScope()), fields, {}, (selection) {
      final condition = selection.condition;
      if (condition != null) {
        fail(
          '@$condition is not allowed on the root field of a subscription, '
          'because a subscription always needs its one field.',
        );
      }
    });

    if (fields.length > 1) {
      final names = fields.keys.map((name) => '"$name"').join(', ');
      fail('A subscription has exactly one root field, but this has $names.');
    }

    final name = fields.values.firstOrNull?.first.field.name;
    if (name != null && name.startsWith('__')) {
      fail('"$name" cannot be the root field of a subscription.');
    }
  }

  /// Section 5.3.2: fields that end up under one response name have to be the
  /// same field with the same arguments.
  void _checkAlone(SelectionSetNode set) {
    if (_hasNothingToMerge(set)) {
      for (final selection in set.selections) {
        final field = selection as FieldNode;
        final inner = field.selections;
        if (inner == null) continue;

        _path.add(field.responseName);
        _checkAlone(inner);
        _path.removeLast();
      }
    } else {
      _checkTogether({(set: set, scope: _newScope())});
    }
  }

  /// Whether [set] has only fields, and each of them once.
  ///
  /// That is true for most sets, and it makes the search below unnecessary.
  bool _hasNothingToMerge(SelectionSetNode set) {
    final SelectionSetNode(:fields, :selections) = set;
    for (final selection in selections) {
      if (selection is! FieldNode) return false;
    }
    if (fields.length + selections.length < 2) return true;

    final names = <String>{};
    return fields.every(names.add) &&
        selections
            .every((field) => names.add((field as FieldNode).responseName));
  }

  void _checkTogether(Set<_ScopedSet> sets) {
    // Whether a set is the wide or the narrow one is all that its scope adds.
    final keys = [
      for (final (:set, :scope) in sets)
        '${_ids[set] ??= _ids.length}${scope.outer == null ? '' : 'n'}',
    ]..sort();
    if (!_checked.add(keys.join(' '))) return;

    final fields = <String, List<_FieldUse>>{};
    final visited = <(String, _Scope)>{};
    for (final set in sets) {
      _collect(set, fields, visited);
    }

    fields.forEach((name, uses) {
      final first = uses.first.field.selections;
      if (uses.length == 1 && first == null) return;

      _path.add(name);
      if (uses.length == 1) {
        _checkAlone(first!);
      } else {
        for (var i = 0; i < uses.length; i++) {
          for (var j = i + 1; j < uses.length; j++) {
            _compare(uses[i], uses[j]);
          }
        }
        _checkInner(uses);
      }
      _path.removeLast();
    });
  }

  /// Adds the fields of [scoped] by response name, looking into its fragments.
  void _collect(
    _ScopedSet scoped,
    Map<String, List<_FieldUse>> into,
    Set<(String, _Scope)> visited, [
    void Function(Selection)? onSelection,
  ]) {
    final (:set, :scope) = scoped;

    for (final name in set.fields) {
      (into[name] ??= []).add((field: FieldNode(name, name), scope: scope));
    }

    for (final selection in set.selections) {
      onSelection?.call(selection);

      switch (selection) {
        case FieldNode():
          (into[selection.responseName] ??= [])
              .add((field: selection, scope: scope));
        case InlineNode(:final typeCondition, :final selections):
          final inner =
              typeCondition == null ? scope : _narrow(scope, typeCondition);
          _collect((set: selections, scope: inner), into, visited, onSelection);
        case SpreadNode(:final name):
          final fragment = _fragments[name];
          if (fragment == null) continue;

          final inner = _narrow(scope, fragment.typeCondition);
          if (visited.add((name, inner))) {
            _collect(
              (set: fragment.selections, scope: inner),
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

    if ((first.selections == null) != (second.selections == null)) {
      fail(
        '$_place is selected with fields of its own in one place and without '
        'them in another.',
      );
    }

    if (!_meet(a.scope, b.scope)) return;

    if (first.name != second.name) {
      fail(
        '$_place stands for both "${first.name}" and "${second.name}". '
        'Give one of them another alias.',
      );
    }

    if (first.argumentsSource == second.argumentsSource) return;

    final (arguments, others) = (first.arguments, second.arguments);
    if (arguments.length != others.length ||
        arguments.entries.any((entry) => others[entry.key] != entry.value)) {
      String show(String source) => source.isEmpty ? 'none' : source;
      fail(
        '$_place is selected twice with different arguments, '
        '${show(first.argumentsSource)} and ${show(second.argumentsSource)}. '
        'Give one of them another alias.',
      );
    }
  }

  String get _place => '"${_path.join('.')}"';

  /// Checks the selection sets under one response name against each other.
  void _checkInner(List<_FieldUse> uses) {
    final byScope = <_Scope, Set<SelectionSetNode>>{};
    for (final (:field, :scope) in uses) {
      final set = field.selections;
      if (set != null) (byScope[scope] ??= Set.identity()).add(set);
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
        _checkTogether({
          for (final set in byScope[a]!) (set: set, scope: first),
          for (final set in byScope[b]!) (set: set, scope: second),
        });
      }

      if (isAlone) {
        final scope = _newScope();
        _checkTogether({
          for (final set in byScope[a]!) (set: set, scope: scope),
        });
      }
    }
  }
}
