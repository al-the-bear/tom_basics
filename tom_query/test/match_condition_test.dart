/// The `match:` grammar over a plain property map: parsing, validation,
/// canonical re-encoding, lowering and sort keys, with no item type of any
/// application in sight.
library;

import 'package:test/test.dart';
import 'package:tom_query/tom_query.dart';

/// A grammar for a recipe box: a recipe has a `course`, `tags` along a path,
/// a `difficulty` from a closed set, ingredients (item facets), and a
/// `cook-by` date; a recipe that is `cooked` is never overdue.
final grammar = MatchGrammar([
  const MatchValueFacet('course'),
  const MatchValueFacet('shelf', hierarchical: true),
  MatchValueFacet(
    'difficulty',
    check: (v) => switch (v) {
      'easy' || 'hard' => v,
      _ => throw FormatException('Unknown difficulty: "$v"'),
    },
  ),
  const MatchValueFacet('ingredient', property: 'ingredients', item: true),
  const MatchDateFacet(
    'cook-by',
    property: 'cookBy',
    item: true,
    overdueAlso: {
      'state': ['planned', 'shopping'],
    },
  ),
], label: 'recipe match');

/// A recipe as a property map; the lookup the lowered query reads.
bool matches(
  MatchCondition condition,
  Map<String, Object?> recipe, {
  DateTime? today,
}) => condition
    .lower(today: today ?? DateTime.utc(2026, 12, 16))
    .matches((key) => recipe[key]);

void main() {
  group('parsing', () {
    test('a scalar and a list are both one facet, any value matching', () {
      final c = grammar.parse({
        'course': ['main', 'dessert'],
        'difficulty': 'easy',
      });
      expect(c.values('course'), ['main', 'dessert']);
      expect(c.values('difficulty'), ['easy']);
      expect(matches(c, {'course': 'dessert', 'difficulty': 'easy'}), isTrue);
      expect(matches(c, {'course': 'starter', 'difficulty': 'easy'}), isFalse);
    });

    test('an unknown facet is refused, naming the facets there are', () {
      expect(
        () => grammar.parse({'colour': 'red'}),
        throwsA(
          isA<FormatException>().having(
            (e) => e.message,
            'message',
            allOf(
              contains('Unknown recipe match facet: "colour"'),
              contains('course, shelf, difficulty, ingredient, cook-by'),
            ),
          ),
        ),
      );
    });

    test('a nested value is refused rather than read as text', () {
      for (final nested in [
        {'not': 'main'},
        [
          ['main'],
        ],
      ]) {
        expect(
          () => grammar.parse({'course': nested}),
          throwsA(
            isA<FormatException>().having(
              (e) => e.message,
              'message',
              startsWith('Recipe match facet "course" takes a value'),
            ),
          ),
        );
      }
    });

    test('a facet\'s check refuses a value it does not know', () {
      expect(
        () => grammar.parse({'difficulty': 'medium'}),
        throwsFormatException,
      );
      expect(
        () => grammar.condition(
          values: {
            'difficulty': ['medium'],
          },
        ),
        throwsFormatException,
      );
    });

    test('a date takes a keyword or a {from, to} window, nothing else', () {
      expect(
        grammar.parse({'cook-by': 'this-week'}).date('cook-by')!.keyword,
        MatchDateKeyword.thisWeek,
      );
      final w = grammar
          .parse({
            'cook-by': {'from': '2026-12-01', 'to': '2026-12-24'},
          })
          .date('cook-by')!;
      expect(w.from, DateTime.utc(2026, 12, 1));
      expect(w.to, DateTime.utc(2026, 12, 24));
      expect(
        () => grammar.parse({'cook-by': 'someday'}),
        throwsFormatException,
      );
      expect(
        () => grammar.parse({'cook-by': <String, Object?>{}}),
        throwsFormatException,
      );
      expect(
        () => grammar.parse({
          'cook-by': {'since': '2026-12-01'},
        }),
        throwsFormatException,
      );
      expect(
        () => grammar.parse({
          'cook-by': {'from': '1st December'},
        }),
        throwsFormatException,
      );
      expect(() => grammar.parse({'cook-by': 3}), throwsFormatException);
    });
  });

  group('re-encoding', () {
    test('facets come out in the grammar\'s order, one value as a scalar', () {
      final c = grammar.parse({
        'cook-by': {'to': '2026-12-24'},
        'ingredient': ['egg'],
        'course': ['main', 'dessert'],
      });
      expect(c.toMap(), {
        'course': ['main', 'dessert'],
        'ingredient': 'egg',
        'cook-by': {'to': '2026-12-24'},
      });
      expect(c.toMap().keys, ['course', 'ingredient', 'cook-by']);
      expect(grammar.parse(c.toMap()).toMap(), c.toMap());
    });

    test('a built condition writes what a parsed one would', () {
      final built = grammar.condition(
        values: {
          'course': ['main'],
          'shelf': const [],
        },
        dates: {'cook-by': const MatchDateValue.keyword(MatchDateKeyword.none)},
      );
      expect(built.toMap(), {'course': 'main', 'cook-by': 'none'});
      expect(
        () => grammar.condition(
          values: {
            'cook-by': ['x'],
          },
        ),
        throwsArgumentError,
      );
    });

    test('an empty condition is empty and matches everything', () {
      final c = grammar.parse({});
      expect(c.isEmpty, isTrue);
      expect(c.toMap(), isEmpty);
      expect(matches(c, const {}), isTrue);
    });
  });

  group('lowering', () {
    test(
      'a facet lowers onto its property, a hierarchical one below paths',
      () {
        final c = grammar.parse({'shelf': 'baking', 'ingredient': 'egg'});
        expect(
          matches(c, {
            'shelf': 'baking/bread',
            'ingredients': ['flour', 'egg'],
          }),
          isTrue,
        );
        expect(
          matches(c, {
            'shelf': 'bakingtools',
            'ingredients': ['egg'],
          }),
          isFalse,
        );
        expect(
          matches(c, {'shelf': 'baking', 'ingredient': 'egg'}),
          isFalse,
          reason: 'the facet name is not the property',
        );
      },
    );

    test('overdue is before today and what the facet admits', () {
      final c = grammar.parse({'cook-by': 'overdue'});
      final today = DateTime.utc(2026, 12, 16);
      Map<String, Object?> recipe(DateTime cookBy, String state) => {
        'cookBy': cookBy,
        'state': state,
      };
      expect(
        matches(c, recipe(DateTime.utc(2026, 12, 15), 'planned'), today: today),
        isTrue,
      );
      expect(
        matches(c, recipe(DateTime.utc(2026, 12, 16), 'planned'), today: today),
        isFalse,
        reason: 'due today is not overdue',
      );
      expect(
        matches(c, recipe(DateTime.utc(2026, 12, 1), 'cooked'), today: today),
        isFalse,
        reason: 'a cooked recipe is never overdue',
      );
    });

    test('today, this-week (ISO, Monday-start) and this-month are windows '
        'around today, inclusive', () {
      final today = DateTime.utc(2026, 12, 16, 15, 30); // a Wednesday
      bool on(String keyword, DateTime day) => matches(
        grammar.parse({'cook-by': keyword}),
        {'cookBy': day},
        today: today,
      );
      expect(on('today', DateTime.utc(2026, 12, 16)), isTrue);
      expect(on('today', DateTime.utc(2026, 12, 17)), isFalse);
      expect(on('this-week', DateTime.utc(2026, 12, 14)), isTrue);
      expect(on('this-week', DateTime.utc(2026, 12, 20)), isTrue);
      expect(on('this-week', DateTime.utc(2026, 12, 21)), isFalse);
      expect(on('this-month', DateTime.utc(2026, 12, 1)), isTrue);
      expect(on('this-month', DateTime.utc(2026, 12, 31)), isTrue);
      expect(on('this-month', DateTime.utc(2027, 1, 1)), isFalse);
    });

    test('none matches only an unset date; a window is inclusive', () {
      final none = grammar.parse({'cook-by': 'none'});
      expect(matches(none, const {}), isTrue);
      expect(matches(none, {'cookBy': DateTime.utc(2026)}), isFalse);
      final window = grammar.parse({
        'cook-by': {'from': '2026-12-01', 'to': '2026-12-24'},
      });
      expect(matches(window, {'cookBy': DateTime.utc(2026, 12, 24)}), isTrue);
      expect(matches(window, {'cookBy': DateTime.utc(2026, 12, 25)}), isFalse);
    });

    test('every named facet is required (a conjunction)', () {
      final c = grammar.parse({'course': 'main', 'difficulty': 'hard'});
      expect(matches(c, {'course': 'main', 'difficulty': 'hard'}), isTrue);
      expect(matches(c, {'course': 'main', 'difficulty': 'easy'}), isFalse);
    });
  });

  test('item facets are the ones marked item', () {
    expect(grammar.parse({'course': 'main'}).hasItemFacets, isFalse);
    expect(grammar.parse({'ingredient': 'egg'}).hasItemFacets, isTrue);
    expect(grammar.parse({'cook-by': 'today'}).hasItemFacets, isTrue);
  });

  group('sort keys', () {
    const newest = MatchSortKey('newest', descending: true);
    const title = MatchSortKey('title', caseInsensitive: true);
    const keys = [newest, title];

    test('a key is parsed by name among a caller\'s keys', () {
      expect(MatchSortKey.parse('title', keys), same(title));
      expect(() => MatchSortKey.parse('oldest', keys), throwsFormatException);
    });

    test('a key\'s sorter carries its direction and case rule', () {
      final recipes = [
        {'id': 'a', 'title': 'banana bread', 'added': 2},
        {'id': 'b', 'title': 'Apple pie', 'added': 3},
        {'id': 'c', 'title': 'cherry tart'},
      ];
      List<String> ids(MatchSortKey key, String property) => [
        for (final r
            in key
                .sorter<Map<String, Object?>>(
                  value: (r) => r[property],
                  tieBreak: (r) => [r['id']! as String],
                )
                .sorted(recipes))
          r['id']! as String,
      ];
      expect(ids(newest, 'added'), [
        'b',
        'a',
        'c',
      ], reason: 'high to low, unset last');
      expect(ids(title, 'title'), [
        'b',
        'a',
        'c',
      ], reason: 'case does not decide');
    });
  });

  test('dates are written as yyyy-MM-dd and read as UTC midnight', () {
    expect(encodeMatchDate(DateTime.utc(26, 3, 4)), '0026-03-04');
    expect(decodeMatchDate('2026-03-04'), DateTime.utc(2026, 3, 4));
    expect(
      decodeMatchDate(DateTime.utc(2026, 3, 4, 9)),
      DateTime.utc(2026, 3, 4),
    );
    expect(() => decodeMatchDate('2026-3-4'), throwsFormatException);
  });
}
