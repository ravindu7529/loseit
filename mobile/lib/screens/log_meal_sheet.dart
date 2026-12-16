import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:provider/provider.dart';

import '../models/recipe.dart';
import '../state/app_state.dart';
import '../widgets/common.dart';

/// Bottom sheet for logging a meal. With [slot] the suggestions are for
/// that meal and the meal is logged into it; otherwise the current slot.
Future<void> showLogMealSheet(BuildContext context, {String? slot}) {
  return showModalBottomSheet<void>(
    context: context,
    isScrollControlled: true,
    useSafeArea: true,
    showDragHandle: false,
    builder: (_) => _LogMealSheet(slot: slot),
  );
}

class _LogMealSheet extends StatefulWidget {
  const _LogMealSheet({this.slot});

  final String? slot;

  @override
  State<_LogMealSheet> createState() => _LogMealSheetState();
}

class _LogMealSheetState extends State<_LogMealSheet> {
  final _controller = TextEditingController();
  String _query = '';

  @override
  void dispose() {
    _controller.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final state = context.watch<AppState>();
    final profile = state.profile;
    final t = context.type;
    final slot = widget.slot ?? state.currentMealSlot;

    // Hard dietary & allergy filter applies here too
    var pool = state.allRecipes.where((r) => profile.allowsRecipe(r)).toList();

    if (_query.trim().isEmpty) {
      // Default view: recommendations for the slot, so the most likely
      // choices are one tap away.
      final ranked = state.recommendations
          .map((s) => s.recipe)
          .where((r) => r.mealType == slot)
          .toList();
      if (ranked.isNotEmpty) {
        pool = ranked;
      } else {
        final bySlot = pool.where((r) => r.mealType == slot).toList();
        if (bySlot.isNotEmpty) pool = bySlot;
      }
    } else {
      final q = _query.toLowerCase().trim();
      pool = pool
          .where(
            (r) =>
                r.name.toLowerCase().contains(q) ||
                r.mainIngredient.toLowerCase().contains(q) ||
                r.keyIngredients.toLowerCase().contains(q),
          )
          .toList();
    }

    final results = pool.take(30).toList();
    final left = state.caloriesRemainingToday;

    return Padding(
      padding: EdgeInsets.only(bottom: MediaQuery.viewInsetsOf(context).bottom),
      child: DraggableScrollableSheet(
        initialChildSize: 0.82,
        minChildSize: 0.5,
        maxChildSize: 0.95,
        snap: true,
        snapSizes: const [0.82],
        expand: false,
        builder: (context, scrollController) {
          return Column(
            children: [
              const SheetHandle(),
              Padding(
                padding: const EdgeInsets.fromLTRB(
                  Space.screen,
                  Space.s8,
                  Space.screen,
                  Space.s12,
                ),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Row(
                      children: [
                        Expanded(
                          child: Semantics(
                            header: true,
                            child: Text(
                              'Log ${slot.toLowerCase()}',
                              style: t.title,
                            ),
                          ),
                        ),
                        StatusPill(
                          left < 0 ? '${-left} kcal over' : '$left kcal left',
                          tone: left < 0 ? Tone.warning : Tone.accent,
                        ),
                      ],
                    ),
                    const SizedBox(height: Space.s16),
                    PillSearchField(
                      controller: _controller,
                      hint: 'Search 300 Sri Lankan dishes',
                      onChanged: (v) => setState(() => _query = v),
                    ),
                    if (_query.trim().isEmpty) ...[
                      const SizedBox(height: Space.s16),
                      Text(
                        'Suggested for ${slot.toLowerCase()}',
                        style: t.labelSecondary,
                      ),
                    ],
                  ],
                ),
              ),
              Expanded(
                child: results.isEmpty
                    ? const EmptyState(
                        icon: AppIcons.noResults,
                        title: 'No matching dishes',
                        message: 'Try a different name or ingredient.',
                      )
                    : ListView.separated(
                        controller: scrollController,
                        padding: EdgeInsets.fromLTRB(
                          Space.screen,
                          Space.s4,
                          Space.screen,
                          Space.s24 + MediaQuery.viewPaddingOf(context).bottom,
                        ),
                        itemCount: results.length,
                        separatorBuilder: (_, _) =>
                            const SizedBox(height: Space.s8),
                        itemBuilder: (context, i) => StaggeredEntry(
                          index: i,
                          child: _MealRow(
                            recipe: results[i],
                            slot: widget.slot,
                          ),
                        ),
                      ),
              ),
            ],
          );
        },
      ),
    );
  }
}

class _MealRow extends StatelessWidget {
  const _MealRow({required this.recipe, this.slot});

  final Recipe recipe;
  final String? slot;

  Future<void> _log(BuildContext context) async {
    final state = context.read<AppState>();
    HapticFeedback.mediumImpact();
    await state.logMeal(recipe, mealType: slot);
    if (!context.mounted) return;
    Navigator.of(context).pop();
    ScaffoldMessenger.of(
      context,
    ).showSnackBar(SnackBar(content: Text('${recipe.name} logged')));
  }

  @override
  Widget build(BuildContext context) {
    final p = context.palette;
    final t = context.type;
    return Pressable(
      onTap: () => _log(context),
      semanticLabel: 'Log ${recipe.name}, ${recipe.calories} kilocalories',
      excludeChildSemantics: true,
      child: Container(
        padding: const EdgeInsets.all(Space.s8),
        decoration: ShapeDecoration(
          color: p.isDark ? p.surfaceElevated : p.background,
          shape: Radii.smooth(Radii.tile + 4),
        ),
        child: Row(
          children: [
            RecipeThumbnail(
              recipe: recipe,
              height: Sizes.thumb,
              width: Sizes.thumb,
              borderRadius: Radii.tileR,
            ),
            const SizedBox(width: Space.s12),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    recipe.name,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: t.body.copyWith(fontWeight: FontWeight.w500),
                  ),
                  const SizedBox(height: Space.s2),
                  Text(
                    '${recipe.calories} kcal · ${recipe.protein.toStringAsFixed(0)}g protein · ${recipe.mealType}',
                    style: t.caption.copyWith(fontFeatures: AppType.tabular),
                  ),
                ],
              ),
            ),
            Container(
              width: Sizes.iconChip,
              height: Sizes.iconChip,
              decoration: BoxDecoration(color: p.ink, shape: BoxShape.circle),
              child: Icon(AppIcons.add, size: 18, color: p.onInk),
            ),
            const SizedBox(width: Space.s4),
          ],
        ),
      ),
    );
  }
}
