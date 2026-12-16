import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:provider/provider.dart';

import '../screens/recipe_details_screen.dart';
import '../state/app_state.dart';
import 'common.dart';

/// Bottom-sheet studio for composing a custom Sri Lankan recipe.
class AiRecipeGeneratorSheet extends StatefulWidget {
  const AiRecipeGeneratorSheet({super.key});

  static Future<void> show(BuildContext context) {
    return showModalBottomSheet(
      context: context,
      isScrollControlled: true,
      useSafeArea: true,
      showDragHandle: false,
      builder: (_) => const AiRecipeGeneratorSheet(),
    );
  }

  @override
  State<AiRecipeGeneratorSheet> createState() => _AiRecipeGeneratorSheetState();
}

class _AiRecipeGeneratorSheetState extends State<AiRecipeGeneratorSheet> {
  final _controller = TextEditingController();
  final _focusNode = FocusNode();
  String _selectedMeal = 'Dinner';
  String? _selectedVibe;
  bool _loading = false;
  String? _error;
  int _loadingStepIndex = 0;
  Timer? _loadingTimer;

  static const List<String> _loadingMessages = [
    'Choosing Sri Lankan spices and herbs...',
    'Balancing coconut and oil for your target...',
    'Calculating calories and macros...',
    'Writing the cooking method...',
  ];

  static const List<String> _quickIngredients = [
    'Chicken',
    'Fish / tuna',
    'Coconut milk',
    'Gotukola / greens',
    'Dhal / parippu',
    'Kochchi & miris',
    'Garlic & ginger',
    'Curry leaves (karapincha)',
    'Eggs',
    'Sweet potato / manioc',
    'Tofu / soya',
    'Tomato & capsicum',
  ];

  static const List<String> _vibes = [
    'High protein',
    'Low calorie',
    'Quick (<20 min)',
    'Extra spicy',
    'Mild & creamy',
    'Low GI / diabetic friendly',
  ];

  static const List<Map<String, String>> _inspirationCards = [
    {
      'title': 'High-protein spicy kottu',
      'subtitle':
          'Shredded rotti with lean chicken, eggs, leeks & black pepper',
      'prompt':
          'Spicy Chicken Kottu with extra eggs, shredded carrots, leeks and low oil',
      'meal': 'Dinner',
      'group': 'Short Eats',
    },
    {
      'title': 'Creamy cashew & bean curry',
      'subtitle': 'Raw cashews simmered with green beans in coconut milk',
      'prompt':
          'Creamy Cashew and Green Bean Kiri Hodi with turmeric and fenugreek',
      'meal': 'Lunch',
      'group': 'Rice & Curry',
    },
    {
      'title': 'Devilled seer fish bowl',
      'subtitle': 'Seer fish with capsicum, tomatoes & tangy chilli sauce',
      'prompt':
          'Devilled Seer Fish with crispy capsicum, red onions and chili paste',
      'meal': 'Dinner',
      'group': 'Seafood',
    },
    {
      'title': 'Low-cal polos jackfruit curry',
      'subtitle': 'Village-style baby jackfruit with roasted curry powder',
      'prompt':
          'Low-calorie Village Style Polos Curry with roasted spices and minimal coconut milk',
      'meal': 'Lunch',
      'group': 'Vegetables',
    },
    {
      'title': 'Gotukola & dhal mallung',
      'subtitle': 'Sliced pennywort with tempered lentils & fresh coconut',
      'prompt':
          'Crisp Gotukola Mallung tossed with tempered red dhal and lime juice',
      'meal': 'Lunch',
      'group': 'Leafy Greens',
    },
    {
      'title': 'Kithul chia custard',
      'subtitle': 'Kithul treacle with coconut milk & chia seeds',
      'prompt':
          'Healthy Kithul Treacle and Chia Seed Coconut Pudding with crushed cardamom',
      'meal': 'Snack',
      'group': 'Dessert',
    },
  ];

  static const List<String> _meals = ['Breakfast', 'Lunch', 'Dinner', 'Snack'];

  @override
  void dispose() {
    _controller.dispose();
    _focusNode.dispose();
    _loadingTimer?.cancel();
    super.dispose();
  }

  void _startLoadingCycle() {
    _loadingStepIndex = 0;
    _loadingTimer?.cancel();
    _loadingTimer = Timer.periodic(const Duration(milliseconds: 2200), (timer) {
      if (mounted && _loading) {
        setState(() {
          _loadingStepIndex = (_loadingStepIndex + 1) % _loadingMessages.length;
        });
      } else {
        timer.cancel();
      }
    });
  }

  void _addIngredient(String ingredientWithEmoji) {
    HapticFeedback.selectionClick();
    final clean = ingredientWithEmoji.replaceAll(RegExp(r'^[^\w]+'), '').trim();
    final current = _controller.text.trim();
    if (current.isEmpty) {
      _controller.text = clean;
    } else if (!current.toLowerCase().contains(clean.toLowerCase())) {
      _controller.text = '$current, $clean';
    }
    _controller.selection = TextSelection.fromPosition(
      TextPosition(offset: _controller.text.length),
    );
  }

  void _applyVibe(String vibe) {
    HapticFeedback.selectionClick();
    setState(() {
      if (_selectedVibe == vibe) {
        _selectedVibe = null;
      } else {
        _selectedVibe = vibe;
        final cleanVibe = vibe.replaceAll(RegExp(r'^[^\w]+'), '').trim();
        final current = _controller.text.trim();
        if (current.isNotEmpty &&
            !current.toLowerCase().contains(cleanVibe.toLowerCase())) {
          _controller.text = '$current ($cleanVibe)';
        }
      }
    });
  }

  Future<void> _generate(String promptText) async {
    final clean = promptText.trim().replaceFirst(RegExp(r'^[^\w]+'), '');
    if (clean.isEmpty) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(
          content: Text(
            'Please describe your craving or select some ingredients first.',
          ),
          duration: Duration(seconds: 2),
        ),
      );
      return;
    }

    _focusNode.unfocus();
    setState(() {
      _loading = true;
      _error = null;
    });
    _startLoadingCycle();

    final state = context.read<AppState>();
    final result = await state.generateRecipe(clean, mealType: _selectedMeal);

    _loadingTimer?.cancel();
    if (!mounted) return;

    setState(() {
      _loading = false;
    });

    if (result != null) {
      HapticFeedback.heavyImpact();
      Navigator.of(context).pop();
      Navigator.of(context).push(
        MaterialPageRoute(
          builder: (_) => RecipeDetailsScreen(recipe: result.recipe),
        ),
      );
    } else {
      setState(() {
        _error =
            state.generationError ??
            'Could not connect to backend generator. Please ensure the server is active.';
      });
    }
  }

  @override
  Widget build(BuildContext context) {
    final state = context.watch<AppState>();
    final profile = state.profile;
    final t = context.type;
    final p = context.palette;
    final insets = MediaQuery.viewInsetsOf(context).bottom;
    final bottom = MediaQuery.viewPaddingOf(context).bottom;

    return Padding(
      padding: EdgeInsets.only(bottom: insets),
      child: ConstrainedBox(
        constraints: BoxConstraints(
          maxHeight: MediaQuery.sizeOf(context).height * 0.92,
        ),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            const SheetHandle(),
            Padding(
              padding: const EdgeInsets.fromLTRB(
                Space.screen,
                Space.s8,
                Space.s12,
                Space.s8,
              ),
              child: Row(
                children: [
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Semantics(
                          header: true,
                          child: Text('AI Recipe Generator', style: t.title),
                        ),
                        const SizedBox(height: Space.s2),
                        Text(
                          'Sri Lankan meals fitted to your calories',
                          style: t.caption,
                        ),
                      ],
                    ),
                  ),
                  CircleIconButton(
                    icon: AppIcons.close,
                    tooltip: 'Close',
                    background: p.surfaceMuted,
                    onPressed: _loading
                        ? null
                        : () => Navigator.of(context).pop(),
                  ),
                ],
              ),
            ),
            Flexible(
              child: SingleChildScrollView(
                keyboardDismissBehavior:
                    ScrollViewKeyboardDismissBehavior.onDrag,
                padding: const EdgeInsets.fromLTRB(
                  Space.screen,
                  Space.s12,
                  Space.screen,
                  Space.s16,
                ),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    if (profile.allergies.isNotEmpty ||
                        profile.dietaryPref.isNotEmpty) ...[
                      NoticeBanner(
                        icon: AppIcons.shield,
                        tone: Tone.success,
                        message: profile.allergies.isNotEmpty
                            ? 'Avoiding: ${profile.allergies}'
                            : 'Tailored for a ${profile.dietaryPref} diet',
                      ),
                      const SizedBox(height: Space.s20),
                    ],
                    Text(
                      'What would you like to eat?',
                      style: t.labelSecondary,
                    ),
                    const SizedBox(height: Space.s8),
                    TextField(
                      controller: _controller,
                      focusNode: _focusNode,
                      enabled: !_loading,
                      maxLines: 3,
                      minLines: 2,
                      style: t.body,
                      decoration: InputDecoration(
                        hintText: 'e.g. spicy chicken kottu with less oil',
                        fillColor: p.isDark ? p.surfaceElevated : p.background,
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
                        suffixIcon: _controller.text.isNotEmpty && !_loading
                            ? IconButton(
                                tooltip: 'Clear',
                                icon: const Icon(
                                  AppIcons.close,
                                  size: IconSizes.inline,
                                ),
                                onPressed: () =>
                                    setState(() => _controller.clear()),
                              )
                            : null,
                      ),
                      onChanged: (_) => setState(() {}),
                    ),
                    const SizedBox(height: Space.s20),

                    Text('Add what you have', style: t.labelSecondary),
                    const SizedBox(height: Space.s4),
                    SizedBox(
                      height: 48,
                      child: ListView.separated(
                        scrollDirection: Axis.horizontal,
                        itemCount: _quickIngredients.length,
                        separatorBuilder: (_, _) =>
                            const SizedBox(width: Space.s8),
                        itemBuilder: (context, i) => Center(
                          child: TagChip(
                            label: _quickIngredients[i],
                            dense: true,
                            icon: AppIcons.add,
                            onTap: _loading
                                ? null
                                : () => _addIngredient(_quickIngredients[i]),
                          ),
                        ),
                      ),
                    ),
                    const SizedBox(height: Space.s16),

                    Text('Meal', style: t.labelSecondary),
                    const SizedBox(height: Space.s8),
                    Row(
                      children: [
                        for (var i = 0; i < _meals.length; i++) ...[
                          if (i > 0) const SizedBox(width: Space.s8),
                          Expanded(
                            child: _MealTile(
                              label: _meals[i],
                              selected: _selectedMeal == _meals[i],
                              onTap: _loading
                                  ? null
                                  : () {
                                      HapticFeedback.selectionClick();
                                      setState(() => _selectedMeal = _meals[i]);
                                    },
                            ),
                          ),
                        ],
                      ],
                    ),
                    const SizedBox(height: Space.s20),

                    Text('Focus', style: t.labelSecondary),
                    const SizedBox(height: Space.s4),
                    Wrap(
                      spacing: Space.s8,
                      children: [
                        for (final vibe in _vibes)
                          TagChip(
                            label: vibe,
                            dense: true,
                            selected: _selectedVibe == vibe,
                            onTap: _loading ? null : () => _applyVibe(vibe),
                          ),
                      ],
                    ),
                    const SizedBox(height: Space.s24),

                    SectionHeader(title: 'Ideas'),
                    const SizedBox(height: Space.s8),
                    GroupedSection(
                      children: [
                        for (final card in _inspirationCards)
                          SettingsRow(
                            icon: AppIcons.foodGroup(card['group']!),
                            title: card['title']!,
                            subtitle: card['subtitle']!,
                            onTap: _loading
                                ? null
                                : () {
                                    HapticFeedback.lightImpact();
                                    _controller.text = card['prompt']!;
                                    setState(
                                      () => _selectedMeal = card['meal']!,
                                    );
                                  },
                          ),
                      ],
                    ),

                    if (_error != null) ...[
                      const SizedBox(height: Space.s16),
                      NoticeBanner(
                        icon: AppIcons.error,
                        tone: Tone.error,
                        message: _error!,
                      ),
                    ],
                    if (_loading) ...[
                      const SizedBox(height: Space.s16),
                      Semantics(
                        liveRegion: true,
                        child: SurfaceCard(
                          highlight: true,
                          padding: const EdgeInsets.all(Space.s16),
                          child: Row(
                            children: [
                              SizedBox(
                                width: 22,
                                height: 22,
                                child: CircularProgressIndicator(
                                  strokeWidth: 2,
                                  color: p.onAccent,
                                ),
                              ),
                              const SizedBox(width: Space.s16),
                              Expanded(
                                child: AnimatedSwitcher(
                                  duration: Motion.of(context, Motion.short),
                                  child: Text(
                                    _loadingMessages[_loadingStepIndex],
                                    key: ValueKey(_loadingStepIndex),
                                    style: t.label.copyWith(color: p.onAccent),
                                  ),
                                ),
                              ),
                            ],
                          ),
                        ),
                      ),
                    ],
                  ],
                ),
              ),
            ),
            Padding(
              padding: EdgeInsets.fromLTRB(
                Space.screen,
                Space.s8,
                Space.screen,
                Space.s12 + (insets > 0 ? 0 : bottom),
              ),
              child: AppButton(
                label: _loading ? 'Generating recipe...' : 'Invent recipe',
                icon: AppIcons.sparkle,
                loading: _loading,
                haptic: true,
                onPressed: () => _generate(_controller.text),
              ),
            ),
          ],
        ),
      ),
    );
  }
}

class _MealTile extends StatelessWidget {
  const _MealTile({
    required this.label,
    required this.selected,
    required this.onTap,
  });

  final String label;
  final bool selected;
  final VoidCallback? onTap;

  @override
  Widget build(BuildContext context) {
    final p = context.palette;
    final t = context.type;
    final fg = selected ? p.onAccent : p.textPrimary;
    return Pressable(
      onTap: onTap,
      selected: selected,
      semanticLabel: label,
      excludeChildSemantics: true,
      child: AnimatedContainer(
        duration: Motion.of(context, Motion.short),
        curve: Motion.spring,
        padding: const EdgeInsets.symmetric(vertical: Space.s12),
        decoration: ShapeDecoration(
          color: selected
              ? p.accent
              : (p.isDark ? p.surfaceElevated : p.background),
          shape: Radii.smooth(Radii.tile),
        ),
        child: Column(
          children: [
            Icon(AppIcons.meal(label), size: IconSizes.inline, color: fg),
            const SizedBox(height: Space.s4),
            Text(
              label,
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: t.caption.copyWith(color: fg),
            ),
          ],
        ),
      ),
    );
  }
}
