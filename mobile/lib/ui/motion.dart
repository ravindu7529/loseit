import 'package:flutter/material.dart';
import 'package:flutter/physics.dart';
import 'package:flutter/services.dart';

import '../theme/tokens.dart';

/// Tap target that scales to 0.97 on press and springs back. Replaces
/// Material ink ripples everywhere.
class Pressable extends StatefulWidget {
  const Pressable({
    super.key,
    required this.child,
    this.onTap,
    this.onLongPress,
    this.haptic = false,
    this.semanticLabel,
    this.scale = 0.97,
    this.selected,
    this.excludeChildSemantics = false,
  });

  final Widget child;
  final VoidCallback? onTap;
  final VoidCallback? onLongPress;

  /// Light haptic on tap (use for meaningful actions, not every tap).
  final bool haptic;
  final String? semanticLabel;
  final double scale;
  final bool? selected;
  final bool excludeChildSemantics;

  @override
  State<Pressable> createState() => _PressableState();
}

class _PressableState extends State<Pressable>
    with SingleTickerProviderStateMixin {
  static final _spring = SpringDescription.withDampingRatio(
    mass: 1,
    stiffness: 420,
    ratio: 0.8,
  );

  late final AnimationController _c = AnimationController.unbounded(
    vsync: this,
    value: 1,
  );

  void _to(double target) {
    if (Motion.reduced(context)) {
      _c.value = 1;
      return;
    }
    _c.animateWith(SpringSimulation(_spring, _c.value, target, _c.velocity));
  }

  @override
  void dispose() {
    _c.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final enabled = widget.onTap != null || widget.onLongPress != null;
    if (!enabled) return widget.child;
    return Semantics(
      button: true,
      selected: widget.selected,
      label: widget.semanticLabel,
      excludeSemantics: widget.excludeChildSemantics,
      child: GestureDetector(
        behavior: HitTestBehavior.opaque,
        onTapDown: (_) => _to(widget.scale),
        onTapUp: (_) => _to(1),
        onTapCancel: () => _to(1),
        onTap: widget.onTap == null
            ? null
            : () {
                if (widget.haptic) HapticFeedback.lightImpact();
                widget.onTap!();
              },
        onLongPress: widget.onLongPress,
        child: ScaleTransition(scale: _c, child: widget.child),
      ),
    );
  }
}

/// A number that counts up/down to [value] whenever it changes.
class AnimatedNumber extends StatelessWidget {
  const AnimatedNumber({
    super.key,
    required this.value,
    this.style,
    this.decimals = 0,
    this.prefix = '',
    this.suffix = '',
    this.semanticsLabel,
  });

  final num value;
  final TextStyle? style;
  final int decimals;
  final String prefix;
  final String suffix;
  final String? semanticsLabel;

  String _fmt(double v) {
    final s = v.toStringAsFixed(decimals);
    if (decimals > 0) return s;
    // thousands separator for large integers
    final neg = s.startsWith('-');
    final digits = neg ? s.substring(1) : s;
    final buf = StringBuffer();
    for (var i = 0; i < digits.length; i++) {
      if (i > 0 && (digits.length - i) % 3 == 0) buf.write(',');
      buf.write(digits[i]);
    }
    return '${neg ? '-' : ''}$buf';
  }

  @override
  Widget build(BuildContext context) {
    final target = value.toDouble();
    return TweenAnimationBuilder<double>(
      tween: Tween(begin: 0, end: target),
      duration: Motion.of(context, Motion.ring),
      curve: Curves.easeOutCubic,
      builder: (context, v, _) => Text(
        '$prefix${_fmt(v)}$suffix',
        style: style,
        semanticsLabel: semanticsLabel ?? '$prefix${_fmt(target)}$suffix',
      ),
    );
  }
}

/// Fades and lifts a list item in on first build only, delayed by its
/// [index] (40 ms per item, capped at 6 items).
class StaggeredEntry extends StatefulWidget {
  const StaggeredEntry({super.key, required this.index, required this.child});

  final int index;
  final Widget child;

  @override
  State<StaggeredEntry> createState() => _StaggeredEntryState();
}

class _StaggeredEntryState extends State<StaggeredEntry>
    with SingleTickerProviderStateMixin {
  late final AnimationController _c = AnimationController(
    vsync: this,
    duration: Motion.medium,
  );
  late final Animation<double> _t = CurvedAnimation(
    parent: _c,
    curve: Motion.springSoft,
  );
  bool _started = false;

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    if (_started) return;
    _started = true;
    if (Motion.reduced(context) || widget.index >= Motion.maxStaggered) {
      _c.value = 1;
    } else {
      Future.delayed(Motion.stagger * widget.index, () {
        if (mounted) _c.forward();
      });
    }
  }

  @override
  void dispose() {
    _c.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return AnimatedBuilder(
      animation: _t,
      builder: (context, child) => Opacity(
        opacity: _t.value.clamp(0.0, 1.0),
        child: Transform.translate(
          offset: Offset(0, (1 - _t.value) * 12),
          child: child,
        ),
      ),
      child: widget.child,
    );
  }
}

/// Page route used for every push that is not a shared-element
/// transition: a fade with a slight upward slide on a spring. The
/// platform's predictive-back gesture still works through
/// [PageTransitionsTheme] for routes pushed with MaterialPageRoute.
class FadeSlideRoute<T> extends PageRouteBuilder<T> {
  FadeSlideRoute({required WidgetBuilder builder, super.settings})
    : super(
        transitionDuration: Motion.medium,
        reverseTransitionDuration: Motion.short,
        pageBuilder: (context, _, _) => builder(context),
        transitionsBuilder: (context, a, _, child) {
          if (Motion.reduced(context)) return child;
          final t = CurvedAnimation(
            parent: a,
            curve: Motion.spring,
            reverseCurve: Curves.easeInCubic,
          );
          return FadeTransition(
            opacity: CurvedAnimation(parent: a, curve: Curves.easeOut),
            child: AnimatedBuilder(
              animation: t,
              builder: (context, c) => Transform.translate(
                offset: Offset(0, (1 - t.value) * 24),
                child: c,
              ),
              child: child,
            ),
          );
        },
      );
}
