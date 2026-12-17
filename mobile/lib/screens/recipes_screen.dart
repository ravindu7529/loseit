import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:provider/provider.dart';

import '../models/recipe.dart';
import '../services/recommender_rules.dart';
import '../state/app_state.dart';
import '../widgets/ai_recipe_generator_sheet.dart';
import '../widgets/common.dart';
import '../widgets/recipe_card.dart';
import 'recipe_details_screen.dart';

/// Browse and search the 300-recipe dataset.
///
/// "For You" shows the ranked output of the recommender; the other
/// filters browse the full dataset (still behind the hard dietary
/// filter, which is never bypassed).
/// A request from elsewhere in the app to open Recipes on a category, or
/// with the search field focused.
class RecipeBrowseRequest {
  const RecipeBrowseRequest({this.filter, this.search = false});

  final String? filter;
  final bool search;
}

class RecipesScreen extends StatefulWidget {
  const RecipesScreen({super.key, this.requests});

  final ValueListenable<RecipeBrowseRequest?>? requests;

  @override
  State<RecipesScreen> createState() => _RecipesScreenState();
}

class _RecipesScreenState extends State<RecipesScreen> {
  final _searchController = TextEditingController();
  final _searchFocus = FocusNode();
  String _query = '';
  String _filter = 'For You';

  static const List<(String, IconData)> _filters = [
    ('For You', AppIcons.sparkle),
    ('Favourites', AppIcons.heart),
    ('Breakfast', AppIcons.breakfast),
    ('Lunch', AppIcons.lunch),
    ('Dinner', AppIcons.dinner),
    ('Snack', AppIcons.snack),
    ('High protein', AppIcons.protein),
    ('Low calorie', AppIcons.flame),
    ('Composed', AppIcons.chef),
  ];

  @override
  void initState() {
    super.initState();
    widget.requests?.addListener(_onRequest);
  }

  void _onRequest() {
    final r = widget.requests?.value;
    if (r == null || !mounted) return;
    setState(() {
      if (r.filter != null && _filters.any((f) => f.$1 == r.filter)) {
        _filter = r.filter!;
      }
      if (!r.search) {
        _searchController.clear();
        _query = '';
      }
    });
    if (r.search) {
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (mounted) _searchFocus.requestFocus();
      });
    }
  }

  @override
  void dispose() {
    widget.requests?.removeListener(_onRequest);
    _searchController.dispose();
    _searchFocus.dispose();
    super.dispose();
  }

  List<ScoredRecipe> _visible(AppState state) {
    final profile = state.profile;
    final searching = _query.trim().isNotEmpty;

    List<ScoredRecipe> items;
    if (_filter == 'For You' && !searching) {
      items = List.of(state.recommendations);
    } else {
      final ranked = {for (final s in state.recommendations) s.recipe.id: s};
      items = state.allRecipes
          .where((r) => profile.allowsRecipe(r))
          .map(
            (r) =>
                ranked[r.id] ??
                ScoredRecipe(
                  recipe: r,
                  score: 0,
                  source: state.scoreSource,
                  portion:
                      RecommenderRules.bestPortion(
                        r.calories,
                        profile.mealTarget(r.mealType),
                      ) ??
                      1.0,
                ),
          )
          .toList();
    }

    switch (_filter) {
      case 'Composed':
        items = state.generatedRecipes
            .map(
              (r) => ScoredRecipe(
                recipe: r,
                score: 100,
                source: ScoreSource.trainedModel,
              ),
            )
            .toList();
        break;
      case 'Favourites':
        items = items.where((s) => state.isFavourite(s.recipe.id)).toList();
        break;
      case 'Breakfast':
      case 'Lunch':
      case 'Dinner':
      case 'Snack':
        final slotBudget = profile.mealTarget(_filter);
        items = items.where((s) => s.recipe.mealType == _filter).toList();
        items.sort(
          (a, b) => (a.portionKcal - slotBudget).abs().compareTo(
            (b.portionKcal - slotBudget).abs(),
          ),
        );
        break;
      case 'High protein':
        items.sort((a, b) => b.recipe.protein.compareTo(a.recipe.protein));
        break;
      case 'Low calorie':
        items.sort((a, b) => a.recipe.calories.compareTo(b.recipe.calories));
        break;
    }

    if (searching) {
      final q = _query.toLowerCase().trim();
      items = items.where((s) {
        final r = s.recipe;
        return r.name.toLowerCase().contains(q) ||
            r.category.toLowerCase().contains(q) ||
            r.mainIngredient.toLowerCase().contains(q) ||
            r.keyIngredients.toLowerCase().contains(q);
      }).toList();
    }

    return items;
  }

  void _open(BuildContext context, Recipe recipe, Object tag) {
    _searchFocus.unfocus();
    Navigator.of(context).push(
      MaterialPageRoute(
        builder: (_) => RecipeDetailsScreen(recipe: recipe, heroTag: tag),
      ),
    );
  }

  void _toggleFav(AppState state, String id) {
    HapticFeedback.selectionClick();
    state.toggleFavourite(id);
  }

  @override
  Widget build(BuildContext context) {
    final state = context.watch<AppState>();
    final t = context.type;
    final items = _visible(state);
    final isSearching = _query.trim().isNotEmpty;
    final forYou = _filter == 'For You' && !isSearching;
    final picks = forYou ? items.take(6).toList() : const <ScoredRecipe>[];
    final rest = forYou ? items.skip(picks.length).toList() : items;
    final bottom = navClearance(context);

    return Scaffold(
      body: RefreshIndicator(
        color: context.palette.ink,
        backgroundColor: context.palette.surface,
        edgeOffset: MediaQuery.paddingOf(context).top,
        onRefresh: () => state.refreshRecommendations(),
        child: CustomScrollView(
          keyboardDismissBehavior: ScrollViewKeyboardDismissBehavior.onDrag,
          slivers: [
            SliverToBoxAdapter(
              child: GreetingHeader(
                eyebrow: 'Personalised nutrition paths tailored for you',
                title: 'Recipes',
                actions: [
                  CircleIconButton(
                    icon: AppIcons.sparkle,
                    tooltip: 'AI Recipe Generator',
                    onPressed: () {
                      HapticFeedback.lightImpact();
                      AiRecipeGeneratorSheet.show(context);
                    },
                  ),
                ],
              ),
            ),
            SliverPadding(
              padding: const EdgeInsets.fromLTRB(
                Space.screen,
                Space.s20,
                Space.screen,
                0,
              ),
              sliver: SliverToBoxAdapter(
                child: PillSearchField(
                  controller: _searchController,
                  hint: 'Search 300 Sri Lankan recipes',
                  onChanged: (v) => setState(() => _query = v),
                  focusNode: _searchFocus,
                  onClear: () => _searchFocus.unfocus(),
                ),
              ),
            ),

            // ----- Categories ------------------------------------------
            SliverToBoxAdapter(
              child: SizedBox(
                height:
                    124 *
                    MediaQuery.textScalerOf(context).scale(1).clamp(1.0, 1.3),
                child: ListView.separated(
                  scrollDirection: Axis.horizontal,
                  padding: const EdgeInsets.fromLTRB(
                    Space.screen,
                    Space.s20,
                    Space.screen,
                    Space.s12,
                  ),
                  clipBehavior: Clip.none,
                  itemCount: _filters.length,
                  separatorBuilder: (_, _) => const SizedBox(width: Space.s12),
                  itemBuilder: (context, i) {
                    final (label, icon) = _filters[i];
                    return _CategoryTile(
                      label: label,
                      icon: icon,
                      selected: label == _filter,
                      onTap: () => setState(() => _filter = label),
                    );
                  },
                ),
              ),
            ),

            SliverPadding(
              padding: const EdgeInsets.fromLTRB(
                Space.screen,
                Space.s8,
                Space.screen,
                0,
              ),
              sliver: SliverToBoxAdapter(
                child: ModelSourceBanner(
                  source: state.scoreSource,
                  onRetry: () => state.refreshRecommendations(),
                ),
              ),
            ),

            if (state.isLoadingRecommendations && items.isEmpty)
              const SliverPadding(
                padding: EdgeInsets.fromLTRB(
                  Space.screen,
                  Space.s24,
                  Space.screen,
                  0,
                ),
                sliver: SliverToBoxAdapter(
                  child: SkeletonList(count: 3, itemHeight: 220),
                ),
              )
            else if (items.isEmpty)
              SliverFillRemaining(
                hasScrollBody: false,
                child: Padding(
                  padding: EdgeInsets.only(bottom: bottom),
                  child: EmptyState(
                    icon: _filter == 'Favourites'
                        ? AppIcons.heart
                        : AppIcons.noResults,
                    title: _filter == 'Favourites'
                        ? 'No favourites yet'
                        : 'Nothing matched',
                    message: _filter == 'Favourites'
                        ? 'Tap the heart on any recipe to save it here.'
                        : 'Try a different search term or filter.',
                    actionLabel: isSearching ? 'Clear search' : 'Show For You',
                    onAction: () {
                      _searchController.clear();
                      _searchFocus.unfocus();
                      setState(() {
                        _query = '';
                        _filter = 'For You';
                      });
                    },
                  ),
                ),
              )
            else ...[
              if (picks.isNotEmpty) ...[
                const SliverPadding(
                  padding: EdgeInsets.fromLTRB(
                    Space.screen,
                    Space.s24,
                    Space.screen,
                    Space.s12,
                  ),
                  sliver: SliverToBoxAdapter(
                    child: SectionHeader(title: 'Top picks for you'),
                  ),
                ),
                SliverToBoxAdapter(
                  child: SizedBox(
                    height: RecipeCarouselCard.heightFor(context, 176),
                    child: ListView.separated(
                      scrollDirection: Axis.horizontal,
                      padding: Space.screenH,
                      itemCount: picks.length,
                      separatorBuilder: (_, _) =>
                          const SizedBox(width: Space.s12),
                      itemBuilder: (context, i) {
                        final r = picks[i].recipe;
                        final tag = recipeHeroTag(r, 'pick');
                        return RecipeCarouselCard(
                          recipe: r,
                          heroTag: tag,
                          isFavourite: state.isFavourite(r.id),
                          onFavourite: () => _toggleFav(state, r.id),
                          onTap: () => _open(context, r, tag),
                        );
                      },
                    ),
                  ),
                ),
              ],
              SliverPadding(
                padding: const EdgeInsets.fromLTRB(
                  Space.screen,
                  Space.s32,
                  Space.screen,
                  Space.s12,
                ),
                sliver: SliverToBoxAdapter(
                  child: Row(
                    children: [
                      Expanded(
                        child: Semantics(
                          header: true,
                          child: Text(
                            isSearching
                                ? 'Results'
                                : forYou
                                ? 'More for your plan'
                                : _filter,
                            style: t.headline,
                          ),
                        ),
                      ),
                      Text(
                        '${items.length} recipe${items.length == 1 ? '' : 's'}',
                        style: t.caption.copyWith(
                          fontFeatures: AppType.tabular,
                        ),
                      ),
                    ],
                  ),
                ),
              ),
              if (isSearching || forYou)
                SliverPadding(
                  padding: EdgeInsets.fromLTRB(
                    Space.screen,
                    0,
                    Space.screen,
                    bottom,
                  ),
                  sliver: SliverList.separated(
                    itemCount: rest.length,
                    separatorBuilder: (_, _) =>
                        const SizedBox(height: Space.s12),
                    itemBuilder: (context, i) {
                      final s = rest[i];
                      final tag = recipeHeroTag(s.recipe, 'list');
                      return StaggeredEntry(
                        index: i,
                        child: RecipeCard(
                          recipe: s.recipe,
                          heroTag: tag,
                          source: null,
                          isFavourite: state.isFavourite(s.recipe.id),
                          portion: s.portion,
                          reasons: forYou ? s.reasons : const [],
                          onFavourite: () => _toggleFav(state, s.recipe.id),
                          onTap: () => _open(context, s.recipe, tag),
                        ),
                      );
                    },
                  ),
                )
              else
                SliverPadding(
                  padding: EdgeInsets.fromLTRB(
                    Space.screen,
                    0,
                    Space.screen,
                    bottom,
                  ),
                  sliver: SliverLayoutBuilder(
                    builder: (context, c) {
                      final w = (c.crossAxisExtent - Space.s12) / 2;
                      return SliverGrid.builder(
                        gridDelegate: SliverGridDelegateWithFixedCrossAxisCount(
                          crossAxisCount: 2,
                          crossAxisSpacing: Space.s12,
                          mainAxisSpacing: Space.s20,
                          mainAxisExtent: RecipeCarouselCard.heightFor(
                            context,
                            w,
                          ),
                        ),
                        itemCount: items.length,
                        itemBuilder: (context, i) {
                          final r = items[i].recipe;
                          final tag = recipeHeroTag(r, 'grid');
                          return StaggeredEntry(
                            index: i,
                            child: RecipeCarouselCard(
                              recipe: r,
                              width: w,
                              heroTag: tag,
                              isFavourite: state.isFavourite(r.id),
                              onFavourite: () => _toggleFav(state, r.id),
                              onTap: () => _open(context, r, tag),
                            ),
                          );
                        },
                      );
                    },
                  ),
                ),
            ],
          ],
        ),
      ),
    );
  }
}

/// Category tile: icon in a circle with a label below; the selected one
/// is lime.
class _CategoryTile extends StatelessWidget {
  const _CategoryTile({
    required this.label,
    required this.icon,
    required this.selected,
    required this.onTap,
  });

  final String label;
  final IconData icon;
  final bool selected;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final p = context.palette;
    final t = context.type;
    return Pressable(
      onTap: () {
        HapticFeedback.selectionClick();
        onTap();
      },
      selected: selected,
      semanticLabel: '$label category',
      excludeChildSemantics: true,
      child: AnimatedContainer(
        duration: Motion.of(context, Motion.short),
        curve: Motion.spring,
        width: 84,
        padding: const EdgeInsets.symmetric(
          horizontal: Space.s4,
          vertical: Space.s12,
        ),
        decoration: ShapeDecoration(
          color: selected ? p.accent : p.surface,
          shape: Radii.smooth(Radii.tile + 4),
          shadows: selected ? const [] : Elevation.soft(p),
        ),
        child: Column(
          mainAxisAlignment: MainAxisAlignment.center,
          children: [
            Icon(
              icon,
              size: IconSizes.nav + 4,
              color: selected ? p.onAccent : p.ink,
            ),
            const SizedBox(height: Space.s8),
            Text(
              label,
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              textAlign: TextAlign.center,
              style: t.caption.copyWith(
                color: selected ? p.onAccent : p.textPrimary,
                fontWeight: selected ? FontWeight.w600 : FontWeight.w500,
              ),
            ),
          ],
        ),
      ),
    );
  }
}
