part of '../screens/recipe_detail_screen.dart';

enum _RecipeDetailTab { ingredients, instructions }

class _HeroImage extends StatelessWidget {
  const _HeroImage({
    required this.dish,
    required this.dishId,
    required this.height,
  });

  final Dish dish;
  final String dishId;
  final double height;

  @override
  Widget build(BuildContext context) {
    return SizedBox(
      height: height,
      width: double.infinity,
      child: ClipRRect(
        borderRadius: const BorderRadius.only(
          bottomLeft: Radius.circular(28),
          bottomRight: Radius.circular(28),
        ),
        child: Hero(
          tag: 'dish-image-$dishId',
          child: SafeDishImage(
            imageUrl: ImageUtils.getImageUrl(
              dish.imageUrl,
              usage: ImageUsage.dishHero,
            ),
            fit: BoxFit.cover,
            emptyImageAsset: isCustomDishWithoutPhoto(dish)
                ? AppEmptyStateAssets.customDishPlaceholder
                : null,
          ),
        ),
      ),
    );
  }
}

class _StickyOverlayButtons extends StatelessWidget {
  const _StickyOverlayButtons({
    required this.isScrolled,
    required this.isFavorite,
    required this.isFavoriteUpdating,
    required this.onBackTap,
    required this.onFavoriteTap,
  });

  final bool isScrolled;
  final bool isFavorite;
  final bool isFavoriteUpdating;
  final VoidCallback onBackTap;
  final VoidCallback onFavoriteTap;

  @override
  Widget build(BuildContext context) {
    final FoodMatchThemeColors colors = context.fmColors;
    return SafeArea(
      child: Padding(
        padding: const EdgeInsets.only(top: 12, left: 16, right: 16),
        child: Row(
          mainAxisAlignment: MainAxisAlignment.spaceBetween,
          children: <Widget>[
            _OverlayCircleButton(
              icon: Icons.arrow_back,
              iconColor: isScrolled
                  ? colors.buttonPrimaryText
                  : colors.textPrimary,
              backgroundColor: isScrolled
                  ? colors.overlay
                  : colors.cardElevated,
              onTap: onBackTap,
            ),
            _OverlayCircleButton(
              icon: isFavorite ? Icons.bookmark : Icons.bookmark_border,
              iconColor: isFavorite
                  ? colors.favoriteActive
                  : isScrolled
                  ? colors.buttonPrimaryText
                  : colors.favoriteInactive,
              backgroundColor: isScrolled
                  ? colors.overlay
                  : colors.cardElevated,
              onTap: isFavoriteUpdating ? null : onFavoriteTap,
              isLoading: isFavoriteUpdating,
            ),
          ],
        ),
      ),
    );
  }
}

class _OverlayCircleButton extends StatelessWidget {
  const _OverlayCircleButton({
    required this.icon,
    required this.iconColor,
    required this.backgroundColor,
    required this.onTap,
    this.isLoading = false,
  });

  final IconData icon;
  final Color iconColor;
  final Color backgroundColor;
  final VoidCallback? onTap;
  final bool isLoading;

  @override
  Widget build(BuildContext context) {
    return Material(
      color: backgroundColor,
      shape: const CircleBorder(),
      child: InkWell(
        customBorder: const CircleBorder(),
        onTap: onTap,
        child: SizedBox(
          width: 42,
          height: 42,
          child: Center(
            child: isLoading
                ? SizedBox(
                    width: 18,
                    height: 18,
                    child: CircularProgressIndicator(
                      strokeWidth: 2,
                      valueColor: AlwaysStoppedAnimation<Color>(iconColor),
                    ),
                  )
                : Icon(icon, size: 22, color: iconColor),
          ),
        ),
      ),
    );
  }
}

class _RecipeContent extends StatelessWidget {
  const _RecipeContent({
    required this.dish,
    required this.fallbackDishId,
    required this.activeTab,
    required this.onTabChanged,
    required this.isAddingIngredients,
    required this.onAddIngredients,
    required this.measurementSystem,
  });

  final Dish dish;
  final String fallbackDishId;
  final _RecipeDetailTab activeTab;
  final ValueChanged<_RecipeDetailTab> onTabChanged;
  final bool isAddingIngredients;
  final MeasurementSystem measurementSystem;
  final Future<void> Function(
    Dish dish,
    List<ShoppingListIngredientInput> ingredients,
  )
  onAddIngredients;

  @override
  Widget build(BuildContext context) {
    final FoodMatchThemeColors colors = context.fmColors;
    final dish = context.displayDish(this.dish);
    final EdgeInsets safePadding = MediaQuery.paddingOf(context);
    final List<_IngredientDisplayRow> ingredientRows = _buildIngredientRows(
      dish,
      measurementSystem,
    );
    final bool groceryListLocked = !context
        .watch<PremiumProvider>()
        .canAddRecipeIngredients(
          shared: context.watch<ShoppingListProvider>().isShared,
        );
    final List<ShoppingListIngredientInput> shoppingIngredients =
        _buildShoppingIngredients(this.dish, measurementSystem);

    return ColoredBox(
      color: colors.background,
      child: Padding(
        padding: EdgeInsets.fromLTRB(
          AppDimensions.paddingM,
          AppDimensions.paddingM,
          AppDimensions.paddingM,
          safePadding.bottom +
              AppDimensions.bottomNavHeight +
              AppDimensions.paddingXL,
        ),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: <Widget>[
            Text(
              dish.name.isNotEmpty ? dish.name : context.tr('Untitled dish'),
              maxLines: 2,
              overflow: TextOverflow.ellipsis,
              style: AppTextStyles.sectionHeader.copyWith(
                height: 1.08,
                color: colors.textPrimary,
              ),
            ),
            const SizedBox(height: AppDimensions.paddingM),
            _StatsRow(dish: dish),
            if (dish.planAhead) ...[
              const SizedBox(height: AppDimensions.paddingS),
              Text(
                context.copy.timeBreakdown(dish),
                style: AppTextStyles.bodyMedium.copyWith(
                  color: colors.textSecondary,
                ),
              ),
            ],
            if (dish.description.trim().isNotEmpty) ...<Widget>[
              const SizedBox(height: AppDimensions.paddingM),
              Text(
                dish.description.trim(),
                maxLines: 3,
                overflow: TextOverflow.ellipsis,
                style: AppTextStyles.bodyLarge.copyWith(
                  height: 1.42,
                  color: colors.textMuted,
                ),
              ),
            ],
            const SizedBox(height: AppDimensions.paddingM),
            _Tabs(activeTab: activeTab, onChanged: onTabChanged),
            const SizedBox(height: AppDimensions.paddingS),
            if (activeTab == _RecipeDetailTab.ingredients) ...<Widget>[
              if (ingredientRows.isNotEmpty || shoppingIngredients.isNotEmpty)
                LayoutBuilder(
                  builder: (context, constraints) => Row(
                    children: <Widget>[
                      Expanded(
                        child: ingredientRows.isEmpty
                            ? const SizedBox.shrink()
                            : Text(
                                context.copy.count(
                                  'ingredients',
                                  ingredientRows.length,
                                ),
                                style: AppTextStyles.bodyMedium.copyWith(
                                  color: colors.textMuted,
                                ),
                              ),
                      ),
                      if (shoppingIngredients.isNotEmpty &&
                          (!groceryListLocked ||
                              context.storeOffersEnabled)) ...<Widget>[
                        const SizedBox(width: AppDimensions.paddingS),
                        ConstrainedBox(
                          constraints: BoxConstraints(
                            maxWidth: constraints.maxWidth * 0.7,
                          ),
                          child: _ShoppingListButton(
                            isLocked: groceryListLocked,
                            isLoading: isAddingIngredients,
                            onPressed: () => onAddIngredients(
                              this.dish,
                              shoppingIngredients,
                            ),
                          ),
                        ),
                      ],
                    ],
                  ),
                ),
              _IngredientsContent(rows: ingredientRows),
            ] else
              _InstructionsContent(steps: dish.steps),
          ],
        ),
      ),
    );
  }

  List<_IngredientDisplayRow> _buildIngredientRows(
    Dish dish,
    MeasurementSystem system,
  ) {
    final List<_IngredientDisplayRow> displayRows = dish.ingredients
        .map(_IngredientDisplayRow.fromDisplayText)
        .where((_IngredientDisplayRow row) => row.displayText.isNotEmpty)
        .toList();
    if (displayRows.isNotEmpty) {
      return displayRows;
    }

    final List<_IngredientDisplayRow> structuredRows = dish.sections
        .expand((DishSection section) => section.components)
        .map((DishComponent component) {
          return _IngredientDisplayRow(
            displayText: formatIngredientLine(component, system: system),
          );
        })
        .where((_IngredientDisplayRow row) => row.displayText.isNotEmpty)
        .toList();

    return structuredRows;
  }

  List<ShoppingListIngredientInput> _buildShoppingIngredients(
    Dish dish,
    MeasurementSystem system,
  ) {
    final List<ShoppingListIngredientInput> displayIngredients = dish
        .ingredients
        .map((text) {
          final original = ShoppingListIngredientInput.fromDisplayText(text);
          final translated = dish.contentText(text, 'de');
          final german = ShoppingListIngredientInput.fromDisplayText(
            translated,
          );
          return ShoppingListIngredientInput(
            name: original.name,
            quantity: original.quantity,
            measure: original.measure,
            nameDe: translated == text ? null : german.name,
          );
        })
        .where(
          (ShoppingListIngredientInput ingredient) =>
              ingredient.name.trim().isNotEmpty,
        )
        .toList();
    if (displayIngredients.isNotEmpty) return displayIngredients;

    final List<ShoppingListIngredientInput> richIngredients = dish.sections
        .expand((DishSection section) => section.components)
        .where((DishComponent component) => component.resolvedName.isNotEmpty)
        .map((DishComponent component) {
          final DishIngredientMeasurement? measurement =
              selectIngredientMeasurement(component.measurements, system);
          return ShoppingListIngredientInput(
            name: component.resolvedName,
            nameDe: dish.contentText(component.resolvedName, 'de'),
            quantity: formatIngredientQuantity(measurement?.quantity),
            measure: measurement?.unit,
          );
        })
        .toList();
    if (richIngredients.isNotEmpty) return richIngredients;
    return dish.ingredients
        .map(ShoppingListIngredientInput.fromName)
        .where(
          (ShoppingListIngredientInput ingredient) =>
              ingredient.name.trim().isNotEmpty,
        )
        .toList();
  }
}

class _ShoppingListButton extends StatelessWidget {
  const _ShoppingListButton({
    required this.isLocked,
    required this.isLoading,
    required this.onPressed,
  });

  final bool isLocked;
  final bool isLoading;
  final VoidCallback onPressed;

  @override
  Widget build(BuildContext context) {
    final colors = context.fmColors;
    final button = OutlinedButton(
      onPressed: isLoading ? null : onPressed,
      style: OutlinedButton.styleFrom(
        foregroundColor: colors.textPrimary,
        side: BorderSide(color: colors.border),
        minimumSize: const Size(0, 36),
        tapTargetSize: MaterialTapTargetSize.padded,
        padding: const EdgeInsets.symmetric(
          horizontal: AppDimensions.paddingS,
          vertical: AppDimensions.paddingXS,
        ),
        shape: const StadiumBorder(),
        textStyle: AppTextStyles.bodySmall.copyWith(
          fontWeight: FontWeight.w800,
        ),
      ),
      child: Wrap(
        alignment: WrapAlignment.center,
        crossAxisAlignment: WrapCrossAlignment.center,
        spacing: AppDimensions.paddingXS,
        runSpacing: AppDimensions.paddingXS,
        children: <Widget>[
          if (isLoading)
            const SizedBox.square(
              dimension: 16,
              child: CircularProgressIndicator(strokeWidth: 2),
            )
          else
            const Icon(Icons.shopping_cart_outlined, size: 16),
          Text(context.tr('Grocery list'), textAlign: TextAlign.center),
          if (isLocked)
            DecoratedBox(
              decoration: BoxDecoration(
                color: colors.primarySoft,
                borderRadius: BorderRadius.circular(AppDimensions.radiusButton),
              ),
              child: Padding(
                padding: const EdgeInsets.symmetric(
                  horizontal: AppDimensions.paddingXS,
                  vertical: 2,
                ),
                child: Row(
                  mainAxisSize: MainAxisSize.min,
                  children: <Widget>[
                    Icon(
                      Icons.lock_outline_rounded,
                      size: 12,
                      color: colors.textPrimary,
                    ),
                    const SizedBox(width: AppDimensions.paddingXS),
                    Flexible(
                      child: Text(
                        context.tr('Premium'),
                        style: AppTextStyles.bodySmall.copyWith(
                          color: colors.textPrimary,
                          fontWeight: FontWeight.w800,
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

    return isLocked
        ? button
        : Tooltip(
            message: context.tr('Add ingredients to the grocery list'),
            child: button,
          );
  }
}

class _StatsRow extends StatelessWidget {
  const _StatsRow({required this.dish});

  final Dish dish;

  @override
  Widget build(BuildContext context) {
    return Wrap(
      spacing: AppDimensions.paddingM,
      runSpacing: AppDimensions.paddingS,
      children: <Widget>[
        _StatItem(
          icon: Icons.schedule,
          label: dish.totalTimeDisplay.isEmpty
              ? context.tr('— min')
              : dish.planAhead
              ? context.tr('{time} total', {
                  'time': context.copy.recipeTime(
                    dish.resolvedTotalTimeMinutes,
                  ),
                })
              : context.copy.duration(dish.totalTimeDisplay),
        ),
        _StatItem(
          icon: Icons.people_outline,
          label: context.copy.servings(dish.servings),
        ),
        _StatItem(
          icon: Icons.local_fire_department_outlined,
          label: _formatCalories(dish),
        ),
      ],
    );
  }

  String _formatCalories(Dish dish) {
    final int? numericCalories = dish.nutrition?.calories;
    if (numericCalories != null && numericCalories > 0) {
      return '${dish.nutrition?.estimated == true ? '≈ ' : ''}$numericCalories kcal';
    }

    final String trimmed = dish.calories.trim();
    if (trimmed.isEmpty) {
      return '— kcal';
    }
    if (trimmed.toLowerCase().contains('kcal')) {
      return trimmed;
    }

    final int? parsed = int.tryParse(trimmed);
    if (parsed != null && parsed > 0) {
      return '$parsed kcal';
    }

    return '— kcal';
  }
}

class _StatItem extends StatelessWidget {
  const _StatItem({required this.icon, required this.label});

  final IconData icon;
  final String label;

  @override
  Widget build(BuildContext context) {
    final FoodMatchThemeColors colors = context.fmColors;
    return Row(
      mainAxisSize: MainAxisSize.min,
      children: <Widget>[
        Icon(icon, size: AppDimensions.iconSizeS, color: colors.metadataIcon),
        const SizedBox(width: AppDimensions.paddingXS),
        Flexible(
          child: Text(
            label,
            style: AppTextStyles.bodyMedium.copyWith(
              color: colors.textSecondary,
              fontWeight: FontWeight.w700,
            ),
          ),
        ),
      ],
    );
  }
}

class _Tabs extends StatelessWidget {
  const _Tabs({required this.activeTab, required this.onChanged});

  final _RecipeDetailTab activeTab;
  final ValueChanged<_RecipeDetailTab> onChanged;

  @override
  Widget build(BuildContext context) {
    return Wrap(
      spacing: AppDimensions.paddingS,
      runSpacing: AppDimensions.paddingS,
      children: <Widget>[
        _TabButton(
          title: AppStrings.ingredients,
          isActive: activeTab == _RecipeDetailTab.ingredients,
          onTap: () => onChanged(_RecipeDetailTab.ingredients),
        ),
        _TabButton(
          title: 'Instructions',
          isActive: activeTab == _RecipeDetailTab.instructions,
          onTap: () => onChanged(_RecipeDetailTab.instructions),
        ),
      ],
    );
  }
}

class _TabButton extends StatelessWidget {
  const _TabButton({
    required this.title,
    required this.isActive,
    required this.onTap,
  });

  final String title;
  final bool isActive;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final FoodMatchThemeColors colors = context.fmColors;
    final borderRadius = BorderRadius.circular(AppDimensions.radiusM);
    return Semantics(
      button: true,
      selected: isActive,
      child: Material(
        color: isActive
            ? colors.buttonPrimaryBackground
            : colors.chipBackground,
        borderRadius: borderRadius,
        child: InkWell(
          borderRadius: borderRadius,
          onTap: onTap,
          child: ConstrainedBox(
            constraints: const BoxConstraints(
              minHeight: kMinInteractiveDimension,
            ),
            child: Padding(
              padding: const EdgeInsets.symmetric(
                horizontal: AppDimensions.paddingM,
                vertical: AppDimensions.paddingS,
              ),
              child: Align(
                widthFactor: 1,
                heightFactor: 1,
                child: Text(
                  context.tr(title),
                  style: AppTextStyles.button.copyWith(
                    fontWeight: FontWeight.w800,
                    color: isActive
                        ? colors.buttonPrimaryText
                        : colors.textPrimary,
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

class _IngredientDisplayRow {
  const _IngredientDisplayRow({required this.displayText});

  factory _IngredientDisplayRow.fromDisplayText(String text) {
    final IngredientDisplayParts parts = splitIngredientDisplay(text);
    if (parts.hasQuantityPrefix && parts.name.isEmpty) {
      AppLogger.info(
        '[IngredientsUI] ingredient name missing text="${parts.original}"',
      );
      return _IngredientDisplayRow(displayText: parts.original);
    }
    return _IngredientDisplayRow(displayText: parts.original);
  }

  final String displayText;
}

class _IngredientsContent extends StatelessWidget {
  const _IngredientsContent({required this.rows});

  final List<_IngredientDisplayRow> rows;

  @override
  Widget build(BuildContext context) {
    if (rows.isEmpty) {
      return const _InlineEmptyState(
        icon: Icons.shopping_basket_outlined,
        message: 'No ingredients available yet.',
      );
    }

    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: rows
          .asMap()
          .entries
          .map(
            (MapEntry<int, _IngredientDisplayRow> entry) => _DashedSeparatedRow(
              showDivider: entry.key < rows.length - 1,
              child: _IngredientText(row: entry.value),
            ),
          )
          .toList(),
    );
  }
}

class _IngredientText extends StatelessWidget {
  const _IngredientText({required this.row});

  final _IngredientDisplayRow row;

  @override
  Widget build(BuildContext context) {
    final FoodMatchThemeColors colors = context.fmColors;
    final TextStyle baseStyle = AppTextStyles.bodyLarge.copyWith(
      height: 1.35,
      color: colors.textSecondary,
    );
    final IngredientDisplayParts parts = splitIngredientDisplay(
      row.displayText,
    );
    return Text.rich(
      TextSpan(
        children: <InlineSpan>[
          if (parts.hasQuantityPrefix && parts.measurement.isNotEmpty)
            TextSpan(
              text: parts.measurement,
              style: baseStyle.copyWith(
                color: colors.textPrimary,
                fontWeight: FontWeight.w800,
              ),
            ),
          if (parts.hasQuantityPrefix && parts.name.isNotEmpty)
            TextSpan(text: ' ${parts.name}', style: baseStyle),
          if (!parts.hasQuantityPrefix)
            TextSpan(text: parts.original, style: baseStyle),
        ],
      ),
      textAlign: TextAlign.start,
    );
  }
}

class _InstructionsContent extends StatelessWidget {
  const _InstructionsContent({required this.steps});

  final List<RecipeStep> steps;

  @override
  Widget build(BuildContext context) {
    final FoodMatchThemeColors colors = context.fmColors;
    if (steps.isEmpty) {
      return const _InlineEmptyState(
        icon: Icons.menu_book_outlined,
        message: 'No instructions available yet.',
      );
    }

    return Column(
      children: steps.asMap().entries.map((MapEntry<int, RecipeStep> entry) {
        final int stepNumber = entry.value.step > 0
            ? entry.value.step
            : entry.key + 1;
        return _DashedSeparatedRow(
          showDivider: entry.key < steps.length - 1,
          child: Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: <Widget>[
              Text(
                '$stepNumber.',
                style: GoogleFonts.nunito(
                  fontSize: 15,
                  fontWeight: FontWeight.w800,
                  color: colors.primary,
                ),
              ),
              const SizedBox(width: 10),
              Expanded(
                child: Text(
                  entry.value.text,
                  style: GoogleFonts.nunito(
                    fontSize: 14.5,
                    height: 1.4,
                    color: colors.textPrimary,
                  ),
                ),
              ),
            ],
          ),
        );
      }).toList(),
    );
  }
}

class _InlineEmptyState extends StatelessWidget {
  const _InlineEmptyState({required this.icon, required this.message});

  final IconData icon;
  final String message;

  @override
  Widget build(BuildContext context) {
    final FoodMatchThemeColors colors = context.fmColors;
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 18),
      child: Row(
        children: <Widget>[
          Icon(icon, color: colors.textMuted),
          const SizedBox(width: 10),
          Expanded(
            child: Text(
              context.tr(message),
              style: GoogleFonts.nunito(
                fontSize: 14,
                fontWeight: FontWeight.w600,
                color: colors.textSecondary,
              ),
            ),
          ),
        ],
      ),
    );
  }
}

class _DashedSeparatedRow extends StatelessWidget {
  const _DashedSeparatedRow({required this.child, required this.showDivider});

  final Widget child;
  final bool showDivider;

  @override
  Widget build(BuildContext context) {
    return SizedBox(
      width: double.infinity,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: <Widget>[
          Padding(
            padding: const EdgeInsets.symmetric(vertical: 11),
            child: Align(alignment: Alignment.centerLeft, child: child),
          ),
          if (showDivider) const _DashedDivider(),
        ],
      ),
    );
  }
}

class _DashedDivider extends StatelessWidget {
  const _DashedDivider();

  @override
  Widget build(BuildContext context) {
    return SizedBox(
      height: 1,
      width: double.infinity,
      child: CustomPaint(
        painter: _DashedDividerPainter(context.fmColors.divider),
      ),
    );
  }
}

class _DashedDividerPainter extends CustomPainter {
  const _DashedDividerPainter(this.color);

  final Color color;

  @override
  void paint(Canvas canvas, Size size) {
    const double dashWidth = 5;
    const double dashGap = 4;
    double startX = 0;
    final Paint paint = Paint()
      ..color = color
      ..strokeWidth = 1;

    while (startX < size.width) {
      canvas.drawLine(
        Offset(startX, 0),
        Offset(math.min(startX + dashWidth, size.width), 0),
        paint,
      );
      startX += dashWidth + dashGap;
    }
  }

  @override
  bool shouldRepaint(covariant _DashedDividerPainter oldDelegate) =>
      oldDelegate.color != color;
}
