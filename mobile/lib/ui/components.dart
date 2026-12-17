import 'dart:math' as math;

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../theme/app_icons.dart';
import '../theme/tokens.dart';
import 'motion.dart';

/// Bottom padding a scrolling tab body needs so its last item clears the
/// floating nav bar and the system gesture area.
double navClearance(BuildContext context) =>
    MediaQuery.viewPaddingOf(context).bottom + Space.navClearance;

// ---------------------------------------------------------------------------
// Surfaces
// ---------------------------------------------------------------------------

/// White card, radius 24, no border, almost flat.
class SurfaceCard extends StatelessWidget {
  const SurfaceCard({
    super.key,
    required this.child,
    this.padding = const EdgeInsets.all(Space.s20),
    this.color,
    this.onTap,
    this.semanticLabel,
    this.highlight = false,
    this.radius = Radii.card,
  });

  final Widget child;
  final EdgeInsetsGeometry padding;
  final Color? color;
  final VoidCallback? onTap;
  final String? semanticLabel;

  /// Lime highlight card (one per screen, at most).
  final bool highlight;
  final double radius;

  @override
  Widget build(BuildContext context) {
    final p = context.palette;
    final card = DecoratedBox(
      decoration: ShapeDecoration(
        color: color ?? (highlight ? p.accent : p.surface),
        shape: RoundedSuperellipseBorder(
          borderRadius: BorderRadius.circular(radius),
        ),
        shadows: highlight ? const [] : Elevation.soft(p),
      ),
      child: Padding(padding: padding, child: child),
    );
    if (onTap == null) return card;
    return Pressable(onTap: onTap, semanticLabel: semanticLabel, child: card);
  }
}

/// iOS-style inset grouped list: a rounded white block of rows separated
/// by inset hairlines, with an optional small heading above.
class GroupedSection extends StatelessWidget {
  const GroupedSection({
    super.key,
    this.title,
    required this.children,
    this.footer,
  });

  final String? title;
  final List<Widget> children;
  final String? footer;

  @override
  Widget build(BuildContext context) {
    final p = context.palette;
    final t = context.type;
    final rows = <Widget>[];
    for (var i = 0; i < children.length; i++) {
      if (i > 0) {
        rows.add(
          Padding(
            padding: const EdgeInsets.only(left: Space.s16 + 36 + Space.s12),
            child: Divider(height: 0.5, thickness: 0.5, color: p.hairline),
          ),
        );
      }
      rows.add(children[i]);
    }
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        if (title != null)
          Padding(
            padding: const EdgeInsets.fromLTRB(
              Space.s16,
              0,
              Space.s16,
              Space.s8,
            ),
            child: Semantics(
              header: true,
              child: Text(title!, style: t.labelSecondary),
            ),
          ),
        ClipRSuperellipse(
          borderRadius: Radii.cardR,
          child: ColoredBox(
            color: p.surface,
            child: Column(children: rows),
          ),
        ),
        if (footer != null)
          Padding(
            padding: const EdgeInsets.fromLTRB(
              Space.s16,
              Space.s8,
              Space.s16,
              0,
            ),
            child: Text(footer!, style: t.caption),
          ),
      ],
    );
  }
}

/// One row inside a [GroupedSection]: icon chip, title/subtitle, then a
/// value + chevron, or a switch.
class SettingsRow extends StatelessWidget {
  const SettingsRow({
    super.key,
    required this.title,
    this.icon,
    this.subtitle,
    this.value,
    this.onTap,
    this.switchValue,
    this.onSwitch,
    this.destructive = false,
    this.showChevron,
    this.trailing,
  });

  final String title;
  final IconData? icon;
  final String? subtitle;
  final String? value;
  final VoidCallback? onTap;
  final bool? switchValue;
  final ValueChanged<bool>? onSwitch;
  final bool destructive;
  final bool? showChevron;
  final Widget? trailing;

  @override
  Widget build(BuildContext context) {
    final p = context.palette;
    final t = context.type;
    final fg = destructive ? p.error : p.textPrimary;
    final chevron = showChevron ?? (onTap != null && switchValue == null);
    final row = ConstrainedBox(
      constraints: const BoxConstraints(minHeight: 56),
      child: Padding(
        padding: const EdgeInsets.symmetric(
          horizontal: Space.s16,
          vertical: Space.s12,
        ),
        child: Row(
          children: [
            if (icon != null) ...[
              Container(
                width: 36,
                height: 36,
                decoration: ShapeDecoration(
                  color: destructive ? p.errorSoft : p.surfaceMuted,
                  shape: Radii.smooth(10),
                ),
                child: Icon(icon, size: IconSizes.inline, color: fg),
              ),
              const SizedBox(width: Space.s12),
            ],
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(title, style: t.body.copyWith(color: fg)),
                  if (subtitle != null) ...[
                    const SizedBox(height: 2),
                    Text(subtitle!, style: t.caption),
                  ],
                ],
              ),
            ),
            if (value != null) ...[
              const SizedBox(width: Space.s8),
              Flexible(
                child: Text(
                  value!,
                  textAlign: TextAlign.end,
                  style: t.body.copyWith(
                    color: p.textSecondary,
                    fontFeatures: AppType.tabular,
                  ),
                ),
              ),
            ],
            if (trailing != null) ...[
              const SizedBox(width: Space.s8),
              trailing!,
            ],
            if (switchValue != null)
              Switch(
                value: switchValue!,
                onChanged: onSwitch == null
                    ? null
                    : (v) {
                        HapticFeedback.selectionClick();
                        onSwitch!(v);
                      },
              ),
            if (chevron) ...[
              const SizedBox(width: Space.s4),
              Icon(
                AppIcons.chevron,
                size: IconSizes.small,
                color: p.textTertiary,
              ),
            ],
          ],
        ),
      ),
    );
    if (onTap == null) {
      return MergeSemantics(child: row);
    }
    return Pressable(onTap: onTap, scale: 0.985, child: row);
  }
}

// ---------------------------------------------------------------------------
// Buttons, chips, fields
// ---------------------------------------------------------------------------

enum ButtonTone { primary, secondary, accent, destructive }

/// Pill button. Primary is black with white text; secondary is a white
/// (or light grey on white surfaces) pill.
class AppButton extends StatelessWidget {
  const AppButton({
    super.key,
    required this.label,
    required this.onPressed,
    this.icon,
    this.tone = ButtonTone.primary,
    this.loading = false,
    this.expand = true,
    this.onSurface = false,
    this.haptic = false,
  });

  const AppButton.secondary({
    super.key,
    required this.label,
    required this.onPressed,
    this.icon,
    this.loading = false,
    this.expand = true,
    this.onSurface = false,
    this.haptic = false,
  }) : tone = ButtonTone.secondary;

  final String label;
  final VoidCallback? onPressed;
  final IconData? icon;
  final ButtonTone tone;
  final bool loading;
  final bool expand;

  /// Set when the button sits on a white card, so the secondary pill
  /// uses a grey fill instead of white-on-white.
  final bool onSurface;
  final bool haptic;

  @override
  Widget build(BuildContext context) {
    final p = context.palette;
    final t = context.type;
    final enabled = onPressed != null && !loading;
    final (Color bg, Color fg) = switch (tone) {
      _ when !enabled && !loading => (p.surfaceMuted, p.textTertiary),
      ButtonTone.primary => (p.ink, p.onInk),
      ButtonTone.accent => (p.accent, p.onAccent),
      ButtonTone.destructive => (p.errorSoft, p.error),
      ButtonTone.secondary => (
        onSurface ? p.surfaceMuted : p.surface,
        p.textPrimary,
      ),
    };
    final content = AnimatedContainer(
      duration: Motion.of(context, Motion.short),
      curve: Motion.spring,
      height: Space.buttonHeight,
      width: expand ? double.infinity : null,
      padding: const EdgeInsets.symmetric(horizontal: Space.s24),
      decoration: ShapeDecoration(color: bg, shape: const StadiumBorder()),
      alignment: Alignment.center,
      child: loading
          ? SizedBox(
              width: 20,
              height: 20,
              child: CircularProgressIndicator(strokeWidth: 2, color: fg),
            )
          : Row(
              mainAxisSize: MainAxisSize.min,
              children: [
                if (icon != null) ...[
                  Icon(icon, size: IconSizes.inline, color: fg),
                  const SizedBox(width: Space.s8),
                ],
                Flexible(
                  child: Text(
                    label,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: t.body.copyWith(
                      color: fg,
                      fontWeight: FontWeight.w500,
                    ),
                  ),
                ),
              ],
            ),
    );
    if (!enabled) {
      return Semantics(
        button: true,
        enabled: false,
        label: label,
        excludeSemantics: true,
        child: content,
      );
    }
    return Pressable(
      onTap: onPressed,
      haptic: haptic,
      semanticLabel: label,
      excludeChildSemantics: true,
      child: content,
    );
  }
}

/// 48dp circular floating icon button (top bars, hero overlays).
class CircleIconButton extends StatelessWidget {
  const CircleIconButton({
    super.key,
    required this.icon,
    required this.onPressed,
    required this.tooltip,
    this.background,
    this.foreground,
    this.size = Space.touchTarget,
    this.iconSize = IconSizes.inline,
  });

  final IconData icon;
  final VoidCallback? onPressed;
  final String tooltip;
  final Color? background;
  final Color? foreground;
  final double size;
  final double iconSize;

  @override
  Widget build(BuildContext context) {
    final p = context.palette;
    return Tooltip(
      message: tooltip,
      excludeFromSemantics: true,
      child: Pressable(
        onTap: onPressed,
        semanticLabel: tooltip,
        excludeChildSemantics: true,
        scale: 0.92,
        child: Container(
          width: size,
          height: size,
          decoration: BoxDecoration(
            color: background ?? p.surface,
            shape: BoxShape.circle,
          ),
          child: Icon(icon, size: iconSize, color: foreground ?? p.textPrimary),
        ),
      ),
    );
  }
}

/// Round black "+" used on meal rows and recipe cards.
class AddButton extends StatelessWidget {
  const AddButton({
    super.key,
    required this.onPressed,
    required this.tooltip,
    this.size = 40,
  });

  final VoidCallback? onPressed;
  final String tooltip;
  final double size;

  @override
  Widget build(BuildContext context) {
    final p = context.palette;
    return Tooltip(
      message: tooltip,
      child: Pressable(
        onTap: onPressed,
        haptic: true,
        scale: 0.9,
        semanticLabel: tooltip,
        excludeChildSemantics: true,
        child: SizedBox(
          width: math.max(size, Space.touchTarget),
          height: math.max(size, Space.touchTarget),
          child: Center(
            child: Container(
              width: size,
              height: size,
              decoration: BoxDecoration(color: p.ink, shape: BoxShape.circle),
              child: Icon(AppIcons.add, size: IconSizes.inline, color: p.onInk),
            ),
          ),
        ),
      ),
    );
  }
}

/// Selectable pill chip: outlined when off, lime fill when on.
class TagChip extends StatelessWidget {
  const TagChip({
    super.key,
    required this.label,
    this.selected = false,
    this.onTap,
    this.icon,
    this.dense = false,
  });

  final String label;
  final bool selected;
  final VoidCallback? onTap;
  final IconData? icon;
  final bool dense;

  @override
  Widget build(BuildContext context) {
    final p = context.palette;
    final t = context.type;
    final fg = selected ? p.onAccent : p.textPrimary;
    final chip = AnimatedContainer(
      duration: Motion.of(context, Motion.short),
      curve: Motion.spring,
      constraints: BoxConstraints(minHeight: dense ? 32 : 40),
      padding: EdgeInsets.symmetric(horizontal: dense ? Space.s12 : Space.s16),
      decoration: ShapeDecoration(
        color: selected ? p.accent : Colors.transparent,
        shape: StadiumBorder(
          side: BorderSide(color: selected ? p.accent : p.hairline, width: 1),
        ),
      ),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          if (icon != null) ...[
            Icon(icon, size: IconSizes.small, color: fg),
            const SizedBox(width: Space.s8),
          ],
          Flexible(
            child: Text(
              label,
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: t.label.copyWith(color: fg),
            ),
          ),
        ],
      ),
    );
    if (onTap == null) return chip;
    // 48dp hit area even for 40dp chips.
    return Pressable(
      onTap: () {
        HapticFeedback.selectionClick();
        onTap!();
      },
      selected: selected,
      semanticLabel: label,
      excludeChildSemantics: true,
      child: Padding(
        padding: EdgeInsets.symmetric(vertical: dense ? 8 : 4),
        child: chip,
      ),
    );
  }
}

enum Tone { neutral, accent, success, warning, error, onImage }

/// Small static label (macros, tiers, provenance). Not interactive.
class StatusPill extends StatelessWidget {
  const StatusPill(
    this.label, {
    super.key,
    this.tone = Tone.neutral,
    this.icon,
  });

  final String label;
  final Tone tone;
  final IconData? icon;

  @override
  Widget build(BuildContext context) {
    final p = context.palette;
    final t = context.type;
    final (Color bg, Color fg) = switch (tone) {
      Tone.neutral => (p.surfaceMuted, p.textSecondary),
      Tone.accent => (p.accent, p.onAccent),
      Tone.success => (p.successSoft, p.success),
      Tone.warning => (p.warningSoft, p.warning),
      Tone.error => (p.errorSoft, p.error),
      Tone.onImage => (p.onImage, p.onImageInk),
    };
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 5),
      decoration: ShapeDecoration(color: bg, shape: const StadiumBorder()),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          if (icon != null) ...[
            Icon(icon, size: 13, color: fg),
            const SizedBox(width: 4),
          ],
          Flexible(
            child: Text(
              label,
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: t.caption.copyWith(color: fg, fontWeight: FontWeight.w500),
            ),
          ),
        ],
      ),
    );
  }
}

/// White pill search field with a leading search icon and no underline.
class PillSearchField extends StatelessWidget {
  const PillSearchField({
    super.key,
    required this.controller,
    this.hint = 'Search',
    this.onChanged,
    this.onSubmitted,
    this.onClear,
    this.fieldKey,
    this.focusNode,
  });

  final TextEditingController controller;
  final String hint;
  final ValueChanged<String>? onChanged;
  final ValueChanged<String>? onSubmitted;
  final VoidCallback? onClear;
  final Key? fieldKey;
  final FocusNode? focusNode;

  @override
  Widget build(BuildContext context) {
    final p = context.palette;
    return ValueListenableBuilder<TextEditingValue>(
      valueListenable: controller,
      builder: (context, v, _) => TextField(
        key: fieldKey,
        controller: controller,
        focusNode: focusNode,
        onChanged: onChanged,
        onSubmitted: onSubmitted,
        textInputAction: TextInputAction.search,
        style: context.type.body,
        decoration: InputDecoration(
          hintText: hint,
          fillColor: p.surface,
          prefixIcon: const Padding(
            padding: EdgeInsets.only(left: Space.s16, right: Space.s8),
            child: Icon(AppIcons.search, size: IconSizes.inline),
          ),
          prefixIconConstraints: const BoxConstraints(
            minWidth: 44,
            minHeight: 52,
          ),
          suffixIcon: v.text.isEmpty
              ? null
              : IconButton(
                  tooltip: 'Clear search',
                  icon: const Icon(AppIcons.close, size: IconSizes.inline),
                  onPressed: () {
                    controller.clear();
                    onChanged?.call('');
                    onClear?.call();
                  },
                ),
        ),
      ),
    );
  }
}

/// Section title with an optional trailing text action ("See all").
class SectionHeader extends StatelessWidget {
  const SectionHeader({
    super.key,
    required this.title,
    this.trailing,
    this.onTrailingTap,
    this.icon,
  });

  final String title;
  final String? trailing;
  final VoidCallback? onTrailingTap;

  /// Ignored - kept so older call sites compile. Section headers are
  /// plain type now.
  final IconData? icon;

  @override
  Widget build(BuildContext context) {
    final t = context.type;
    return Row(
      crossAxisAlignment: CrossAxisAlignment.center,
      children: [
        Expanded(
          child: Semantics(header: true, child: Text(title, style: t.headline)),
        ),
        if (trailing != null)
          Pressable(
            onTap: onTrailingTap,
            semanticLabel: trailing,
            excludeChildSemantics: true,
            child: ConstrainedBox(
              constraints: const BoxConstraints(minHeight: Space.touchTarget),
              child: Center(child: Text(trailing!, style: t.labelSecondary)),
            ),
          ),
      ],
    );
  }
}

// ---------------------------------------------------------------------------
// Header
// ---------------------------------------------------------------------------

class Avatar extends StatelessWidget {
  const Avatar({
    super.key,
    required this.initials,
    this.size = Space.touchTarget,
    this.onTap,
  });

  final String initials;
  final double size;
  final VoidCallback? onTap;

  @override
  Widget build(BuildContext context) {
    final p = context.palette;
    final a = Container(
      width: size,
      height: size,
      decoration: BoxDecoration(color: p.accent, shape: BoxShape.circle),
      alignment: Alignment.center,
      child: Text(
        initials,
        style: context.type.label.copyWith(
          color: p.onAccent,
          fontSize: size * 0.32,
        ),
      ),
    );
    if (onTap == null) return ExcludeSemantics(child: a);
    return Pressable(
      onTap: onTap,
      semanticLabel: 'Profile',
      excludeChildSemantics: true,
      child: a,
    );
  }
}

/// Top of a main tab: no app bar - a small greeting line, a large title,
/// and circular floating icon buttons.
class GreetingHeader extends StatelessWidget {
  const GreetingHeader({
    super.key,
    required this.title,
    this.eyebrow,
    this.leading,
    this.actions = const [],
  });

  final String title;
  final String? eyebrow;
  final Widget? leading;
  final List<Widget> actions;

  @override
  Widget build(BuildContext context) {
    final t = context.type;
    return Padding(
      padding: EdgeInsets.fromLTRB(
        Space.screen,
        MediaQuery.paddingOf(context).top + Space.s12,
        Space.screen,
        0,
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              ?leading,
              const Spacer(),
              for (var i = 0; i < actions.length; i++) ...[
                if (i > 0) const SizedBox(width: Space.s8),
                actions[i],
              ],
            ],
          ),
          const SizedBox(height: Space.s20),
          if (eyebrow != null) ...[
            Text(eyebrow!, style: t.bodySecondary),
            const SizedBox(height: Space.s4),
          ],
          Semantics(header: true, child: Text(title, style: t.display)),
        ],
      ),
    );
  }
}

/// Header for pushed screens: a circular back button, then a large title.
class PageHeader extends StatelessWidget {
  const PageHeader({
    super.key,
    required this.title,
    this.subtitle,
    this.actions = const [],
  });

  final String title;
  final String? subtitle;
  final List<Widget> actions;

  @override
  Widget build(BuildContext context) {
    final t = context.type;
    final canPop = Navigator.of(context).canPop();
    return Padding(
      padding: EdgeInsets.fromLTRB(
        Space.screen,
        MediaQuery.paddingOf(context).top + Space.s8,
        Space.screen,
        0,
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              if (canPop)
                CircleIconButton(
                  icon: AppIcons.back,
                  tooltip: 'Back',
                  onPressed: () => Navigator.of(context).maybePop(),
                ),
              const Spacer(),
              ...actions,
            ],
          ),
          const SizedBox(height: Space.s16),
          Semantics(header: true, child: Text(title, style: t.title)),
          if (subtitle != null) ...[
            const SizedBox(height: Space.s4),
            Text(subtitle!, style: t.bodySecondary),
          ],
        ],
      ),
    );
  }
}

// ---------------------------------------------------------------------------
// Data display
// ---------------------------------------------------------------------------

/// Animated circular progress ring with rounded caps. Fills from zero on
/// first appearance; announces [semanticsLabel] to screen readers.
class ProgressRing extends StatelessWidget {
  const ProgressRing({
    super.key,
    required this.progress,
    required this.semanticsLabel,
    this.size = 160,
    this.stroke = 14,
    this.color,
    this.trackColor,
    this.child,
  });

  final double progress;
  final String semanticsLabel;
  final double size;
  final double stroke;
  final Color? color;
  final Color? trackColor;
  final Widget? child;

  @override
  Widget build(BuildContext context) {
    final p = context.palette;
    final target = progress.isFinite ? progress.clamp(0.0, 1.0) : 0.0;
    return Semantics(
      label: semanticsLabel,
      container: true,
      child: ExcludeSemantics(
        child: SizedBox(
          width: size,
          height: size,
          child: TweenAnimationBuilder<double>(
            tween: Tween(begin: 0, end: target),
            duration: Motion.of(context, Motion.ring),
            curve: Motion.springSoft,
            builder: (context, v, c) => CustomPaint(
              painter: RingPainter(
                progress: v,
                stroke: stroke,
                color: color ?? p.ink,
                track: trackColor ?? p.ringTrack,
              ),
              child: c,
            ),
            child: Center(child: child),
          ),
        ),
      ),
    );
  }
}

class RingPainter extends CustomPainter {
  RingPainter({
    required this.progress,
    required this.stroke,
    required this.color,
    required this.track,
  });

  final double progress;
  final double stroke;
  final Color color;
  final Color track;

  @override
  void paint(Canvas canvas, Size size) {
    final rect = Offset.zero & size;
    final r = rect.deflate(stroke / 2);
    final base = Paint()
      ..style = PaintingStyle.stroke
      ..strokeWidth = stroke
      ..strokeCap = StrokeCap.round;
    canvas.drawArc(r, 0, math.pi * 2, false, base..color = track);
    if (progress <= 0) return;
    canvas.drawArc(
      r,
      -math.pi / 2,
      math.pi * 2 * progress.clamp(0.0, 1.0),
      false,
      base..color = color,
    );
  }

  @override
  bool shouldRepaint(RingPainter old) =>
      old.progress != progress ||
      old.color != color ||
      old.track != track ||
      old.stroke != stroke;
}

/// Thin rounded bar that fills on first appearance.
class LinearMeter extends StatelessWidget {
  const LinearMeter({
    super.key,
    required this.progress,
    this.color,
    this.trackColor,
    this.height = 6,
  });

  final double progress;
  final Color? color;
  final Color? trackColor;
  final double height;

  @override
  Widget build(BuildContext context) {
    final p = context.palette;
    final target = progress.isFinite ? progress.clamp(0.0, 1.0) : 0.0;
    return ExcludeSemantics(
      child: ClipRRect(
        borderRadius: Radii.pillR,
        child: SizedBox(
          height: height,
          child: ColoredBox(
            color: trackColor ?? p.ringTrack,
            child: TweenAnimationBuilder<double>(
              tween: Tween(begin: 0, end: target),
              duration: Motion.of(context, Motion.ring),
              curve: Motion.springSoft,
              builder: (context, v, _) => FractionallySizedBox(
                alignment: Alignment.centerLeft,
                widthFactor: v.clamp(0.0, 1.0),
                child: DecoratedBox(
                  decoration: BoxDecoration(
                    color: color ?? p.ink,
                    borderRadius: Radii.pillR,
                  ),
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }
}

/// Stat tile: label, a mini bar, then the value with a smaller grey unit.
class StatTile extends StatelessWidget {
  const StatTile({
    super.key,
    required this.label,
    required this.value,
    this.unit,
    this.progress,
    this.color,
    this.semanticsLabel,
    this.decimals = 0,
  });

  final String label;
  final num value;
  final String? unit;
  final double? progress;
  final Color? color;
  final String? semanticsLabel;
  final int decimals;

  @override
  Widget build(BuildContext context) {
    final t = context.type;
    return Semantics(
      container: true,
      label:
          semanticsLabel ??
          '$label ${value.toStringAsFixed(decimals)}${unit == null ? '' : ' $unit'}',
      child: ExcludeSemantics(
        child: SurfaceCard(
          padding: const EdgeInsets.all(Space.s16),
          radius: Radii.tile + 4,
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(
                label,
                style: t.labelSecondary,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
              ),
              if (progress != null) ...[
                const SizedBox(height: Space.s12),
                LinearMeter(progress: progress!, color: color, height: 5),
              ],
              const SizedBox(height: Space.s12),
              FittedBox(
                fit: BoxFit.scaleDown,
                alignment: Alignment.centerLeft,
                child: Row(
                  crossAxisAlignment: CrossAxisAlignment.baseline,
                  textBaseline: TextBaseline.alphabetic,
                  children: [
                    AnimatedNumber(
                      value: value,
                      decimals: decimals,
                      style: t.number(22),
                    ),
                    if (unit != null) ...[
                      const SizedBox(width: 3),
                      Text(unit!, style: t.unit(12)),
                    ],
                  ],
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

/// Small macro tile with a ring (food details screen).
class MacroRingTile extends StatelessWidget {
  const MacroRingTile({
    super.key,
    required this.label,
    required this.grams,
    required this.share,
    required this.color,
  });

  final String label;
  final double grams;

  /// Fraction of the dish's energy from this macro (0..1).
  final double share;
  final Color color;

  @override
  Widget build(BuildContext context) {
    final t = context.type;
    final p = context.palette;
    return Semantics(
      container: true,
      label:
          '$label ${grams.toStringAsFixed(0)} grams, '
          '${(share * 100).round()} percent of calories',
      child: ExcludeSemantics(
        child: Container(
          padding: const EdgeInsets.symmetric(
            vertical: Space.s16,
            horizontal: Space.s8,
          ),
          decoration: ShapeDecoration(
            color: p.surfaceMuted.withValues(alpha: p.isDark ? 1 : 0.6),
            shape: Radii.smooth(Radii.tile + 4),
          ),
          child: Column(
            children: [
              ProgressRing(
                progress: share,
                semanticsLabel: '',
                size: 56,
                stroke: 6,
                color: color,
                child: Text(
                  '${(share * 100).round()}%',
                  style: t.caption.copyWith(
                    color: p.textPrimary,
                    fontFeatures: AppType.tabular,
                  ),
                ),
              ),
              const SizedBox(height: Space.s12),
              Row(
                mainAxisAlignment: MainAxisAlignment.center,
                crossAxisAlignment: CrossAxisAlignment.baseline,
                textBaseline: TextBaseline.alphabetic,
                children: [
                  AnimatedNumber(value: grams, style: t.number(18)),
                  const SizedBox(width: 2),
                  Text('g', style: t.unit(12)),
                ],
              ),
              const SizedBox(height: 2),
              Text(label, style: t.caption),
            ],
          ),
        ),
      ),
    );
  }
}

// ---------------------------------------------------------------------------
// Loading / empty / error
// ---------------------------------------------------------------------------

/// Shimmer placeholder block.
class Skeleton extends StatefulWidget {
  const Skeleton({
    super.key,
    this.width,
    this.height = 16,
    this.radius = Radii.tile,
  });

  final double? width;
  final double height;
  final double radius;

  @override
  State<Skeleton> createState() => _SkeletonState();
}

class _SkeletonState extends State<Skeleton>
    with SingleTickerProviderStateMixin {
  late final AnimationController _c = AnimationController(
    vsync: this,
    duration: const Duration(milliseconds: 1400),
  );

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    if (Motion.reduced(context)) {
      _c.stop();
    } else if (!_c.isAnimating) {
      _c.repeat();
    }
  }

  @override
  void dispose() {
    _c.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final p = context.palette;
    return ExcludeSemantics(
      child: AnimatedBuilder(
        animation: _c,
        builder: (context, _) {
          final x = -1.5 + _c.value * 3;
          return Container(
            width: widget.width,
            height: widget.height,
            decoration: BoxDecoration(
              borderRadius: BorderRadius.circular(widget.radius),
              gradient: LinearGradient(
                begin: Alignment(x - 1, 0),
                end: Alignment(x + 1, 0),
                colors: [p.skeletonBase, p.skeletonHighlight, p.skeletonBase],
              ),
            ),
          );
        },
      ),
    );
  }
}

/// A list of card-shaped skeletons used in place of a spinner.
class SkeletonList extends StatelessWidget {
  const SkeletonList({super.key, this.count = 3, this.itemHeight = 96});

  final int count;
  final double itemHeight;

  @override
  Widget build(BuildContext context) {
    return Semantics(
      label: 'Loading',
      liveRegion: true,
      child: Column(
        children: [
          for (var i = 0; i < count; i++)
            Padding(
              padding: const EdgeInsets.only(bottom: Space.s12),
              child: Skeleton(height: itemHeight, radius: Radii.card),
            ),
        ],
      ),
    );
  }
}

/// Friendly empty state: an icon, one line of copy, one action.
class EmptyState extends StatelessWidget {
  const EmptyState({
    super.key,
    required this.icon,
    required this.title,
    this.message,
    this.action,
    this.actionLabel,
    this.onAction,
  });

  final IconData icon;
  final String title;
  final String? message;
  final Widget? action;
  final String? actionLabel;
  final VoidCallback? onAction;

  @override
  Widget build(BuildContext context) {
    final p = context.palette;
    final t = context.type;
    return Center(
      child: Padding(
        padding: const EdgeInsets.symmetric(
          horizontal: Space.s32,
          vertical: Space.s40,
        ),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            Container(
              width: 64,
              height: 64,
              decoration: BoxDecoration(
                color: p.surface,
                shape: BoxShape.circle,
              ),
              child: Icon(icon, size: 26, color: p.textSecondary),
            ),
            const SizedBox(height: Space.s16),
            Text(title, textAlign: TextAlign.center, style: t.headline),
            if (message != null) ...[
              const SizedBox(height: Space.s8),
              Text(
                message!,
                textAlign: TextAlign.center,
                style: t.bodySecondary,
              ),
            ],
            if (action != null) ...[
              const SizedBox(height: Space.s20),
              action!,
            ] else if (actionLabel != null && onAction != null) ...[
              const SizedBox(height: Space.s20),
              AppButton.secondary(
                label: actionLabel!,
                onPressed: onAction,
                expand: false,
              ),
            ],
          ],
        ),
      ),
    );
  }
}

/// Inline notice row (info / warning / error) - soft background, never
/// pure red.
class NoticeBanner extends StatelessWidget {
  const NoticeBanner({
    super.key,
    required this.message,
    this.tone = Tone.neutral,
    this.icon,
    this.actionLabel,
    this.onAction,
  });

  final String message;
  final Tone tone;
  final IconData? icon;
  final String? actionLabel;
  final VoidCallback? onAction;

  @override
  Widget build(BuildContext context) {
    final p = context.palette;
    final t = context.type;
    final (Color bg, Color fg) = switch (tone) {
      Tone.success => (p.successSoft, p.success),
      Tone.warning => (p.warningSoft, p.warning),
      Tone.error => (p.errorSoft, p.error),
      Tone.accent => (p.accent, p.onAccent),
      _ => (p.surface, p.textSecondary),
    };
    return Container(
      padding: const EdgeInsets.fromLTRB(
        Space.s16,
        Space.s12,
        Space.s8,
        Space.s12,
      ),
      decoration: ShapeDecoration(color: bg, shape: Radii.smooth(Radii.tile)),
      child: Row(
        children: [
          Icon(icon ?? AppIcons.info, size: IconSizes.inline, color: fg),
          const SizedBox(width: Space.s12),
          Expanded(
            child: Text(message, style: t.caption.copyWith(color: fg)),
          ),
          if (actionLabel != null && onAction != null)
            TextButton(
              onPressed: onAction,
              style: TextButton.styleFrom(foregroundColor: fg),
              child: Text(actionLabel!),
            )
          else
            const SizedBox(width: Space.s8),
        ],
      ),
    );
  }
}

/// Grab handle for custom bottom sheets.
class SheetHandle extends StatelessWidget {
  const SheetHandle({super.key});

  @override
  Widget build(BuildContext context) {
    return Center(
      child: Container(
        margin: const EdgeInsets.only(top: Space.s12, bottom: Space.s8),
        width: 40,
        height: 5,
        decoration: BoxDecoration(
          color: context.palette.hairline,
          borderRadius: Radii.pillR,
        ),
      ),
    );
  }
}
