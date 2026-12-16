import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../ui/ui.dart';
import 'ai_assistant_screen.dart';
import 'dashboard_screen.dart';
import 'profile_screen.dart';
import 'recipes_screen.dart';

/// The four-tab shell: Dashboard / Recipes / AI Assistant / Profile.
/// Tabs are kept alive with an IndexedStack so scroll position and chat
/// state survive switching. Content scrolls underneath the floating nav.
class HomeShell extends StatefulWidget {
  const HomeShell({super.key, this.initialIndex = 0});

  final int initialIndex;

  @override
  State<HomeShell> createState() => _HomeShellState();
}

class _HomeShellState extends State<HomeShell> {
  late int _index = widget.initialIndex;

  static const _tabs = [
    NavDestination(
      icon: AppIcons.home,
      label: 'Dashboard',
      key: ValueKey('nav_dashboard'),
    ),
    NavDestination(
      icon: AppIcons.recipes,
      label: 'Recipes',
      key: ValueKey('nav_recipes'),
    ),
    NavDestination(
      icon: AppIcons.assistant,
      label: 'AI Chat',
      key: ValueKey('nav_assistant'),
    ),
    NavDestination(
      icon: AppIcons.profile,
      label: 'Profile',
      key: ValueKey('nav_profile'),
    ),
  ];

  void _goToTab(int i) {
    if (_index == i) return;
    HapticFeedback.selectionClick();
    setState(() => _index = i);
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      extendBody: true,
      resizeToAvoidBottomInset: false,
      body: IndexedStack(
        index: _index,
        children: [
          DashboardScreen(onSeeAllRecipes: () => _goToTab(1)),
          const RecipesScreen(),
          const AiAssistantScreen(),
          const ProfileScreen(),
        ],
      ),
      bottomNavigationBar: FloatingNavBar(
        destinations: _tabs,
        currentIndex: _index,
        onSelect: _goToTab,
      ),
    );
  }
}
