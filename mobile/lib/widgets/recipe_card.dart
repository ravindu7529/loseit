import 'package:flutter/material.dart';

import '../models/recipe.dart';
import '../theme/app_theme.dart';
import 'common.dart';

/// The recipe card used on the Recipes tab and in search results.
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

  @override
  Widget build(BuildContext context) {
    return Container(
      decoration: BoxDecoration(
        color: AppColors.surface,
        borderRadius: AppRadius.card,
        boxShadow: AppShadows.card,
      ),
      clipBehavior: Clip.antiAlias,
      child: Material(
        color: Colors.transparent,
        child: InkWell(
          onTap: onTap,
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Stack(
                children: [
                  RecipeThumbnail(recipe: recipe, height: 150),
                  if (source != null)
                    Positioned(
                      top: 12,
                      left: 12,
                      child: Pill(
                        source!.label,
                        icon: source == ScoreSource.trainedModel
                            ? Icons.auto_awesome
                            : Icons.cloud_off_rounded,
                        background: source == ScoreSource.trainedModel
                            ? AppColors.primary
                            : AppColors.accentDeep,
                        foreground: Colors.white,
                        dense: true,
                      ),
                    ),
                  Positioned(
                    top: 10,
                    right: 10,
                    child: Material(
                      color: Colors.white.withValues(alpha: 0.92),
                      shape: const CircleBorder(),
                      child: IconButton(
                        visualDensity: VisualDensity.compact,
                        iconSize: 19,
                        icon: Icon(
                          isFavourite
                              ? Icons.favorite
                              : Icons.favorite_border_rounded,
                          color: isFavourite
                              ? AppColors.accent
                              : AppColors.textSecondary,
                        ),
                        tooltip: isFavourite
                            ? 'Remove from favourites'
                            : 'Save to favourites',
                        onPressed: onFavourite,
                      ),
                    ),
                  ),
                  Positioned(
                    bottom: 12,
                    right: 12,
                    child: Pill(
                      '${recipe.totalTimeMin} min',
                      icon: Icons.schedule_rounded,
                      background: Colors.white.withValues(alpha: 0.92),
                      dense: true,
                    ),
                  ),
                ],
              ),
              Padding(
                padding: const EdgeInsets.fromLTRB(16, 14, 16, 16),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      recipe.name,
                      maxLines: 2,
                      overflow: TextOverflow.ellipsis,
                      style: Theme.of(context).textTheme.titleMedium,
                    ),
                    const SizedBox(height: 8),
                    ProvenanceBadge(recipe: recipe),
                    const SizedBox(height: 10),
                    Wrap(
                      spacing: 8,
                      runSpacing: 8,
                      children: [
                        Pill(portion < 1
                            ? '${portionLabel(portion)} portion · ${(recipe.calories * portion).round()} kcal'
                            : '${recipe.calories} kcal'),
                        Pill(
                          '${(recipe.protein * portion).toStringAsFixed(0)}g Protein',
                          background: const Color(0xFFFBE4D8),
                          foreground: AppColors.accentDeep,
                        ),
                        Pill(
                          '${(recipe.carbs * portion).toStringAsFixed(0)}g Carbs',
                          background: const Color(0xFFEDEDEB),
                          foreground: AppColors.textSecondary,
                        ),
                      ],
                    ),
                    if (recipe.allergens.isNotEmpty) ...[
                      const SizedBox(height: 8),
                      Text(
                        'Contains: ${recipe.allergenLabels.join(', ')}',
                        key: ValueKey('allergens_${recipe.id}'),
                        style: const TextStyle(
                            fontSize: 12, color: AppColors.textSecondary),
                      ),
                    ],
                    for (final reason in reasons.take(3)) ...[
                      const SizedBox(height: 6),
                      Row(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          const Padding(
                            padding: EdgeInsets.only(top: 1),
                            child: Icon(Icons.check_circle_outline_rounded,
                                size: 15, color: AppColors.primary),
                          ),
                          const SizedBox(width: 7),
                          Expanded(
                            child: Text(
                              reason,
                              style: const TextStyle(
                                fontSize: 12.5,
                                height: 1.35,
                                color: AppColors.textSecondary,
                              ),
                            ),
                          ),
                        ],
                      ),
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

/// "½", "¾" or "Full" for a portion multiplier.
String portionLabel(double portion) =>
    portion == 0.5 ? '½' : portion == 0.75 ? '¾' : 'Full';
