import 'package:cached_network_image/cached_network_image.dart';
import 'package:flutter/material.dart';

import '../models/recipe.dart';
import '../ui/ui.dart';

export '../ui/ui.dart';

/// Card used by screens for their sections. Thin wrapper over
/// [SurfaceCard], kept so section code reads the same everywhere.
class AppCard extends StatelessWidget {
  const AppCard({
    super.key,
    required this.child,
    this.padding = const EdgeInsets.all(Space.s20),
    this.color,
    this.onTap,
    this.highlight = false,
  });

  final Widget child;
  final EdgeInsetsGeometry padding;
  final Color? color;
  final VoidCallback? onTap;
  final bool highlight;

  @override
  Widget build(BuildContext context) => SurfaceCard(
    padding: padding,
    color: color,
    onTap: onTap,
    highlight: highlight,
    child: child,
  );
}

/// Shared-element tag for a recipe photo: the card's image flies into the
/// details hero.
String recipeHeroTag(Recipe r, [String scope = '']) =>
    'recipe-photo-$scope-${r.id}';

/// Recipe photo, cached on disk, with a soft placeholder while it loads
/// and a calm tinted fallback (food-group icon) when there is no photo
/// or it cannot load.
class RecipeThumbnail extends StatelessWidget {
  const RecipeThumbnail({
    super.key,
    required this.recipe,
    this.height = 160,
    this.width = double.infinity,
    this.borderRadius,
    this.showFoodGroup = false,
    this.heroTag,
  });

  final Recipe recipe;
  final double height;
  final double width;
  final BorderRadius? borderRadius;

  /// Ignored - food-group captions on photos were removed as clutter.
  final bool showFoodGroup;
  final Object? heroTag;

  Widget _fallback(BuildContext context) {
    final p = context.palette;
    return Container(
      color: p.surfaceMuted,
      alignment: Alignment.center,
      child: Icon(
        AppIcons.foodGroup(recipe.foodGroup),
        size: (height * 0.32).clamp(18.0, 48.0),
        color: p.textTertiary,
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final p = context.palette;
    final url = recipe.imageUrl;
    final dpr = MediaQuery.devicePixelRatioOf(context);
    Widget img = (url == null || url.isEmpty)
        ? _fallback(context)
        : CachedNetworkImage(
            imageUrl: url,
            fit: BoxFit.cover,
            memCacheHeight: (height * dpr).round(),
            fadeInDuration: Motion.of(context, Motion.short),
            placeholder: (context, _) => ColoredBox(color: p.skeletonBase),
            errorWidget: (context, _, _) => _fallback(context),
          );
    img = ClipRSuperellipse(
      borderRadius: borderRadius ?? Radii.tileR,
      child: SizedBox(height: height, width: width, child: img),
    );
    if (heroTag != null) img = Hero(tag: heroTag!, child: img);
    return Semantics(image: true, label: 'Photo of ${recipe.name}', child: img);
  }
}

/// Legacy-named small label. Prefer [StatusPill] in new code.
class Pill extends StatelessWidget {
  const Pill(this.label, {super.key, this.tone = Tone.neutral, this.icon});

  final String label;
  final Tone tone;
  final IconData? icon;

  @override
  Widget build(BuildContext context) =>
      StatusPill(label, tone: tone, icon: icon);
}

/// Note saying which scorer produced the current list.
class ModelSourceBanner extends StatelessWidget {
  const ModelSourceBanner({super.key, required this.source, this.onRetry});

  final ScoreSource source;
  final VoidCallback? onRetry;

  @override
  Widget build(BuildContext context) {
    final trained = source == ScoreSource.trainedModel;
    return NoticeBanner(
      message: source.description,
      icon: trained ? AppIcons.sparkle : AppIcons.offline,
      tone: trained ? Tone.neutral : Tone.warning,
      actionLabel: !trained && onRetry != null ? 'Retry' : null,
      onAction: onRetry,
    );
  }
}

/// Tone for a planner safety tier, so "assertive" always looks the same.
Tone tierTone(String tier) => switch (tier) {
  'gentle' || 'standard' => Tone.success,
  'assertive' => Tone.warning,
  'maintain' => Tone.neutral,
  _ => Tone.error,
};

/// Small badge naming the planner tier (Gentle / Standard / Assertive ...).
class TierBadge extends StatelessWidget {
  const TierBadge({super.key, required this.tier, required this.label});

  final String tier;
  final String label;

  @override
  Widget build(BuildContext context) => StatusPill(
    '$label pace',
    tone: tierTone(tier),
    icon: tier == 'infeasible'
        ? AppIcons.blocked
        : tier == 'assertive'
        ? AppIcons.warning
        : AppIcons.gauge,
  );
}

/// Where a recipe's content comes from. Approval is only ever shown when a
/// named reviewer approved the recipe (see backend/tools/nutritionist_review.py).
class ProvenanceBadge extends StatelessWidget {
  const ProvenanceBadge({super.key, required this.recipe, this.dense = true});

  final Recipe recipe;
  final bool dense;

  @override
  Widget build(BuildContext context) {
    final (IconData icon, Tone tone) = recipe.isComposed
        ? (AppIcons.sparkle, Tone.neutral)
        : recipe.isApproved
        ? (AppIcons.verified, Tone.success)
        : (AppIcons.pending, Tone.neutral);
    return Tooltip(
      message: recipe.isComposed
          ? 'Composed by the system from approved ingredients. Not reviewed by a nutritionist.'
          : recipe.isApproved
          ? 'Approved by ${recipe.reviewer ?? 'a nutritionist'}'
                '${recipe.reviewedAt != null ? ' on ${recipe.reviewedAt}' : ''}.'
          : 'Nutrition computed from ingredients; awaiting nutritionist review.',
      child: StatusPill(recipe.provenanceLabel, icon: icon, tone: tone),
    );
  }
}
