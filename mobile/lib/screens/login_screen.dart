import 'dart:math' as math;

import 'package:flutter/material.dart';
import 'package:intl/intl.dart';
import 'package:provider/provider.dart';

import '../models/recipe.dart';
import '../screens/profile_screen.dart';
import '../state/app_state.dart';
import '../widgets/common.dart';
import 'register_screen.dart';

/// Email/password sign-in connected to the backend, with a guest path.
class LoginScreen extends StatefulWidget {
  const LoginScreen({super.key});

  @override
  State<LoginScreen> createState() => _LoginScreenState();
}

class _LoginScreenState extends State<LoginScreen> {
  final _formKey = GlobalKey<FormState>();
  final _email = TextEditingController();
  final _password = TextEditingController();
  bool _obscure = true;
  bool _busy = false;
  String? _errorMessage;

  @override
  void dispose() {
    _email.dispose();
    _password.dispose();
    super.dispose();
  }

  Future<void> _submit() async {
    if (!_formKey.currentState!.validate()) return;
    setState(() {
      _busy = true;
      _errorMessage = null;
    });

    final res = await context.read<AppState>().signIn(
      email: _email.text.trim(),
      password: _password.text,
    );

    if (!mounted) return;
    setState(() => _busy = false);

    if (!res.success) {
      setState(() => _errorMessage = res.message);
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text(res.message),
          action: res.isOffline
              ? SnackBarAction(
                  label: 'Guest Mode',
                  onPressed: () => context.read<AppState>().continueAsGuest(),
                )
              : null,
        ),
      );
    }
  }

  @override
  Widget build(BuildContext context) {
    final t = context.type;
    final p = context.palette;
    final pad = MediaQuery.paddingOf(context);
    final size = MediaQuery.sizeOf(context);
    final clusterH = (size.height * 0.3).clamp(170.0, 300.0);
    final recipes = context.select<AppState, List<Recipe>>((s) => s.allRecipes);

    return Scaffold(
      body: CustomScrollView(
        keyboardDismissBehavior: ScrollViewKeyboardDismissBehavior.onDrag,
        slivers: [
          // --- Header ------------------------------------------------------
          SliverPadding(
            padding: EdgeInsets.fromLTRB(
              Space.screen,
              pad.top + Space.s8,
              Space.screen,
              0,
            ),
            sliver: SliverToBoxAdapter(
              child: Row(
                children: [
                  const SizedBox(width: Space.touchTarget),
                  Expanded(
                    child: Column(
                      children: [
                        Text('Featured recipes', style: t.label),
                        const SizedBox(height: Space.s2),
                        Text(
                          DateFormat('EEE d MMM').format(DateTime.now()),
                          style: t.caption.copyWith(color: p.textTertiary),
                        ),
                      ],
                    ),
                  ),
                  CircleIconButton(
                    icon: AppIcons.settings,
                    tooltip: 'API Settings',
                    onPressed: () => Navigator.of(context).push(
                      FadeSlideRoute(builder: (_) => const SettingsScreen()),
                    ),
                  ),
                ],
              ),
            ),
          ),

          // --- Cluster of recipe photos --------------------------------------
          SliverToBoxAdapter(
            child: SizedBox(
              height: clusterH,
              child: ExcludeSemantics(
                child: Center(
                  child: FittedBox(child: _FoodCluster(recipes: recipes)),
                ),
              ),
            ),
          ),

          // --- Sign-in sheet -------------------------------------------------
          SliverToBoxAdapter(
            child: Container(
              constraints: BoxConstraints(
                minHeight: math.max(
                  0,
                  size.height - clusterH - pad.top - Space.s8 - 56,
                ),
              ),
              margin: const EdgeInsets.only(top: Space.s40),
              decoration: ShapeDecoration(
                color: p.surface,
                shape: const RoundedSuperellipseBorder(
                  borderRadius: BorderRadius.vertical(
                    top: Radius.circular(Radii.sheet + 8),
                  ),
                ),
                shadows: p.isDark
                    ? const []
                    : [
                        BoxShadow(
                          color: p.shadow,
                          blurRadius: 32,
                          offset: const Offset(0, -8),
                        ),
                      ],
              ),
              child: Stack(
                clipBehavior: Clip.none,
                alignment: Alignment.topCenter,
                children: [
                  // Logo straddling the top edge of the sheet.
                  Positioned(
                    top: -36,
                    child: Container(
                      width: 72,
                      height: 72,
                      padding: const EdgeInsets.all(4),
                      decoration: BoxDecoration(
                        color: p.surface,
                        shape: BoxShape.circle,
                      ),
                      child: DecoratedBox(
                        decoration: BoxDecoration(
                          color: p.ink,
                          shape: BoxShape.circle,
                        ),
                        child: Icon(AppIcons.leaf, size: 28, color: p.accent),
                      ),
                    ),
                  ),
                  Center(
                    child: ConstrainedBox(
                      constraints: const BoxConstraints(maxWidth: 460),
                      child: Padding(
                        padding: EdgeInsets.fromLTRB(
                          Space.s24,
                          Space.s40 + Space.s12,
                          Space.s24,
                          pad.bottom + Space.s24,
                        ),
                        child: AutofillGroup(
                          child: Form(
                            key: _formKey,
                            child: Column(
                              crossAxisAlignment: CrossAxisAlignment.stretch,
                              children: [
                                Semantics(
                                  header: true,
                                  child: Text(
                                    'Spice & Scale',
                                    textAlign: TextAlign.center,
                                    style: t.title,
                                  ),
                                ),
                                const SizedBox(height: Space.s4),
                                Text(
                                  'Sri Lankan recipes, smarter weight loss.',
                                  textAlign: TextAlign.center,
                                  style: t.bodySecondary,
                                ),
                                const SizedBox(height: Space.s24),
                                if (_errorMessage != null) ...[
                                  NoticeBanner(
                                    icon: AppIcons.error,
                                    tone: Tone.error,
                                    message: _errorMessage!,
                                  ),
                                  const SizedBox(height: Space.s16),
                                ],
                                TextFormField(
                                  controller: _email,
                                  keyboardType: TextInputType.emailAddress,
                                  textInputAction: TextInputAction.next,
                                  autofillHints: const [AutofillHints.email],
                                  decoration: const InputDecoration(
                                    hintText: 'Email',
                                    prefixIcon: Icon(
                                      AppIcons.mail,
                                      size: IconSizes.inline,
                                    ),
                                  ),
                                  validator: (v) {
                                    final value = (v ?? '').trim();
                                    if (value.isEmpty) {
                                      return 'Enter your email';
                                    }
                                    if (!value.contains('@') ||
                                        !value.contains('.')) {
                                      return 'Enter a valid email address';
                                    }
                                    return null;
                                  },
                                ),
                                const SizedBox(height: Space.s12),
                                TextFormField(
                                  controller: _password,
                                  obscureText: _obscure,
                                  textInputAction: TextInputAction.done,
                                  autofillHints: const [AutofillHints.password],
                                  onFieldSubmitted: (_) => _submit(),
                                  decoration: InputDecoration(
                                    hintText: 'Password',
                                    prefixIcon: const Icon(
                                      AppIcons.lock,
                                      size: IconSizes.inline,
                                    ),
                                    suffixIcon: IconButton(
                                      tooltip: _obscure
                                          ? 'Show password'
                                          : 'Hide password',
                                      icon: Icon(
                                        _obscure
                                            ? AppIcons.eyeOff
                                            : AppIcons.eye,
                                        size: IconSizes.inline,
                                      ),
                                      onPressed: () =>
                                          setState(() => _obscure = !_obscure),
                                    ),
                                  ),
                                  validator: (v) => (v ?? '').length < 6
                                      ? 'Password must be at least 6 characters'
                                      : null,
                                ),
                                const SizedBox(height: Space.s24),
                                AppButton(
                                  label: 'Log In',
                                  loading: _busy,
                                  onPressed: _submit,
                                ),
                                const SizedBox(height: Space.s12),
                                AppButton.secondary(
                                  label: 'Continue as Guest',
                                  onPressed: _busy
                                      ? null
                                      : () => context
                                            .read<AppState>()
                                            .continueAsGuest(),
                                ),
                                const SizedBox(height: Space.s32),
                                Wrap(
                                  alignment: WrapAlignment.center,
                                  crossAxisAlignment: WrapCrossAlignment.center,
                                  children: [
                                    Text(
                                      "Don't have an account?",
                                      style: t.bodySecondary,
                                    ),
                                    TextButton(
                                      onPressed: () =>
                                          Navigator.of(context).push(
                                            MaterialPageRoute(
                                              builder: (_) =>
                                                  const RegisterScreen(),
                                            ),
                                          ),
                                      child: const Text('Sign Up'),
                                    ),
                                  ],
                                ),
                              ],
                            ),
                          ),
                        ),
                      ),
                    ),
                  ),
                ],
              ),
            ),
          ),
        ],
      ),
    );
  }
}

/// Circular cluster of round recipe photos: one in the middle, a ring of
/// six, a ring of twelve smaller ones, and faint dots around the edge.
/// Fades and scales in once when the screen opens.
class _FoodCluster extends StatelessWidget {
  const _FoodCluster({required this.recipes});

  final List<Recipe> recipes;

  static const double _extent = 500;

  @override
  Widget build(BuildContext context) {
    final p = context.palette;
    // A spread of different-looking dishes with photos, same on every run.
    final seen = <String>{};
    final picks = <Recipe>[];
    for (var i = 0; i < recipes.length && picks.length < 19; i += 7) {
      final r = recipes[i];
      final url = r.imageUrl ?? '';
      if (url.isNotEmpty && seen.add(url)) picks.add(r);
    }

    final spots = <(Offset, double, double)>[
      (Offset.zero, 96, 1),
      for (var i = 0; i < 6; i++)
        (Offset.fromDirection(i * math.pi / 3 - math.pi / 2, 100), 76, 1),
      for (var i = 0; i < 12; i++)
        (Offset.fromDirection(i * math.pi / 6 - math.pi / 3, 182), 54, 0.75),
    ];
    const dots = 18;

    Widget fadeIn(int order, Widget child) {
      if (Motion.reduced(context)) return child;
      return TweenAnimationBuilder<double>(
        tween: Tween(begin: 0, end: 1),
        duration: Duration(milliseconds: 420 + order * 45),
        curve: Motion.spring,
        child: child,
        builder: (context, v, child) => Opacity(
          opacity: v.clamp(0.0, 1.0),
          child: Transform.scale(scale: 0.6 + 0.4 * v, child: child),
        ),
      );
    }

    return SizedBox(
      width: _extent,
      height: _extent,
      child: Stack(
        alignment: Alignment.center,
        children: [
          for (var i = 0; i < dots; i++)
            Transform.translate(
              offset: Offset.fromDirection(i * 2 * math.pi / dots, 236),
              child: fadeIn(
                20,
                Container(
                  width: 22,
                  height: 22,
                  decoration: BoxDecoration(
                    color: p.surfaceMuted,
                    shape: BoxShape.circle,
                  ),
                ),
              ),
            ),
          for (var i = 0; i < spots.length; i++)
            Transform.translate(
              offset: spots[i].$1,
              child: fadeIn(
                i,
                Opacity(
                  opacity: spots[i].$3,
                  child: Container(
                    width: spots[i].$2,
                    height: spots[i].$2,
                    padding: const EdgeInsets.all(3),
                    decoration: BoxDecoration(
                      color: p.surface,
                      shape: BoxShape.circle,
                      boxShadow: Elevation.soft(p),
                    ),
                    child: i < picks.length
                        ? RecipeThumbnail(
                            recipe: picks[i],
                            height: spots[i].$2 - 6,
                            width: spots[i].$2 - 6,
                            borderRadius: BorderRadius.circular(spots[i].$2),
                          )
                        : DecoratedBox(
                            decoration: BoxDecoration(
                              color: p.surfaceMuted,
                              shape: BoxShape.circle,
                            ),
                          ),
                  ),
                ),
              ),
            ),
        ],
      ),
    );
  }
}
