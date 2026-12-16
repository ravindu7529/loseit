import 'package:flutter/foundation.dart';

/// Display names for the allergen vocabulary shared with the backend.
const Map<String, String> kAllergenLabels = {
  'fish': 'Fish',
  'shellfish': 'Shellfish',
  'mollusc': 'Molluscs',
  'egg': 'Egg',
  'dairy': 'Dairy',
  'gluten': 'Gluten',
  'peanut': 'Peanut',
  'tree_nut': 'Tree nuts',
  'soy': 'Soy',
  'sesame': 'Sesame',
  'mustard': 'Mustard',
  'coconut': 'Coconut',
};

/// One Sri Lankan recipe from the 300-item dataset.
///
/// Field names mirror the JSON keys produced by `backend/tools/build_recipe_dataset.py`
/// so the same file can be bundled as a Flutter asset and read by the
/// Python training pipeline without a translation layer.
@immutable
class Recipe {
  final String id;
  final String name;
  final String category;
  final String mainIngredient;
  final String dietaryTag;
  final String mealType;
  final String spiceLevel;
  final int calories;
  final double protein;
  final double carbs;
  final double fat;
  final double fiber;
  final int prepTimeMin;
  final int cookTimeMin;
  final int servings;
  final String keyIngredients;
  final String description;
  final String foodGroup;
  final String? imageUrl;
  final String? cookingSteps;
  final bool isGenerated;
  final int? noveltyScorePercent;
  final String? inspirationRecipe;

  /// Allergen tags derived from the ingredient list by the dataset builder
  /// (backend/tools/build_recipe_dataset.py). Used for zero-tolerance filtering.
  final List<String> allergens;
  final String dishFamily;

  /// 'pending', 'approved', 'needs_revision' or 'rejected'. Only a real,
  /// imported nutritionist review can set 'approved'.
  final String reviewStatus;
  final String? reviewer;
  final String? reviewedAt;

  /// 'curated' (from the recipe database) or 'composed' (made by the
  /// constrained composer).
  final String origin;
  final String nutritionConfidence;
  final int servingG;
  final String? ingredientsFull;
  final List<String> dataFlags;

  const Recipe({
    required this.id,
    required this.name,
    required this.category,
    required this.mainIngredient,
    required this.dietaryTag,
    required this.mealType,
    required this.spiceLevel,
    required this.calories,
    required this.protein,
    required this.carbs,
    required this.fat,
    required this.fiber,
    required this.prepTimeMin,
    required this.cookTimeMin,
    required this.servings,
    required this.keyIngredients,
    required this.description,
    required this.foodGroup,
    this.imageUrl,
    this.cookingSteps,
    this.isGenerated = false,
    this.noveltyScorePercent,
    this.inspirationRecipe,
    this.allergens = const [],
    this.dishFamily = 'other',
    this.reviewStatus = 'pending',
    this.reviewer,
    this.reviewedAt,
    this.origin = 'curated',
    this.nutritionConfidence = 'unknown',
    this.servingG = 0,
    this.ingredientsFull,
    this.dataFlags = const [],
  });

  bool get isApproved => reviewStatus == 'approved';
  bool get isComposed => origin == 'composed' || isGenerated;

  /// Badge text for the provenance of a recipe. Never claims approval that
  /// was not recorded.
  String get provenanceLabel {
    if (isComposed) return 'System-composed';
    if (isApproved) return 'Nutritionist-approved';
    if (reviewStatus == 'needs_revision') return 'Under revision';
    return 'Pending review';
  }

  /// Human-readable allergen names.
  List<String> get allergenLabels =>
      allergens.map((a) => kAllergenLabels[a] ?? a).toList();

  /// Ingredient lines for the detail screen: full list when present.
  List<String> get fullIngredientLines {
    final full = ingredientsFull;
    if (full == null || full.trim().isEmpty) return ingredientList;
    return full
        .split('\n')
        .map((l) => l.trim().replaceFirst(RegExp(r'^-\s*'), ''))
        .where((l) => l.isNotEmpty)
        .toList();
  }

  int get totalTimeMin => prepTimeMin + cookTimeMin;

  /// Comma-separated `Key_Ingredients` split into a display list.
  List<String> get ingredientList => keyIngredients
      .split(',')
      .map((e) => e.trim())
      .where((e) => e.isNotEmpty)
      .toList();

  /// Short badges shown on cards ("High protein", "Low fat", ...).
  /// Derived from the nutrition numbers rather than stored, so they stay
  /// consistent if the dataset is regenerated.
  List<String> get tags {
    final out = <String>[];
    if (isGenerated) {
      out.add('System-composed');
    }
    if (protein >= 20) {
      out.add('High protein');
    }
    if (fiber >= 4) {
      out.add('High fibre');
    }
    if (fat <= 8) {
      out.add('Low fat');
    }
    if (calories <= 200) {
      out.add('Light');
    }
    if (dietaryTag == 'Vegan') {
      out.add('Vegan');
    }
    return out.take(2).toList();
  }

  static double _toDouble(dynamic v) {
    if (v is num) return v.toDouble();
    return double.tryParse('$v') ?? 0;
  }

  static int _toInt(dynamic v) {
    if (v is num) return v.round();
    return int.tryParse('$v') ?? 0;
  }

  static List<String> _strings(dynamic v) =>
      v is List ? v.map((e) => '$e').toList() : const [];

  factory Recipe.fromJson(Map<String, dynamic> json) {
    final noveltyMap = json['novelty'] is Map ? (json['novelty'] as Map<String, dynamic>) : null;
    final review = json['Review'] is Map ? json['Review'] as Map : const {};
    return Recipe(
      id: json['Recipe_ID'] as String? ?? '',
      name: json['Recipe_Name'] as String? ?? 'Unnamed recipe',
      category: json['Category'] as String? ?? '',
      mainIngredient: json['Main_Ingredient'] as String? ?? '',
      dietaryTag: json['Dietary_Tag'] as String? ?? 'Non-Vegetarian',
      mealType: json['Meal_Type'] as String? ?? 'Lunch',
      spiceLevel: json['Spice_Level'] as String? ?? 'Medium',
      calories: _toInt(json['Calories_kcal']),
      protein: _toDouble(json['Protein_g']),
      carbs: _toDouble(json['Carbs_g']),
      fat: _toDouble(json['Fat_g']),
      fiber: _toDouble(json['Fiber_g']),
      prepTimeMin: _toInt(json['Prep_Time_Min']),
      cookTimeMin: _toInt(json['Cook_Time_Min']),
      servings: _toInt(json['Servings']),
      keyIngredients: json['Key_Ingredients'] as String? ?? '',
      description: json['Short_Description'] as String? ?? '',
      foodGroup: json['Food_Group'] as String? ?? '',
      imageUrl: json['Image_Url'] as String? ?? json['image_url'] as String? ?? json['Image'] as String?,
      cookingSteps: json['Cooking_Steps'] as String?,
      isGenerated: json['is_generated'] as bool? ?? false,
      noveltyScorePercent: noveltyMap != null ? (noveltyMap['novelty_score_percent'] as num?)?.toInt() : null,
      inspirationRecipe: noveltyMap != null ? noveltyMap['closest_inspiration'] as String? : null,
      allergens: _strings(json['Allergens']),
      dishFamily: json['Dish_Family'] as String? ?? 'other',
      reviewStatus: review['status'] as String? ?? 'pending',
      reviewer: review['reviewer'] as String?,
      reviewedAt: review['reviewed_at'] as String?,
      origin: json['Origin'] as String? ??
          ((json['is_generated'] as bool? ?? false) ? 'composed' : 'curated'),
      nutritionConfidence: json['Nutrition_Confidence'] as String? ?? 'unknown',
      servingG: _toInt(json['Serving_g']),
      ingredientsFull: json['Ingredients_Full'] as String?,
      dataFlags: _strings(json['Data_Flags']),
    );
  }

  Map<String, dynamic> toJson() => {
        'Recipe_ID': id,
        'Recipe_Name': name,
        'Category': category,
        'Main_Ingredient': mainIngredient,
        'Dietary_Tag': dietaryTag,
        'Meal_Type': mealType,
        'Spice_Level': spiceLevel,
        'Calories_kcal': calories,
        'Protein_g': protein,
        'Carbs_g': carbs,
        'Fat_g': fat,
        'Fiber_g': fiber,
        'Prep_Time_Min': prepTimeMin,
        'Cook_Time_Min': cookTimeMin,
        'Servings': servings,
        'Key_Ingredients': keyIngredients,
        'Short_Description': description,
        'Food_Group': foodGroup,
        'Image_Url': imageUrl,
        'Cooking_Steps': cookingSteps,
        'is_generated': isGenerated,
        'Allergens': allergens,
        'Dish_Family': dishFamily,
        'Review': {
          'status': reviewStatus,
          'reviewer': reviewer,
          'reviewed_at': reviewedAt,
        },
        'Origin': origin,
        'Nutrition_Confidence': nutritionConfidence,
        'Serving_g': servingG,
        'Ingredients_Full': ingredientsFull,
        'Data_Flags': dataFlags,
        'novelty': {
          'novelty_score_percent': noveltyScorePercent ?? 0,
          'closest_inspiration': inspirationRecipe ?? '',
        },
      };

  @override
  bool operator ==(Object other) => other is Recipe && other.id == id;

  @override
  int get hashCode => id.hashCode;
}

/// A recipe paired with the score that ranked it, plus where that score
/// came from. The UI surfaces the source so it is always honest about
/// whether the trained model or the offline fallback produced the list.
@immutable
class ScoredRecipe {
  final Recipe recipe;
  final double score;
  final ScoreSource source;

  /// Suggested portion (1.0, 0.75 or 0.5) that fits the meal-slot budget.
  final double portion;

  /// Plain-language reasons, strongest first (2-3 items).
  final List<String> reasons;

  const ScoredRecipe({
    required this.recipe,
    required this.score,
    required this.source,
    this.portion = 1.0,
    this.reasons = const [],
  });

  int get portionKcal => (recipe.calories * portion).round();

  ScoredRecipe copyWith({double? score}) => ScoredRecipe(
        recipe: recipe,
        score: score ?? this.score,
        source: source,
        portion: portion,
        reasons: reasons,
      );
}

enum ScoreSource {
  /// Scored by the trained MLP served from the FastAPI backend.
  trainedModel,

  /// Scored on-device by the rule-based fallback in `recipe_service.dart`.
  localFallback,
}

extension ScoreSourceLabel on ScoreSource {
  String get label => switch (this) {
        ScoreSource.trainedModel => 'AI PICK',
        ScoreSource.localFallback => 'OFFLINE',
      };

  String get description => switch (this) {
        ScoreSource.trainedModel =>
          'Ranked by the trained model on the Spice & Scale server.',
        ScoreSource.localFallback =>
          'Server unreachable - ranked on-device by the rule-based fallback.',
      };
}
