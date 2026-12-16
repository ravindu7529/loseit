import 'package:flutter/material.dart';

import '../theme/tokens.dart';
import 'motion.dart';

class NavDestination {
  const NavDestination({required this.icon, required this.label, this.key});
  final IconData icon;
  final String label;
  final Key? key;
}

/// Floating dark pill navigation bar. The active tab is a lime circle
/// with a dark icon that slides between tabs on a spring.
class FloatingNavBar extends StatelessWidget {
  const FloatingNavBar({
    super.key,
    required this.destinations,
    required this.currentIndex,
    required this.onSelect,
  });

  final List<NavDestination> destinations;
  final int currentIndex;
  final ValueChanged<int> onSelect;

  static const double _height = 68;
  static const double _bubble = 52;

  @override
  Widget build(BuildContext context) {
    final p = context.palette;
    final bottom = MediaQuery.viewPaddingOf(context).bottom;
    final slide = Motion.of(context, const Duration(milliseconds: 560));
    return Padding(
      padding: EdgeInsets.fromLTRB(Space.s24, 0, Space.s24, Space.s16 + bottom),
      child: Container(
        height: _height,
        padding: const EdgeInsets.all(Space.s8),
        decoration: ShapeDecoration(
          color: p.navBar,
          shape: const StadiumBorder(),
          shadows: Elevation.floating(p),
        ),
        child: LayoutBuilder(
          builder: (context, c) {
            final slot = c.maxWidth / destinations.length;
            return Stack(
              children: [
                AnimatedPositioned(
                  duration: slide,
                  curve: Motion.spring,
                  left: slot * currentIndex + (slot - _bubble) / 2,
                  top: (_height - Space.s16 - _bubble) / 2,
                  width: _bubble,
                  height: _bubble,
                  child: DecoratedBox(
                    decoration: BoxDecoration(
                      color: p.accent,
                      shape: BoxShape.circle,
                    ),
                  ),
                ),
                Row(
                  children: [
                    for (var i = 0; i < destinations.length; i++)
                      Expanded(
                        child: Tooltip(
                          message: destinations[i].label,
                          excludeFromSemantics: true,
                          child: Pressable(
                            key: destinations[i].key,
                            onTap: () => onSelect(i),
                            selected: i == currentIndex,
                            semanticLabel:
                                '${destinations[i].label} tab, ${i + 1} of ${destinations.length}',
                            excludeChildSemantics: true,
                            scale: 0.9,
                            child: SizedBox.expand(
                              child: Center(
                                child: TweenAnimationBuilder<Color?>(
                                  tween: ColorTween(
                                    end: i == currentIndex
                                        ? p.onAccent
                                        : p.navIcon,
                                  ),
                                  duration: Motion.of(context, Motion.short),
                                  builder: (context, color, _) => Icon(
                                    destinations[i].icon,
                                    size: IconSizes.nav,
                                    color: color,
                                  ),
                                ),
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
      ),
    );
  }
}
