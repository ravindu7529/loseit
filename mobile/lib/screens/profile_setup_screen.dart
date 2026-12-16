import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:provider/provider.dart';

import '../models/user_profile.dart';
import '../services/energy_planner.dart';
import '../state/app_state.dart';
import '../widgets/common.dart';

/// Onboarding / profile editing, one topic per screen:
///
///  0. Safety screening (proposal section 3.5) - adults only, and not for
///     pregnancy, eating disorders or conditions needing a supervised diet.
///  1. Body: age, sex, height, weight.
///  2. Activity level.
///  3. Goal & timeline: target weight and goal date, with a live preview of
///     the timeline-aware plan (tier, daily target, earliest safe date).
///  4. Diet.
///  5. Spice.
///  6. Allergies and foods to avoid.
class ProfileSetupScreen extends StatefulWidget {
  const ProfileSetupScreen({super.key, this.isEditing = false});

  /// When true the screen is opened from the app rather than onboarding,
  /// so it starts after the screening step and ends with "Save changes".
  final bool isEditing;

  @override
  State<ProfileSetupScreen> createState() => _ProfileSetupScreenState();
}

class _ProfileSetupScreenState extends State<ProfileSetupScreen> {
  final _formKey = GlobalKey<FormState>();

  static const int _lastStep = 6;
  static const int _goalStep = 3;
  int _currentStep = 0;
  bool _forward = true;

  int get _firstStep => widget.isEditing && _disclaimer ? 1 : 0;

  late TextEditingController _age;
  late TextEditingController _height;
  late TextEditingController _weight;
  late TextEditingController _targetWeight;
  late TextEditingController _allergies;

  late String _gender;
  late String _activity;
  late String _diet;
  late String _spice;

  DateTime? _goalDate;
  bool _ackAssertive = false;
  bool _pregnant = false;
  bool _eatingDisorder = false;
  bool _medical = false;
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

  @override
  void initState() {
    super.initState();
    final p = context.read<AppState>().profile;
    _age = TextEditingController(text: '${p.age}');
    _height = TextEditingController(text: p.heightCm.round().toString());
    _weight = TextEditingController(text: _trim(p.weightKg));
    _targetWeight = TextEditingController(text: _trim(p.targetWeightKg));
    _allergies = TextEditingController(text: p.allergies);
    _gender = p.gender;
    _activity = p.activityLevel;
    _diet = p.dietaryPref;
    _spice = p.spicePref;
    _goalDate = p.goalDate;
    _ackAssertive = p.acknowledgedAssertive;
    _pregnant = p.isPregnantOrBreastfeeding;
    _eatingDisorder = p.hasEatingDisorder;
    _medical = p.hasMedicalCondition;
    _disclaimer = p.acceptedDisclaimer;
    for (final c in [_age, _height, _weight, _targetWeight]) {
      c.addListener(_refresh);
    }
    // Editing an existing profile skips the screening the user already did.
    if (widget.isEditing && _disclaimer) _currentStep = 1;
  }

  void _refresh() {
    if (mounted) setState(() {});
  }

  /// Profile built from whatever is in the form right now.
  UserProfile get _draft {
    final p = context.read<AppState>().profile;
    return p.copyWith(
      age: int.tryParse(_age.text.trim()) ?? p.age,
      gender: _gender,
      heightCm: double.tryParse(_height.text.trim()) ?? p.heightCm,
      weightKg: double.tryParse(_weight.text.trim()) ?? p.weightKg,
      targetWeightKg:
          double.tryParse(_targetWeight.text.trim()) ?? p.targetWeightKg,
      activityLevel: _activity,
      goalDate: _goalDate,
      acknowledgedAssertive: _ackAssertive,
      isPregnantOrBreastfeeding: _pregnant,
      hasEatingDisorder: _eatingDisorder,
      hasMedicalCondition: _medical,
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

  bool get _screeningPassed =>
      _disclaimer && !_pregnant && !_eatingDisorder && !_medical;

  bool get _goalStepOk {
    final plan = _previewPlan;
    if (plan == null || plan.isBlocked) return false;
    if (plan.requiresAcknowledgement && !_ackAssertive) return false;
    return true;
  }

  bool get _canContinue => switch (_currentStep) {
    0 => _screeningPassed,
    _goalStep => _goalStepOk,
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

  static String _trim(double v) =>
      v == v.roundToDouble() ? v.round().toString() : v.toStringAsFixed(1);

  @override
  void dispose() {
    for (final c in [_age, _height, _weight, _targetWeight]) {
      c.removeListener(_refresh);
    }
    _age.dispose();
    _height.dispose();
    _weight.dispose();
    _targetWeight.dispose();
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

  void _nextStep() {
    FocusManager.instance.primaryFocus?.unfocus();
    if (_currentStep == 1 || _currentStep == _goalStep) {
      if (!_formKey.currentState!.validate()) return;
    }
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
            // --- Top: back + segmented progress ------------------------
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
                      label: 'Step ${index + 1} of $total',
                      child: ExcludeSemantics(
                        child: Row(
                          children: [
                            for (var i = 0; i < total; i++) ...[
                              if (i > 0) const SizedBox(width: Space.s4),
                              Expanded(
                                child: AnimatedContainer(
                                  duration: Motion.of(context, Motion.medium),
                                  curve: Motion.spring,
                                  height: 4,
                                  decoration: BoxDecoration(
                                    color: i <= index ? p.ink : p.hairline,
                                    borderRadius: Radii.pillR,
                                  ),
                                ),
                              ),
                            ],
                          ],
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

            // --- Step content -------------------------------------------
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

  Widget _title(String title, String subtitle) {
    final t = context.type;
    return Padding(
      padding: const EdgeInsets.only(bottom: Space.s32),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Semantics(header: true, child: Text(title, style: t.display)),
          const SizedBox(height: Space.s8),
          Text(subtitle, style: t.bodySecondary),
        ],
      ),
    );
  }

  TextStyle get _bigInput => context.type.number(22, weight: FontWeight.w500);

  List<Widget> _stepContent(BuildContext context) {
    switch (_currentStep) {
      // ---------------------------------------------------------------
      case 0:
        return [
          _title(
            'Before we start',
            'Spice & Scale is for healthy adults who want to lose weight. '
                'A few questions make sure it is safe for you.',
          ),
          _ScreeningQuestion(
            key: const ValueKey('screen_pregnant'),
            question: 'Are you pregnant or breastfeeding?',
            value: _pregnant,
            onChanged: (v) => setState(() => _pregnant = v),
          ),
          _ScreeningQuestion(
            key: const ValueKey('screen_eating'),
            question: 'Do you have, or have you had, an eating disorder?',
            value: _eatingDisorder,
            onChanged: (v) => setState(() => _eatingDisorder = v),
          ),
          _ScreeningQuestion(
            key: const ValueKey('screen_medical'),
            question:
                'Has a doctor asked you to follow a special diet '
                '(for example for diabetes or kidney disease)?',
            value: _medical,
            onChanged: (v) => setState(() => _medical = v),
          ),
          if (_pregnant || _eatingDisorder || _medical) ...[
            const SizedBox(height: Space.s4),
            NoticeBanner(
              icon: AppIcons.health,
              tone: Tone.error,
              message:
                  'This app is not the right tool for you. ${_draft.exclusionReason ?? ''}',
            ),
          ],
          const SizedBox(height: Space.s16),
          CheckboxListTile(
            key: const ValueKey('screen_disclaimer'),
            contentPadding: EdgeInsets.zero,
            controlAffinity: ListTileControlAffinity.leading,
            value: _disclaimer,
            onChanged: (v) {
              HapticFeedback.selectionClick();
              setState(() => _disclaimer = v ?? false);
            },
            title: Text(
              'I understand Spice & Scale gives general guidance only. It is '
              'not medical advice and does not replace a doctor or dietitian.',
              style: context.type.caption.copyWith(
                color: context.palette.textPrimary,
              ),
            ),
          ),
        ];

      // ---------------------------------------------------------------
      case 1:
        return [
          _title(
            'Tell us about yourself',
            "We'll compute your baseline metabolic rate (Mifflin-St Jeor) and a safe calorie deficit.",
          ),
          _Field(
            label: 'Sex',
            child: _SegmentedChoice(
              options: kGenders,
              selected: _gender,
              onChanged: (v) => setState(() => _gender = v),
            ),
          ),
          const SizedBox(height: Space.s20),
          _Field(
            label: 'Age',
            child: TextFormField(
              controller: _age,
              style: _bigInput,
              keyboardType: TextInputType.number,
              textInputAction: TextInputAction.next,
              inputFormatters: [FilteringTextInputFormatter.digitsOnly],
              decoration: const InputDecoration(suffixText: 'years'),
              validator: (v) =>
                  _validateRange(v, UserProfile.minAge, 100, 'age'),
            ),
          ),
          const SizedBox(height: Space.s20),
          _Field(
            label: 'Height',
            child: TextFormField(
              controller: _height,
              style: _bigInput,
              keyboardType: TextInputType.number,
              textInputAction: TextInputAction.next,
              inputFormatters: [FilteringTextInputFormatter.digitsOnly],
              decoration: const InputDecoration(suffixText: 'cm'),
              validator: (v) => _validateRange(v, 100, 250, 'height'),
            ),
          ),
          const SizedBox(height: Space.s20),
          _Field(
            label: 'Current weight',
            child: TextFormField(
              controller: _weight,
              style: _bigInput,
              keyboardType: const TextInputType.numberWithOptions(
                decimal: true,
              ),
              textInputAction: TextInputAction.done,
              inputFormatters: [_decimalFormatter],
              decoration: const InputDecoration(suffixText: 'kg'),
              validator: (v) => _validateRange(v, 25, 300, 'weight'),
            ),
          ),
        ];

      // ---------------------------------------------------------------
      case 2:
        return [
          _title(
            'How active are you?',
            'Your activity level sets how many calories you burn on a normal day.',
          ),
          for (final level in kActivityLevels) ...[
            _OptionCard(
              key: ValueKey('activity_$level'),
              title: level,
              subtitle: kActivityBlurb[level],
              icon: AppIcons.run,
              selected: _activity == level,
              onTap: () => setState(() => _activity = level),
            ),
            const SizedBox(height: Space.s12),
          ],
        ];

      // ---------------------------------------------------------------
      case _goalStep:
        return [
          _title(
            'Your goal and your deadline',
            'Pick the weight you want to reach and when. Your daily calories '
                'are worked out from both, and unsafe dates are moved to the '
                'earliest safe one.',
          ),
          _Field(
            label: 'Goal weight',
            child: TextFormField(
              key: const ValueKey('goal_weight_field'),
              controller: _targetWeight,
              style: _bigInput,
              keyboardType: const TextInputType.numberWithOptions(
                decimal: true,
              ),
              inputFormatters: [_decimalFormatter],
              decoration: const InputDecoration(suffixText: 'kg'),
              validator: (v) => _validateRange(v, 30, 300, 'goal weight'),
            ),
          ),
          const SizedBox(height: Space.s20),
          _Field(
            label: 'Reach it by',
            child: _DateField(
              key: const ValueKey('goal_date_button'),
              text: _goalDate == null
                  ? 'Choose a date'
                  : _formatDate(_goalDate!),
              placeholder: _goalDate == null,
              onTap: _pickGoalDate,
            ),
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
      case 4:
        return [
          _title(
            'How do you eat?',
            'Applied as a hard filter: recipes outside this are never shown.',
          ),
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
              onTap: () => setState(() => _diet = d),
            ),
            const SizedBox(height: Space.s12),
          ],
        ];

      // ---------------------------------------------------------------
      case 5:
        return [
          _title(
            'How much heat do you like?',
            'Used to match recipes to the spice level you enjoy.',
          ),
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
              onTap: () => setState(() => _spice = s),
            ),
            const SizedBox(height: Space.s12),
          ],
        ];

      // ---------------------------------------------------------------
      default:
        return [
          _title(
            'Anything to avoid?',
            'Recipes containing these are never recommended or generated for you.',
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
            label: 'Other foods or ingredients (comma-separated)',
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
                  borderSide: BorderSide(
                    color: context.palette.ink,
                    width: 1.2,
                  ),
                ),
              ),
            ),
          ),
          const SizedBox(height: Space.s12),
          NoticeBanner(
            icon: AppIcons.shield,
            message: 'Any recipe containing these terms will be hidden.',
          ),
        ];
    }
  }

  static final _decimalFormatter = FilteringTextInputFormatter.allow(
    RegExp(r'^\d{0,3}\.?\d{0,1}'),
  );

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

  static String? _validateRange(String? v, num lo, num hi, String label) {
    final value = double.tryParse((v ?? '').trim());
    if (value == null) return 'Enter your $label';
    if (value < lo || value > hi) return 'Enter a $label between $lo and $hi';
    return null;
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

/// Two-option pill segmented control (also used for yes/no).
class _SegmentedChoice extends StatelessWidget {
  const _SegmentedChoice({
    required this.options,
    required this.selected,
    required this.onChanged,
    this.labels,
  });

  final List<String> options;
  final String selected;
  final ValueChanged<String> onChanged;
  final Map<String, String>? labels;

  @override
  Widget build(BuildContext context) {
    final p = context.palette;
    final t = context.type;
    final i = options.indexOf(selected).clamp(0, options.length - 1);
    return Container(
      height: 52,
      padding: const EdgeInsets.all(Space.s4),
      decoration: ShapeDecoration(
        color: p.isDark ? p.surfaceElevated : p.surfaceMuted,
        shape: const StadiumBorder(),
      ),
      child: LayoutBuilder(
        builder: (context, c) {
          final w = c.maxWidth / options.length;
          return Stack(
            children: [
              AnimatedPositioned(
                duration: Motion.of(context, Motion.medium),
                curve: Motion.spring,
                left: w * i,
                top: 0,
                bottom: 0,
                width: w,
                child: DecoratedBox(
                  decoration: ShapeDecoration(
                    color: p.isDark ? p.surfaceMuted : p.surface,
                    shape: const StadiumBorder(),
                    shadows: Elevation.soft(p),
                  ),
                ),
              ),
              Row(
                children: [
                  for (final opt in options)
                    Expanded(
                      child: Pressable(
                        onTap: () {
                          HapticFeedback.selectionClick();
                          onChanged(opt);
                        },
                        selected: opt == selected,
                        semanticLabel: labels?[opt] ?? opt,
                        excludeChildSemantics: true,
                        child: Center(
                          child: Text(
                            labels?[opt] ?? opt,
                            style: t.label.copyWith(
                              color: opt == selected
                                  ? p.textPrimary
                                  : p.textSecondary,
                            ),
                          ),
                        ),
                      ),
                    ),
                ],
              ),
            ],
          );
        },
      ),
    );
  }
}

/// One yes/no screening question.
class _ScreeningQuestion extends StatelessWidget {
  const _ScreeningQuestion({
    super.key,
    required this.question,
    required this.value,
    required this.onChanged,
  });

  final String question;
  final bool value;
  final ValueChanged<bool> onChanged;

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.only(bottom: Space.s12),
      child: SurfaceCard(
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Text(question, style: context.type.body),
            const SizedBox(height: Space.s12),
            _SegmentedChoice(
              options: const ['no', 'yes'],
              labels: const {'no': 'No', 'yes': 'Yes'},
              selected: value ? 'yes' : 'no',
              onChanged: (v) => onChanged(v == 'yes'),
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
