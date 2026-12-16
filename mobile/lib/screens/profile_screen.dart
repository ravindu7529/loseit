import 'dart:convert';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:provider/provider.dart';

import '../models/recipe.dart';
import '../services/energy_planner.dart';
import '../state/app_state.dart';
import '../widgets/common.dart';
import 'profile_setup_screen.dart';
import 'progress_screen.dart';
import 'recipe_details_screen.dart';

/// Profile, plan summary, favourites and settings, as grouped lists.
class ProfileScreen extends StatelessWidget {
  const ProfileScreen({super.key});

  @override
  Widget build(BuildContext context) {
    final state = context.watch<AppState>();
    final p = state.profile;
    final t = context.type;
    final plan = state.plan;

    void push(Widget page) =>
        Navigator.of(context).push(FadeSlideRoute(builder: (_) => page));

    return Scaffold(
      body: CustomScrollView(
        slivers: [
          SliverToBoxAdapter(
            child: GreetingHeader(
              leading: Avatar(initials: _initials(p.name), size: 56),
              eyebrow: (p.email.isEmpty || state.isGuest)
                  ? 'Guest session (offline)'
                  : p.email,
              title: p.name,
              actions: [
                CircleIconButton(
                  icon: AppIcons.settings,
                  tooltip: 'Settings',
                  onPressed: () => push(const SettingsScreen()),
                ),
              ],
            ),
          ),
          SliverPadding(
            padding: EdgeInsets.fromLTRB(
              Space.screen,
              Space.s12,
              Space.screen,
              navClearance(context),
            ),
            sliver: SliverList.list(
              children: [
                Wrap(
                  spacing: Space.s8,
                  runSpacing: Space.s8,
                  children: [
                    TagChip(label: p.dietaryPref, dense: true),
                    TagChip(
                      label: '${p.spicePref} spice',
                      dense: true,
                      icon: AppIcons.flame,
                    ),
                  ],
                ),
                const SizedBox(height: Space.s24),
                _Snapshot(state: state),
                const SizedBox(height: Space.s32),

                GroupedSection(
                  title: 'Your targets',
                  children: [
                    SettingsRow(
                      icon: AppIcons.flame,
                      title: 'Daily calorie target',
                      value: '${p.dailyCalorieTarget.round()} kcal',
                    ),
                    SettingsRow(
                      icon: AppIcons.gauge,
                      title: 'Pace',
                      value:
                          '${plan.tierLabel} · ${plan.weeklyRateKg.toStringAsFixed(2)} kg/wk',
                    ),
                    SettingsRow(
                      icon: AppIcons.calendar,
                      title: 'Goal date',
                      value: EnergyPlanner.iso(plan.effectiveGoalDate),
                    ),
                    SettingsRow(
                      icon: AppIcons.lunch,
                      title: 'Meal budgets',
                      subtitle: plan.mealTargetsKcal.entries
                          .map((e) => '${e.key} ${e.value}')
                          .join(' · '),
                    ),
                    SettingsRow(
                      icon: AppIcons.bolt,
                      title: 'BMR (Mifflin-St Jeor)',
                      value: '${p.bmr.round()} kcal',
                    ),
                    SettingsRow(
                      icon: AppIcons.run,
                      title: 'Maintenance (TDEE)',
                      value: '${p.maintenanceCalories.round()} kcal',
                    ),
                    SettingsRow(
                      icon: AppIcons.protein,
                      title: 'Protein / carbs / fat',
                      value:
                          '${p.proteinTargetG.round()} / ${p.carbsTargetG.round()} / '
                          '${p.fatTargetG.round()} g',
                    ),
                    SettingsRow(
                      icon: AppIcons.edit,
                      title: 'Edit goal and details',
                      onTap: () => Navigator.of(context).push(
                        MaterialPageRoute(
                          builder: (_) =>
                              const ProfileSetupScreen(isEditing: true),
                        ),
                      ),
                    ),
                  ],
                ),
                const SizedBox(height: Space.s24),

                GroupedSection(
                  title: 'Body stats',
                  children: [
                    SettingsRow(
                      icon: AppIcons.ruler,
                      title: 'Height',
                      value: '${p.heightCm.round()} cm',
                    ),
                    SettingsRow(
                      icon: AppIcons.scale,
                      title: 'Current weight',
                      value: '${state.latestWeight.toStringAsFixed(1)} kg',
                    ),
                    SettingsRow(
                      icon: AppIcons.target,
                      title: 'Target weight',
                      value: '${p.targetWeightKg.toStringAsFixed(1)} kg',
                    ),
                    SettingsRow(
                      icon: AppIcons.chartBar,
                      title: 'BMI',
                      value: '${p.bmi.toStringAsFixed(1)} (${p.bmiCategory})',
                    ),
                    SettingsRow(
                      icon: AppIcons.run,
                      title: 'Activity level',
                      value: p.activityLevel,
                    ),
                    SettingsRow(
                      icon: AppIcons.warning,
                      title: 'Allergies / avoided',
                      value: p.allergies.isEmpty ? 'None set' : p.allergies,
                    ),
                    SettingsRow(
                      icon: AppIcons.clock,
                      title: 'Time to goal',
                      value: '${p.estimatedWeeksToGoal} weeks',
                    ),
                  ],
                ),
                const SizedBox(height: Space.s24),

                GroupedSection(
                  title: 'My account',
                  children: [
                    SettingsRow(
                      icon: AppIcons.chart,
                      title: 'Progress & weigh-ins',
                      subtitle:
                          '${state.weightHistory.length} entries recorded',
                      onTap: () => push(const ProgressScreen()),
                    ),
                    SettingsRow(
                      icon: AppIcons.heart,
                      title: 'Favourite recipes',
                      subtitle: '${state.favourites.length} saved',
                      onTap: () => showModalBottomSheet<void>(
                        context: context,
                        isScrollControlled: true,
                        useSafeArea: true,
                        showDragHandle: false,
                        builder: (_) => const _FavouritesSheet(),
                      ),
                    ),
                    SettingsRow(
                      icon: AppIcons.settings,
                      title: 'Backend & assistant',
                      subtitle: state.assistantUsesLlm
                          ? 'Claude enabled'
                          : 'Offline assistant',
                      onTap: () => push(const SettingsScreen()),
                    ),
                  ],
                ),
                const SizedBox(height: Space.s24),

                SurfaceCard(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text('How recommendations work', style: t.headline),
                      const SizedBox(height: Space.s8),
                      Text(
                        'Your goal weight and goal date are turned into a daily '
                        'target (Mifflin-St Jeor energy needs, never below the safe '
                        'minimum or faster than 1 kg a week) and split across your '
                        'meals. Recipes that break your diet, contain an allergen '
                        'you listed or cannot fit a meal budget even at half a '
                        'portion are removed by hard rules the model never sees. '
                        'The rest are ranked by a model trained on synthetic '
                        'profiles while expert ratings are being collected. If the '
                        'server is unreachable, the app ranks with the same rules '
                        'on-device and tells you it has done so.',
                        style: t.bodySecondary,
                      ),
                    ],
                  ),
                ),
                const SizedBox(height: Space.s24),

                GroupedSection(
                  children: [
                    SettingsRow(
                      icon: AppIcons.logout,
                      title: 'Sign out',
                      destructive: true,
                      showChevron: false,
                      onTap: () {
                        HapticFeedback.lightImpact();
                        state.signOut();
                      },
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

  static String _initials(String name) {
    final parts = name.trim().split(RegExp(r'\s+'));
    if (parts.isEmpty || parts.first.isEmpty) return 'SS';
    if (parts.length == 1) return parts.first.substring(0, 1).toUpperCase();
    return (parts.first.substring(0, 1) + parts.last.substring(0, 1))
        .toUpperCase();
  }
}

class _Snapshot extends StatelessWidget {
  const _Snapshot({required this.state});
  final AppState state;

  @override
  Widget build(BuildContext context) {
    final t = context.type;
    final p = context.palette;
    final consumed = state.caloriesConsumedToday;
    final target = state.profile.dailyCalorieTarget.round();
    final remaining = state.caloriesRemainingToday;
    final over = remaining < 0;

    return Semantics(
      container: true,
      label:
          "Today's intake: $consumed of $target kilocalories. "
          '${over ? 'Over budget' : '$remaining kilocalories left'}',
      child: ExcludeSemantics(
        child: SurfaceCard(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Row(
                crossAxisAlignment: CrossAxisAlignment.end,
                children: [
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text("Today's intake", style: t.labelSecondary),
                        const SizedBox(height: Space.s4),
                        FittedBox(
                          fit: BoxFit.scaleDown,
                          alignment: Alignment.centerLeft,
                          child: Row(
                            mainAxisSize: MainAxisSize.min,
                            crossAxisAlignment: CrossAxisAlignment.baseline,
                            textBaseline: TextBaseline.alphabetic,
                            children: [
                              AnimatedNumber(
                                value: consumed,
                                style: t.number(26),
                              ),
                              Text(' / $target kcal', style: t.unit()),
                            ],
                          ),
                        ),
                      ],
                    ),
                  ),
                  Text(
                    over ? 'Over budget' : '${remaining.abs()} left',
                    style: t.label.copyWith(
                      color: over ? p.warning : p.textSecondary,
                      fontFeatures: AppType.tabular,
                    ),
                  ),
                ],
              ),
              const SizedBox(height: Space.s12),
              LinearMeter(
                progress: state.calorieProgress,
                color: over ? p.warning : p.ink,
              ),
            ],
          ),
        ),
      ),
    );
  }
}

class _FavouritesSheet extends StatelessWidget {
  const _FavouritesSheet();

  @override
  Widget build(BuildContext context) {
    final state = context.watch<AppState>();
    final favourites = state.favouriteRecipes;
    final t = context.type;
    final p = context.palette;

    return DraggableScrollableSheet(
      initialChildSize: 0.75,
      minChildSize: 0.4,
      maxChildSize: 0.95,
      snap: true,
      expand: false,
      builder: (context, controller) => Column(
        children: [
          const SheetHandle(),
          Padding(
            padding: const EdgeInsets.fromLTRB(
              Space.screen,
              Space.s8,
              Space.screen,
              Space.s12,
            ),
            child: Row(
              children: [
                Expanded(
                  child: Semantics(
                    header: true,
                    child: Text('Favourites', style: t.title),
                  ),
                ),
                StatusPill('${favourites.length} saved'),
              ],
            ),
          ),
          Expanded(
            child: favourites.isEmpty
                ? const EmptyState(
                    icon: AppIcons.heart,
                    title: 'No favourites yet',
                    message: 'Tap the heart on any recipe to save it here.',
                  )
                : ListView.separated(
                    controller: controller,
                    padding: EdgeInsets.fromLTRB(
                      Space.screen,
                      Space.s4,
                      Space.screen,
                      Space.s24 + MediaQuery.viewPaddingOf(context).bottom,
                    ),
                    itemCount: favourites.length,
                    separatorBuilder: (_, _) =>
                        const SizedBox(height: Space.s8),
                    itemBuilder: (context, i) {
                      final Recipe r = favourites[i];
                      final tag = recipeHeroTag(r, 'fav');
                      return Pressable(
                        onTap: () => Navigator.of(context).push(
                          MaterialPageRoute(
                            builder: (_) =>
                                RecipeDetailsScreen(recipe: r, heroTag: tag),
                          ),
                        ),
                        semanticLabel: r.name,
                        child: Container(
                          padding: const EdgeInsets.all(Space.s8),
                          decoration: ShapeDecoration(
                            color: p.isDark ? p.surfaceElevated : p.background,
                            shape: Radii.smooth(Radii.tile + 4),
                          ),
                          child: Row(
                            children: [
                              RecipeThumbnail(
                                recipe: r,
                                height: Sizes.thumb,
                                width: Sizes.thumb,
                                heroTag: tag,
                                borderRadius: Radii.tileR,
                              ),
                              const SizedBox(width: Space.s12),
                              Expanded(
                                child: Column(
                                  crossAxisAlignment: CrossAxisAlignment.start,
                                  children: [
                                    Text(
                                      r.name,
                                      maxLines: 1,
                                      overflow: TextOverflow.ellipsis,
                                      style: t.body.copyWith(
                                        fontWeight: FontWeight.w500,
                                      ),
                                    ),
                                    Text(
                                      '${r.calories} kcal · ${r.protein.toStringAsFixed(0)}g protein',
                                      style: t.caption.copyWith(
                                        fontFeatures: AppType.tabular,
                                      ),
                                    ),
                                  ],
                                ),
                              ),
                              IconButton(
                                icon: Icon(
                                  AppIcons.heartFilled,
                                  color: p.carbs,
                                  size: IconSizes.inline,
                                ),
                                tooltip: 'Remove from favourites',
                                onPressed: () {
                                  HapticFeedback.selectionClick();
                                  state.toggleFavourite(r.id);
                                },
                              ),
                            ],
                          ),
                        ),
                      );
                    },
                  ),
          ),
        ],
      ),
    );
  }
}

/// Backend URL, optional Claude key, and your data.
class SettingsScreen extends StatefulWidget {
  const SettingsScreen({super.key});

  @override
  State<SettingsScreen> createState() => _SettingsScreenState();
}

class _SettingsScreenState extends State<SettingsScreen> {
  late final TextEditingController _baseUrl = TextEditingController(
    text: context.read<AppState>().apiBaseUrl,
  );
  final _apiKey = TextEditingController();
  bool _obscureKey = true;

  @override
  void dispose() {
    _baseUrl.dispose();
    _apiKey.dispose();
    super.dispose();
  }

  Future<void> _delete(AppState state) async {
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (dialogContext) => AlertDialog(
        title: const Text('Delete everything?'),
        content: Text(
          'This permanently deletes your profile, plan, logged meals, '
          'weigh-ins, favourites and chat history'
          '${state.isGuest ? ' on this device' : ', on this device and on the server, and closes your account'}. '
          'It cannot be undone.',
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.of(dialogContext).pop(false),
            child: const Text('Cancel'),
          ),
          TextButton(
            key: const ValueKey('confirm_delete'),
            style: TextButton.styleFrom(foregroundColor: context.palette.error),
            onPressed: () => Navigator.of(dialogContext).pop(true),
            child: const Text('Delete permanently'),
          ),
        ],
      ),
    );
    if (confirmed != true || !mounted) return;
    final ok = await state.deleteAccount();
    if (!mounted) return;
    if (!ok) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(
          content: Text(
            'The server could not be reached, so nothing '
            'was deleted. Please try again when you are online.',
          ),
        ),
      );
      return;
    }
    Navigator.of(context).popUntil((r) => r.isFirst);
  }

  @override
  Widget build(BuildContext context) {
    final state = context.watch<AppState>();
    final t = context.type;
    final bottom = MediaQuery.viewPaddingOf(context).bottom;

    return Scaffold(
      body: ListView(
        keyboardDismissBehavior: ScrollViewKeyboardDismissBehavior.onDrag,
        padding: EdgeInsets.only(bottom: Space.s40 + bottom),
        children: [
          const PageHeader(title: 'Settings'),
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
                Text('Recommendation backend', style: t.headline),
                const SizedBox(height: Space.s4),
                Text(
                  'Where the trained model is served from. Leave the default '
                  'for a local run; the app falls back to on-device scoring '
                  'if this is unreachable.',
                  style: t.bodySecondary,
                ),
                const SizedBox(height: Space.s16),
                TextField(
                  controller: _baseUrl,
                  keyboardType: TextInputType.url,
                  decoration: const InputDecoration(
                    labelText: 'API base URL',
                    hintText: 'http://127.0.0.1:8000',
                    prefixIcon: Icon(AppIcons.database, size: IconSizes.inline),
                  ),
                ),
                const SizedBox(height: Space.s12),
                AppButton(
                  label: 'Save & test',
                  onPressed: () async {
                    await state.setApiBaseUrl(_baseUrl.text.trim());
                    if (!context.mounted) return;
                    ScaffoldMessenger.of(context).showSnackBar(
                      SnackBar(
                        content: Text(
                          state.scoreSource == ScoreSource.trainedModel
                              ? 'Connected to the trained-model API'
                              : 'Saved - server still unreachable, using on-device scoring',
                        ),
                      ),
                    );
                  },
                ),
                const SizedBox(height: Space.s12),
                ModelSourceBanner(
                  source: state.scoreSource,
                  onRetry: () => state.refreshRecommendations(),
                ),
                const SizedBox(height: Space.s32),

                Text('AI assistant', style: t.headline),
                const SizedBox(height: Space.s4),
                Text(
                  'The assistant works offline using the bundled recipe dataset. '
                  'Adding an Anthropic API key switches it to Claude, which still '
                  'receives the same recipes as grounding context. The key is '
                  'stored on this device only and never written into the source '
                  'code - you can also supply it at build time with '
                  '--dart-define=ANTHROPIC_API_KEY=...',
                  style: t.bodySecondary,
                ),
                const SizedBox(height: Space.s16),
                TextField(
                  controller: _apiKey,
                  obscureText: _obscureKey,
                  decoration: InputDecoration(
                    labelText: 'Anthropic API key (optional)',
                    hintText: 'sk-ant-...',
                    prefixIcon: const Icon(
                      AppIcons.key,
                      size: IconSizes.inline,
                    ),
                    suffixIcon: IconButton(
                      tooltip: _obscureKey ? 'Show key' : 'Hide key',
                      icon: Icon(
                        _obscureKey ? AppIcons.eyeOff : AppIcons.eye,
                        size: IconSizes.inline,
                      ),
                      onPressed: () =>
                          setState(() => _obscureKey = !_obscureKey),
                    ),
                  ),
                ),
                const SizedBox(height: Space.s12),
                Row(
                  children: [
                    Expanded(
                      child: AppButton.secondary(
                        label: 'Clear',
                        onPressed: () {
                          _apiKey.clear();
                          state.setAssistantApiKey(null);
                        },
                      ),
                    ),
                    const SizedBox(width: Space.s12),
                    Expanded(
                      flex: 2,
                      child: AppButton(
                        label: 'Apply key',
                        onPressed: () {
                          state.setAssistantApiKey(_apiKey.text);
                          ScaffoldMessenger.of(context).showSnackBar(
                            SnackBar(
                              content: Text(
                                _apiKey.text.trim().isEmpty
                                    ? 'Cleared - using the offline assistant'
                                    : 'Claude enabled for this session',
                              ),
                            ),
                          );
                        },
                      ),
                    ),
                  ],
                ),
                const SizedBox(height: Space.s32),

                GroupedSection(
                  title: 'Your data',
                  footer: state.isGuest
                      ? 'As a guest, everything is stored on this device only.'
                      : 'Your data is stored on this device and, for your account, '
                            'on the Spice & Scale server so it follows you between '
                            'devices. Only you can access it.',
                  children: [
                    SettingsRow(
                      key: const ValueKey('export_data'),
                      icon: AppIcons.download,
                      title: 'Export my data',
                      subtitle: 'Copies everything as JSON',
                      onTap: () async {
                        final data = await state.exportMyData();
                        await Clipboard.setData(
                          ClipboardData(
                            text: const JsonEncoder.withIndent(
                              '  ',
                            ).convert(data),
                          ),
                        );
                        if (!context.mounted) return;
                        ScaffoldMessenger.of(context).showSnackBar(
                          const SnackBar(
                            content: Text(
                              'All your data was copied to the clipboard as JSON.',
                            ),
                          ),
                        );
                      },
                    ),
                    SettingsRow(
                      key: const ValueKey('delete_account'),
                      icon: AppIcons.delete,
                      title: state.isGuest
                          ? 'Delete all my data'
                          : 'Delete my account and data',
                      destructive: true,
                      showChevron: false,
                      onTap: () => _delete(state),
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
