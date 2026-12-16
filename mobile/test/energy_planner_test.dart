import 'dart:convert';
import 'dart:io';
import 'dart:math';

import 'package:flutter_test/flutter_test.dart';
import 'package:loseit/services/energy_planner.dart';

/// Holds the Dart planner to the same 50 hand-calculated cases as the
/// Python planner (shared/planner_reference_cases.json).
void main() {
  final cases = (jsonDecode(
          File('../shared/planner_reference_cases.json').readAsStringSync())
      as List)
      .cast<Map<String, dynamic>>();

  PlannerProfile profileOf(Map<String, dynamic> i) => PlannerProfile(
        sex: i['sex'] as String,
        age: i['age'] as int,
        heightCm: (i['height_cm'] as num).toDouble(),
        weightKg: (i['weight_kg'] as num).toDouble(),
        targetWeightKg: (i['target_weight_kg'] as num).toDouble(),
        activityLevel: i['activity_level'] as String,
      );

  group('reference cases', () {
    test('there are 50', () => expect(cases.length, 50));

    for (final c in cases) {
      test(c['label'], () {
        final i = c['input'] as Map<String, dynamic>;
        final e = c['expected'] as Map<String, dynamic>;
        final p = EnergyPlanner.plan(
          profileOf(i),
          DateTime.parse(i['goal_date'] as String),
          DateTime.parse(c['today'] as String),
        );
        expect(p.status, e['status']);
        expect(p.tier, e['tier']);
        expect((p.maintenanceKcal - (e['maintenance_kcal'] as int)).abs(),
            lessThanOrEqualTo(1));
        expect((p.dailyTargetKcal - (e['daily_target_kcal'] as int)).abs(),
            lessThanOrEqualTo(1));
        expect(EnergyPlanner.iso(p.effectiveGoalDate), e['effective_goal_date']);
        expect(p.weeklyRateKg,
            closeTo((e['weekly_rate_kg'] as num).toDouble(), 0.011));
      });
    }
  });

  test('never below the floor or above 1 kg/week (5,000 random profiles)', () {
    final rng = Random(7);
    final today = DateTime.utc(2027, 1, 1);
    final levels = EnergyPlanner.activityFactors.keys.toList();
    for (var n = 0; n < 5000; n++) {
      final w = 40 + rng.nextDouble() * 140;
      final prof = PlannerProfile(
        sex: ['Male', 'Female', 'Other'][rng.nextInt(3)],
        age: 18 + rng.nextInt(62),
        heightCm: 140 + rng.nextDouble() * 60,
        weightKg: w,
        targetWeightKg: w - (rng.nextDouble() * 45 - 5),
        activityLevel: levels[rng.nextInt(levels.length)],
      );
      final p = EnergyPlanner.plan(
          prof, today.add(Duration(days: 1 + rng.nextInt(730))), today);
      expect(p.dailyTargetKcal, greaterThanOrEqualTo(p.intakeFloorKcal));
      expect(p.weeklyRateKg, lessThanOrEqualTo(1.005));
      expect(p.messages, isNotEmpty);
    }
  });

  test('re-plan lowers the target when loss is slower than planned', () {
    final start = DateTime.utc(2027, 1, 1);
    final today = start.add(const Duration(days: 28));
    final goal = start.add(const Duration(days: 180));
    const prof = PlannerProfile(
        sex: 'Female',
        age: 35,
        heightCm: 162,
        weightKg: 82,
        targetWeightKg: 70,
        activityLevel: 'Light');
    final planned = EnergyPlanner.plan(prof, goal, start).weeklyRateKg;
    final weights = [
      for (var d = 0; d <= 28; d += 3)
        (start.add(Duration(days: d)), 82 - planned * 0.3 * d / 7)
    ];
    final r = EnergyPlanner.replan(prof, goal, today, weighIns: weights);
    expect(r.applied, isTrue);
    expect(r.tdeeAdjustmentKcal, lessThan(0));
    expect(r.plan.dailyTargetKcal, greaterThanOrEqualTo(1200));
  });
}
