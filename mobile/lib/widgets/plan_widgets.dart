import 'package:flutter/material.dart';

import '../models/recipe.dart';
import '../models/user_profile.dart';
import '../services/energy_planner.dart';
import '../state/app_state.dart';
import 'common.dart';

/// Goal, deadline and pace at a glance, with the planner's explanation and
/// the latest weekly re-plan note. Shown on the dashboard.
class GoalTimelineCard extends StatelessWidget {
  const GoalTimelineCard({super.key, required this.state, this.onEdit});

  final AppState state;
  final VoidCallback? onEdit;

  @override
  Widget build(BuildContext context) {
    final t = context.type;
    final p = context.palette;
    final plan = state.plan;
    final profile = state.profile;
    final daysLeft = EnergyPlanner.daysBetween(
      DateTime.now(),
      plan.effectiveGoalDate,
    );
    final replan = state.lastReplan;

    return SurfaceCard(
      key: const ValueKey('goal_timeline_card'),
      onTap: onEdit,
      semanticLabel: 'Your goal. Edit goal and date',
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Expanded(child: Text('Your goal', style: t.headline)),
              TierBadge(tier: plan.tier, label: plan.tierLabel),
              if (onEdit != null) ...[
                const SizedBox(width: Space.s8),
                Icon(
                  AppIcons.chevron,
                  size: IconSizes.small,
                  color: p.textTertiary,
                ),
              ],
            ],
          ),
          const SizedBox(height: Space.s16),
          LayoutBuilder(
            builder: (context, c) {
              final cols = c.maxWidth < 300 ? 2 : 4;
              final w = (c.maxWidth - Space.s12 * (cols - 1)) / cols;
              final stats = [
                (
                  'Goal weight',
                  profile.targetWeightKg.toStringAsFixed(1),
                  'kg',
                ),
                ('Goal date', EnergyPlanner.iso(plan.effectiveGoalDate), null),
                ('Days left', daysLeft <= 0 ? '-' : '$daysLeft', null),
                ('Pace', plan.weeklyRateKg.toStringAsFixed(2), 'kg/wk'),
              ];
              return Wrap(
                spacing: Space.s12,
                runSpacing: Space.s16,
                children: [
                  for (final s in stats)
                    SizedBox(
                      width: w,
                      child: _Stat(label: s.$1, value: s.$2, unit: s.$3),
                    ),
                ],
              );
            },
          ),
          if (plan.wasAdjusted || plan.isBlocked) ...[
            const SizedBox(height: Space.s16),
            NoticeBanner(
              icon: plan.isBlocked ? AppIcons.blocked : AppIcons.info,
              tone: plan.isBlocked ? Tone.error : Tone.warning,
              message: plan.messages.join(' '),
            ),
          ],
          if (replan != null && replan.applied) ...[
            const SizedBox(height: Space.s12),
            NoticeBanner(
              key: const ValueKey('replan_note'),
              icon: AppIcons.refresh,
              tone: Tone.success,
              message: 'Weekly check-in: ${replan.reason}',
            ),
          ] else if (replan != null && !replan.applied) ...[
            const SizedBox(height: Space.s12),
            Text(
              'Weekly re-planning starts after two weeks of weigh-ins. ${replan.reason}',
              style: t.caption,
            ),
          ],
        ],
      ),
    );
  }
}

class _Stat extends StatelessWidget {
  const _Stat({required this.label, required this.value, this.unit});

  final String label;
  final String value;
  final String? unit;

  @override
  Widget build(BuildContext context) {
    final t = context.type;
    return MergeSemantics(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(
            label,
            style: t.caption,
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
          ),
          const SizedBox(height: Space.s4),
          FittedBox(
            fit: BoxFit.scaleDown,
            alignment: Alignment.centerLeft,
            child: Text.rich(
              TextSpan(
                children: [
                  TextSpan(
                    text: value,
                    style: t.number(17, weight: FontWeight.w500),
                  ),
                  if (unit != null) TextSpan(text: ' $unit', style: t.unit(12)),
                ],
              ),
            ),
          ),
        ],
      ),
    );
  }
}

/// One card per meal slot: name, eaten / budget kcal, thumbnails of what
/// was logged in that slot (overlapping), and a round "+" that logs into
/// that slot.
class MealSlotBudgets extends StatelessWidget {
  const MealSlotBudgets({super.key, required this.state, required this.onAdd});

  final AppState state;
  final ValueChanged<String> onAdd;

  @override
  Widget build(BuildContext context) {
    final plan = state.plan;
    final today = state.todaysMeals;
    return Column(
      key: const ValueKey('meal_slot_budgets'),
      children: [
        for (var i = 0; i < kMealSlots.length; i++) ...[
          if (i > 0) const SizedBox(height: Space.s12),
          StaggeredEntry(
            index: i,
            child: MealRowCard(
              slot: kMealSlots[i],
              budget: plan.mealTarget(kMealSlots[i]),
              eaten: state.caloriesInSlotToday(kMealSlots[i]),
              recipes: [
                for (final m in today.where((m) => m.mealType == kMealSlots[i]))
                  ?state.recipeById(m.recipeId),
              ],
              onAdd: () => onAdd(kMealSlots[i]),
            ),
          ),
        ],
      ],
    );
  }
}

class MealRowCard extends StatelessWidget {
  const MealRowCard({
    super.key,
    required this.slot,
    required this.budget,
    required this.eaten,
    required this.recipes,
    required this.onAdd,
  });

  final String slot;
  final int budget;
  final int eaten;
  final List<Recipe> recipes;
  final VoidCallback onAdd;

  @override
  Widget build(BuildContext context) {
    final p = context.palette;
    final t = context.type;
    final over = eaten > budget;
    final low = (budget * 0.9).round();
    final high = (budget * 1.1).round();
    return Semantics(
      container: true,
      label: '$slot: $eaten of $budget kilocalories eaten',
      child: SurfaceCard(
        padding: const EdgeInsets.fromLTRB(
          Space.s16,
          Space.s16,
          Space.s12,
          Space.s16,
        ),
        child: Row(
          children: [
            Container(
              width: Sizes.iconBadge,
              height: Sizes.iconBadge,
              decoration: ShapeDecoration(
                color: p.surfaceMuted,
                shape: Radii.smooth(14),
              ),
              child: Icon(
                AppIcons.meal(slot),
                size: IconSizes.inline,
                color: p.textPrimary,
              ),
            ),
            const SizedBox(width: Space.s12),
            Expanded(
              child: ExcludeSemantics(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      slot,
                      style: t.body.copyWith(fontWeight: FontWeight.w500),
                    ),
                    const SizedBox(height: Space.s2),
                    Text(
                      eaten == 0
                          ? '$low – $high kcal suggested'
                          : '$eaten of $budget kcal',
                      style: t.caption.copyWith(
                        color: over ? p.warning : p.textSecondary,
                        fontFeatures: AppType.tabular,
                      ),
                    ),
                  ],
                ),
              ),
            ),
            if (recipes.isNotEmpty) ...[
              _Stack(recipes: recipes),
              const SizedBox(width: Space.s4),
            ],
            AddButton(onPressed: onAdd, tooltip: 'Log $slot', size: 36),
          ],
        ),
      ),
    );
  }
}

/// Up to three overlapping round thumbnails.
class _Stack extends StatelessWidget {
  const _Stack({required this.recipes});
  final List<Recipe> recipes;

  @override
  Widget build(BuildContext context) {
    final p = context.palette;
    final shown = recipes.take(3).toList();
    const d = 30.0, overlap = 10.0;
    return ExcludeSemantics(
      child: SizedBox(
        width: d + (shown.length - 1) * (d - overlap),
        height: d,
        child: Stack(
          children: [
            for (var i = 0; i < shown.length; i++)
              Positioned(
                left: i * (d - overlap),
                child: Container(
                  width: d,
                  height: d,
                  padding: const EdgeInsets.all(Space.s2),
                  decoration: BoxDecoration(
                    color: p.surface,
                    shape: BoxShape.circle,
                  ),
                  child: ClipOval(
                    child: RecipeThumbnail(
                      recipe: shown[i],
                      height: d - 4,
                      width: d - 4,
                      borderRadius: BorderRadius.circular(d),
                    ),
                  ),
                ),
              ),
          ],
        ),
      ),
    );
  }
}
