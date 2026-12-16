import 'package:flutter/material.dart';

import '../models/recipe.dart';
import 'common.dart';

/// Heart toggle in a white circle, used over recipe photos.
class FavouriteButton extends StatelessWidget {
  const FavouriteButton({
    super.key,
    required this.isFavourite,
    required this.onPressed,
  });

  final bool isFavourite;
  final VoidCallback? onPressed;

  @override
  Widget build(BuildContext context) {
    final p = context.palette;
    return CircleIconButton(
      icon: isFavourite ? AppIcons.heartFilled : AppIcons.heart,
      tooltip: isFavourite ? 'Remove from favourites' : 'Save to favourites',
      background: p.onImage,
      foreground: isFavourite ? p.carbs : p.onImageInk,
      size: 40,
      iconSize: 18,
      onPressed: onPressed,
    );
  }
}

/// Full-width recipe card used on the Recipes tab and in search results.
class RecipeCard extends StatelessWidget {
  const RecipeCard({
    super.key,
    required this.recipe,
    this.score,
    this.source,
    this.isFavourite = false,
    this.onTap,
    this.onFavourite,
    this.portion = 1.0,
    this.reasons = const [],
    this.heroTag,
  });

  final Recipe recipe;
  final double? score;
  final ScoreSource? source;
  final bool isFavourite;
  final VoidCallback? onTap;
  final VoidCallback? onFavourite;

  /// Suggested portion that fits the meal-slot budget (1.0, 0.75 or 0.5).
  final double portion;

  /// Reasons this dish was recommended, strongest first.
  final List<String> reasons;
  final Object? heroTag;

  @override
  Widget build(BuildContext context) {
    final p = context.palette;
    final t = context.type;
    final kcal = (recipe.calories * portion).round();
    return SurfaceCard(
      onTap: onTap,
      semanticLabel: '${recipe.name}, $kcal kilocalories',
      padding: const EdgeInsets.all(Space.s8),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Stack(
            children: [
              RecipeThumbnail(
                recipe: recipe,
                height: 168,
                heroTag: heroTag,
                borderRadius: BorderRadius.circular(Radii.card - Space.s8),
              ),
              Positioned(
                top: Space.s8,
                right: Space.s8,
                child: FavouriteButton(
                  isFavourite: isFavourite,
                  onPressed: onFavourite,
                ),
              ),
              Positioned(
                left: Space.s12,
                bottom: Space.s12,
                child: StatusPill(
                  '${recipe.totalTimeMin} min',
                  icon: AppIcons.clock,
                  tone: Tone.onImage,
                ),
              ),
            ],
          ),
          Padding(
            padding: const EdgeInsets.fromLTRB(
              Space.s12,
              Space.s16,
              Space.s12,
              Space.s12,
            ),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  recipe.name,
                  maxLines: 2,
                  overflow: TextOverflow.ellipsis,
                  style: t.headline,
                ),
                const SizedBox(height: Space.s8),
                Text.rich(
                  TextSpan(
                    children: [
                      TextSpan(
                        text: '$kcal',
                        style: t.number(15, weight: FontWeight.w500),
                      ),
                      TextSpan(text: ' kcal', style: t.unit()),
                      if (portion < 1)
                        TextSpan(
                          text: '  ·  ${portionLabel(portion)} portion',
                          style: t.unit(),
                        ),
                      TextSpan(
                        text:
                            '  ·  ${(recipe.protein * portion).toStringAsFixed(0)}g protein'
                            '  ·  ${(recipe.carbs * portion).toStringAsFixed(0)}g carbs',
                        style: t.unit(),
                      ),
                    ],
                  ),
                ),
                const SizedBox(height: Space.s12),
                Wrap(
                  spacing: Space.s8,
                  runSpacing: Space.s8,
                  children: [
                    ProvenanceBadge(recipe: recipe),
                    if (source != null)
                      StatusPill(
                        source!.label,
                        icon: source == ScoreSource.trainedModel
                            ? AppIcons.sparkle
                            : AppIcons.offline,
                      ),
                  ],
                ),
                if (recipe.allergens.isNotEmpty) ...[
                  const SizedBox(height: Space.s12),
                  Text(
                    'Contains: ${recipe.allergenLabels.join(', ')}',
                    key: ValueKey('allergens_${recipe.id}'),
                    style: t.caption,
                  ),
                ],
                if (reasons.isNotEmpty) const SizedBox(height: Space.s8),
                for (final reason in reasons.take(3))
                  Padding(
                    padding: const EdgeInsets.only(top: Space.s4),
                    child: Row(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Padding(
                          padding: const EdgeInsets.only(top: Space.s2),
                          child: Icon(
                            AppIcons.check,
                            size: 14,
                            color: p.success,
                          ),
                        ),
                        const SizedBox(width: Space.s8),
                        Expanded(child: Text(reason, style: t.caption)),
                      ],
                    ),
                  ),
              ],
            ),
          ),
        ],
      ),
    );
  }
}

/// Compact card for horizontal carousels.
class RecipeCarouselCard extends StatelessWidget {
  const RecipeCarouselCard({
    super.key,
    required this.recipe,
    this.isFavourite = false,
    this.onTap,
    this.onFavourite,
    this.heroTag,
    this.width = 176,
  });

  final Recipe recipe;
  final bool isFavourite;
  final VoidCallback? onTap;
  final VoidCallback? onFavourite;
  final Object? heroTag;
  final double width;

  /// Total height of a card [width] wide, including the two text lines at
  /// the current text scale - used by carousels and grids to size rows.
  static double heightFor(BuildContext context, double width) {
    final scaler = MediaQuery.textScalerOf(context);
    return width * 1.05 +
        Space.s8 +
        scaler.scale(15) * 1.45 +
        scaler.scale(12) * 1.35 +
        2 +
        Space.s12;
  }

  @override
  Widget build(BuildContext context) {
    final t = context.type;
    return SizedBox(
      width: width,
      child: Pressable(
        onTap: onTap,
        semanticLabel: '${recipe.name}, ${recipe.calories} kilocalories',
        child: LayoutBuilder(
          builder: (context, c) {
            // In a fixed-height cell the photo takes whatever the text does
            // not, so large text scales can never overflow the card.
            final bounded = c.hasBoundedHeight;
            final photo = LayoutBuilder(
              builder: (context, pc) => Stack(
                children: [
                  RecipeThumbnail(
                    recipe: recipe,
                    height: bounded ? pc.maxHeight : width * 1.05,
                    heroTag: heroTag,
                    borderRadius: Radii.cardR,
                  ),
                  Positioned(
                    top: Space.s8,
                    right: Space.s8,
                    child: FavouriteButton(
                      isFavourite: isFavourite,
                      onPressed: onFavourite,
                    ),
                  ),
                ],
              ),
            );
            return Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              mainAxisSize: bounded ? MainAxisSize.max : MainAxisSize.min,
              children: [
                if (bounded) Expanded(child: photo) else photo,
                const SizedBox(height: Space.s8),
                Padding(
                  padding: const EdgeInsets.symmetric(horizontal: Space.s4),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        recipe.name,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: t.body.copyWith(fontWeight: FontWeight.w500),
                      ),
                      const SizedBox(height: Space.s2),
                      Text(
                        '${recipe.calories} kcal · ${recipe.totalTimeMin} min',
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: t.caption.copyWith(
                          fontFeatures: AppType.tabular,
                        ),
                      ),
                    ],
                  ),
                ),
              ],
            );
          },
        ),
      ),
    );
  }
}

/// "½", "¾" or "Full" for a portion multiplier.
String portionLabel(double portion) => portion == 0.5
    ? '½'
    : portion == 0.75
    ? '¾'
    : 'Full';
