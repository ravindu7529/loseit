import 'dart:convert';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:loseit/models/recipe.dart';
import 'package:loseit/services/recommender_rules.dart';

/// Replays shared/recommender_reference_cases.json (written by
/// backend/tools/make_recommender_reference_cases.py) through the Dart
/// mirror. Offline results must equal the backend's rule-based results.
void main() {
  final recipes = (jsonDecode(File('assets/data/recipes.json').readAsStringSync())
          as List)
      .map((e) => Recipe.fromJson(e as Map<String, dynamic>))
      .toList();
  final cases = (jsonDecode(
          File('../shared/recommender_reference_cases.json').readAsStringSync())
      as Map<String, dynamic>)['cases'] as List;

  for (var i = 0; i < cases.length; i++) {
    final c = cases[i] as Map<String, dynamic>;
    test('case $i: ${c['slot']} ${c['dietary_pref']} avoid=${c['avoid_items']}',
        () {
      final items = (c['avoid_items'] as List).cast<String>();
      final (tags, terms) = RecommenderRules.parseAvoidances(items);
      expect(tags.toList()..sort(), (c['allergen_tags'] as List).cast<String>());

      final budget = (c['budget'] as num).toDouble();
      final got = <String, double>{};
      final scores = <String, double>{};
      for (final r in recipes) {
        if (r.mealType != c['slot']) continue;
        if (!RecommenderRules.passesSafety(r,
            dietaryPref: c['dietary_pref'] as String,
            allergenTags: tags,
            avoidTerms: terms)) {
          continue;
        }
        final p = RecommenderRules.bestPortion(r.calories, budget);
        if (p == null) continue;
        got[r.id] = p;
        scores[r.id] = RecommenderRules.ruleBasedScore(r, p, budget);
      }
      final expected = (c['eligible'] as Map)
          .map((k, v) => MapEntry(k as String, (v as num).toDouble()));
      expect(got, expected);

      final byId = {for (final r in recipes) r.id: r};
      for (final t in (c['top'] as List).cast<Map<String, dynamic>>()) {
        final id = t['id'] as String;
        expect(scores[id], closeTo((t['score'] as num).toDouble(), 1e-6), reason: id);
        expect(
          RecommenderRules.reasons(byId[id]!,
              portion: got[id]!, budget: budget, spicePref: c['spice_pref'] as String),
          (t['reasons'] as List).cast<String>(),
          reason: id,
        );
      }
    });
  }
}
