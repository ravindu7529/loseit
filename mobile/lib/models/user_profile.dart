import 'package:flutter/foundation.dart';

import '../services/energy_planner.dart';
import '../services/recommender_rules.dart';
import 'recipe.dart';

/// Values must match the strings the trained model was fitted on -
/// they are sent verbatim to the API and one-hot encoded there.
const List<String> kGenders = ['Male', 'Female', 'Other'];
const List<String> kActivityLevels = [
  'Sedentary',
  'Light',
  'Moderate',
  'Active',
  'Very Active',
];
const List<String> kDietaryPrefs = [
  'Non-Vegetarian',
  'Pescatarian',
  'Vegetarian',
  'Vegan',
];
const List<String> kSpicePrefs = ['Mild', 'Medium', 'Hot'];

const Map<String, double> kActivityMultiplier = EnergyPlanner.activityFactors;

const Map<String, String> kActivityBlurb = {
  'Sedentary': 'Office job, very little exercise',
  'Light': 'Light movement, 1-2 workouts/week',
  'Moderate': 'Daily movement, 3-4 workouts/week',
  'Active': 'Physical job or hard exercise most days',
  'Very Active': 'Hard physical work plus daily training',
};

/// Meal slots in display order, matching the planner's split.
const List<String> kMealSlots = ['Breakfast', 'Lunch', 'Dinner', 'Snack'];

/// Diets ranked from most to least restrictive. A recipe is eligible when
/// its tag rank is <= the user's preference rank. Used by the on-device
/// hard dietary filter, mirroring `DIET_RANK` in the backend.
const Map<String, int> kDietRank = {
  'Vegan': 0,
  'Vegetarian': 1,
  'Pescatarian': 2,
  'Non-Vegetarian': 3,
};

@immutable
class UserProfile {
  final String name;
  final String email;
  final int age;
  final String gender;
  final double heightCm;
  final double weightKg;
  final double targetWeightKg;
  final String activityLevel;
  final String dietaryPref;
  final String spicePref;
  final String allergies;

  /// The date the user wants to reach [targetWeightKg] by. Null only for
  /// profiles saved before timeline planning existed; see [goalDateOrDefault].
  final DateTime? goalDate;

  /// The user confirmed they accept an assertive (0.75-1 kg/week) pace.
  final bool acknowledgedAssertive;

  /// Correction to estimated maintenance energy learned by weekly
  /// re-planning from logged weights (kcal/day, capped by the planner).
  final double tdeeAdjustment;

  /// When re-planning last ran, so it happens at most once a week.
  final DateTime? lastReplanAt;

  // Safety screening (proposal section 3.5). Any "yes" means the app is
  // not suitable and the user is pointed to professional help instead.
  final bool isPregnantOrBreastfeeding;
  final bool hasEatingDisorder;
  final bool hasMedicalCondition;
  final bool acceptedDisclaimer;

  const UserProfile({
    this.name = 'Guest',
    this.email = '',
    required this.age,
    required this.gender,
    required this.heightCm,
    required this.weightKg,
    required this.targetWeightKg,
    required this.activityLevel,
    required this.dietaryPref,
    required this.spicePref,
    this.allergies = '',
    this.goalDate,
    this.acknowledgedAssertive = false,
    this.tdeeAdjustment = 0,
    this.lastReplanAt,
    this.isPregnantOrBreastfeeding = false,
    this.hasEatingDisorder = false,
    this.hasMedicalCondition = false,
    this.acceptedDisclaimer = false,
  });

  /// A neutral starting point for the profile form.
  factory UserProfile.initial() => const UserProfile(
        age: 25,
        gender: 'Male',
        heightCm: 175,
        weightKg: 80,
        targetWeightKg: 72,
        activityLevel: 'Moderate',
        dietaryPref: 'Non-Vegetarian',
        spicePref: 'Medium',
        allergies: '',
      );

  // ---------------------------------------------------------------
  // Nutrition maths. Every calorie number in the app comes from the
  // timeline-aware planner (services/energy_planner.dart), which mirrors
  // backend/planner.py and is documented in the report (RQ1).
  // ---------------------------------------------------------------

  /// Users must be adults (proposal scope: 18-65).
  static const int minAge = 18;

  /// Why the app should not plan for this person, or null if it may.
  String? get exclusionReason {
    if (age < minAge) {
      return 'Spice & Scale is for adults aged 18 and over.';
    }
    if (isPregnantOrBreastfeeding) {
      return 'Calorie restriction during pregnancy or breastfeeding needs '
          'supervision from your doctor or midwife.';
    }
    if (hasEatingDisorder) {
      return 'Calorie counting can be harmful with a current or past eating '
          'disorder. Please talk to a doctor or a specialist dietitian.';
    }
    if (hasMedicalCondition) {
      return 'Conditions such as diabetes or kidney disease need a diet '
          'planned by your doctor or a dietitian.';
    }
    return null;
  }

  bool get isExcluded => exclusionReason != null;

  PlannerProfile get plannerProfile => PlannerProfile(
        sex: gender,
        age: age,
        heightCm: heightCm,
        weightKg: weightKg,
        targetWeightKg: targetWeightKg,
        activityLevel: activityLevel,
      );

  /// The user's goal date, or (for legacy profiles with none) the date a
  /// steady 0.5 kg/week pace would reach the goal.
  DateTime goalDateOrDefault([DateTime? today]) {
    final now = EnergyPlanner.day(today ?? DateTime.now());
    final g = goalDate;
    if (g != null && EnergyPlanner.daysBetween(now, g) >= 1) {
      return EnergyPlanner.day(g);
    }
    final days = (weightToLose / 0.5 * 7).ceil();
    return now.add(Duration(days: days < 7 ? 7 : days));
  }

  /// The safe, timeline-aware plan for today.
  EnergyPlan energyPlan([DateTime? today]) {
    final now = today ?? DateTime.now();
    return EnergyPlanner.plan(
      plannerProfile,
      goalDateOrDefault(now),
      now,
      tdeeAdjustment: tdeeAdjustment,
      acknowledgedAssertive: acknowledgedAssertive,
    );
  }

  /// Mifflin-St Jeor resting energy (planner constants).
  double get bmr =>
      EnergyPlanner.mifflinStJeor(gender, age, heightCm, weightKg);

  /// Maintenance energy, including any re-planning correction.
  double get maintenanceCalories =>
      bmr * (kActivityMultiplier[activityLevel] ?? 1.2) + tdeeAdjustment;

  /// Today's safe daily target from the planner (never below the floor).
  double get dailyCalorieTarget => energyPlan().dailyTargetKcal.toDouble();

  /// Budget for one meal slot (Breakfast 25%, Lunch 35%, Dinner 30%,
  /// Snack 10% of the daily target).
  double mealTarget(String slot) =>
      energyPlan().mealTarget(slot).toDouble();

  /// A main meal (dinner slot, 30%) - used where no slot is known.
  double get perMealTarget => mealTarget('Dinner');

  double get bmi => weightKg / ((heightCm / 100) * (heightCm / 100));

  String get bmiCategory {
    final b = bmi;
    if (b < 18.5) return 'Underweight';
    if (b < 25) return 'Healthy';
    if (b < 30) return 'Overweight';
    return 'Obese';
  }

  double get weightToLose {
    final diff = weightKg - targetWeightKg;
    return diff < 0 ? 0 : diff;
  }

  /// Weeks until the plan's (possibly adjusted) goal date.
  int get estimatedWeeksToGoal {
    final now = DateTime.now();
    final days = EnergyPlanner.daysBetween(now, energyPlan(now).effectiveGoalDate);
    return days <= 0 ? 0 : (days / 7).ceil();
  }

  /// Macro split: 30% protein, 40% carbs, 30% fat, converted from kcal to
  /// grams (protein/carbs 4 kcal/g, fat 9 kcal/g).
  double get proteinTargetG => dailyCalorieTarget * 0.30 / 4;
  double get carbsTargetG => dailyCalorieTarget * 0.40 / 4;
  double get fatTargetG => dailyCalorieTarget * 0.30 / 9;

  /// Normalized list of foods and allergens to strictly avoid.
  List<String> get avoidList {
    if (allergies.trim().isEmpty) return const [];
    final set = <String>{};
    for (final raw in allergies.split(RegExp(r'[,;\n]'))) {
      final s = raw.trim().toLowerCase();
      if (s.isEmpty) continue;
      set.add(s);
      if (s.endsWith('ies') && s.length > 4) {
        set.add('${s.substring(0, s.length - 3)}y');
      } else if (s.endsWith('es') && s.length > 3) {
        set.add(s.substring(0, s.length - 2));
      } else if (s.endsWith('s') && s.length > 3) {
        set.add(s.substring(0, s.length - 1));
      }
    }
    return set.toList();
  }

  /// True when [recipeDietaryTag] is allowed for this user's preference.
  /// This is a hard filter, applied before any scoring - never learned.
  bool allowsDiet(String recipeDietaryTag) {
    final pref = kDietRank[dietaryPref] ?? 3;
    final tag = kDietRank[recipeDietaryTag] ?? 3;
    return tag <= pref;
  }

  /// What the user asked to avoid, split into allergen tags (checked against
  /// each recipe's derived Allergens, zero tolerance) and other terms
  /// (checked against the full ingredient text).
  (Set<String>, Set<String>) get avoidance =>
      RecommenderRules.parseAvoidances(avoidList);

  /// Hard safety filter: diet, allergens, avoided ingredients and recipes a
  /// reviewer rejected. Applied before any scoring, never learned.
  bool allowsRecipe(Recipe r) {
    final (tags, terms) = avoidance;
    return RecommenderRules.passesSafety(
      r,
      dietaryPref: dietaryPref,
      allergenTags: tags,
      avoidTerms: terms,
    );
  }

  UserProfile copyWith({
    String? name,
    String? email,
    int? age,
    String? gender,
    double? heightCm,
    double? weightKg,
    double? targetWeightKg,
    String? activityLevel,
    String? dietaryPref,
    String? spicePref,
    String? allergies,
    DateTime? goalDate,
    bool clearGoalDate = false,
    bool? acknowledgedAssertive,
    double? tdeeAdjustment,
    DateTime? lastReplanAt,
    bool? isPregnantOrBreastfeeding,
    bool? hasEatingDisorder,
    bool? hasMedicalCondition,
    bool? acceptedDisclaimer,
  }) {
    return UserProfile(
      name: name ?? this.name,
      email: email ?? this.email,
      age: age ?? this.age,
      gender: gender ?? this.gender,
      heightCm: heightCm ?? this.heightCm,
      weightKg: weightKg ?? this.weightKg,
      targetWeightKg: targetWeightKg ?? this.targetWeightKg,
      activityLevel: activityLevel ?? this.activityLevel,
      dietaryPref: dietaryPref ?? this.dietaryPref,
      spicePref: spicePref ?? this.spicePref,
      allergies: allergies ?? this.allergies,
      goalDate: clearGoalDate ? null : (goalDate ?? this.goalDate),
      acknowledgedAssertive:
          acknowledgedAssertive ?? this.acknowledgedAssertive,
      tdeeAdjustment: tdeeAdjustment ?? this.tdeeAdjustment,
      lastReplanAt: lastReplanAt ?? this.lastReplanAt,
      isPregnantOrBreastfeeding:
          isPregnantOrBreastfeeding ?? this.isPregnantOrBreastfeeding,
      hasEatingDisorder: hasEatingDisorder ?? this.hasEatingDisorder,
      hasMedicalCondition: hasMedicalCondition ?? this.hasMedicalCondition,
      acceptedDisclaimer: acceptedDisclaimer ?? this.acceptedDisclaimer,
    );
  }

  Map<String, dynamic> toJson() => {
        'name': name,
        'email': email,
        'age': age,
        'gender': gender,
        'height_cm': heightCm,
        'weight_kg': weightKg,
        'target_weight_kg': targetWeightKg,
        'activity_level': activityLevel,
        'dietary_pref': dietaryPref,
        'spice_pref': spicePref,
        'allergies': allergies,
        if (goalDate != null) 'goal_date': EnergyPlanner.iso(goalDate!),
        'acknowledged_assertive': acknowledgedAssertive,
        'tdee_adjustment': tdeeAdjustment,
        if (lastReplanAt != null)
          'last_replan_at': lastReplanAt!.toIso8601String(),
        'screening': {
          'pregnant_or_breastfeeding': isPregnantOrBreastfeeding,
          'eating_disorder': hasEatingDisorder,
          'medical_condition': hasMedicalCondition,
          'accepted_disclaimer': acceptedDisclaimer,
        },
      };

  /// The exact payload shape `POST /recommend` expects.
  Map<String, dynamic> toApiRequest({int topN = 30, String? mealType}) => {
        'age': age,
        'gender': gender,
        'height_cm': heightCm,
        'weight_kg': weightKg,
        'activity_level': activityLevel,
        'dietary_pref': dietaryPref,
        'spice_pref': spicePref,
        'allergies': allergies,
        'avoid_ingredients': avoidList,
        'allergens': avoidance.$1.toList()..sort(),
        'top_n': topN,
        'meal_type': ?mealType,
        'target_weight_kg': targetWeightKg,
        'goal_date': EnergyPlanner.iso(goalDateOrDefault()),
        'acknowledged_assertive': acknowledgedAssertive,
        'tdee_adjustment': tdeeAdjustment,
      };

  factory UserProfile.fromJson(Map<String, dynamic> json) {
    double d(String k, double fallback) {
      final v = json[k];
      if (v is num) return v.toDouble();
      return double.tryParse('$v') ?? fallback;
    }

    String s(String k, String fallback, List<String> allowed) {
      final v = json[k];
      return (v is String && allowed.contains(v)) ? v : fallback;
    }

    final screening = json['screening'] is Map
        ? (json['screening'] as Map).cast<String, dynamic>()
        : const <String, dynamic>{};

    return UserProfile(
      name: json['name'] as String? ?? 'Guest',
      email: json['email'] as String? ?? '',
      age: (json['age'] as num?)?.round() ?? 25,
      gender: s('gender', 'Male', kGenders),
      heightCm: d('height_cm', 175),
      weightKg: d('weight_kg', 80),
      targetWeightKg: d('target_weight_kg', 72),
      activityLevel: s('activity_level', 'Moderate', kActivityLevels),
      dietaryPref: s('dietary_pref', 'Non-Vegetarian', kDietaryPrefs),
      spicePref: s('spice_pref', 'Medium', kSpicePrefs),
      allergies: json['allergies'] as String? ?? '',
      goalDate: DateTime.tryParse('${json['goal_date'] ?? ''}'),
      acknowledgedAssertive: json['acknowledged_assertive'] == true,
      tdeeAdjustment: d('tdee_adjustment', 0),
      lastReplanAt: DateTime.tryParse('${json['last_replan_at'] ?? ''}'),
      isPregnantOrBreastfeeding: screening['pregnant_or_breastfeeding'] == true,
      hasEatingDisorder: screening['eating_disorder'] == true,
      hasMedicalCondition: screening['medical_condition'] == true,
      acceptedDisclaimer: screening['accepted_disclaimer'] == true,
    );
  }
}
