/// The `match:` condition grammar: a query language over item properties.
///
/// A condition is a mapping of **facets** to values, written in a document's
/// YAML and read back byte for byte:
///
/// ```yaml
/// match: {type: todo, category: [docs, ops], status: in-progress, due: this-week}
/// ```
///
/// Which facets there are is the caller's: a [MatchGrammar] lists them, each
/// lowered onto one property of whatever the caller is filtering, read through
/// a [TomPropertyLookup]. The grammar itself knows no item type, no document
/// and no section — only that a facet takes **one value or a list of values**
/// (any of them matches; a hierarchical facet also matches a path below a
/// value), or, for a date facet, a relative keyword or a `{from, to}` window.
///
/// There are no boolean operators: a mapping or a nested list as a facet value
/// is refused rather than read as text, because `category: {not: draft}` read
/// as text is a condition on a category literally named `{not: draft}` — one
/// that silently matches nothing.
///
/// A condition lowers to a [TomPropertyQuery] ([MatchCondition.lower]). The
/// lowered form is derived and never persisted; relative date keywords resolve
/// against the day passed in, so a view re-evaluates rather than materializing
/// a window.
library;

import 'property_query.dart';
import 'property_sort.dart';

/// The relative keywords of a date facet.
enum MatchDateKeyword {
  /// Before today, and — when the facet says so — only on items its
  /// [MatchDateFacet.overdueAlso] admits (an item that is done is not overdue).
  overdue('overdue'),
  today('today'),

  /// The ISO week (Monday to Sunday) holding today.
  thisWeek('this-week'),

  /// The calendar month holding today.
  thisMonth('this-month'),

  /// No date set.
  none('none');

  const MatchDateKeyword(this.wire);

  /// The keyword as written.
  final String wire;

  static MatchDateKeyword parse(String value) => values.firstWhere(
    (v) => v.wire == value,
    orElse: () => throw FormatException('Unknown due keyword: "$value"'),
  );
}

/// A date facet's value: a keyword, or a window of days (either end open).
class MatchDateValue {
  final MatchDateKeyword? keyword;

  /// The first day of the window, UTC midnight.
  final DateTime? from;

  /// The last day of the window, UTC midnight.
  final DateTime? to;

  const MatchDateValue.keyword(MatchDateKeyword this.keyword)
    : from = null,
      to = null;

  MatchDateValue.window({this.from, this.to}) : keyword = null {
    if (from == null && to == null) {
      throw const FormatException(
        'A due window must set at least one of "from" / "to"',
      );
    }
  }

  /// The value as written: the keyword, or `{from, to}` as `yyyy-MM-dd`.
  Object toWire() =>
      keyword?.wire ??
      {
        if (from != null) 'from': encodeMatchDate(from!),
        if (to != null) 'to': encodeMatchDate(to!),
      };
}

/// A day as a `match:` date writes it: `yyyy-MM-dd`.
String encodeMatchDate(DateTime date) {
  String p2(int v) => v.toString().padLeft(2, '0');
  return '${date.year.toString().padLeft(4, '0')}-${p2(date.month)}-'
      '${p2(date.day)}';
}

final RegExp _dateOnly = RegExp(r'^\d{4}-\d{2}-\d{2}$');

/// Reads a `yyyy-MM-dd` day (as text or as a YAML date) as UTC midnight.
DateTime decodeMatchDate(Object value, {String field = 'due'}) {
  final text = value is DateTime ? encodeMatchDate(value) : value.toString();
  if (!_dateOnly.hasMatch(text)) {
    throw FormatException('"$field" must be date-only "yyyy-MM-dd": "$text"');
  }
  return DateTime.parse('${text}T00:00:00Z');
}

/// One facet a [MatchGrammar] accepts.
sealed class MatchFacet {
  /// The facet as written in a `match:` mapping.
  final String name;

  /// The property it lowers onto; [name] when null.
  final String? _property;

  const MatchFacet(this.name, {String? property}) : _property = property;

  /// The property key the lowered term reads.
  String get property => _property ?? name;
}

/// A facet whose value is one value or a list of values; any of them matches.
final class MatchValueFacet extends MatchFacet {
  /// Whether a value also matches the paths below it (`docs` matches
  /// `docs/api`).
  final bool hierarchical;

  /// Checks one value as written and answers its canonical form; throws a
  /// [FormatException] for a value the facet does not know. Null accepts any.
  final String Function(String value)? check;

  /// Whether this facet filters the **items** of a record rather than the
  /// record itself — a caller that shows items and records differently asks
  /// [MatchCondition.hasItemFacets].
  final bool item;

  const MatchValueFacet(
    super.name, {
    super.property,
    this.hierarchical = false,
    this.check,
    this.item = false,
  });
}

/// A date facet: a [MatchDateKeyword] or a `{from, to}` window.
final class MatchDateFacet extends MatchFacet {
  /// What `overdue` adds besides "before today": a property and the values it
  /// must hold (for example the open statuses — a done item is not overdue).
  final Map<String, List<String>> overdueAlso;

  /// As [MatchValueFacet.item].
  final bool item;

  const MatchDateFacet(
    super.name, {
    super.property,
    this.overdueAlso = const {},
    this.item = false,
  });
}

/// The facets a `match:` condition may name, in their canonical order.
///
/// [label] names the grammar in an error message ("Unknown board match
/// facet").
class MatchGrammar {
  final List<MatchFacet> facets;
  final String label;

  const MatchGrammar(this.facets, {this.label = 'match'});

  MatchFacet? facet(String name) {
    for (final facet in facets) {
      if (facet.name == name) return facet;
    }
    return null;
  }

  /// Reads a `match:` mapping. Refuses an unknown facet, a value a facet's
  /// check refuses, and a nested value.
  MatchCondition parse(Map<dynamic, dynamic> map) {
    for (final key in map.keys) {
      if (facet('$key') == null) {
        throw FormatException(
          'Unknown $label facet: "$key". The facets are '
          '${facets.map((f) => f.name).join(", ")}.',
        );
      }
    }
    final values = <String, List<String>>{};
    final dates = <String, MatchDateValue>{};
    for (final facet in facets) {
      final raw = map[facet.name];
      if (raw == null) continue;
      switch (facet) {
        case MatchValueFacet():
          final list = _list(facet.name, raw);
          values[facet.name] = [
            for (final v in list) facet.check?.call(v) ?? v,
          ];
        case MatchDateFacet():
          dates[facet.name] = _date(raw);
      }
    }
    return MatchCondition._(this, values, dates);
  }

  /// A condition built from values rather than read: [values] by value facet,
  /// [dates] by date facet. Values go through each facet's check.
  MatchCondition condition({
    Map<String, List<String>> values = const {},
    Map<String, MatchDateValue> dates = const {},
  }) {
    final checked = <String, List<String>>{};
    for (final MapEntry(:key, :value) in values.entries) {
      final facet = this.facet(key);
      if (facet is! MatchValueFacet) {
        throw ArgumentError.value(key, 'values', 'is no value facet');
      }
      if (value.isEmpty) continue;
      checked[key] = [for (final v in value) facet.check?.call(v) ?? v];
    }
    for (final key in dates.keys) {
      if (this.facet(key) is! MatchDateFacet) {
        throw ArgumentError.value(key, 'dates', 'is no date facet');
      }
    }
    return MatchCondition._(this, checked, Map.of(dates));
  }

  /// A facet's value: one scalar, or a list of scalars. Anything else is
  /// refused, never stringified.
  List<String> _list(String facet, Object value) {
    final values = value is List ? value : [value];
    return [
      for (final v in values)
        if (v is Map || v is List)
          throw FormatException(
            '${label[0].toUpperCase()}${label.substring(1)} facet "$facet" '
            'takes a value or a list of values; a nested condition such as '
            '{not: …} or {any: […]} is not part of the grammar: got $value',
          )
        else
          v.toString(),
    ];
  }

  MatchDateValue _date(Object value) {
    if (value is String) {
      return MatchDateValue.keyword(MatchDateKeyword.parse(value));
    }
    if (value is Map) {
      for (final key in value.keys) {
        if (key != 'from' && key != 'to') {
          throw FormatException('Unknown due window key: "$key"');
        }
      }
      return MatchDateValue.window(
        from: value['from'] == null ? null : decodeMatchDate(value['from']!),
        to: value['to'] == null ? null : decodeMatchDate(value['to']!),
      );
    }
    throw FormatException(
      'due must be a keyword or a {from,to} object, got: $value',
    );
  }
}

/// One `match:` condition: the facets as written, re-encoded byte for byte by
/// [toMap] and lowered for evaluation by [lower].
class MatchCondition {
  final MatchGrammar grammar;
  final Map<String, List<String>> _values;
  final Map<String, MatchDateValue> _dates;

  const MatchCondition._(this.grammar, this._values, this._dates);

  /// The values of a value facet, canonical; empty when it is not named.
  List<String> values(String facet) => _values[facet] ?? const [];

  /// The value of a date facet, or null when it is not named.
  MatchDateValue? date(String facet) => _dates[facet];

  /// Whether no facet is named.
  bool get isEmpty => _values.isEmpty && _dates.isEmpty;

  /// Whether a facet marked `item` is named.
  bool get hasItemFacets => grammar.facets.any(
    (f) =>
        switch (f) {
          MatchValueFacet(:final item) => item,
          MatchDateFacet(:final item) => item,
        } &&
        (_values.containsKey(f.name) || _dates.containsKey(f.name)),
  );

  /// The canonical mapping, facets in the grammar's order. A one-value facet
  /// is written as a scalar, so `{type: todo}` does not grow into
  /// `{type: [todo]}` across a load and a save.
  Map<String, Object?> toMap() => {
    for (final facet in grammar.facets)
      if (_values[facet.name] case final values?)
        facet.name: values.length == 1 ? values.single : List.of(values)
      else if (_dates[facet.name] case final date?)
        facet.name: date.toWire(),
  };

  /// The condition as a [TomPropertyQuery]: every named facet one term, all of
  /// them required. Relative keywords resolve against [today]'s UTC day.
  TomPropertyQuery lower({required DateTime today}) {
    final day = DateTime.utc(today.year, today.month, today.day);
    final terms = <TomQueryTerm>[];
    for (final facet in grammar.facets) {
      switch (facet) {
        case MatchValueFacet():
          final values = _values[facet.name];
          if (values == null) continue;
          terms.add(
            TomQueryTerm(
              facet.property,
              TomAnyOf(values, hierarchical: facet.hierarchical),
            ),
          );
        case MatchDateFacet():
          final date = _dates[facet.name];
          if (date == null) continue;
          terms.addAll(_dateTerms(facet, date, day));
      }
    }
    return TomPropertyQuery(terms);
  }

  static List<TomQueryTerm> _dateTerms(
    MatchDateFacet facet,
    MatchDateValue date,
    DateTime day,
  ) {
    final key = facet.property;
    switch (date.keyword) {
      case null:
        return [TomQueryTerm(key, TomDateWindow(from: date.from, to: date.to))];
      case MatchDateKeyword.none:
        return [TomQueryTerm(key, const TomUnset())];
      case MatchDateKeyword.overdue:
        return [
          TomQueryTerm(
            key,
            TomDateWindow(to: day.subtract(const Duration(days: 1))),
          ),
          // The grammar owns no negation and needs none: what may be overdue
          // is a positive set, stated by the facet.
          for (final MapEntry(:key, :value) in facet.overdueAlso.entries)
            TomQueryTerm(key, TomAnyOf(value)),
        ];
      case MatchDateKeyword.today:
        return [TomQueryTerm(key, TomDateWindow(from: day, to: day))];
      case MatchDateKeyword.thisWeek:
        final monday = day.subtract(Duration(days: day.weekday - 1));
        return [
          TomQueryTerm(
            key,
            TomDateWindow(
              from: monday,
              to: monday.add(const Duration(days: 6)),
            ),
          ),
        ];
      case MatchDateKeyword.thisMonth:
        final first = DateTime.utc(day.year, day.month, 1);
        final last = DateTime.utc(
          day.year,
          day.month + 1,
          1,
        ).subtract(const Duration(days: 1));
        return [TomQueryTerm(key, TomDateWindow(from: first, to: last))];
    }
  }
}

/// A named sort key with its direction fixed by the key: "newest first" and
/// "highest priority first" are what the key means, not a user's flag.
///
/// Equality is identity, so a caller's set of constant keys can be matched in
/// a `switch`.
class MatchSortKey {
  final String name;

  /// Whether the key sorts high to low.
  final bool descending;

  /// Whether text is compared ignoring case.
  final bool caseInsensitive;

  const MatchSortKey(
    this.name, {
    this.descending = false,
    this.caseInsensitive = false,
  });

  /// The key of [keys] named [name].
  static MatchSortKey parse(String name, List<MatchSortKey> keys) =>
      keys.firstWhere(
        (k) => k.name == name,
        orElse: () => throw FormatException('Unknown board sort key: "$name"'),
      );

  /// A sorter in this key's direction: unset values last, [tieBreak] after.
  TomPropertySorter<T> sorter<T>({
    required Object? Function(T item) value,
    required List<String> Function(T item) tieBreak,
  }) => TomPropertySorter<T>(
    value: value,
    tieBreak: tieBreak,
    descending: descending,
    caseInsensitive: caseInsensitive,
  );

  @override
  String toString() => name;
}
