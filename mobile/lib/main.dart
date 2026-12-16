import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:provider/provider.dart';

import 'screens/home_shell.dart';
import 'screens/login_screen.dart';
import 'screens/profile_setup_screen.dart';
import 'state/app_state.dart';
import 'theme/app_theme.dart';
import 'ui/ui.dart';

void main() {
  WidgetsFlutterBinding.ensureInitialized();
  // Draw behind transparent status and navigation bars; each screen pads
  // itself with the real insets.
  SystemChrome.setEnabledSystemUIMode(SystemUiMode.edgeToEdge);

  final state = AppState();
  state.bootstrap();

  runApp(ChangeNotifierProvider.value(value: state, child: const LoseItApp()));
}

class LoseItApp extends StatelessWidget {
  const LoseItApp({super.key});

  @override
  Widget build(BuildContext context) {
    return MaterialApp(
      title: 'Spice & Scale - Sri Lankan Nutrition & AI Recipes',
      debugShowCheckedModeBanner: false,
      theme: AppTheme.light,
      darkTheme: AppTheme.dark,
      themeMode: ThemeMode.system,
      builder: (context, child) {
        final p = context.palette;
        final app = AnnotatedRegion<SystemUiOverlayStyle>(
          value: AppTheme.overlayFor(p.brightness),
          child: child ?? const SizedBox.shrink(),
        );
        if (!kIsWeb) return app;
        // On the web demo, frame the phone-sized layout in the middle of
        // the browser window.
        return ColoredBox(
          color: p.isDark ? p.surface : p.surfaceMuted,
          child: Center(
            child: ConstrainedBox(
              constraints: const BoxConstraints(maxWidth: 480),
              child: DecoratedBox(
                decoration: BoxDecoration(
                  color: p.background,
                  boxShadow: Elevation.floating(p),
                ),
                child: ClipRect(child: app),
              ),
            ),
          ),
        );
      },
      home: const RootRouter(),
    );
  }
}

/// Decides which screen the app opens on:
///   not signed in       -> Login
///   signed in, no plan  -> Profile setup
///   signed in with plan -> Home shell (4 tabs)
class RootRouter extends StatelessWidget {
  const RootRouter({super.key});

  @override
  Widget build(BuildContext context) {
    final state = context.watch<AppState>();

    final Widget page;
    if (!state.isReady) {
      page = const _SplashScreen();
    } else if (!state.isSignedIn) {
      page = const LoginScreen();
    } else if (!state.isOnboarded) {
      page = const ProfileSetupScreen();
    } else {
      page = const HomeShell();
    }
    return AnimatedSwitcher(
      duration: Motion.of(context, Motion.medium),
      switchInCurve: Curves.easeOutCubic,
      switchOutCurve: Curves.easeInCubic,
      child: KeyedSubtree(key: ValueKey(page.runtimeType), child: page),
    );
  }
}

/// Calm launch screen shown while app state bootstraps: the mark fades
/// and settles in; no spinner.
class _SplashScreen extends StatelessWidget {
  const _SplashScreen();

  @override
  Widget build(BuildContext context) {
    final p = context.palette;
    final t = context.type;
    return Scaffold(
      body: Center(
        child: TweenAnimationBuilder<double>(
          tween: Tween(begin: 0, end: 1),
          duration: Motion.of(context, Motion.ring),
          curve: Motion.springSoft,
          builder: (context, v, child) => Opacity(
            opacity: v.clamp(0.0, 1.0),
            child: Transform.scale(scale: 0.94 + 0.06 * v, child: child),
          ),
          child: Semantics(
            label: 'Spice and Scale is loading',
            liveRegion: true,
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                Container(
                  width: 72,
                  height: 72,
                  decoration: BoxDecoration(
                    color: p.accent,
                    shape: BoxShape.circle,
                  ),
                  child: Icon(AppIcons.leaf, size: 32, color: p.onAccent),
                ),
                const SizedBox(height: Space.s20),
                Text('Spice & Scale', style: t.title),
                const SizedBox(height: Space.s4),
                Text(
                  'Sri Lankan nutrition, planned to your date',
                  style: t.bodySecondary,
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}
