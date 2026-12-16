import '../models/recipe.dart';

/// On-device mirror of `backend/recommender.py`, used when the backend is
/// unreachable. Same hard constraints, same rule-based baseline and the
/// same reason wording, so offline results are the backend's rule-based
/// ranking, never a looser one.
class RecommenderRules {
  RecommenderRules._();

  static const double slotTolerance = 0.15;
  static const List<double> portions = [1.0, 0.75, 0.5];
  static const Map<String, int> dietRank = {
    'Vegan': 0,
    'Vegetarian': 1,
    'Pescatarian': 2,
    'Non-Vegetarian': 3,
  };
  static const Map<String, int> spiceRank = {'Mild': 0, 'Medium': 1, 'Hot': 2};

  /// Words people type -> allergen tags (kept identical to the backend).
  static const Map<String, List<String>> allergenSynonyms = {
    'fish': ['fish'], 'sprat': ['fish'], 'tuna': ['fish'], 'maldive': ['fish'],
    'shellfish': ['shellfish', 'mollusc'],
    'seafood': ['fish', 'shellfish', 'mollusc'],
    'prawn': ['shellfish'], 'shrimp': ['shellfish'], 'crab': ['shellfish'],
    'crustacean': ['shellfish'], 'mollusc': ['mollusc'],
    'cuttlefish': ['mollusc'], 'squid': ['mollusc'],
    'egg': ['egg'],
    'dairy': ['dairy'], 'milk': ['dairy'], 'lactose': ['dairy'],
    'curd': ['dairy'], 'yogurt': ['dairy'], 'yoghurt': ['dairy'],
    'ghee': ['dairy'], 'butter': ['dairy'], 'cheese': ['dairy'],
    'gluten': ['gluten'], 'wheat': ['gluten'], 'flour': ['gluten'],
    'peanut': ['peanut'], 'groundnut': ['peanut'],
    'nut': ['peanut', 'tree_nut'], 'tree nut': ['tree_nut'],
    'tree_nut': ['tree_nut'], 'cashew': ['tree_nut'], 'almond': ['tree_nut'],
    'soy': ['soy'], 'soya': ['soy'], 'tofu': ['soy'],
    'sesame': ['sesame'], 'gingelly': ['sesame'],
    'mustard': ['mustard'],
    'coconut': ['coconut'], 'pol': ['coconut'],
  };

  static String singular(String t) {
    if (t.endsWith('ies') && t.length > 4) return '${t.substring(0, t.length - 3)}y';
    if (t.endsWith('es') && t.length > 3 && !t.endsWith('ces')) {
      return t.substring(0, t.length - 2);
    }
    if (t.endsWith('s') && t.length > 3) return t.substring(0, t.length - 1);
    return t;
  }

  /// Splits what the user typed into (allergen tags, other avoid terms).
  static (Set<String>, Set<String>) parseAvoidances(Iterable<String> items) {
    final tags = <String>{};
    final terms = <String>{};
    for (final raw in items) {
      final t = raw.trim().toLowerCase();
      if (t.isEmpty) continue;
      final key = allergenSynonyms.containsKey(t) ? t : singular(t);
      final mapped = allergenSynonyms[key];
      if (mapped != null) {
        tags.addAll(mapped);
      } else {
        terms
          ..add(t)
          ..add(singular(t));
      }
    }
    return (tags, terms);
  }

  static String searchText(Recipe r) => [
        r.name,
        r.mainIngredient,
        r.keyIngredients,
        r.ingredientsFull ?? '',
      ].join(' ').toLowerCase();

  /// Diet, allergen, avoid-term and review checks (everything except energy).
  static bool passesSafety(
    Recipe r, {
    required String dietaryPref,
    required Set<String> allergenTags,
    required Set<String> avoidTerms,
  }) {
    if ((dietRank[r.dietaryTag] ?? 3) > (dietRank[dietaryPref] ?? 3)) return false;
    if (r.allergens.any(allergenTags.contains)) return false;
    if (avoidTerms.isNotEmpty) {
      final text = searchText(r);
      for (final term in avoidTerms) {
        if (RegExp('\\b${RegExp.escape(term)}').hasMatch(text)) return false;
      }
    }
    if (r.reviewStatus == 'rejected') return false;
    return true;
  }

  /// Largest of full / 3/4 / 1/2 portion that fits [budget] (+15 %), or null.
  static double? bestPortion(num kcal, double budget) {
    final limit = budget * (1 + slotTolerance);
    for (final p in portions) {
      if (kcal * p <= limit) return p;
    }
    return null;
  }

  static double calorieFit(double portionKcal, double budget) =>
      (1 - (portionKcal - budget).abs() / budget).clamp(0.0, 1.0);

  /// Same formula as `rule_based_score` in the backend (0-100 scale).
  static double ruleBasedScore(Recipe r, double portion, double budget) {
    final fit = calorieFit(r.calories * portion, budget);
    final protein = (r.protein * portion).clamp(0.0, 40.0);
    return fit * 100 * 0.7 + protein * 0.75;
  }

  static String _portionText(double p) => p == 0.75 ? '¾' : p == 0.5 ? '½' : 'full';

  /// Up to three reasons, strongest first. Wording matches the backend.
  static List<String> reasons(
    Recipe r, {
    required double portion,
    required double budget,
    required String spicePref,
  }) {
    final out = <(double, String)>[];
    final slot = r.mealType.toLowerCase();
    final kcal = r.calories * portion;
    final protein = r.protein * portion;
    final perKcal = r.calories <= 0 ? 0.0 : 100 / r.calories;
    final fit = calorieFit(kcal, budget);
    if (portion < 1) {
      out.add((3.0, 'A ${_portionText(portion)} portion (${kcal.round()} kcal) '
          'keeps you within your $slot budget'));
    } else if (fit >= 0.8) {
      out.add((2.5, 'Fits your $slot budget: ${kcal.round()} of ${budget.round()} kcal'));
    } else if (kcal < budget) {
      out.add((1.0, 'Light option: ${kcal.round()} kcal leaves room in your $slot budget'));
    }
    if (protein >= 20) {
      out.add((2.2, 'High in protein (${protein.round()} g) to keep you full'));
    } else if (r.protein * perKcal >= 6) {
      out.add((1.6, 'Good protein for its calories'));
    }
    if (r.fiber * perKcal >= 1.5) out.add((1.5, 'Rich in fibre for its calories'));
    if (r.servingG > 0 && r.calories / r.servingG <= 1.0) {
      out.add((1.4, 'Low energy density: a filling plate for fewer calories'));
    }
    if (r.spiceLevel == spicePref) {
      out.add((1.2, 'Matches your ${spicePref.toLowerCase()} spice preference'));
    }
    if (r.totalTimeMin <= 25) {
      out.add((0.8, 'Quick: ready in about ${r.totalTimeMin} minutes'));
    }
    out.sort((a, b) => b.$1.compareTo(a.$1));
    final texts = out.take(3).map((e) => e.$2).toList();
    return texts.isEmpty ? ['Suits your $slot calorie budget'] : texts;
  }
}
