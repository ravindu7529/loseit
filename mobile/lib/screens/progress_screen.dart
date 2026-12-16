import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:intl/intl.dart';
import 'package:provider/provider.dart';

import '../models/tracking.dart';
import '../state/app_state.dart';
import '../widgets/charts.dart';
import '../widgets/common.dart';
import 'log_meal_sheet.dart';

/// Weight journey, the week's calories, a weigh-in entry, and history.
class ProgressScreen extends StatefulWidget {
  const ProgressScreen({super.key});

  @override
  State<ProgressScreen> createState() => _ProgressScreenState();
}

class _ProgressScreenState extends State<ProgressScreen> {
  final _weight = TextEditingController();
  bool _showAllHistory = false;

  @override
  void dispose() {
    _weight.dispose();
    super.dispose();
  }

  Future<void> _save() async {
    final value = double.tryParse(_weight.text.trim());
    if (value == null || value < 25 || value > 300) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text('Enter a weight between 25 and 300 kg')),
      );
      return;
    }
    final state = context.read<AppState>();
    final before = state.latestWeight;
    await state.logWeight(value);
    if (!mounted) return;
    // Haptic "success" when the user reaches their goal weight.
    if (value <= state.profile.targetWeightKg &&
        before > state.profile.targetWeightKg) {
      HapticFeedback.heavyImpact();
    } else {
      HapticFeedback.lightImpact();
    }
    _weight.clear();
    FocusScope.of(context).unfocus();
    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(content: Text('Logged ${value.toStringAsFixed(1)} kg')),
    );
  }

  /// Calories per day for the last 7 days, oldest first (display only).
  (List<int>, List<String>) _week(AppState state) {
    final now = DateTime.now();
    final days = [
      for (var i = 6; i >= 0; i--) DateTime(now.year, now.month, now.day - i),
    ];
    final totals = [
      for (final d in days)
        state.meals
            .where(
              (m) =>
                  m.loggedAt.year == d.year &&
                  m.loggedAt.month == d.month &&
                  m.loggedAt.day == d.day,
            )
            .fold<int>(0, (s, m) => s + m.calories),
    ];
    final labels = [
      for (final d in days) DateFormat.E().format(d).substring(0, 1),
    ];
    return (totals, labels);
  }

  @override
  Widget build(BuildContext context) {
    final state = context.watch<AppState>();
    final t = context.type;
    final history = state.weightHistory;
    final shown = _showAllHistory ? history : history.take(5).toList();
    final change = state.totalWeightChange;
    final series = state.weightSeries;
    final (weekVals, weekLabels) = _week(state);
    final bottom = MediaQuery.viewPaddingOf(context).bottom;

    return Scaffold(
      body: ListView(
        padding: EdgeInsets.fromLTRB(0, 0, 0, Space.s40 + bottom),
        keyboardDismissBehavior: ScrollViewKeyboardDismissBehavior.onDrag,
        children: [
          PageHeader(
            title: 'Your progress',
            subtitle: 'Weight journey and the last seven days',
            actions: [
              CircleIconButton(
                icon: AppIcons.add,
                tooltip: 'Log a meal',
                onPressed: () => showLogMealSheet(context),
              ),
            ],
          ),
          Padding(
            padding: const EdgeInsets.fromLTRB(
              Space.screen,
              Space.s24,
              Space.screen,
              0,
            ),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                // --- Weight chart ---------------------------------------
                SurfaceCard(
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
                                Text('Weight', style: t.labelSecondary),
                                const SizedBox(height: Space.s4),
                                Row(
                                  crossAxisAlignment:
                                      CrossAxisAlignment.baseline,
                                  textBaseline: TextBaseline.alphabetic,
                                  children: [
                                    AnimatedNumber(
                                      value: state.latestWeight,
                                      decimals: 1,
                                      style: t.number(32),
                                    ),
                                    const SizedBox(width: Space.s4),
                                    Text('kg', style: t.unit(15)),
                                  ],
                                ),
                              ],
                            ),
                          ),
                          StatusPill(
                            change == 0
                                ? 'No change'
                                : '${change > 0 ? '+' : '−'}${change.abs().toStringAsFixed(1)} kg',
                            icon: change <= 0
                                ? AppIcons.trendDown
                                : AppIcons.trendUp,
                            tone: change < 0
                                ? Tone.success
                                : change > 0
                                ? Tone.warning
                                : Tone.neutral,
                          ),
                        ],
                      ),
                      const SizedBox(height: Space.s20),
                      WeightLineChart(
                        values: [for (final w in series) w.weightKg],
                        labels: [
                          for (final w in series)
                            DateFormat('d MMM').format(w.recordedAt),
                        ],
                      ),
                      if (series.length >= 2) ...[
                        const SizedBox(height: Space.s8),
                        Row(
                          mainAxisAlignment: MainAxisAlignment.spaceBetween,
                          children: [
                            Text(
                              DateFormat(
                                'd MMM',
                              ).format(series.first.recordedAt),
                              style: t.caption,
                            ),
                            Text('Today', style: t.caption),
                          ],
                        ),
                      ],
                    ],
                  ),
                ),
                const SizedBox(height: Space.s12),

                // --- Stat tiles -------------------------------------------
                Row(
                  children: [
                    Expanded(
                      child: StatTile(
                        label: 'Eaten today',
                        value: state.caloriesConsumedToday,
                        unit: 'kcal',
                      ),
                    ),
                    const SizedBox(width: Space.s12),
                    Expanded(
                      child: StatTile(
                        label: 'To goal',
                        value: state.profile.weightToLose,
                        decimals: 1,
                        unit: 'kg',
                      ),
                    ),
                    const SizedBox(width: Space.s12),
                    Expanded(
                      child: StatTile(
                        label: 'Est. weeks',
                        value: state.profile.estimatedWeeksToGoal,
                        unit: 'wks',
                      ),
                    ),
                  ],
                ),
                const SizedBox(height: Space.s12),

                // --- Week calories ----------------------------------------
                SurfaceCard(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text('Calories this week', style: t.headline),
                      const SizedBox(height: Space.s4),
                      Text(
                        'Line shows your ${state.plan.dailyTargetKcal} kcal target',
                        style: t.caption,
                      ),
                      const SizedBox(height: Space.s12),
                      WeekCaloriesChart(
                        values: weekVals,
                        labels: weekLabels,
                        goal: state.plan.dailyTargetKcal,
                      ),
                    ],
                  ),
                ),
                const SizedBox(height: Space.s32),

                // --- Log weight -------------------------------------------
                SectionHeader(title: "Log today's weight"),
                const SizedBox(height: Space.s12),
                Row(
                  children: [
                    Expanded(
                      child: TextField(
                        controller: _weight,
                        keyboardType: const TextInputType.numberWithOptions(
                          decimal: true,
                        ),
                        inputFormatters: [
                          FilteringTextInputFormatter.allow(
                            RegExp(r'^\d{0,3}\.?\d{0,1}'),
                          ),
                        ],
                        onSubmitted: (_) => _save(),
                        style: t.body.copyWith(fontFeatures: AppType.tabular),
                        decoration: const InputDecoration(
                          hintText: '00.0',
                          suffixText: 'kg',
                        ),
                      ),
                    ),
                    const SizedBox(width: Space.s12),
                    AppButton(label: 'Save', onPressed: _save, expand: false),
                  ],
                ),
                const SizedBox(height: Space.s8),
                Padding(
                  padding: const EdgeInsets.symmetric(horizontal: Space.s16),
                  child: Text(
                    'Saving also updates your calorie target, since it is derived from your current weight.',
                    style: t.caption,
                  ),
                ),
                const SizedBox(height: Space.s32),

                // --- History ----------------------------------------------
                SectionHeader(
                  title: 'Recent history',
                  trailing: history.length > 5
                      ? (_showAllHistory ? 'Show less' : 'View all')
                      : null,
                  onTrailingTap: () =>
                      setState(() => _showAllHistory = !_showAllHistory),
                ),
                const SizedBox(height: Space.s8),
                if (history.isEmpty)
                  const SurfaceCard(
                    child: EmptyState(
                      icon: AppIcons.scale,
                      title: 'No weigh-ins yet',
                      message:
                          'Log your first weight above to start the chart.',
                    ),
                  )
                else
                  GroupedSection(
                    children: [
                      for (var i = 0; i < shown.length; i++)
                        _HistoryRow(
                          entry: shown[i],
                          previous: i + 1 < history.length
                              ? history[i + 1]
                              : null,
                        ),
                    ],
                  ),
                const SizedBox(height: Space.s32),

                // --- Today's meals ----------------------------------------
                SectionHeader(title: "Today's meals"),
                const SizedBox(height: Space.s8),
                if (state.todaysMeals.isEmpty)
                  SurfaceCard(
                    child: EmptyState(
                      icon: AppIcons.recipes,
                      title: 'Nothing logged today',
                      actionLabel: 'Log a meal',
                      onAction: () => showLogMealSheet(context),
                    ),
                  )
                else
                  GroupedSection(
                    children: [
                      for (final meal in state.todaysMeals.reversed)
                        SettingsRow(
                          icon: AppIcons.meal(meal.mealType),
                          title: meal.recipeName,
                          subtitle:
                              '${meal.mealType} · ${DateFormat.jm().format(meal.loggedAt)}',
                          value: '${meal.calories} kcal',
                          trailing: IconButton(
                            tooltip: 'Remove',
                            icon: Icon(
                              AppIcons.close,
                              size: IconSizes.small,
                              color: context.palette.textTertiary,
                            ),
                            onPressed: () {
                              HapticFeedback.lightImpact();
                              state.removeMeal(meal.id);
                            },
                          ),
                        ),
                    ],
                  ),
              ],
            ),
          ),
        ],
      ),
    );
  }
}

class _HistoryRow extends StatelessWidget {
  const _HistoryRow({required this.entry, this.previous});

  final WeightEntry entry;

  /// The next-older entry, used to show the delta.
  final WeightEntry? previous;

  @override
  Widget build(BuildContext context) {
    final p = context.palette;
    final t = context.type;
    final delta = previous == null ? null : entry.weightKg - previous!.weightKg;
    return MergeSemantics(
      child: Padding(
        padding: const EdgeInsets.symmetric(
          horizontal: Space.s16,
          vertical: Space.s12,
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
              alignment: Alignment.center,
              child: Text(
                DateFormat('d').format(entry.recordedAt),
                style: t.label.copyWith(fontFeatures: AppType.tabular),
              ),
            ),
            const SizedBox(width: Space.s12),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    '${entry.weightKg.toStringAsFixed(1)} kg',
                    style: t.body.copyWith(fontFeatures: AppType.tabular),
                  ),
                  Text(
                    DateFormat('EEE d MMM, h:mm a').format(entry.recordedAt),
                    style: t.caption,
                  ),
                ],
              ),
            ),
            Text(
              delta == null
                  ? '–'
                  : '${delta > 0
                        ? '+'
                        : delta < 0
                        ? '−'
                        : ''}${delta.abs().toStringAsFixed(1)} kg',
              style: t.label.copyWith(
                fontFeatures: AppType.tabular,
                color: delta == null || delta == 0
                    ? p.textTertiary
                    : delta < 0
                    ? p.success
                    : p.warning,
              ),
            ),
          ],
        ),
      ),
    );
  }
}
