import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:intl/intl.dart';
import 'package:provider/provider.dart';

import '../models/recipe.dart';
import '../models/tracking.dart';
import '../state/app_state.dart';
import '../widgets/ai_recipe_generator_sheet.dart';
import '../widgets/charts.dart';
import '../widgets/common.dart';
import '../widgets/plan_widgets.dart';
import 'log_meal_sheet.dart';
import 'profile_setup_screen.dart';
import 'progress_screen.dart';
import 'recipe_details_screen.dart';

/// Today at a glance: calories, macros, meals by slot, goal timeline,
/// weight trend and the top recommendation for the current meal slot.
class DashboardScreen extends StatelessWidget {
  const DashboardScreen({
    super.key,
    this.onSeeAllRecipes,
    this.onBrowseRecipes,
  });

  final VoidCallback? onSeeAllRecipes;

  /// Opens the Recipes tab, optionally on a category or with search focused.
  final void Function({String? filter, bool search})? onBrowseRecipes;

  @override
  Widget build(BuildContext context) {
    final state = context.watch<AppState>();
    final profile = state.profile;

    void openProgress() => Navigator.of(
      context,
    ).push(FadeSlideRoute(builder: (_) => const ProgressScreen()));

    return Scaffold(
      body: RefreshIndicator(
        color: context.palette.ink,
        backgroundColor: context.palette.surface,
        edgeOffset: MediaQuery.paddingOf(context).top,
        onRefresh: () => state.refreshRecommendations(),
        child: CustomScrollView(
          slivers: [
            SliverToBoxAdapter(
              child: _HomeHeader(
                initials: _initials(profile.name),
                name: profile.name.split(' ').first,
                onProgress: openProgress,
              ),
            ),
            SliverPadding(
              padding: const EdgeInsets.fromLTRB(
                Space.screen,
                Space.s20,
                Space.screen,
                0,
              ),
              sliver: SliverList.list(
                children: [
                  _SearchPill(onTap: () => onBrowseRecipes?.call(search: true)),
                  const SizedBox(height: Space.s20),
                  _CategoryGrid(
                    onSelect: (filter) => onBrowseRecipes?.call(filter: filter),
                  ),
                  const SizedBox(height: Space.s32),
                  SectionHeader(
                    title: 'Recommended for you',
                    trailing: 'See all',
                    onTrailingTap: onSeeAllRecipes,
                  ),
                  const SizedBox(height: Space.s12),
                ],
              ),
            ),
            SliverToBoxAdapter(child: _RecommendedCarousel(state: state)),
            SliverPadding(
              padding: EdgeInsets.fromLTRB(
                Space.screen,
                Space.s32,
                Space.screen,
                navClearance(context),
              ),
              sliver: SliverList.list(
                children: [
                  SectionHeader(title: 'Today'),
                  const SizedBox(height: Space.s12),
                  _CalorieCard(
                    remaining: state.caloriesRemainingToday,
                    consumed: state.caloriesConsumedToday,
                    target: state.plan.dailyTargetKcal,
                    progress: state.calorieProgress,
                  ),
                  const SizedBox(height: Space.s12),
                  _MacroTiles(state: state),
                  const SizedBox(height: Space.s32),

                  SectionHeader(
                    title: 'Meals',
                    trailing: 'History',
                    onTrailingTap: openProgress,
                  ),
                  const SizedBox(height: Space.s8),
                  MealSlotBudgets(
                    state: state,
                    onAdd: (slot) => showLogMealSheet(context, slot: slot),
                  ),
                  if (state.todaysMeals.isNotEmpty) ...[
                    const SizedBox(height: Space.s12),
                    _TodaysLog(state: state, onSeeAll: openProgress),
                  ],
                  const SizedBox(height: Space.s32),

                  SectionHeader(title: 'Plan'),
                  const SizedBox(height: Space.s12),
                  GoalTimelineCard(
                    state: state,
                    onEdit: () => Navigator.of(context).push(
                      MaterialPageRoute(
                        builder: (_) =>
                            const ProfileSetupScreen(isEditing: true),
                      ),
                    ),
                  ),
                  const SizedBox(height: Space.s12),
                  _WeightCard(state: state, onTap: openProgress),
                  const SizedBox(height: Space.s32),

                  SectionHeader(
                    title: 'Recommended ${state.currentMealSlot.toLowerCase()}',
                    trailing: 'See all',
                    onTrailingTap: onSeeAllRecipes,
                  ),
                  if (state.personalizationInsight != null) ...[
                    const SizedBox(height: Space.s4),
                    Text(
                      state.personalizationInsight!,
                      style: context.type.caption,
                    ),
                  ],
                  const SizedBox(height: Space.s12),
                  _RecommendationSlot(state: state),
                  const SizedBox(height: Space.s12),
                  const _AiRecipeGeneratorCard(),
                ],
              ),
            ),
          ],
        ),
      ),
    );
  }

  static String _initials(String name) {
    final parts = name.trim().split(RegExp(r'\s+'));
    if (parts.isEmpty || parts.first.isEmpty) return 'SS';
    if (parts.length == 1) return parts.first.substring(0, 1).toUpperCase();
    return (parts.first.substring(0, 1) + parts.last.substring(0, 1))
        .toUpperCase();
  }
}

// ---------------------------------------------------------------------------
// Total calories (lime highlight card)
// ---------------------------------------------------------------------------

class _CalorieCard extends StatelessWidget {
  const _CalorieCard({
    required this.remaining,
    required this.consumed,
    required this.target,
    required this.progress,
  });

  final int remaining;
  final int consumed;
  final int target;
  final double progress;

  @override
  Widget build(BuildContext context) {
    final p = context.palette;
    final t = context.type;
    final over = remaining < 0;
    // Text on the lime card is always dark ink, in light and dark mode.
    final ink = p.onAccent;
    final fmt = NumberFormat.decimalPattern();

    return SurfaceCard(
      highlight: true,
      padding: const EdgeInsets.all(Space.s24),
      child: Row(
        children: [
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  over ? 'Over budget by' : 'Calories remaining',
                  style: t.label.copyWith(color: ink.withValues(alpha: 0.7)),
                ),
                const SizedBox(height: Space.s8),
                FittedBox(
                  fit: BoxFit.scaleDown,
                  alignment: Alignment.centerLeft,
                  child: Row(
                    crossAxisAlignment: CrossAxisAlignment.baseline,
                    textBaseline: TextBaseline.alphabetic,
                    children: [
                      AnimatedNumber(
                        value: remaining.abs(),
                        style: t.number(44).copyWith(color: ink),
                      ),
                      const SizedBox(width: Space.s4),
                      Text(
                        'kcal',
                        style: t
                            .unit(15)
                            .copyWith(color: ink.withValues(alpha: 0.6)),
                      ),
                    ],
                  ),
                ),
                const SizedBox(height: Space.s12),
                Text(
                  '${fmt.format(consumed)} of ${fmt.format(target)} kcal eaten',
                  style: t.caption.copyWith(
                    color: ink.withValues(alpha: 0.7),
                    fontFeatures: AppType.tabular,
                  ),
                ),
              ],
            ),
          ),
          const SizedBox(width: Space.s16),
          ProgressRing(
            progress: progress,
            size: 104,
            stroke: 12,
            color: over ? p.error : ink,
            trackColor: ink.withValues(alpha: 0.1),
            semanticsLabel: '$consumed of $target kilocalories eaten',
            child: AnimatedNumber(
              value: (progress * 100).round(),
              suffix: '%',
              style: t.number(18, weight: FontWeight.w500).copyWith(color: ink),
            ),
          ),
        ],
      ),
    );
  }
}

// ---------------------------------------------------------------------------
// Macro stat tiles
// ---------------------------------------------------------------------------

class _MacroTiles extends StatelessWidget {
  const _MacroTiles({required this.state});
  final AppState state;

  @override
  Widget build(BuildContext context) {
    final p = context.palette;
    final profile = state.profile;
    Widget tile(String label, double v, double target, Color c) => Expanded(
      child: StatTile(
        label: label,
        value: v.round(),
        unit: 'g',
        progress: target > 0 ? v / target : 0,
        color: c,
        semanticsLabel: '$label ${v.round()} of ${target.round()} grams',
      ),
    );
    return Row(
      children: [
        tile('Protein', state.proteinToday, profile.proteinTargetG, p.protein),
        const SizedBox(width: Space.s12),
        tile('Carbs', state.carbsToday, profile.carbsTargetG, p.carbs),
        const SizedBox(width: Space.s12),
        tile('Fat', state.fatToday, profile.fatTargetG, p.fat),
      ],
    );
  }
}

// ---------------------------------------------------------------------------
// Today's log (with remove)
// ---------------------------------------------------------------------------

class _TodaysLog extends StatelessWidget {
  const _TodaysLog({required this.state, required this.onSeeAll});
  final AppState state;
  final VoidCallback onSeeAll;

  @override
  Widget build(BuildContext context) {
    final meals = state.todaysMeals;
    final recent = meals.reversed.take(3).toList();
    return GroupedSection(
      title: 'Logged today',
      children: [
        for (final m in recent) _LoggedMealRow(meal: m, state: state),
        if (meals.length > 3)
          SettingsRow(
            title: 'All ${meals.length} meals',
            icon: AppIcons.list,
            onTap: onSeeAll,
          ),
      ],
    );
  }
}

class _LoggedMealRow extends StatelessWidget {
  const _LoggedMealRow({required this.meal, required this.state});
  final MealLog meal;
  final AppState state;

  @override
  Widget build(BuildContext context) {
    final t = context.type;
    final p = context.palette;
    return Padding(
      padding: const EdgeInsets.fromLTRB(
        Space.s16,
        Space.s8,
        Space.s4,
        Space.s8,
      ),
      child: Row(
        children: [
          Container(
            width: Sizes.iconChip,
            height: Sizes.iconChip,
            decoration: ShapeDecoration(
              color: p.surfaceMuted,
              shape: Radii.smooth(10),
            ),
            child: Icon(AppIcons.meal(meal.mealType), size: IconSizes.inline),
          ),
          const SizedBox(width: Space.s12),
          Expanded(
            child: MergeSemantics(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    meal.recipeName,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: t.body,
                  ),
                  Text(
                    '${meal.mealType} · ${DateFormat.jm().format(meal.loggedAt)} · ${meal.calories} kcal',
                    style: t.caption.copyWith(fontFeatures: AppType.tabular),
                  ),
                ],
              ),
            ),
          ),
          IconButton(
            icon: Icon(
              AppIcons.close,
              size: IconSizes.small,
              color: p.textTertiary,
            ),
            tooltip: 'Remove meal',
            onPressed: () {
              HapticFeedback.lightImpact();
              state.removeMeal(meal.id);
            },
          ),
        ],
      ),
    );
  }
}

// ---------------------------------------------------------------------------
// Weight
// ---------------------------------------------------------------------------

class _WeightCard extends StatelessWidget {
  const _WeightCard({required this.state, required this.onTap});
  final AppState state;
  final VoidCallback onTap;

  static String _weeklyLabel(double change) {
    if (change == 0) return 'No change logged this week';
    final verb = change < 0 ? 'down' : 'up';
    return '${change.abs().toStringAsFixed(1)} kg $verb from last week';
  }

  @override
  Widget build(BuildContext context) {
    final t = context.type;
    final series = state.weightSeries;
    final recent = series.length > 7
        ? series.sublist(series.length - 7)
        : series;
    return SurfaceCard(
      onTap: onTap,
      semanticLabel: 'Weight Progress, open progress',
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text('Weight Progress', style: t.headline),
                    const SizedBox(height: Space.s4),
                    Text(
                      _weeklyLabel(state.weeklyWeightChange),
                      style: t.caption,
                    ),
                  ],
                ),
              ),
              Row(
                crossAxisAlignment: CrossAxisAlignment.baseline,
                textBaseline: TextBaseline.alphabetic,
                children: [
                  AnimatedNumber(
                    value: state.latestWeight,
                    decimals: 1,
                    style: t.number(26),
                  ),
                  const SizedBox(width: Space.s4),
                  Text('kg', style: t.unit()),
                ],
              ),
            ],
          ),
          const SizedBox(height: Space.s16),
          WeightBarChart(
            values: [for (final w in recent) w.weightKg],
            labels: [
              for (final w in recent) DateFormat.MMMd().format(w.recordedAt),
            ],
          ),
        ],
      ),
    );
  }
}

// ---------------------------------------------------------------------------
// Recommendation
// ---------------------------------------------------------------------------

class _RecommendationSlot extends StatelessWidget {
  const _RecommendationSlot({required this.state});

  final AppState state;

  @override
  Widget build(BuildContext context) {
    final t = context.type;
    if (state.isLoadingRecommendations && state.recommendations.isEmpty) {
      return const Column(
        children: [
          Skeleton(height: 200, radius: Radii.card),
          SizedBox(height: Space.s12),
          Skeleton(height: 20, width: 180),
        ],
      );
    }

    final featured = state.featuredRecipe;
    if (featured == null) {
      return SurfaceCard(
        child: EmptyState(
          icon: AppIcons.recipes,
          title: 'No recommendation yet',
          message:
              state.recommendationError ?? 'Pull down to refresh your list.',
          actionLabel: 'Try again',
          onAction: () => state.refreshRecommendations(),
        ),
      );
    }

    final recipe = featured.recipe;
    final tag = recipeHeroTag(recipe, 'dash');
    void open() => Navigator.of(context).push(
      MaterialPageRoute(
        builder: (_) => RecipeDetailsScreen(recipe: recipe, heroTag: tag),
      ),
    );

    return SurfaceCard(
      onTap: open,
      semanticLabel:
          '${recipe.name}, ${recipe.calories} kilocalories. View recipe',
      padding: const EdgeInsets.all(Space.s8),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Stack(
            children: [
              RecipeThumbnail(
                recipe: recipe,
                height: 188,
                heroTag: tag,
                borderRadius: BorderRadius.circular(Radii.card - Space.s8),
              ),
              Positioned(
                left: Space.s12,
                bottom: Space.s12,
                child: StatusPill(
                  '${recipe.totalTimeMin} min',
                  icon: AppIcons.clock,
                  tone: Tone.onImage,
                ),
              ),
            ],
          ),
          Padding(
            padding: const EdgeInsets.fromLTRB(
              Space.s12,
              Space.s16,
              Space.s4,
              Space.s8,
            ),
            child: Row(
              children: [
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        recipe.name,
                        maxLines: 2,
                        overflow: TextOverflow.ellipsis,
                        style: t.headline,
                      ),
                      const SizedBox(height: Space.s4),
                      Text(
                        '${recipe.calories} kcal · ${recipe.protein.toStringAsFixed(0)}g protein'
                        '${recipe.tags.isEmpty ? '' : ' · ${recipe.tags.first}'}',
                        style: t.caption.copyWith(
                          fontFeatures: AppType.tabular,
                        ),
                      ),
                      const SizedBox(height: Space.s8),
                      StatusPill(
                        featured.source.label,
                        icon: featured.source == ScoreSource.trainedModel
                            ? AppIcons.sparkle
                            : AppIcons.offline,
                      ),
                    ],
                  ),
                ),
                const SizedBox(width: Space.s8),
                _LogButton(recipe: recipe, state: state),
              ],
            ),
          ),
        ],
      ),
    );
  }
}

class _LogButton extends StatefulWidget {
  const _LogButton({required this.recipe, required this.state});
  final Recipe recipe;
  final AppState state;

  @override
  State<_LogButton> createState() => _LogButtonState();
}

class _LogButtonState extends State<_LogButton> {
  bool _logged = false;

  Future<void> _log() async {
    if (_logged) return;
    HapticFeedback.mediumImpact();
    setState(() => _logged = true);
    await widget.state.logMeal(widget.recipe);
    if (!mounted) return;
    ScaffoldMessenger.of(
      context,
    ).showSnackBar(SnackBar(content: Text('${widget.recipe.name} logged')));
  }

  @override
  Widget build(BuildContext context) {
    final p = context.palette;
    return Tooltip(
      message: 'Log this meal',
      child: Pressable(
        onTap: _log,
        scale: 0.9,
        semanticLabel: _logged ? 'Logged' : 'Log this meal',
        excludeChildSemantics: true,
        child: AnimatedContainer(
          duration: Motion.of(context, Motion.medium),
          curve: Motion.spring,
          width: Space.touchTarget,
          height: Space.touchTarget,
          decoration: BoxDecoration(
            color: _logged ? p.accent : p.ink,
            shape: BoxShape.circle,
          ),
          child: AnimatedSwitcher(
            duration: Motion.of(context, Motion.short),
            transitionBuilder: (c, a) => ScaleTransition(scale: a, child: c),
            child: Icon(
              _logged ? AppIcons.check : AppIcons.add,
              key: ValueKey(_logged),
              color: _logged ? p.onAccent : p.onInk,
              size: IconSizes.inline,
            ),
          ),
        ),
      ),
    );
  }
}

// ---------------------------------------------------------------------------
// AI recipe generator entry
// ---------------------------------------------------------------------------

class _AiRecipeGeneratorCard extends StatelessWidget {
  const _AiRecipeGeneratorCard();

  @override
  Widget build(BuildContext context) {
    final p = context.palette;
    final t = context.type;
    return SurfaceCard(
      onTap: () {
        HapticFeedback.lightImpact();
        AiRecipeGeneratorSheet.show(context);
      },
      semanticLabel:
          'AI Recipe Generator. Invent a Sri Lankan recipe from your pantry',
      padding: const EdgeInsets.all(Space.s16),
      child: Row(
        children: [
          Container(
            width: 48,
            height: 48,
            decoration: BoxDecoration(color: p.ink, shape: BoxShape.circle),
            child: Icon(
              AppIcons.sparkle,
              color: p.accent,
              size: IconSizes.inline,
            ),
          ),
          const SizedBox(width: Space.s16),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  'AI Recipe Generator',
                  style: t.body.copyWith(fontWeight: FontWeight.w500),
                ),
                const SizedBox(height: Space.s2),
                Text(
                  'Turn pantry ingredients into a Sri Lankan dish.',
                  style: t.caption,
                ),
              ],
            ),
          ),
          Icon(AppIcons.chevron, size: IconSizes.small, color: p.textTertiary),
        ],
      ),
    );
  }
}

// ---------------------------------------------------------------------------
// Home top: header, search, categories, recommended carousel
// ---------------------------------------------------------------------------

class _HomeHeader extends StatelessWidget {
  const _HomeHeader({
    required this.initials,
    required this.name,
    required this.onProgress,
  });

  final String initials;
  final String name;
  final VoidCallback onProgress;

  @override
  Widget build(BuildContext context) {
    final t = context.type;
    return Padding(
      padding: EdgeInsets.fromLTRB(
        Space.screen,
        MediaQuery.paddingOf(context).top + Space.s12,
        Space.screen,
        0,
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Avatar(initials: initials),
              const SizedBox(width: Space.s12),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text('Ayubowan,', style: t.caption),
                    Text(
                      name,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: t.headline,
                    ),
                  ],
                ),
              ),
              CircleIconButton(
                icon: AppIcons.chart,
                tooltip: 'Progress',
                onPressed: onProgress,
              ),
              const SizedBox(width: Space.s8),
              CircleIconButton(
                icon: AppIcons.bell,
                tooltip: 'Notifications',
                onPressed: () => ScaffoldMessenger.of(context).showSnackBar(
                  const SnackBar(content: Text('No new notifications')),
                ),
              ),
            ],
          ),
          const SizedBox(height: Space.s24),
          Semantics(
            header: true,
            child: Text("What's cooking today?", style: t.display),
          ),
        ],
      ),
    );
  }
}

/// Looks like a search field; opens the Recipes tab with search focused.
class _SearchPill extends StatelessWidget {
  const _SearchPill({required this.onTap});

  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final p = context.palette;
    final t = context.type;
    return Pressable(
      key: const ValueKey('home_search'),
      onTap: onTap,
      semanticLabel: 'Search recipes',
      excludeChildSemantics: true,
      child: Container(
        height: 56,
        padding: const EdgeInsets.symmetric(horizontal: Space.s20),
        decoration: ShapeDecoration(
          color: p.surface,
          shape: const StadiumBorder(),
          shadows: Elevation.soft(p),
        ),
        child: Row(
          children: [
            Icon(AppIcons.search, size: IconSizes.inline, color: p.textPrimary),
            const SizedBox(width: Space.s12),
            Expanded(
              child: Text(
                'Search Sri Lankan recipes',
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: t.body.copyWith(color: p.textTertiary),
              ),
            ),
          ],
        ),
      ),
    );
  }
}

/// 4 x 2 grid of white category tiles; the last one ("More") is lime.
class _CategoryGrid extends StatelessWidget {
  const _CategoryGrid({required this.onSelect});

  final ValueChanged<String> onSelect;

  // (label on the tile, Recipes-tab filter, icon)
  static const _items = [
    ('Breakfast', 'Breakfast', AppIcons.breakfast),
    ('Lunch', 'Lunch', AppIcons.lunch),
    ('Dinner', 'Dinner', AppIcons.dinner),
    ('Snack', 'Snack', AppIcons.snack),
    ('Protein', 'High protein', AppIcons.protein),
    ('Light', 'Low calorie', AppIcons.flame),
    ('Saved', 'Favourites', AppIcons.heart),
    ('More', 'For You', AppIcons.grid),
  ];

  @override
  Widget build(BuildContext context) {
    final p = context.palette;
    final t = context.type;
    Widget tile((String, String, IconData) item) {
      final (label, filter, icon) = item;
      final more = label == 'More';
      return Expanded(
        child: AspectRatio(
          aspectRatio: 0.95,
          child: Pressable(
            key: ValueKey('home_category_$filter'),
            onTap: () {
              HapticFeedback.selectionClick();
              onSelect(filter);
            },
            semanticLabel: '$label recipes',
            excludeChildSemantics: true,
            child: DecoratedBox(
              decoration: ShapeDecoration(
                color: more ? p.accent : p.surface,
                shape: Radii.smooth(Radii.tile + 4),
                shadows: more ? const [] : Elevation.soft(p),
              ),
              child: Padding(
                padding: const EdgeInsets.all(Space.s8),
                child: Column(
                  mainAxisAlignment: MainAxisAlignment.center,
                  children: [
                    Icon(
                      icon,
                      size: IconSizes.nav + 4,
                      color: more ? p.onAccent : p.ink,
                    ),
                    const SizedBox(height: Space.s8),
                    FittedBox(
                      fit: BoxFit.scaleDown,
                      child: Text(
                        label,
                        maxLines: 1,
                        style: t.label.copyWith(
                          color: more ? p.onAccent : p.textPrimary,
                        ),
                      ),
                    ),
                  ],
                ),
              ),
            ),
          ),
        ),
      );
    }

    Widget row(int from) => Row(
      children: [
        for (var i = from; i < from + 4; i++) ...[
          if (i > from) const SizedBox(width: Space.s8),
          tile(_items[i]),
        ],
      ],
    );

    return Column(
      children: [
        row(0),
        const SizedBox(height: Space.s8),
        row(4),
      ],
    );
  }
}

/// Horizontal row of large photo cards for the top recommendations.
class _RecommendedCarousel extends StatelessWidget {
  const _RecommendedCarousel({required this.state});

  final AppState state;

  static const double _width = 236;
  static const double _height = 296;

  @override
  Widget build(BuildContext context) {
    final items = state.recommendations.take(8).toList();
    if (items.isEmpty) {
      return Padding(
        padding: Space.screenH,
        child: state.isLoadingRecommendations
            ? const Skeleton(height: _height, radius: Radii.card)
            : SurfaceCard(
                child: EmptyState(
                  icon: AppIcons.recipes,
                  title: 'No recommendations yet',
                  message:
                      state.recommendationError ??
                      'Pull down to refresh your list.',
                  actionLabel: 'Try again',
                  onAction: () => state.refreshRecommendations(),
                ),
              ),
      );
    }
    return SizedBox(
      height: _height,
      child: ListView.separated(
        scrollDirection: Axis.horizontal,
        padding: Space.screenH,
        itemCount: items.length,
        separatorBuilder: (_, _) => const SizedBox(width: Space.s12),
        itemBuilder: (context, i) =>
            _PhotoRecipeCard(state: state, recipe: items[i].recipe),
      ),
    );
  }
}

class _PhotoRecipeCard extends StatelessWidget {
  const _PhotoRecipeCard({required this.state, required this.recipe});

  final AppState state;
  final Recipe recipe;

  @override
  Widget build(BuildContext context) {
    final p = context.palette;
    final t = context.type;
    final tag = recipeHeroTag(recipe, 'home');
    final fav = state.isFavourite(recipe.id);
    const w = _RecommendedCarousel._width;
    const h = _RecommendedCarousel._height;

    return Pressable(
      onTap: () => Navigator.of(context).push(
        MaterialPageRoute(
          builder: (_) => RecipeDetailsScreen(recipe: recipe, heroTag: tag),
        ),
      ),
      semanticLabel: '${recipe.name}, ${recipe.calories} kcal',
      child: SizedBox(
        width: w,
        height: h,
        child: Stack(
          fit: StackFit.expand,
          children: [
            RecipeThumbnail(
              recipe: recipe,
              height: h,
              width: w,
              borderRadius: Radii.cardR,
              heroTag: tag,
            ),
            // Dark fade so the white text stays readable on any photo.
            ClipRSuperellipse(
              borderRadius: Radii.cardR,
              child: const DecoratedBox(
                decoration: BoxDecoration(
                  gradient: LinearGradient(
                    begin: Alignment.topCenter,
                    end: Alignment.bottomCenter,
                    colors: [Color(0x00000000), Color(0xB3000000)],
                    stops: [0.45, 1],
                  ),
                ),
              ),
            ),
            Positioned(
              top: Space.s12,
              right: Space.s12,
              child: CircleIconButton(
                icon: fav ? AppIcons.heartFilled : AppIcons.heart,
                tooltip: fav ? 'Remove from saved' : 'Save recipe',
                background: p.onImage,
                foreground: fav ? p.error : p.onImageInk,
                onPressed: () {
                  HapticFeedback.lightImpact();
                  state.toggleFavourite(recipe.id);
                },
              ),
            ),
            Positioned(
              left: Space.s16,
              right: Space.s16,
              bottom: Space.s16,
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    recipe.name,
                    maxLines: 2,
                    overflow: TextOverflow.ellipsis,
                    style: t.headline.copyWith(color: Colors.white),
                  ),
                  const SizedBox(height: Space.s4),
                  Text(
                    '${recipe.calories} kcal  ·  ${recipe.totalTimeMin} min',
                    maxLines: 1,
                    style: t.caption.copyWith(color: const Color(0xD9FFFFFF)),
                  ),
                ],
              ),
            ),
          ],
        ),
      ),
    );
  }
}
