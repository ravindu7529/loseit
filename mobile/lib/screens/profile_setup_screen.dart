import 'dart:async';

import 'package:flutter/gestures.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:provider/provider.dart';

import '../models/user_profile.dart';
import '../services/energy_planner.dart';
import '../state/app_state.dart';
import '../widgets/common.dart';

/// The questions of onboarding, asked one per screen.
enum _Step {
  pregnant,
  eating,
  medical,
  disclaimer,
  sex,
  age,
  height,
  weight,
  activity,
  goalWeight,
  goalDate,
  diet,
  spice,
  avoid,
}

/// Onboarding / profile editing, one question per screen:
///
///  * Safety screening (proposal section 3.5) - adults only, and not for
///    pregnancy, eating disorders or conditions needing a supervised diet.
///    Each question is its own screen, then the disclaimer.
///  * About you: sex, then age, height and weight on ruler sliders.
///  * Activity level.
///  * Goal weight (ruler), then goal date with a live preview of the
///    timeline-aware plan (tier, daily target, earliest safe date).
///  * Diet, spice, and allergies / foods to avoid.
///
/// Single-choice questions move on by themselves once answered.
class ProfileSetupScreen extends StatefulWidget {
  const ProfileSetupScreen({super.key, this.isEditing = false});

  /// When true the screen is opened from the app rather than onboarding,
  /// so it starts after the screening steps and ends with "Save changes".
  final bool isEditing;

  @override
  State<ProfileSetupScreen> createState() => _ProfileSetupScreenState();
}

class _ProfileSetupScreenState extends State<ProfileSetupScreen> {
  final _formKey = GlobalKey<FormState>();

  static final int _lastStep = _Step.values.length - 1;
  int _currentStep = 0;
  bool _forward = true;

  _Step get _step => _Step.values[_currentStep];

  int get _firstStep => widget.isEditing && _disclaimer ? _Step.sex.index : 0;

  late double _age;
  late double _height;
  late double _weight;
  late double _targetWeight;
  late TextEditingController _allergies;

  late String _gender;
  late String _activity;
  late String _diet;
  late String _spice;

  DateTime? _goalDate;
  bool _ackAssertive = false;

  /// Screening answers; null until the question has been answered.
  bool? _pregnant;
  bool? _eatingDisorder;
  bool? _medical;
  bool _disclaimer = false;

  bool _busy = false;

  static const List<Map<String, String>> _commonAllergens = [
    {'label': 'Peanuts & nuts', 'value': 'nuts'},
    {'label': 'Dairy & milk', 'value': 'dairy'},
    {'label': 'Shellfish & prawns', 'value': 'shellfish'},
    {'label': 'Eggs', 'value': 'egg'},
    {'label': 'Gluten / wheat', 'value': 'gluten'},
    {'label': 'Bitter gourd (karawila)', 'value': 'karawila'},
    {'label': 'Mushrooms', 'value': 'mushroom'},
    {'label': 'Coconut milk / pol', 'value': 'coconut'},
    {'label': 'Kithul treacle', 'value': 'kithul'},
    {'label': 'Fish / sprats', 'value': 'fish'},
  ];

  // Slider ranges.
  static const double _minHeight = 100, _maxHeight = 250;
  static const double _minWeight = 25, _maxWeight = 300;
  static const double _minGoal = 30, _maxGoal = 300;
  static const double _maxAge = 100;

  @override
  void initState() {
    super.initState();
    final p = context.read<AppState>().profile;
    _age = p.age.toDouble().clamp(UserProfile.minAge.toDouble(), _maxAge);
    _height = p.heightCm.roundToDouble().clamp(_minHeight, _maxHeight);
    _weight = _round1(p.weightKg).clamp(_minWeight, _maxWeight);
    _targetWeight = _round1(p.targetWeightKg).clamp(_minGoal, _maxGoal);
    _allergies = TextEditingController(text: p.allergies);
    _gender = p.gender;
    _activity = p.activityLevel;
    _diet = p.dietaryPref;
    _spice = p.spicePref;
    _goalDate = p.goalDate;
    _ackAssertive = p.acknowledgedAssertive;
    _disclaimer = p.acceptedDisclaimer;
    // Someone who already finished screening has answered these.
    if (_disclaimer) {
      _pregnant = p.isPregnantOrBreastfeeding;
      _eatingDisorder = p.hasEatingDisorder;
      _medical = p.hasMedicalCondition;
    }
    // Editing an existing profile skips the screening the user already did.
    _currentStep = _firstStep;
  }

  static double _round1(double v) => (v * 10).roundToDouble() / 10;

  /// Profile built from whatever is in the form right now.
  UserProfile get _draft {
    final p = context.read<AppState>().profile;
    return p.copyWith(
      age: _age.round(),
      gender: _gender,
      heightCm: _height,
      weightKg: _weight,
      targetWeightKg: _targetWeight,
      activityLevel: _activity,
      goalDate: _goalDate,
      acknowledgedAssertive: _ackAssertive,
      isPregnantOrBreastfeeding: _pregnant ?? false,
      hasEatingDisorder: _eatingDisorder ?? false,
      hasMedicalCondition: _medical ?? false,
      acceptedDisclaimer: _disclaimer,
    );
  }

  /// Live preview of the plan; null while the form is incomplete.
  EnergyPlan? get _previewPlan {
    try {
      return _draft.energyPlan();
    } catch (_) {
      return null;
    }
  }

  bool get _goalStepOk {
    final plan = _previewPlan;
    if (plan == null || plan.isBlocked) return false;
    if (plan.requiresAcknowledgement && !_ackAssertive) return false;
    return true;
  }

  bool get _canContinue => switch (_step) {
    _Step.pregnant => _pregnant == false,
    _Step.eating => _eatingDisorder == false,
    _Step.medical => _medical == false,
    _Step.disclaimer => _disclaimer,
    _Step.goalWeight => !(_previewPlan?.isBlocked ?? true),
    _Step.goalDate => _goalStepOk,
    _ => true,
  };

  Future<void> _pickGoalDate() async {
    final today = DateTime.now();
    final plan = _previewPlan;
    final initial =
        _goalDate ??
        plan?.standardPaceDate ??
        today.add(const Duration(days: 90));
    final picked = await showDatePicker(
      context: context,
      initialDate: initial.isAfter(today)
          ? initial
          : today.add(const Duration(days: 30)),
      firstDate: today.add(const Duration(days: 1)),
      lastDate: today.add(const Duration(days: 3 * 365)),
      helpText: 'Reach my goal by',
    );
    if (picked != null) {
      setState(() {
        _goalDate = picked;
        _ackAssertive = false;
      });
    }
  }

  @override
  void dispose() {
    _allergies.dispose();
    super.dispose();
  }

  bool _isAllergenSelected(String value) {
    final currentText = _allergies.text.trim();
    if (currentText.isEmpty) return false;
    final items = currentText
        .split(',')
        .map((s) => s.trim().toLowerCase())
        .toList();
    return items.contains(value.toLowerCase());
  }

  void _toggleAllergen(String value) {
    final currentText = _allergies.text.trim();
    final items = currentText.isEmpty
        ? <String>[]
        : currentText.split(',').map((s) => s.trim().toLowerCase()).toList();

    final valLow = value.toLowerCase();
    if (items.contains(valLow)) {
      items.remove(valLow);
    } else {
      items.add(valLow);
    }

    setState(() {
      _allergies.text = items.join(', ');
    });
  }

  /// Records a single-choice answer, then moves on by itself shortly after
  /// so the selection is seen first.
  void _choose(VoidCallback update) {
    setState(update);
    final at = _currentStep;
    Future.delayed(Motion.of(context, const Duration(milliseconds: 320)), () {
      if (!mounted || _busy || _currentStep != at || !_canContinue) return;
      if (_currentStep < _lastStep) _nextStep();
    });
  }

  void _nextStep() {
    FocusManager.instance.primaryFocus?.unfocus();
    if (!_canContinue) return;
    if (_currentStep < _lastStep) {
      HapticFeedback.selectionClick();
      setState(() {
        _forward = true;
        _currentStep++;
      });
    } else {
      _submit();
    }
  }

  void _prevStep() {
    FocusManager.instance.primaryFocus?.unfocus();
    if (_currentStep > _firstStep) {
      setState(() {
        _forward = false;
        _currentStep--;
      });
    } else if (widget.isEditing) {
      Navigator.of(context).maybePop();
    }
  }

  Future<void> _submit() async {
    setState(() => _busy = true);

    final appState = context.read<AppState>();
    var updated = _draft.copyWith(
      dietaryPref: _diet,
      spicePref: _spice,
      allergies: _allergies.text.trim(),
    );
    // An unsafe date is never kept: adopt the planner's earliest safe date
    // (the preview has already explained why) so the saved goal and the
    // plan the user sees always agree.
    final plan = updated.energyPlan();
    updated = updated.copyWith(
      goalDate: plan.effectiveGoalDate,
      acknowledgedAssertive: plan.requiresAcknowledgement ? true : null,
    );

    await appState.saveProfile(updated, completeOnboarding: !widget.isEditing);

    if (!mounted) return;
    setState(() => _busy = false);

    if (widget.isEditing) {
      Navigator.of(context).pop();
      ScaffoldMessenger.of(
        context,
      ).showSnackBar(const SnackBar(content: Text('Nutrition plan updated.')));
    }
  }

  /// Small heading above each question so people know where they are.
  String get _section => switch (_step) {
    _Step.pregnant ||
    _Step.eating ||
    _Step.medical ||
    _Step.disclaimer => 'Safety check',
    _Step.sex ||
    _Step.age ||
    _Step.height ||
    _Step.weight ||
    _Step.activity => 'About you',
    _Step.goalWeight || _Step.goalDate => 'Your goal',
    _ => 'Your food',
  };

  @override
  Widget build(BuildContext context) {
    final t = context.type;
    final p = context.palette;
    final total = _lastStep + 1 - _firstStep;
    final index = _currentStep - _firstStep;
    final isLast = _currentStep == _lastStep;
    final bottom = MediaQuery.viewPaddingOf(context).bottom;

    return Scaffold(
      body: Form(
        key: _formKey,
        child: Column(
          children: [
            // --- Top: back + progress -----------------------------------
            Padding(
              padding: EdgeInsets.fromLTRB(
                Space.screen,
                MediaQuery.paddingOf(context).top + Space.s8,
                Space.screen,
                Space.s8,
              ),
              child: Row(
                children: [
                  SizedBox(
                    width: Space.touchTarget,
                    child: (_currentStep > _firstStep || widget.isEditing)
                        ? CircleIconButton(
                            icon: _currentStep > _firstStep
                                ? AppIcons.back
                                : AppIcons.close,
                            tooltip: _currentStep > _firstStep
                                ? 'Back'
                                : 'Close',
                            onPressed: _busy ? null : _prevStep,
                          )
                        : null,
                  ),
                  const SizedBox(width: Space.s16),
                  Expanded(
                    child: Semantics(
                      label: 'Question ${index + 1} of $total',
                      child: ExcludeSemantics(
                        child: ClipRRect(
                          borderRadius: Radii.pillR,
                          child: Container(
                            height: 6,
                            color: p.hairline,
                            alignment: Alignment.centerLeft,
                            child: AnimatedFractionallySizedBox(
                              duration: Motion.of(context, Motion.medium),
                              curve: Motion.spring,
                              widthFactor: (index + 1) / total,
                              heightFactor: 1,
                              child: DecoratedBox(
                                decoration: BoxDecoration(
                                  color: p.ink,
                                  borderRadius: Radii.pillR,
                                ),
                              ),
                            ),
                          ),
                        ),
                      ),
                    ),
                  ),
                  const SizedBox(width: Space.s16),
                  Text(
                    '${index + 1}/$total',
                    style: t.caption.copyWith(fontFeatures: AppType.tabular),
                  ),
                ],
              ),
            ),

            // --- Question ------------------------------------------------
            Expanded(
              child: AnimatedSwitcher(
                duration: Motion.of(context, Motion.medium),
                switchInCurve: Motion.spring,
                switchOutCurve: Curves.easeInCubic,
                transitionBuilder: (child, anim) {
                  final incoming =
                      child.key == ValueKey('step_page_$_currentStep');
                  final dx = (incoming ? 1 : -1) * (_forward ? 1 : -1) * 0.08;
                  return FadeTransition(
                    opacity: anim,
                    child: SlideTransition(
                      position: Tween(
                        begin: Offset(dx, 0),
                        end: Offset.zero,
                      ).animate(anim),
                      child: child,
                    ),
                  );
                },
                layoutBuilder: (current, previous) => Stack(
                  alignment: Alignment.topCenter,
                  children: [...previous, ?current],
                ),
                child: SingleChildScrollView(
                  key: ValueKey('step_page_$_currentStep'),
                  keyboardDismissBehavior:
                      ScrollViewKeyboardDismissBehavior.onDrag,
                  padding: const EdgeInsets.fromLTRB(
                    Space.screen,
                    Space.s24,
                    Space.screen,
                    Space.s24,
                  ),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    children: _stepContent(context),
                  ),
                ),
              ),
            ),

            // --- Bottom action ------------------------------------------
            Padding(
              padding: EdgeInsets.fromLTRB(
                Space.screen,
                Space.s8,
                Space.screen,
                Space.s12 + bottom,
              ),
              child: ElevatedButton(
                key: const ValueKey('wizard_next_button'),
                style: ElevatedButton.styleFrom(
                  minimumSize: const Size.fromHeight(Space.buttonHeight),
                ),
                onPressed: _busy || !_canContinue ? null : _nextStep,
                child: _busy
                    ? SizedBox(
                        width: 20,
                        height: 20,
                        child: CircularProgressIndicator(
                          strokeWidth: 2,
                          color: p.onInk,
                        ),
                      )
                    : Text(
                        !isLast
                            ? 'Continue'
                            : (widget.isEditing
                                  ? 'Save Changes'
                                  : 'Calculate My Plan'),
                      ),
              ),
            ),
          ],
        ),
      ),
    );
  }

  Widget _title(String title, [String? subtitle]) {
    final t = context.type;
    final p = context.palette;
    return Padding(
      padding: const EdgeInsets.only(bottom: Space.s32),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(
            _section.toUpperCase(),
            style: t.caption.copyWith(
              color: p.ink,
              fontWeight: FontWeight.w600,
              letterSpacing: 1.1,
            ),
          ),
          const SizedBox(height: Space.s8),
          Semantics(header: true, child: Text(title, style: t.display)),
          if (subtitle != null) ...[
            const SizedBox(height: Space.s8),
            Text(subtitle, style: t.bodySecondary),
          ],
        ],
      ),
    );
  }

  /// A yes/no screening question: "No" moves on, "Yes" explains why the
  /// app is not suitable.
  List<Widget> _yesNo({
    required String id,
    required String title,
    String? subtitle,
    required bool? value,
    required ValueChanged<bool> onChanged,
  }) {
    return [
      _title(title, subtitle),
      _OptionCard(
        key: ValueKey('screen_${id}_no'),
        title: 'No',
        icon: AppIcons.check,
        selected: value == false,
        onTap: () => _choose(() => onChanged(false)),
      ),
      const SizedBox(height: Space.s12),
      _OptionCard(
        key: ValueKey('screen_${id}_yes'),
        title: 'Yes',
        icon: AppIcons.close,
        selected: value == true,
        onTap: () => setState(() => onChanged(true)),
      ),
      if (value == true) ...[
        const SizedBox(height: Space.s20),
        NoticeBanner(
          icon: AppIcons.health,
          tone: Tone.error,
          message:
              'Sorry, this app is not the right tool for you. '
              '${_draft.exclusionReason ?? ''}',
        ),
      ],
    ];
  }

  List<Widget> _stepContent(BuildContext context) {
    final p = context.palette;
    final t = context.type;
    switch (_step) {
      // ---------------------------------------------------------------
      case _Step.pregnant:
        return _yesNo(
          id: 'pregnant',
          title: 'Are you pregnant or breastfeeding?',
          subtitle: 'Three quick safety questions before we start.',
          value: _pregnant,
          onChanged: (v) => _pregnant = v,
        );

      case _Step.eating:
        return _yesNo(
          id: 'eating',
          title: 'Have you ever had an eating disorder?',
          value: _eatingDisorder,
          onChanged: (v) => _eatingDisorder = v,
        );

      case _Step.medical:
        return _yesNo(
          id: 'medical',
          title: 'Has a doctor put you on a special diet?',
          subtitle: 'For example, for diabetes or kidney disease.',
          value: _medical,
          onChanged: (v) => _medical = v,
        );

      case _Step.disclaimer:
        return [
          _title('One last thing'),
          SurfaceCard(
            child: Material(
              type: MaterialType.transparency,
              child: CheckboxListTile(
                key: const ValueKey('screen_disclaimer'),
                contentPadding: EdgeInsets.zero,
                controlAffinity: ListTileControlAffinity.leading,
                value: _disclaimer,
                onChanged: (v) {
                  HapticFeedback.selectionClick();
                  setState(() => _disclaimer = v ?? false);
                },
                title: Text(
                  'I understand Spice & Scale gives general guidance only. It '
                  'is not medical advice and does not replace a doctor or '
                  'dietitian.',
                  style: t.body,
                ),
              ),
            ),
          ),
        ];

      // ---------------------------------------------------------------
      case _Step.sex:
        return [
          _title(
            "What's your sex?",
            'This helps us work out how many calories you burn.',
          ),
          for (final g in kGenders) ...[
            _OptionCard(
              key: ValueKey('sex_$g'),
              title: g,
              icon: AppIcons.profile,
              selected: _gender == g,
              onTap: () => _choose(() => _gender = g),
            ),
            const SizedBox(height: Space.s12),
          ],
        ];

      case _Step.age:
        return [
          _title('How old are you?'),
          _RulerPicker(
            key: const ValueKey('picker_age'),
            label: 'Age',
            unit: 'years',
            value: _age,
            min: UserProfile.minAge.toDouble(),
            max: _maxAge,
            step: 1,
            majorEvery: 5,
            labelEvery: 10,
            onChanged: (v) => setState(() => _age = v),
          ),
        ];

      case _Step.height:
        final inches = _height / 2.54;
        var ft = inches ~/ 12;
        var inch = (inches - ft * 12).round();
        if (inch == 12) {
          ft++;
          inch = 0;
        }
        return [
          _title('How tall are you?'),
          _RulerPicker(
            key: const ValueKey('picker_height'),
            label: 'Height',
            unit: 'cm',
            caption: "That's about $ft ft $inch in",
            value: _height,
            min: _minHeight,
            max: _maxHeight,
            step: 1,
            majorEvery: 5,
            labelEvery: 10,
            onChanged: (v) => setState(() => _height = v),
          ),
        ];

      case _Step.weight:
        final bmi = _weight / ((_height / 100) * (_height / 100));
        return [
          _title('What do you weigh now?'),
          _RulerPicker(
            key: const ValueKey('picker_weight'),
            label: 'Current weight',
            unit: 'kg',
            caption: 'BMI ${bmi.toStringAsFixed(1)}',
            value: _weight,
            min: _minWeight,
            max: _maxWeight,
            step: 0.1,
            decimals: 1,
            majorEvery: 5,
            labelEvery: 50,
            onChanged: (v) => setState(() {
              _weight = v;
              _ackAssertive = false;
            }),
          ),
        ];

      // ---------------------------------------------------------------
      case _Step.activity:
        return [
          _title('How active are you?', 'Think of a normal day.'),
          for (final level in kActivityLevels) ...[
            _OptionCard(
              key: ValueKey('activity_$level'),
              title: level,
              subtitle: kActivityBlurb[level],
              icon: AppIcons.run,
              selected: _activity == level,
              onTap: () => _choose(() => _activity = level),
            ),
            const SizedBox(height: Space.s12),
          ],
        ];

      // ---------------------------------------------------------------
      case _Step.goalWeight:
        final plan = _previewPlan;
        final diff = _weight - _targetWeight;
        return [
          _title("What's your goal weight?"),
          _RulerPicker(
            key: const ValueKey('picker_goal'),
            label: 'Goal weight',
            unit: 'kg',
            caption: diff > 0.05
                ? '${diff.toStringAsFixed(1)} kg to lose'
                : 'Same as now: we will help you maintain',
            value: _targetWeight,
            min: _minGoal,
            max: _maxGoal,
            step: 0.1,
            decimals: 1,
            majorEvery: 5,
            labelEvery: 50,
            onChanged: (v) => setState(() {
              _targetWeight = v;
              _ackAssertive = false;
            }),
          ),
          if (plan != null && plan.isBlocked) ...[
            const SizedBox(height: Space.s20),
            NoticeBanner(
              icon: AppIcons.health,
              tone: Tone.error,
              message: plan.messages.join(' '),
            ),
          ],
        ];

      case _Step.goalDate:
        return [
          _title(
            'When do you want to get there?',
            'Too fast is not safe, so we will suggest a better date if '
                'needed.',
          ),
          _DateField(
            key: const ValueKey('goal_date_button'),
            text: _goalDate == null ? 'Choose a date' : _formatDate(_goalDate!),
            placeholder: _goalDate == null,
            onTap: _pickGoalDate,
          ),
          const SizedBox(height: Space.s24),
          if (_previewPlan case final plan?)
            _PlanPreview(
              plan: plan,
              userPickedDate: _goalDate != null,
              acknowledged: _ackAssertive,
              onAcknowledge: (v) => setState(() => _ackAssertive = v),
              onUseDate: (d) => setState(() {
                _goalDate = d;
                _ackAssertive = false;
              }),
            ),
        ];

      // ---------------------------------------------------------------
      case _Step.diet:
        return [
          _title('How do you eat?', "We'll only show recipes that fit."),
          for (final d in kDietaryPrefs) ...[
            _OptionCard(
              key: ValueKey('diet_$d'),
              title: d,
              icon: d == 'Vegan'
                  ? AppIcons.leaf
                  : d == 'Vegetarian'
                  ? AppIcons.carbs
                  : d == 'Pescatarian'
                  ? AppIcons.foodGroup('Seafood')
                  : AppIcons.recipes,
              selected: _diet == d,
              onTap: () => _choose(() => _diet = d),
            ),
            const SizedBox(height: Space.s12),
          ],
        ];

      case _Step.spice:
        return [
          _title('How spicy do you like it?'),
          for (final s in kSpicePrefs) ...[
            _OptionCard(
              key: ValueKey('spice_$s'),
              title: s == 'Hot' ? 'Hot & spicy' : s,
              subtitle: switch (s) {
                'Mild' => 'Gentle, family-friendly heat',
                'Medium' => 'A noticeable kick',
                _ => 'Bring on the chilli',
              },
              icon: AppIcons.flame,
              selected: _spice == s,
              onTap: () => _choose(() => _spice = s),
            ),
            const SizedBox(height: Space.s12),
          ],
        ];

      // ---------------------------------------------------------------
      case _Step.avoid:
        return [
          _title(
            'Anything you can\'t eat?',
            'Tap any that apply. We will never suggest recipes with them.',
          ),
          Wrap(
            spacing: Space.s8,
            runSpacing: Space.s4,
            children: [
              for (final item in _commonAllergens)
                TagChip(
                  key: ValueKey('allergen_${item['value']}'),
                  label: item['label']!,
                  icon: _isAllergenSelected(item['value']!)
                      ? AppIcons.check
                      : null,
                  selected: _isAllergenSelected(item['value']!),
                  onTap: () => _toggleAllergen(item['value']!),
                ),
            ],
          ),
          const SizedBox(height: Space.s24),
          _Field(
            label: 'Anything else? (separate with commas)',
            child: TextFormField(
              controller: _allergies,
              maxLines: 3,
              minLines: 2,
              decoration: InputDecoration(
                hintText: 'e.g. peanuts, dairy, mushrooms, kithul',
                border: OutlineInputBorder(
                  borderRadius: Radii.cardR,
                  borderSide: BorderSide.none,
                ),
                enabledBorder: OutlineInputBorder(
                  borderRadius: Radii.cardR,
                  borderSide: BorderSide.none,
                ),
                focusedBorder: OutlineInputBorder(
                  borderRadius: Radii.cardR,
                  borderSide: BorderSide(color: p.ink, width: 1.2),
                ),
              ),
            ),
          ),
        ];
    }
  }

  static const _months = [
    'Jan',
    'Feb',
    'Mar',
    'Apr',
    'May',
    'Jun',
    'Jul',
    'Aug',
    'Sep',
    'Oct',
    'Nov',
    'Dec',
  ];

  static String _formatDate(DateTime d) =>
      '${d.day} ${_months[d.month - 1]} ${d.year}';
}

/// Horizontal ruler slider for a number: a big readout, a ruler you drag
/// (or scroll, or nudge with - / +) under a fixed deep-green marker, and
/// tap-the-number to type an exact value.
class _RulerPicker extends StatefulWidget {
  const _RulerPicker({
    super.key,
    required this.label,
    required this.unit,
    required this.value,
    required this.min,
    required this.max,
    required this.step,
    required this.onChanged,
    this.decimals = 0,
    this.majorEvery = 5,
    this.labelEvery = 10,
    this.caption,
  });

  final String label;
  final String unit;
  final double value;
  final double min;
  final double max;
  final double step;
  final int decimals;

  /// Every n-th tick is taller; every m-th tick also gets a number.
  final int majorEvery;
  final int labelEvery;
  final String? caption;
  final ValueChanged<double> onChanged;

  @override
  State<_RulerPicker> createState() => _RulerPickerState();
}

class _RulerPickerState extends State<_RulerPicker> {
  static const double _gap = 10;
  static const double _rulerHeight = 84;

  late final ScrollController _ctrl;
  late double _emitted;
  bool _syncing = false;
  Timer? _wheelSnap;

  int get _count => ((widget.max - widget.min) / widget.step).round() + 1;

  int _indexOf(double v) =>
      ((v - widget.min) / widget.step).round().clamp(0, _count - 1);

  double _valueAt(int i) => double.parse(
    (widget.min + i * widget.step).toStringAsFixed(widget.decimals),
  );

  String _fmt(double v) => v.toStringAsFixed(widget.decimals);

  int get _nearest => (_ctrl.offset / _gap).round().clamp(0, _count - 1);

  @override
  void initState() {
    super.initState();
    _emitted = widget.value;
    _ctrl = ScrollController(initialScrollOffset: _indexOf(widget.value) * _gap)
      ..addListener(_onScroll);
  }

  @override
  void didUpdateWidget(covariant _RulerPicker old) {
    super.didUpdateWidget(old);
    if (widget.value != _emitted) {
      _emitted = widget.value;
      WidgetsBinding.instance.addPostFrameCallback(
        (_) => _scrollTo(widget.value),
      );
    }
  }

  @override
  void dispose() {
    _wheelSnap?.cancel();
    _ctrl.dispose();
    super.dispose();
  }

  void _onScroll() {
    if (_syncing || !_ctrl.hasClients) return;
    final v = _valueAt(_nearest);
    if (v != _emitted) {
      _emitted = v;
      HapticFeedback.selectionClick();
      widget.onChanged(v);
    }
  }

  Future<void> _scrollTo(double v) async {
    if (!mounted || !_ctrl.hasClients) return;
    final target = _indexOf(v) * _gap;
    _syncing = true;
    try {
      if (Motion.reduced(context)) {
        _ctrl.jumpTo(target);
      } else {
        await _ctrl.animateTo(
          target,
          duration: Motion.short,
          curve: Curves.easeOutCubic,
        );
      }
    } finally {
      _syncing = false;
    }
  }

  void _snap() {
    if (_syncing || !_ctrl.hasClients) return;
    final target = _nearest * _gap;
    if ((_ctrl.offset - target).abs() < 0.5) return;
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted || !_ctrl.hasClients) return;
      _ctrl.animateTo(
        target,
        duration: const Duration(milliseconds: 160),
        curve: Curves.easeOut,
      );
    });
  }

  void _nudge(int ticks) {
    final v = _valueAt(_indexOf(widget.value) + ticks);
    if (v == widget.value) return;
    HapticFeedback.selectionClick();
    _emitted = v;
    widget.onChanged(v);
    _scrollTo(v);
  }

  /// Mouse wheels scroll vertically; turn that into ruler movement.
  void _onPointerSignal(PointerSignalEvent e) {
    if (e is! PointerScrollEvent) return;
    GestureBinding.instance.pointerSignalResolver.register(e, (event) {
      final s = event as PointerScrollEvent;
      if (!_ctrl.hasClients) return;
      final d = s.scrollDelta.dx.abs() > s.scrollDelta.dy.abs()
          ? s.scrollDelta.dx
          : s.scrollDelta.dy;
      _ctrl.jumpTo(
        (_ctrl.offset + d).clamp(0.0, _ctrl.position.maxScrollExtent),
      );
      _wheelSnap?.cancel();
      _wheelSnap = Timer(const Duration(milliseconds: 140), _snap);
    });
  }

  Future<void> _type() async {
    final v = await showDialog<double>(
      context: context,
      builder: (_) => _NumberEntryDialog(
        title: widget.label,
        unit: widget.unit,
        initial: _fmt(widget.value),
        decimals: widget.decimals,
        min: widget.min,
        max: widget.max,
      ),
    );
    if (v == null || !mounted) return;
    final snapped = _valueAt(_indexOf(v.clamp(widget.min, widget.max)));
    _emitted = snapped;
    widget.onChanged(snapped);
    _scrollTo(snapped);
  }

  @override
  Widget build(BuildContext context) {
    final p = context.palette;
    final t = context.type;
    final i = _indexOf(widget.value);

    return SurfaceCard(
      padding: const EdgeInsets.fromLTRB(0, Space.s24, 0, Space.s20),
      child: Column(
        children: [
          // --- Readout (tap to type) ---------------------------------
          Pressable(
            key: const ValueKey('picker_value'),
            onTap: _type,
            semanticLabel: 'Type ${widget.label.toLowerCase()}',
            excludeChildSemantics: true,
            child: Padding(
              padding: const EdgeInsets.symmetric(
                horizontal: Space.s16,
                vertical: Space.s4,
              ),
              child: FittedBox(
                fit: BoxFit.scaleDown,
                child: Row(
                  mainAxisSize: MainAxisSize.min,
                  crossAxisAlignment: CrossAxisAlignment.baseline,
                  textBaseline: TextBaseline.alphabetic,
                  children: [
                    Text(
                      _fmt(widget.value),
                      style: t.number(64).copyWith(color: p.ink),
                    ),
                    const SizedBox(width: Space.s8),
                    Text(widget.unit, style: t.unit(18)),
                    const SizedBox(width: Space.s8),
                    Icon(
                      AppIcons.edit,
                      size: IconSizes.small,
                      color: p.textTertiary,
                    ),
                  ],
                ),
              ),
            ),
          ),
          SizedBox(
            height: 20,
            child: widget.caption == null
                ? null
                : Text(widget.caption!, style: t.caption),
          ),
          const SizedBox(height: Space.s16),

          // --- Ruler ---------------------------------------------------
          Semantics(
            slider: true,
            label: widget.label,
            value: '${_fmt(widget.value)} ${widget.unit}',
            increasedValue: '${_fmt(_valueAt(i + 1))} ${widget.unit}',
            decreasedValue: '${_fmt(_valueAt(i - 1))} ${widget.unit}',
            onIncrease: () => _nudge(1),
            onDecrease: () => _nudge(-1),
            child: ExcludeSemantics(
              child: SizedBox(
                height: _rulerHeight,
                child: LayoutBuilder(
                  builder: (context, c) {
                    final side = (c.maxWidth - _gap) / 2;
                    return Stack(
                      alignment: Alignment.topCenter,
                      children: [
                        ShaderMask(
                          blendMode: BlendMode.dstIn,
                          shaderCallback: (r) => const LinearGradient(
                            colors: [
                              Color(0x00000000),
                              Color(0xFF000000),
                              Color(0xFF000000),
                              Color(0x00000000),
                            ],
                            stops: [0, 0.22, 0.78, 1],
                          ).createShader(r),
                          child: Listener(
                            onPointerSignal: _onPointerSignal,
                            child: ScrollConfiguration(
                              behavior: ScrollConfiguration.of(context)
                                  .copyWith(
                                    scrollbars: false,
                                    dragDevices: PointerDeviceKind.values
                                        .toSet(),
                                  ),
                              child:
                                  NotificationListener<ScrollEndNotification>(
                                    onNotification: (_) {
                                      _snap();
                                      return false;
                                    },
                                    child: ListView.builder(
                                      controller: _ctrl,
                                      scrollDirection: Axis.horizontal,
                                      physics: const ClampingScrollPhysics(),
                                      padding: EdgeInsets.symmetric(
                                        horizontal: side,
                                      ),
                                      itemExtent: _gap,
                                      itemCount: _count,
                                      itemBuilder: (context, k) =>
                                          _tick(context, k),
                                    ),
                                  ),
                            ),
                          ),
                        ),
                        // Fixed marker in the middle.
                        IgnorePointer(
                          child: Column(
                            children: [
                              Container(
                                width: 4,
                                height: 48,
                                decoration: BoxDecoration(
                                  color: p.ink,
                                  borderRadius: Radii.pillR,
                                ),
                              ),
                              const SizedBox(height: Space.s4),
                              Container(
                                width: 8,
                                height: 8,
                                decoration: BoxDecoration(
                                  color: p.ink,
                                  shape: BoxShape.circle,
                                ),
                              ),
                            ],
                          ),
                        ),
                      ],
                    );
                  },
                ),
              ),
            ),
          ),
          const SizedBox(height: Space.s12),

          // --- Nudge buttons -------------------------------------------
          Row(
            mainAxisAlignment: MainAxisAlignment.center,
            children: [
              CircleIconButton(
                key: const ValueKey('picker_minus'),
                icon: AppIcons.remove,
                tooltip: 'Decrease',
                onPressed: i > 0 ? () => _nudge(-1) : null,
              ),
              const SizedBox(width: Space.s16),
              Flexible(
                child: Text(
                  'Swipe the ruler',
                  style: t.caption,
                  textAlign: TextAlign.center,
                ),
              ),
              const SizedBox(width: Space.s16),
              CircleIconButton(
                key: const ValueKey('picker_plus'),
                icon: AppIcons.add,
                tooltip: 'Increase',
                onPressed: i < _count - 1 ? () => _nudge(1) : null,
              ),
            ],
          ),
        ],
      ),
    );
  }

  Widget _tick(BuildContext context, int k) {
    final p = context.palette;
    final t = context.type;
    final labelled = k % widget.labelEvery == 0;
    final major = k % widget.majorEvery == 0;
    final h = labelled ? 40.0 : (major ? 28.0 : 16.0);
    return Stack(
      clipBehavior: Clip.none,
      alignment: Alignment.topCenter,
      children: [
        Container(
          width: labelled ? 2 : 1.5,
          height: h,
          decoration: BoxDecoration(
            color: labelled
                ? p.textSecondary
                : p.textTertiary.withValues(alpha: major ? 0.9 : 0.5),
            borderRadius: Radii.pillR,
          ),
        ),
        if (labelled)
          Positioned(
            top: 50,
            child: Text(
              _valueAt(k).toStringAsFixed(0),
              style: t.caption.copyWith(fontFeatures: AppType.tabular),
            ),
          ),
      ],
    );
  }
}

/// Dialog for typing an exact number into a [_RulerPicker].
class _NumberEntryDialog extends StatefulWidget {
  const _NumberEntryDialog({
    required this.title,
    required this.unit,
    required this.initial,
    required this.decimals,
    required this.min,
    required this.max,
  });

  final String title;
  final String unit;
  final String initial;
  final int decimals;
  final double min;
  final double max;

  @override
  State<_NumberEntryDialog> createState() => _NumberEntryDialogState();
}

class _NumberEntryDialogState extends State<_NumberEntryDialog> {
  late final TextEditingController _ctrl = TextEditingController(
    text: widget.initial,
  );
  String? _error;

  @override
  void dispose() {
    _ctrl.dispose();
    super.dispose();
  }

  void _submit() {
    final v = double.tryParse(_ctrl.text.trim());
    if (v == null || v < widget.min || v > widget.max) {
      setState(
        () => _error =
            'Enter a number between ${widget.min.toStringAsFixed(0)} '
            'and ${widget.max.toStringAsFixed(0)}',
      );
      return;
    }
    Navigator.of(context).pop(v);
  }

  @override
  Widget build(BuildContext context) {
    return AlertDialog(
      title: Text(widget.title),
      content: TextField(
        key: const ValueKey('picker_input'),
        controller: _ctrl,
        autofocus: true,
        style: context.type.number(22, weight: FontWeight.w500),
        keyboardType: TextInputType.numberWithOptions(
          decimal: widget.decimals > 0,
        ),
        inputFormatters: [
          FilteringTextInputFormatter.allow(
            RegExp(widget.decimals > 0 ? r'^\d{0,3}\.?\d{0,1}' : r'^\d{0,3}'),
          ),
        ],
        decoration: InputDecoration(suffixText: widget.unit, errorText: _error),
        onSubmitted: (_) => _submit(),
      ),
      actions: [
        TextButton(
          onPressed: () => Navigator.of(context).pop(),
          child: const Text('Cancel'),
        ),
        TextButton(
          key: const ValueKey('picker_ok'),
          onPressed: _submit,
          child: const Text('Done'),
        ),
      ],
    );
  }
}

class _Field extends StatelessWidget {
  const _Field({required this.label, required this.child});

  final String label;
  final Widget child;

  @override
  Widget build(BuildContext context) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Padding(
          padding: const EdgeInsets.only(left: Space.s4, bottom: Space.s8),
          child: Text(label, style: context.type.labelSecondary),
        ),
        child,
      ],
    );
  }
}

class _DateField extends StatelessWidget {
  const _DateField({
    super.key,
    required this.text,
    required this.placeholder,
    required this.onTap,
  });

  final String text;
  final bool placeholder;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final p = context.palette;
    final t = context.type;
    return Pressable(
      onTap: onTap,
      semanticLabel: 'Goal date: $text',
      excludeChildSemantics: true,
      child: Container(
        height: 60,
        padding: const EdgeInsets.symmetric(horizontal: Space.s20),
        decoration: ShapeDecoration(
          color: p.surface,
          shape: const StadiumBorder(),
        ),
        child: Row(
          children: [
            Expanded(
              child: Text(
                text,
                style: placeholder
                    ? t.body.copyWith(color: p.textTertiary)
                    : t.number(20, weight: FontWeight.w500),
              ),
            ),
            Icon(
              AppIcons.calendar,
              size: IconSizes.inline,
              color: p.textSecondary,
            ),
          ],
        ),
      ),
    );
  }
}

/// Big selectable card - lime when selected.
class _OptionCard extends StatelessWidget {
  const _OptionCard({
    super.key,
    required this.title,
    required this.selected,
    required this.onTap,
    this.subtitle,
    this.icon,
  });

  final String title;
  final String? subtitle;
  final IconData? icon;
  final bool selected;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final p = context.palette;
    final t = context.type;
    final fg = selected ? p.onAccent : p.textPrimary;
    return Pressable(
      onTap: () {
        HapticFeedback.selectionClick();
        onTap();
      },
      selected: selected,
      semanticLabel: subtitle == null ? title : '$title. $subtitle',
      excludeChildSemantics: true,
      child: AnimatedContainer(
        duration: Motion.of(context, Motion.short),
        curve: Motion.spring,
        constraints: const BoxConstraints(minHeight: 72),
        padding: const EdgeInsets.symmetric(
          horizontal: Space.s20,
          vertical: Space.s16,
        ),
        decoration: ShapeDecoration(
          color: selected ? p.accent : p.surface,
          shape: Radii.smooth(Radii.card),
        ),
        child: Row(
          children: [
            if (icon != null) ...[
              Container(
                width: 40,
                height: 40,
                decoration: BoxDecoration(
                  color: selected
                      ? p.onAccent.withValues(alpha: 0.08)
                      : p.surfaceMuted,
                  shape: BoxShape.circle,
                ),
                child: Icon(icon, size: IconSizes.inline, color: fg),
              ),
              const SizedBox(width: Space.s16),
            ],
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(title, style: t.headline.copyWith(color: fg)),
                  if (subtitle != null && subtitle!.isNotEmpty) ...[
                    const SizedBox(height: Space.s2),
                    Text(
                      subtitle!,
                      style: t.caption.copyWith(
                        color: selected
                            ? p.onAccent.withValues(alpha: 0.7)
                            : p.textSecondary,
                      ),
                    ),
                  ],
                ],
              ),
            ),
            AnimatedOpacity(
              opacity: selected ? 1 : 0,
              duration: Motion.of(context, Motion.short),
              child: Icon(AppIcons.checkCircle, size: IconSizes.nav, color: fg),
            ),
          ],
        ),
      ),
    );
  }
}

/// Live result of the timeline-aware planner for the goal being entered.
class _PlanPreview extends StatelessWidget {
  const _PlanPreview({
    required this.plan,
    required this.userPickedDate,
    required this.acknowledged,
    required this.onAcknowledge,
    required this.onUseDate,
  });

  final EnergyPlan plan;
  final bool userPickedDate;
  final bool acknowledged;
  final ValueChanged<bool> onAcknowledge;
  final ValueChanged<DateTime> onUseDate;

  @override
  Widget build(BuildContext context) {
    final t = context.type;
    final p = context.palette;
    return SurfaceCard(
      key: const ValueKey('plan_preview'),
      highlight: !plan.isBlocked,
      color: plan.isBlocked ? p.errorSoft : null,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Wrap(
            alignment: WrapAlignment.spaceBetween,
            crossAxisAlignment: WrapCrossAlignment.center,
            spacing: Space.s12,
            runSpacing: Space.s8,
            children: [
              TierBadge(tier: plan.tier, label: plan.tierLabel),
              if (!plan.isBlocked)
                Text.rich(
                  TextSpan(
                    children: [
                      TextSpan(
                        text: '${plan.dailyTargetKcal}',
                        style: t.number(24).copyWith(color: p.onAccent),
                      ),
                      TextSpan(
                        text: ' kcal/day',
                        style: t.unit().copyWith(
                          color: p.onAccent.withValues(alpha: 0.7),
                        ),
                      ),
                    ],
                  ),
                  key: const ValueKey('plan_preview_target'),
                ),
            ],
          ),
          const SizedBox(height: Space.s12),
          if (!userPickedDate)
            Padding(
              padding: const EdgeInsets.only(bottom: Space.s8),
              child: Text(
                'No date chosen yet - showing a steady 0.5 kg/week pace.',
                style: t.caption.copyWith(
                  color: p.onAccent.withValues(alpha: 0.7),
                ),
              ),
            ),
          for (final m in plan.messages)
            Padding(
              padding: const EdgeInsets.only(bottom: Space.s8),
              child: Text(
                m,
                style: t.body.copyWith(
                  color: plan.isBlocked ? p.error : p.onAccent,
                ),
              ),
            ),
          if (!plan.isBlocked && plan.tier != 'maintain') ...[
            const SizedBox(height: Space.s8),
            Wrap(
              spacing: Space.s20,
              runSpacing: Space.s12,
              children: [
                _mini(context, 'Maintenance', '${plan.maintenanceKcal} kcal'),
                _mini(context, 'Deficit', '${plan.dailyDeficitKcal} kcal'),
                _mini(
                  context,
                  'Pace',
                  '${plan.weeklyRateKg.toStringAsFixed(2)} kg/wk',
                ),
                _mini(
                  context,
                  'Goal date',
                  EnergyPlanner.iso(plan.effectiveGoalDate),
                ),
              ],
            ),
          ],
          if (plan.wasAdjusted ||
              (plan.standardPaceDate != null && plan.tier == 'assertive')) ...[
            const SizedBox(height: Space.s16),
            Wrap(
              spacing: Space.s8,
              runSpacing: Space.s8,
              children: [
                if (plan.earliestSafeDate != null && plan.wasAdjusted)
                  AppButton.secondary(
                    key: const ValueKey('use_earliest_date'),
                    expand: false,
                    label: 'Use ${EnergyPlanner.iso(plan.earliestSafeDate!)}',
                    onPressed: () => onUseDate(plan.earliestSafeDate!),
                  ),
                if (plan.standardPaceDate != null)
                  AppButton.secondary(
                    key: const ValueKey('use_standard_date'),
                    expand: false,
                    label:
                        'Steadier: ${EnergyPlanner.iso(plan.standardPaceDate!)}',
                    onPressed: () => onUseDate(plan.standardPaceDate!),
                  ),
              ],
            ),
          ],
          if (plan.requiresAcknowledgement) ...[
            const SizedBox(height: Space.s8),
            Theme(
              data: Theme.of(context).copyWith(
                checkboxTheme: Theme.of(context).checkboxTheme.copyWith(
                  side: BorderSide(color: p.onAccent, width: 1.5),
                  fillColor: WidgetStateProperty.resolveWith(
                    (s) => s.contains(WidgetState.selected)
                        ? p.onAccent
                        : Colors.transparent,
                  ),
                  checkColor: WidgetStatePropertyAll(p.accent),
                ),
              ),
              child: CheckboxListTile(
                key: const ValueKey('ack_assertive'),
                contentPadding: EdgeInsets.zero,
                controlAffinity: ListTileControlAffinity.leading,
                value: acknowledged,
                onChanged: (v) {
                  HapticFeedback.selectionClick();
                  onAcknowledge(v ?? false);
                },
                title: Text(
                  'I understand this is a demanding pace (0.75-1 kg a week) '
                  'and will stop and seek advice if I feel unwell.',
                  style: t.caption.copyWith(color: p.onAccent),
                ),
              ),
            ),
          ],
        ],
      ),
    );
  }

  Widget _mini(BuildContext context, String label, String value) {
    final t = context.type;
    final p = context.palette;
    final fg = plan.isBlocked ? p.textPrimary : p.onAccent;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text(
          label,
          style: t.caption.copyWith(color: fg.withValues(alpha: 0.7)),
        ),
        Text(
          value,
          style: t.label.copyWith(color: fg, fontFeatures: AppType.tabular),
        ),
      ],
    );
  }
}
