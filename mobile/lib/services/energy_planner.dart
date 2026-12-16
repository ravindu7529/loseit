import 'dart:math' as math;

import 'package:flutter/foundation.dart';

/// Timeline-aware energy planner (RQ1, O3).
///
/// A line-by-line port of `backend/planner.py` so the app can plan with no
/// network. Both implementations are tested against the same 50 reference
/// cases in `shared/planner_reference_cases.json`; if you change a constant
/// or rule here, change it in planner.py and the report too.
///
/// Dates are handled as UTC calendar days so daylight-saving changes can
/// never shift a goal date by one day.
class EnergyPlanner {
  EnergyPlanner._();

  static const double kcalPerKg = 7700; // Wishnofsky (1958)

  static const Map<String, double> activityFactors = {
    'Sedentary': 1.2,
    'Light': 1.375,
    'Moderate': 1.55,
    'Active': 1.725,
    'Very Active': 1.9,
  };

  /// Jensen et al. (2014). "Other" takes the higher, more conservative floor.
  static const Map<String, double> intakeFloors = {
    'Male': 1500,
    'Female': 1200,
    'Other': 1500,
  };

  static const double maxWeeklyLossKg = 1.0;
  static const double gentleMax = 0.25;
  static const double standardMax = 0.75;
  static const double minTargetBmi = 18.5;
  static const int maxPlanDays = 3 * 365;

  static const Map<String, double> mealSplit = {
    'Breakfast': 0.25,
    'Lunch': 0.35,
    'Dinner': 0.30,
    'Snack': 0.10,
  };

  static const int replanMinDays = 14;
  static const int replanMinWeighIns = 3;
  static const int replanWindowDays = 28;
  static const double replanDamping = 0.5;
  static const double replanMaxAdjust = 300;
  static const double replanIntakeCoverage = 0.7;

  static const String disclaimer =
      'Spice & Scale gives general guidance for healthy adults. It is not '
      'medical advice and does not replace a doctor or dietitian.';

  /// Rounds .5 away from zero, identical to `round_half_up` in planner.py.
  static int roundHalfUp(double x) =>
      x >= 0 ? (x + 0.5).floor() : -((-x + 0.5).floor());

  static double _round2(double x) => (x * 100).round() / 100;

  static DateTime day(DateTime d) => DateTime.utc(d.year, d.month, d.day);

  static int daysBetween(DateTime from, DateTime to) =>
      day(to).difference(day(from)).inDays;

  static String iso(DateTime d) {
    final u = day(d);
    return '${u.year.toString().padLeft(4, '0')}-'
        '${u.month.toString().padLeft(2, '0')}-'
        '${u.day.toString().padLeft(2, '0')}';
  }

  static double mifflinStJeor(
      String sex, int age, double heightCm, double weightKg) {
    final base = 10 * weightKg + 6.25 * heightCm - 5 * age;
    if (sex == 'Male') return base + 5;
    if (sex == 'Female') return base - 161;
    return base - 78;
  }

  static double activityFactor(String level) {
    final f = activityFactors[level];
    if (f == null) throw ArgumentError('Unknown activity level "$level"');
    return f;
  }

  static double intakeFloor(String sex) =>
      intakeFloors[sex] ?? intakeFloors['Other']!;

  static String tierForRate(double rate) {
    if (rate <= 0) return 'maintain';
    if (rate <= gentleMax) return 'gentle';
    if (rate <= standardMax) return 'standard';
    if (rate <= maxWeeklyLossKg) return 'assertive';
    return 'infeasible';
  }

  static Map<String, int> splitMeals(num dailyTarget) => {
        for (final e in mealSplit.entries)
          e.key: roundHalfUp(dailyTarget * e.value),
      };

  static int _daysFor(double kg, double deficit) =>
      (kg * kcalPerKg / deficit).ceil();

  static String _g(double v) =>
      v == v.roundToDouble() ? v.toStringAsFixed(0) : '$v';

  /// Builds a safe plan for reaching [p.targetWeightKg] by [goalDate].
  static EnergyPlan plan(
    PlannerProfile p,
    DateTime goalDate,
    DateTime today, {
    double tdeeAdjustment = 0,
    bool acknowledgedAssertive = false,
  }) {
    if (p.heightCm <= 0 || p.weightKg <= 0) {
      throw ArgumentError('Height and weight must be positive.');
    }
    final days = daysBetween(today, goalDate);
    if (days < 1) throw ArgumentError('The goal date must be after today.');

    final bmr = mifflinStJeor(p.sex, p.age, p.heightCm, p.weightKg);
    final tdee = bmr * activityFactor(p.activityLevel) + tdeeAdjustment;
    final floor = intakeFloor(p.sex);
    final hM = p.heightCm / 100;
    final minHealthy = (minTargetBmi * hM * hM * 10).roundToDouble() / 10;

    final toLose = math.max(0.0, p.weightKg - p.targetWeightKg);
    final requestedDeficit = toLose * kcalPerKg / days;
    final requestedTarget = tdee - requestedDeficit;
    final requestedRate = toLose / days * 7;

    final maxSafeDeficit =
        math.min(tdee - floor, maxWeeklyLossKg * kcalPerKg / 7);
    final standardDeficit = math.min(tdee - floor, standardMax * kcalPerKg / 7);

    DateTime? earliestSafe;
    DateTime? standardDate;
    if (toLose > 0 &&
        maxSafeDeficit > 0 &&
        _daysFor(toLose, maxSafeDeficit) <= maxPlanDays) {
      earliestSafe =
          day(today).add(Duration(days: _daysFor(toLose, maxSafeDeficit)));
    }
    if (toLose > 0 &&
        standardDeficit > 0 &&
        _daysFor(toLose, standardDeficit) <= maxPlanDays) {
      standardDate =
          day(today).add(Duration(days: _daysFor(toLose, standardDeficit)));
    }

    final messages = <String>[];

    EnergyPlan build(String status, String tier, double target,
        DateTime effective, bool ack) {
      final deficit = math.max(0.0, tdee - target);
      final rate = toLose > 0 ? deficit * 7 / kcalPerKg : 0.0;
      final t = roundHalfUp(target);
      return EnergyPlan(
        status: status,
        tier: tier,
        bmr: roundHalfUp(bmr),
        maintenanceKcal: roundHalfUp(tdee),
        tdeeAdjustmentKcal: roundHalfUp(tdeeAdjustment),
        intakeFloorKcal: floor.round(),
        weightToLoseKg: _round2(toLose),
        daysAvailable: days,
        requestedGoalDate: day(goalDate),
        requestedDailyDeficitKcal: roundHalfUp(requestedDeficit),
        requestedTargetKcal: roundHalfUp(requestedTarget),
        requestedWeeklyRateKg: _round2(requestedRate),
        dailyTargetKcal: t,
        dailyDeficitKcal: roundHalfUp(deficit),
        weeklyRateKg: _round2(rate),
        effectiveGoalDate: day(effective),
        earliestSafeDate: earliestSafe,
        standardPaceDate: standardDate,
        requiresAcknowledgement: ack,
        mealTargetsKcal: splitMeals(t),
        macroTargetsG: {
          'protein': roundHalfUp(t * 0.30 / 4),
          'carbs': roundHalfUp(t * 0.40 / 4),
          'fat': roundHalfUp(t * 0.30 / 9),
        },
        minHealthyTargetKg: minHealthy,
        messages: List.unmodifiable(messages),
      );
    }

    if (p.targetWeightKg < minHealthy) {
      messages.add('A goal of ${_g(p.targetWeightKg)} kg would put your BMI '
          'below $minTargetBmi. The lowest healthy goal for your height is '
          '${_g(minHealthy)} kg. Your plan keeps you at maintenance until you '
          'choose a new goal.');
      return build(PlanStatus.targetWeightUnsafe, 'infeasible',
          math.max(tdee, floor), goalDate, false);
    }

    if (toLose == 0) {
      messages.add('You are already at or below your goal weight, so your '
          'target is your maintenance energy.');
      return build(PlanStatus.maintain, 'maintain', math.max(tdee, floor),
          goalDate, false);
    }

    final requestedOk =
        requestedTarget >= floor && requestedRate <= maxWeeklyLossKg + 1e-9;
    if (maxSafeDeficit <= 0 || (earliestSafe == null && !requestedOk)) {
      messages.add('Your estimated maintenance energy (${roundHalfUp(tdee)} '
          'kcal) is too close to the safe minimum intake of ${floor.round()} '
          'kcal for the app to set a safe calorie deficit. Being more active '
          'raises maintenance energy; please also speak to a doctor or '
          'dietitian.');
      return build(
          PlanStatus.noSafeDeficit, 'infeasible', floor, goalDate, false);
    }

    final belowFloor = requestedTarget < floor;
    final tooFast = requestedRate > maxWeeklyLossKg + 1e-9;
    if (belowFloor || tooFast) {
      final reasons = <String>[
        if (belowFloor)
          '${roundHalfUp(requestedTarget)} kcal a day, below the safe minimum '
              'of ${floor.round()} kcal',
        if (tooFast)
          'losing ${requestedRate.toStringAsFixed(2)} kg a week, above the '
              'safe maximum of 1 kg',
      ];
      final safeTarget = tdee - maxSafeDeficit;
      final tier = tierForRate(maxSafeDeficit * 7 / kcalPerKg);
      messages.add('Reaching ${_g(p.targetWeightKg)} kg by ${iso(goalDate)} '
          'would mean ${reasons.join(' and ')}.');
      messages.add('The earliest safe date is ${iso(earliestSafe!)}, eating '
          '${roundHalfUp(safeTarget)} kcal a day. Your plan uses that date '
          'instead.');
      if (standardDate != null && standardDate != earliestSafe) {
        messages.add('At a steadier pace of up to $standardMax kg a week you '
            'would reach it by ${iso(standardDate)}.');
      }
      return build(PlanStatus.adjusted, tier, safeTarget, earliestSafe,
          tier == 'assertive');
    }

    final tier = tierForRate(requestedRate);
    if (tier == 'assertive') {
      messages.add('This goal needs about ${requestedRate.toStringAsFixed(2)} '
          'kg of loss a week, the fast end of the safe range. It is allowed, '
          'but please confirm you understand it is demanding.');
      if (standardDate != null) {
        messages.add('A steadier pace would reach your goal by '
            '${iso(standardDate)}.');
      }
      return build(
          acknowledgedAssertive ? PlanStatus.ok : PlanStatus.needsAcknowledgement,
          tier,
          requestedTarget,
          goalDate,
          true);
    }

    messages.add('Eat about ${roundHalfUp(requestedTarget)} kcal a day to '
        'lose ${requestedRate.toStringAsFixed(2)} kg a week and reach '
        '${_g(p.targetWeightKg)} kg by ${iso(goalDate)}.');
    return build(PlanStatus.ok, tier, requestedTarget, goalDate, false);
  }

  /// Weekly re-plan from the user's real weight trend (Hall et al., 2011).
  /// Mirrors `replan()` in planner.py.
  static ReplanResult replan(
    PlannerProfile p,
    DateTime goalDate,
    DateTime today, {
    required List<(DateTime, double)> weighIns,
    Map<DateTime, double>? dailyIntake,
    double previousAdjustment = 0,
    bool acknowledgedAssertive = false,
  }) {
    ReplanResult unchanged(String reason) => ReplanResult(
          applied: false,
          reason: reason,
          tdeeAdjustmentKcal: roundHalfUp(previousAdjustment),
          plan: plan(p, goalDate, today,
              tdeeAdjustment: previousAdjustment,
              acknowledgedAssertive: acknowledgedAssertive),
        );

    final windowStart =
        day(today).subtract(const Duration(days: replanWindowDays));
    final pts = weighIns
        .map((e) => (day(e.$1), e.$2))
        .where((e) => !e.$1.isBefore(windowStart) && !e.$1.isAfter(day(today)))
        .toList()
      ..sort((a, b) => a.$1.compareTo(b.$1));
    if (pts.length < replanMinWeighIns) {
      return unchanged(
          'Need at least $replanMinWeighIns weigh-ins in the last four weeks.');
    }
    final span = pts.last.$1.difference(pts.first.$1).inDays;
    if (span < replanMinDays) {
      return unchanged('Need weigh-ins spanning at least $replanMinDays days.');
    }

    final t0 = pts.first.$1;
    final xs = [for (final e in pts) e.$1.difference(t0).inDays.toDouble()];
    final ys = [for (final e in pts) e.$2];
    final mx = xs.reduce((a, b) => a + b) / xs.length;
    final my = ys.reduce((a, b) => a + b) / ys.length;
    var sxx = 0.0, sxy = 0.0;
    for (var i = 0; i < xs.length; i++) {
      sxx += (xs[i] - mx) * (xs[i] - mx);
      sxy += (xs[i] - mx) * (ys[i] - my);
    }
    final slope = sxx == 0 ? 0.0 : sxy / sxx;
    final intercept = my - slope * mx;
    final observedRate = -slope * 7;
    final trendNow = intercept + slope * daysBetween(t0, today);
    final trendStart = intercept;

    final startProfile = p.copyWith(weightKg: trendStart);
    final plannedRate = day(goalDate).isAfter(t0)
        ? plan(startProfile, goalDate, t0,
                tdeeAdjustment: previousAdjustment, acknowledgedAssertive: true)
            .weeklyRateKg
        : 0.0;
    final plannedTdee =
        mifflinStJeor(p.sex, p.age, p.heightCm, trendStart) *
                activityFactor(p.activityLevel) +
            previousAdjustment;

    var method = 'rate';
    var raw = (observedRate - plannedRate) * kcalPerKg / 7;
    if (dailyIntake != null && dailyIntake.isNotEmpty) {
      final logged = [
        for (final e in dailyIntake.entries)
          if (!day(e.key).isBefore(t0) && !day(e.key).isAfter(pts.last.$1))
            e.value
      ];
      if (logged.length >= replanIntakeCoverage * (span + 1)) {
        final observedTdee = logged.reduce((a, b) => a + b) / logged.length +
            observedRate * kcalPerKg / 7;
        raw = observedTdee - plannedTdee;
        method = 'intake';
      }
    }

    final step = (raw * replanDamping).clamp(-replanMaxAdjust, replanMaxAdjust);
    final newAdjustment = (previousAdjustment + step)
        .clamp(-replanMaxAdjust * 2, replanMaxAdjust * 2)
        .toDouble();

    final current =
        p.copyWith(weightKg: (trendNow * 10).roundToDouble() / 10);
    final newPlan = plan(current, goalDate, today,
        tdeeAdjustment: newAdjustment,
        acknowledgedAssertive: acknowledgedAssertive);

    final String why;
    if (observedRate < plannedRate) {
      why = 'You lost ${observedRate.toStringAsFixed(2)} kg a week against the '
          '${plannedRate.toStringAsFixed(2)} kg planned, so your body is likely '
          'using about ${roundHalfUp(step).abs()} kcal a day less than '
          'estimated. Your target has been updated.';
    } else if (observedRate > plannedRate) {
      why = 'You lost ${observedRate.toStringAsFixed(2)} kg a week, faster '
          'than the ${plannedRate.toStringAsFixed(2)} kg planned, so your '
          'target has been raised by about ${roundHalfUp(step).abs()} kcal a day.';
    } else {
      why = 'Your weight is tracking the plan, so nothing changed.';
    }

    return ReplanResult(
      applied: true,
      reason: why,
      observedWeeklyRateKg: _round2(observedRate),
      plannedWeeklyRateKg: _round2(plannedRate),
      trendWeightKg: (trendNow * 10).roundToDouble() / 10,
      tdeeAdjustmentKcal: roundHalfUp(newAdjustment),
      method: method,
      plan: newPlan.withLeadingMessage(why),
    );
  }
}

/// Status values, identical strings to planner.py.
class PlanStatus {
  PlanStatus._();
  static const ok = 'ok';
  static const needsAcknowledgement = 'needs_acknowledgement';
  static const adjusted = 'adjusted';
  static const maintain = 'maintain';
  static const targetWeightUnsafe = 'target_weight_unsafe';
  static const noSafeDeficit = 'no_safe_deficit';
}

@immutable
class PlannerProfile {
  final String sex;
  final int age;
  final double heightCm;
  final double weightKg;
  final double targetWeightKg;
  final String activityLevel;

  const PlannerProfile({
    required this.sex,
    required this.age,
    required this.heightCm,
    required this.weightKg,
    required this.targetWeightKg,
    required this.activityLevel,
  });

  PlannerProfile copyWith({double? weightKg}) => PlannerProfile(
        sex: sex,
        age: age,
        heightCm: heightCm,
        weightKg: weightKg ?? this.weightKg,
        targetWeightKg: targetWeightKg,
        activityLevel: activityLevel,
      );
}

@immutable
class EnergyPlan {
  final String status;
  final String tier;
  final int bmr;
  final int maintenanceKcal;
  final int tdeeAdjustmentKcal;
  final int intakeFloorKcal;
  final double weightToLoseKg;
  final int daysAvailable;
  final DateTime requestedGoalDate;
  final int requestedDailyDeficitKcal;
  final int requestedTargetKcal;
  final double requestedWeeklyRateKg;
  final int dailyTargetKcal;
  final int dailyDeficitKcal;
  final double weeklyRateKg;
  final DateTime effectiveGoalDate;
  final DateTime? earliestSafeDate;
  final DateTime? standardPaceDate;
  final bool requiresAcknowledgement;
  final Map<String, int> mealTargetsKcal;
  final Map<String, int> macroTargetsG;
  final double minHealthyTargetKg;
  final List<String> messages;

  const EnergyPlan({
    required this.status,
    required this.tier,
    required this.bmr,
    required this.maintenanceKcal,
    required this.tdeeAdjustmentKcal,
    required this.intakeFloorKcal,
    required this.weightToLoseKg,
    required this.daysAvailable,
    required this.requestedGoalDate,
    required this.requestedDailyDeficitKcal,
    required this.requestedTargetKcal,
    required this.requestedWeeklyRateKg,
    required this.dailyTargetKcal,
    required this.dailyDeficitKcal,
    required this.weeklyRateKg,
    required this.effectiveGoalDate,
    required this.earliestSafeDate,
    required this.standardPaceDate,
    required this.requiresAcknowledgement,
    required this.mealTargetsKcal,
    required this.macroTargetsG,
    required this.minHealthyTargetKg,
    required this.messages,
  });

  /// True when the user's own date was kept (possibly after acknowledging).
  bool get keepsRequestedDate => status == PlanStatus.ok;

  bool get wasAdjusted => status == PlanStatus.adjusted;

  bool get isBlocked =>
      status == PlanStatus.targetWeightUnsafe ||
      status == PlanStatus.noSafeDeficit;

  int mealTarget(String slot) => mealTargetsKcal[slot] ?? 0;

  String get tierLabel => switch (tier) {
        'gentle' => 'Gentle',
        'standard' => 'Standard',
        'assertive' => 'Assertive',
        'maintain' => 'Maintain',
        _ => 'Not safe',
      };

  EnergyPlan withLeadingMessage(String m) => EnergyPlan(
        status: status,
        tier: tier,
        bmr: bmr,
        maintenanceKcal: maintenanceKcal,
        tdeeAdjustmentKcal: tdeeAdjustmentKcal,
        intakeFloorKcal: intakeFloorKcal,
        weightToLoseKg: weightToLoseKg,
        daysAvailable: daysAvailable,
        requestedGoalDate: requestedGoalDate,
        requestedDailyDeficitKcal: requestedDailyDeficitKcal,
        requestedTargetKcal: requestedTargetKcal,
        requestedWeeklyRateKg: requestedWeeklyRateKg,
        dailyTargetKcal: dailyTargetKcal,
        dailyDeficitKcal: dailyDeficitKcal,
        weeklyRateKg: weeklyRateKg,
        effectiveGoalDate: effectiveGoalDate,
        earliestSafeDate: earliestSafeDate,
        standardPaceDate: standardPaceDate,
        requiresAcknowledgement: requiresAcknowledgement,
        mealTargetsKcal: mealTargetsKcal,
        macroTargetsG: macroTargetsG,
        minHealthyTargetKg: minHealthyTargetKg,
        messages: List.unmodifiable([m, ...messages]),
      );
}

@immutable
class ReplanResult {
  final bool applied;
  final String reason;
  final double? observedWeeklyRateKg;
  final double? plannedWeeklyRateKg;
  final double? trendWeightKg;
  final int tdeeAdjustmentKcal;
  final String? method;
  final EnergyPlan plan;

  const ReplanResult({
    required this.applied,
    required this.reason,
    this.observedWeeklyRateKg,
    this.plannedWeeklyRateKg,
    this.trendWeightKg,
    required this.tdeeAdjustmentKcal,
    this.method,
    required this.plan,
  });
}
