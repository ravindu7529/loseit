import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:provider/provider.dart';

import '../models/recipe.dart';
import '../services/recommender_rules.dart';
import '../state/app_state.dart';
import '../widgets/common.dart';

/// Food details: a full-bleed photo with a sheet overlapping it, chips,
/// the name, a kcal row, three macro rings, then provenance, swap,
/// ingredients and method. Save / Add meal stay pinned at the bottom.
class RecipeDetailsScreen extends StatelessWidget {
  const RecipeDetailsScreen({super.key, required this.recipe, this.heroTag});

  final Recipe recipe;

  /// Shared-element tag of the photo the user tapped, if any.
  final Object? heroTag;

  static const double _imageHeight = 360;

  Future<void> _logMeal(BuildContext context, AppState state) async {
    HapticFeedback.mediumImpact();
    await state.logMeal(recipe);
    if (!context.mounted) return;
    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(
        content: Text(
          '${recipe.name} logged - ${state.caloriesRemainingToday} kcal left today',
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final state = context.watch<AppState>();
    final p = context.palette;
    final t = context.type;
    final isFav = state.isFavourite(recipe.id);
    final slotBudget = state.profile.mealTarget(recipe.mealType);
    final top = MediaQuery.paddingOf(context).top;
    final bottom = MediaQuery.viewPaddingOf(context).bottom;

    final kcal = recipe.calories <= 0 ? 1 : recipe.calories;
    double share(double grams, int kcalPerG) =>
        ((grams * kcalPerG) / kcal).clamp(0.0, 1.0);

    return AnnotatedRegion<SystemUiOverlayStyle>(
      // Light status-bar icons over the photo.
      value: SystemUiOverlayStyle.light.copyWith(
        statusBarColor: Colors.transparent,
        systemNavigationBarColor: Colors.transparent,
        systemNavigationBarIconBrightness: p.isDark
            ? Brightness.light
            : Brightness.dark,
      ),
      child: Scaffold(
        body: Stack(
          children: [
            // --- Photo ---------------------------------------------------
            Positioned(
              top: 0,
              left: 0,
              right: 0,
              height: _imageHeight,
              child: RecipeThumbnail(
                recipe: recipe,
                height: _imageHeight,
                borderRadius: BorderRadius.zero,
                heroTag: heroTag,
              ),
            ),

            // --- Sheet over the photo -----------------------------------
            CustomScrollView(
              slivers: [
                const SliverToBoxAdapter(
                  child: SizedBox(height: _imageHeight - Radii.sheet),
                ),
                SliverToBoxAdapter(
                  child: Container(
                    decoration: ShapeDecoration(
                      color: p.background,
                      shape: const RoundedSuperellipseBorder(
                        borderRadius: Radii.sheetTop,
                      ),
                    ),
                    padding: EdgeInsets.fromLTRB(
                      Space.screen,
                      0,
                      Space.screen,
                      Space.s24 + 80 + bottom,
                    ),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        const SheetHandle(),
                        const SizedBox(height: Space.s8),
                        Wrap(
                          spacing: Space.s8,
                          runSpacing: Space.s8,
                          children: [
                            TagChip(label: recipe.dietaryTag, dense: true),
                            TagChip(label: recipe.mealType, dense: true),
                            if (recipe.spiceLevel.isNotEmpty)
                              TagChip(
                                label: recipe.spiceLevel,
                                dense: true,
                                icon: AppIcons.flame,
                              ),
                          ],
                        ),
                        const SizedBox(height: Space.s16),
                        Semantics(
                          header: true,
                          child: Text(recipe.name, style: t.display),
                        ),
                        const SizedBox(height: Space.s12),
                        _FactsRow(recipe: recipe),
                        const SizedBox(height: Space.s24),
                        Row(
                          children: [
                            Expanded(
                              child: MacroRingTile(
                                label: 'Protein',
                                grams: recipe.protein,
                                share: share(recipe.protein, 4),
                                color: p.protein,
                              ),
                            ),
                            const SizedBox(width: Space.s12),
                            Expanded(
                              child: MacroRingTile(
                                label: 'Carbs',
                                grams: recipe.carbs,
                                share: share(recipe.carbs, 4),
                                color: p.carbs,
                              ),
                            ),
                            const SizedBox(width: Space.s12),
                            Expanded(
                              child: MacroRingTile(
                                label: 'Fat',
                                grams: recipe.fat,
                                share: share(recipe.fat, 9),
                                color: p.fat,
                              ),
                            ),
                          ],
                        ),
                        const SizedBox(height: Space.s16),
                        NoticeBanner(
                          icon: AppIcons.target,
                          tone: Tone.accent,
                          message: _budgetFit(
                            recipe.calories,
                            slotBudget,
                            recipe.mealType,
                          ),
                        ),
                        const SizedBox(height: Space.s12),

                        // --- Provenance, allergens, data quality ----------
                        SurfaceCard(
                          key: const ValueKey('recipe_provenance'),
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              Wrap(
                                spacing: Space.s8,
                                runSpacing: Space.s8,
                                children: [
                                  ProvenanceBadge(recipe: recipe, dense: false),
                                  if (recipe.servingG > 0)
                                    StatusPill(
                                      '1 serving ≈ ${recipe.servingG} g',
                                    ),
                                ],
                              ),
                              const SizedBox(height: Space.s12),
                              Text(
                                recipe.allergens.isEmpty
                                    ? 'No common allergens found in the ingredient list.'
                                    : 'Contains: ${recipe.allergenLabels.join(', ')}',
                                style: t.body.copyWith(
                                  fontWeight: FontWeight.w500,
                                ),
                              ),
                              const SizedBox(height: Space.s4),
                              Text(_nutritionNote(recipe), style: t.caption),
                            ],
                          ),
                        ),

                        if (recipe.isGenerated) ...[
                          const SizedBox(height: Space.s12),
                          _ComposedCard(recipe: recipe),
                        ],

                        const SizedBox(height: Space.s12),
                        _HealthierSwapCard(recipe: recipe),

                        const SizedBox(height: Space.s32),
                        SectionHeader(title: 'Ingredients'),
                        const SizedBox(height: Space.s12),
                        SurfaceCard(
                          padding: const EdgeInsets.symmetric(
                            horizontal: Space.s20,
                            vertical: Space.s8,
                          ),
                          child: Column(
                            children: [
                              for (
                                var i = 0;
                                i < recipe.fullIngredientLines.length;
                                i++
                              ) ...[
                                if (i > 0) Divider(color: p.hairline),
                                Padding(
                                  padding: const EdgeInsets.symmetric(
                                    vertical: Space.s12,
                                  ),
                                  child: Row(
                                    children: [
                                      Container(
                                        width: Sizes.dot,
                                        height: Sizes.dot,
                                        decoration: BoxDecoration(
                                          color: p.accent,
                                          shape: BoxShape.circle,
                                        ),
                                      ),
                                      const SizedBox(width: Space.s12),
                                      Expanded(
                                        child: Text(
                                          _capitalise(
                                            recipe.fullIngredientLines[i],
                                          ),
                                          style: t.body,
                                        ),
                                      ),
                                    ],
                                  ),
                                ),
                              ],
                            ],
                          ),
                        ),

                        if (recipe.cookingSteps != null &&
                            recipe.cookingSteps!.trim().isNotEmpty) ...[
                          const SizedBox(height: Space.s32),
                          SectionHeader(title: 'Method'),
                          const SizedBox(height: Space.s12),
                          _Steps(
                            steps: recipe.cookingSteps!
                                .split('\n')
                                .map((s) => s.trim())
                                .where((s) => s.isNotEmpty)
                                .toList(),
                          ),
                        ],

                        const SizedBox(height: Space.s32),
                        SectionHeader(title: 'About this dish'),
                        const SizedBox(height: Space.s12),
                        if (recipe.description.isNotEmpty) ...[
                          Text(recipe.description, style: t.bodySecondary),
                          const SizedBox(height: Space.s16),
                        ],
                        GroupedSection(
                          children: [
                            SettingsRow(
                              title: 'Category',
                              value: recipe.category,
                            ),
                            SettingsRow(
                              title: 'Food group',
                              value: recipe.foodGroup,
                            ),
                            SettingsRow(
                              title: 'Main ingredient',
                              value: recipe.mainIngredient,
                            ),
                            SettingsRow(
                              title: 'Prep / cook',
                              value:
                                  '${recipe.prepTimeMin} / ${recipe.cookTimeMin} min',
                            ),
                            SettingsRow(
                              title: 'Fibre',
                              value: '${recipe.fiber.toStringAsFixed(1)} g',
                            ),
                            SettingsRow(title: 'Recipe ID', value: recipe.id),
                          ],
                        ),
                      ],
                    ),
                  ),
                ),
              ],
            ),

            // --- Floating top buttons -----------------------------------
            Positioned(
              top: top + Space.s8,
              left: Space.screen,
              right: Space.screen,
              child: Row(
                children: [
                  CircleIconButton(
                    icon: AppIcons.back,
                    tooltip: 'Back',
                    background: p.onImage,
                    foreground: p.onImageInk,
                    onPressed: () => Navigator.of(context).maybePop(),
                  ),
                  const Spacer(),
                  CircleIconButton(
                    icon: isFav ? AppIcons.heartFilled : AppIcons.heart,
                    tooltip: isFav
                        ? 'Remove from favourites'
                        : 'Save to favourites',
                    background: p.onImage,
                    foreground: isFav ? p.carbs : p.onImageInk,
                    onPressed: () {
                      HapticFeedback.selectionClick();
                      state.toggleFavourite(recipe.id);
                    },
                  ),
                ],
              ),
            ),

            // --- Pinned actions -----------------------------------------
            Positioned(
              left: 0,
              right: 0,
              bottom: 0,
              child: DecoratedBox(
                decoration: BoxDecoration(
                  gradient: LinearGradient(
                    begin: Alignment.topCenter,
                    end: Alignment.bottomCenter,
                    colors: [p.background.withValues(alpha: 0), p.background],
                    stops: const [0, 0.35],
                  ),
                ),
                child: Padding(
                  padding: EdgeInsets.fromLTRB(
                    Space.screen,
                    Space.s24,
                    Space.screen,
                    Space.s12 + bottom,
                  ),
                  child: Row(
                    children: [
                      Expanded(
                        child: AppButton.secondary(
                          key: const ValueKey('recipe_favourite_button'),
                          label: isFav ? 'Saved' : 'Save',
                          icon: isFav ? AppIcons.heartFilled : AppIcons.heart,
                          onPressed: () {
                            HapticFeedback.selectionClick();
                            state.toggleFavourite(recipe.id);
                          },
                        ),
                      ),
                      const SizedBox(width: Space.s12),
                      Expanded(
                        flex: 2,
                        child: AppButton(
                          key: const ValueKey('recipe_log_button'),
                          label: 'Add meal',
                          icon: AppIcons.add,
                          onPressed: () => _logMeal(context, state),
                        ),
                      ),
                    ],
                  ),
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }

  static String _budgetFit(int calories, double budget, String slot) {
    final meal = slot.toLowerCase();
    final delta = calories - budget;
    if (delta.abs() <= budget * 0.1) {
      return 'One serving lands close to your ${budget.round()} kcal $meal budget.';
    }
    if (delta > 0) {
      final portion = RecommenderRules.bestPortion(calories, budget);
      return portion == null
          ? 'One serving is ${delta.round()} kcal over your ${budget.round()} kcal '
                '$meal budget, even at half a portion. Keep it for an occasional treat.'
          : 'One serving is ${delta.round()} kcal over your ${budget.round()} kcal '
                '$meal budget. A ${portion == 1.0
                    ? 'full'
                    : portion == 0.75
                    ? '¾'
                    : '½'} '
                'portion (${(calories * portion).round()} kcal) fits.';
    }
    return 'One serving is ${delta.abs().round()} kcal under your ${budget.round()} '
        'kcal $meal budget, leaving room for a side.';
  }

  static String _nutritionNote(Recipe r) {
    final base = r.nutritionConfidence == 'unknown'
        ? 'Nutrition values as supplied with the recipe.'
        : 'Nutrition is calculated from the ingredient quantities'
              '${r.nutritionConfidence == 'high' ? '' : ' (some quantities estimated)'}.';
    return r.isApproved
        ? '$base Reviewed by ${r.reviewer ?? 'a nutritionist'}.'
        : '$base Values are estimates and have not yet been checked by a nutritionist.';
  }

  static String _capitalise(String s) =>
      s.isEmpty ? s : '${s[0].toUpperCase()}${s.substring(1)}';
}

class _FactsRow extends StatelessWidget {
  const _FactsRow({required this.recipe});
  final Recipe recipe;

  @override
  Widget build(BuildContext context) {
    final t = context.type;
    final p = context.palette;
    Widget fact(IconData icon, Widget value) => Row(
      mainAxisSize: MainAxisSize.min,
      children: [
        Icon(icon, size: IconSizes.small, color: p.textSecondary),
        const SizedBox(width: Space.s4),
        value,
      ],
    );
    return Semantics(
      label:
          '${recipe.calories} kilocalories, ${recipe.totalTimeMin} minutes, '
          '${recipe.servings} servings',
      child: ExcludeSemantics(
        child: Wrap(
          spacing: Space.s20,
          runSpacing: Space.s8,
          crossAxisAlignment: WrapCrossAlignment.center,
          children: [
            fact(
              AppIcons.flame,
              Row(
                mainAxisSize: MainAxisSize.min,
                crossAxisAlignment: CrossAxisAlignment.baseline,
                textBaseline: TextBaseline.alphabetic,
                children: [
                  AnimatedNumber(value: recipe.calories, style: t.number(20)),
                  const SizedBox(width: Space.s4),
                  Text('kcal', style: t.unit()),
                ],
              ),
            ),
            fact(
              AppIcons.clock,
              Text('${recipe.totalTimeMin} min', style: t.bodySecondary),
            ),
            fact(
              AppIcons.users,
              Text('${recipe.servings} servings', style: t.bodySecondary),
            ),
          ],
        ),
      ),
    );
  }
}

class _Steps extends StatelessWidget {
  const _Steps({required this.steps});
  final List<String> steps;

  @override
  Widget build(BuildContext context) {
    final t = context.type;
    final p = context.palette;
    return SurfaceCard(
      child: Column(
        children: [
          for (var i = 0; i < steps.length; i++)
            Padding(
              padding: EdgeInsets.only(
                bottom: i == steps.length - 1 ? 0 : Space.s16,
              ),
              child: Row(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Container(
                    width: 28,
                    height: 28,
                    alignment: Alignment.center,
                    decoration: BoxDecoration(
                      color: p.surfaceMuted,
                      shape: BoxShape.circle,
                    ),
                    child: Text(
                      '${i + 1}',
                      style: t.caption.copyWith(
                        color: p.textPrimary,
                        fontFeatures: AppType.tabular,
                      ),
                    ),
                  ),
                  const SizedBox(width: Space.s12),
                  Expanded(child: Text(steps[i], style: t.body)),
                ],
              ),
            ),
        ],
      ),
    );
  }
}

class _ComposedCard extends StatelessWidget {
  const _ComposedCard({required this.recipe});
  final Recipe recipe;

  @override
  Widget build(BuildContext context) {
    final t = context.type;
    final p = context.palette;
    return SurfaceCard(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Container(
                width: 40,
                height: 40,
                decoration: BoxDecoration(color: p.ink, shape: BoxShape.circle),
                child: Icon(
                  AppIcons.sparkle,
                  color: p.accent,
                  size: IconSizes.inline,
                ),
              ),
              const SizedBox(width: Space.s12),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      'Composed for your meal budget',
                      style: t.body.copyWith(fontWeight: FontWeight.w500),
                    ),
                    Text(
                      'Novelty: ${recipe.noveltyScorePercent ?? 0}% different from the closest database recipe',
                      style: t.caption,
                    ),
                  ],
                ),
              ),
            ],
          ),
          if (recipe.inspirationRecipe != null) ...[
            const SizedBox(height: Space.s12),
            NoticeBanner(
              icon: AppIcons.lightbulb,
              message: 'Closest database recipe: ${recipe.inspirationRecipe}',
            ),
          ],
        ],
      ),
    );
  }
}

/// A deterministic, rule-derived "healthier swap" suggestion.
///
/// This is explicitly NOT model output - it is a documented lookup based
/// on the recipe's own ingredients, so the app never presents a made-up
/// nutritional claim as if a model produced it.
class _HealthierSwapCard extends StatelessWidget {
  const _HealthierSwapCard({required this.recipe});

  final Recipe recipe;

  /// ingredient trigger -> (swap, rationale)
  static const List<(String, String, String, String)> _swaps = [
    (
      'coconut milk',
      'Full-fat coconut milk',
      'Light coconut milk + cashew paste',
      'Cuts saturated fat by roughly half while keeping the creamy '
          'mouthfeel of a traditional curry.',
    ),
    (
      'white rice',
      'White rice',
      'Red or samba rice',
      'More fibre and a lower glycaemic load, so you stay full longer '
          'on the same portion.',
    ),
    (
      'rice',
      'Polished rice',
      'Red rice or kurakkan',
      'Swapping to unpolished grain adds fibre and slows the '
          'blood-sugar spike after a meal.',
    ),
    (
      'sugar',
      'Refined sugar',
      'Kithul treacle, used sparingly',
      'Traditional, lower on the glycaemic index, and you need less of '
          'it for the same sweetness.',
    ),
    (
      'oil',
      'Deep frying',
      'Air-fry or shallow-fry',
      'Removes most of the added cooking oil without changing the '
          'spice profile.',
    ),
  ];

  (String, String, String)? _findSwap() {
    final haystack =
        '${recipe.keyIngredients} ${recipe.category} ${recipe.name}'
            .toLowerCase();
    for (final (trigger, from, to, why) in _swaps) {
      if (haystack.contains(trigger)) return (from, to, why);
    }
    if (recipe.fat > 18) {
      return (
        'Generous oil / coconut',
        'Half the oil, finish with lime',
        'Fat is the densest source of calories - halving it here saves '
            'roughly 80-100 kcal per serving.',
      );
    }
    if (recipe.protein < 10) {
      return (
        'As written',
        'Add an egg, dhal or soya',
        'This dish is light on protein; adding some improves satiety '
            'and helps protect muscle in a deficit.',
      );
    }
    return null;
  }

  @override
  Widget build(BuildContext context) {
    final swap = _findSwap();
    if (swap == null) return const SizedBox.shrink();
    final (from, to, why) = swap;
    final t = context.type;
    final p = context.palette;

    return SurfaceCard(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Icon(AppIcons.leaf, size: IconSizes.inline, color: p.success),
              const SizedBox(width: Space.s8),
              Text('Healthier swap', style: t.headline),
            ],
          ),
          const SizedBox(height: Space.s16),
          Row(
            children: [
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text('Traditional', style: t.caption),
                    const SizedBox(height: Space.s4),
                    Text(from, style: t.body.copyWith(color: p.textSecondary)),
                  ],
                ),
              ),
              Padding(
                padding: const EdgeInsets.symmetric(horizontal: Space.s12),
                child: Icon(
                  AppIcons.forward,
                  size: IconSizes.small,
                  color: p.textTertiary,
                ),
              ),
              Expanded(
                child: Container(
                  padding: const EdgeInsets.all(Space.s12),
                  decoration: ShapeDecoration(
                    color: p.accent,
                    shape: Radii.smooth(Radii.tile),
                  ),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        'Lighter choice',
                        style: t.caption.copyWith(color: p.onAccent),
                      ),
                      const SizedBox(height: Space.s4),
                      Text(
                        to,
                        style: t.body.copyWith(
                          color: p.onAccent,
                          fontWeight: FontWeight.w500,
                        ),
                      ),
                    ],
                  ),
                ),
              ),
            ],
          ),
          const SizedBox(height: Space.s12),
          Text(why, style: t.caption),
        ],
      ),
    );
  }
}
