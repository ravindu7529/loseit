import 'package:flutter/material.dart';

import '../models/user_profile.dart';
import '../services/energy_planner.dart';
import '../state/app_state.dart';
import '../theme/app_theme.dart';
import 'common.dart';

/// Goal, deadline and pace at a glance, with the planner's explanation and
/// the latest weekly re-plan note. Shown on the dashboard and profile.
class GoalTimelineCard extends StatelessWidget {
  const GoalTimelineCard({super.key, required this.state, this.onEdit});

  final AppState state;
  final VoidCallback? onEdit;

  @override
  Widget build(BuildContext context) {
    final plan = state.plan;
    final profile = state.profile;
    final now = DateTime.now();
    final daysLeft = EnergyPlanner.daysBetween(now, plan.effectiveGoalDate);
    final replan = state.lastReplan;

    return AppCard(
      key: const ValueKey('goal_timeline_card'),
      onTap: onEdit,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Text('Your goal',
                  style: Theme.of(context).textTheme.titleLarge),
              const SizedBox(width: 10),
              TierBadge(tier: plan.tier, label: plan.tierLabel),
              const Spacer(),
              if (onEdit != null)
                const Icon(Icons.edit_calendar_rounded,
                    size: 18, color: AppColors.textSecondary),
            ],
          ),
          const SizedBox(height: 12),
          Row(
            children: [
              _Stat(
                label: 'Goal weight',
                value: '${profile.targetWeightKg.toStringAsFixed(1)} kg',
              ),
              _Stat(
                label: 'Goal date',
                value: EnergyPlanner.iso(plan.effectiveGoalDate),
              ),
              _Stat(
                label: 'Days left',
                value: daysLeft <= 0 ? '-' : '$daysLeft',
              ),
              _Stat(
                label: 'Pace',
                value: '${plan.weeklyRateKg.toStringAsFixed(2)} kg/wk',
              ),
            ],
          ),
          if (plan.wasAdjusted || plan.isBlocked) ...[
            const SizedBox(height: 12),
            _Note(
              icon: Icons.info_outline_rounded,
              color: plan.isBlocked ? AppColors.danger : AppColors.accent,
              text: plan.messages.join(' '),
            ),
          ],
          if (replan != null && replan.applied) ...[
            const SizedBox(height: 10),
            _Note(
              key: const ValueKey('replan_note'),
              icon: Icons.autorenew_rounded,
              color: AppColors.primary,
              text: 'Weekly check-in: ${replan.reason}',
            ),
          ] else if (replan != null && !replan.applied) ...[
            const SizedBox(height: 10),
            Text(
              'Weekly re-planning starts after two weeks of weigh-ins. '
              '${replan.reason}',
              style: const TextStyle(
                  fontSize: 12, color: AppColors.textSecondary),
            ),
          ],
        ],
      ),
    );
  }
}

/// Calorie budget for each meal slot today against what has been logged.
class MealSlotBudgets extends StatelessWidget {
  const MealSlotBudgets({super.key, required this.state});

  final AppState state;

  static const _icons = {
    'Breakfast': Icons.free_breakfast_rounded,
    'Lunch': Icons.lunch_dining_rounded,
    'Dinner': Icons.dinner_dining_rounded,
    'Snack': Icons.cookie_rounded,
  };

  @override
  Widget build(BuildContext context) {
    final plan = state.plan;
    return AppCard(
      key: const ValueKey('meal_slot_budgets'),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text("Today's meal budgets",
              style: Theme.of(context).textTheme.titleLarge),
          const SizedBox(height: 4),
          Text(
            'Your daily target split 25% / 35% / 30% / 10%.',
            style: Theme.of(context).textTheme.bodyMedium,
          ),
          const SizedBox(height: 12),
          for (final slot in kMealSlots) ...[
            _SlotRow(
              icon: _icons[slot]!,
              slot: slot,
              budget: plan.mealTarget(slot),
              eaten: state.caloriesInSlotToday(slot),
            ),
            if (slot != kMealSlots.last) const SizedBox(height: 10),
          ],
        ],
      ),
    );
  }
}

class _SlotRow extends StatelessWidget {
  const _SlotRow({
    required this.icon,
    required this.slot,
    required this.budget,
    required this.eaten,
  });

  final IconData icon;
  final String slot;
  final int budget;
  final int eaten;

  @override
  Widget build(BuildContext context) {
    final over = eaten > budget;
    final progress = budget <= 0 ? 0.0 : (eaten / budget).clamp(0.0, 1.0);
    return Row(
      children: [
        Icon(icon, size: 20, color: AppColors.primary),
        const SizedBox(width: 10),
        SizedBox(
          width: 74,
          child: Text(slot,
              style: const TextStyle(fontWeight: FontWeight.w700)),
        ),
        Expanded(
          child: ClipRRect(
            borderRadius: BorderRadius.circular(99),
            child: LinearProgressIndicator(
              value: progress,
              minHeight: 8,
              backgroundColor: AppColors.surfaceMuted,
              color: over ? AppColors.accent : AppColors.primary,
            ),
          ),
        ),
        const SizedBox(width: 10),
        SizedBox(
          width: 86,
          child: Text(
            '$eaten / $budget',
            textAlign: TextAlign.right,
            style: TextStyle(
              fontSize: 12.5,
              fontWeight: FontWeight.w700,
              color: over ? AppColors.accentDeep : AppColors.textSecondary,
            ),
          ),
        ),
      ],
    );
  }
}

class _Stat extends StatelessWidget {
  const _Stat({required this.label, required this.value});

  final String label;
  final String value;

  @override
  Widget build(BuildContext context) {
    return Expanded(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(label,
              style: const TextStyle(
                  fontSize: 11.5, color: AppColors.textSecondary)),
          const SizedBox(height: 2),
          Text(value,
              style: const TextStyle(
                  fontSize: 13.5, fontWeight: FontWeight.w800)),
        ],
      ),
    );
  }
}

class _Note extends StatelessWidget {
  const _Note({
    super.key,
    required this.icon,
    required this.color,
    required this.text,
  });

  final IconData icon;
  final Color color;
  final String text;

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.all(10),
      decoration: BoxDecoration(
        color: color.withValues(alpha: 0.08),
        borderRadius: BorderRadius.circular(12),
      ),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Icon(icon, size: 18, color: color),
          const SizedBox(width: 8),
          Expanded(
            child: Text(text,
                style: const TextStyle(fontSize: 12.5, height: 1.4)),
          ),
        ],
      ),
    );
  }
}
