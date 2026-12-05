import 'package:flutter/material.dart';

import '../models/food_item.dart';
import '../models/recipe.dart';
import '../services/food_service.dart';
import '../services/recipe_service.dart';
import '../theme/app_colors.dart';
import '../theme/app_spacing.dart';
import '../theme/app_typography.dart';
import 'recipe_detail_screen.dart';

class RecipeScreen extends StatefulWidget {
  final String? userId;
  final String? initialIngredient;
  final Stream<List<FoodItem>>? itemsStream;
  final RecipeService? recipeService;

  const RecipeScreen({
    super.key,
    this.userId,
    this.initialIngredient,
    this.itemsStream,
    this.recipeService,
  });

  @override
  State<RecipeScreen> createState() => _RecipeScreenState();
}

class _RecipeScreenState extends State<RecipeScreen> {
  late RecipeService _recipeService;
  late FoodService _foodService;
  late Stream<List<FoodItem>> _itemsStream;
  final TextEditingController _searchController = TextEditingController();

  List<Recipe> _recipes = [];
  bool _loading = false;
  String? _error;
  String? _selectedIngredient;
  int _requestToken = 0;

  @override
  void initState() {
    super.initState();
    _recipeService = widget.recipeService ?? RecipeService();
    _foodService = FoodService(userId: widget.userId);
    _itemsStream = widget.itemsStream ?? _foodService.streamItems();
    final initial = widget.initialIngredient?.trim() ?? '';
    if (initial.isNotEmpty) {
      _filterByIngredient(initial, syncStateOnly: true);
    } else {
      _loadInitialRecipes(syncStateOnly: true);
    }
  }

  @override
  void didUpdateWidget(covariant RecipeScreen oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.recipeService != widget.recipeService) {
      _recipeService = widget.recipeService ?? RecipeService();
    }
    if (oldWidget.userId != widget.userId ||
        oldWidget.itemsStream != widget.itemsStream) {
      _foodService = FoodService(userId: widget.userId);
      _itemsStream = widget.itemsStream ?? _foodService.streamItems();
    }
    final prevInitial = oldWidget.initialIngredient?.trim() ?? '';
    final nextInitial = widget.initialIngredient?.trim() ?? '';
    if (prevInitial != nextInitial) {
      if (nextInitial.isNotEmpty) {
        _filterByIngredient(nextInitial, syncStateOnly: true);
      } else {
        _searchController.clear();
        _loadInitialRecipes(syncStateOnly: true, clearSelectedIngredient: true);
      }
    }
  }

  @override
  void dispose() {
    _requestToken++;
    _searchController.dispose();
    super.dispose();
  }

  Future<void> _clearFilterAndReload() {
    _searchController.clear();
    return _loadInitialRecipes(clearSelectedIngredient: true);
  }

  Future<void> _retryLastRequest() {
    final selected = _selectedIngredient;
    if (selected != null && selected.isNotEmpty) {
      return _filterByIngredient(selected);
    }
    final query = _searchController.text.trim();
    if (query.isNotEmpty) {
      return _search(query);
    }
    return _loadInitialRecipes();
  }

  Future<void> _loadInitialRecipes({
    bool syncStateOnly = false,
    bool clearSelectedIngredient = false,
  }) async {
    final requestToken = ++_requestToken;
    if (syncStateOnly) {
      if (clearSelectedIngredient) {
        _selectedIngredient = null;
      }
      _loading = true;
      _error = null;
    } else {
      setState(() {
        if (clearSelectedIngredient) {
          _selectedIngredient = null;
        }
        _loading = true;
        _error = null;
      });
    }

    try {
      final results = await _recipeService.getRandomRecipes(count: 6);
      if (!mounted || requestToken != _requestToken) return;
      setState(() {
        _recipes = results;
        _loading = false;
      });
    } catch (e) {
      if (!mounted || requestToken != _requestToken) return;
      setState(() {
        _error = 'Could not load recipes. Check internet connection.';
        _loading = false;
      });
    }
  }

  Future<void> _search(String query) async {
    final text = query.trim();
    if (text.isEmpty) return;

    final requestToken = ++_requestToken;
    setState(() {
      _loading = true;
      _error = null;
      _selectedIngredient = null;
    });

    try {
      final results = await _recipeService.searchRecipes(text);
      if (!mounted || requestToken != _requestToken) return;
      setState(() {
        _recipes = results;
        _loading = false;
      });
    } catch (e) {
      if (!mounted || requestToken != _requestToken) return;
      setState(() {
        _error = 'Search failed: $e';
        _loading = false;
      });
    }
  }

  Future<void> _filterByIngredient(
    String ingredient, {
    bool syncStateOnly = false,
  }) async {
    final cleaned = ingredient.trim();
    if (cleaned.isEmpty) {
      return _clearFilterAndReload();
    }

    final requestToken = ++_requestToken;
    if (syncStateOnly) {
      _loading = true;
      _error = null;
      _selectedIngredient = cleaned;
      _searchController.text = cleaned;
    } else {
      setState(() {
        _loading = true;
        _error = null;
        _selectedIngredient = cleaned;
        _searchController.text = cleaned;
      });
    }

    try {
      final results = await _recipeService.getRecipesByIngredient(cleaned);
      if (!mounted || requestToken != _requestToken) return;
      setState(() {
        _recipes = results;
        _loading = false;
      });
    } catch (e) {
      if (!mounted || requestToken != _requestToken) return;
      setState(() {
        _error = 'Could not find recipes for "$cleaned".';
        _loading = false;
      });
    }
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      backgroundColor: AppColors.background,
      appBar: AppBar(
        backgroundColor: AppColors.surface,
        elevation: 0,
        centerTitle: false,
        title: Text(
          'Discover Recipes',
          style: AppTypography.headlineSmall.copyWith(
            fontWeight: FontWeight.bold,
            color: AppColors.textPrimary,
          ),
        ),
        bottom: PreferredSize(
          preferredSize: const Size.fromHeight(1),
          child: Container(color: AppColors.cardBorder, height: 1),
        ),
      ),
      body: Column(
        children: [
          // Search Bar
          Padding(
            padding: const EdgeInsets.fromLTRB(16, 12, 16, 8),
            child: TextField(
              controller: _searchController,
              style: AppTypography.bodyMedium.copyWith(
                color: AppColors.textPrimary,
              ),
              decoration: InputDecoration(
                hintText: 'Search meals or ingredients...',
                hintStyle: AppTypography.bodyMedium.copyWith(
                  color: AppColors.textTertiary,
                ),
                prefixIcon: const Icon(Icons.search, color: AppColors.primary),
                suffixIcon: _searchController.text.isNotEmpty
                    ? IconButton(
                        icon: const Icon(
                          Icons.clear,
                          color: AppColors.textSecondary,
                        ),
                        onPressed: _clearFilterAndReload,
                        tooltip: 'Clear search',
                      )
                    : null,
                filled: true,
                fillColor: AppColors.surface,
                contentPadding: const EdgeInsets.symmetric(
                  horizontal: 16,
                  vertical: 12,
                ),
                border: OutlineInputBorder(
                  borderRadius: BorderRadius.circular(AppRadius.md),
                  borderSide: const BorderSide(color: AppColors.cardBorder),
                ),
                enabledBorder: OutlineInputBorder(
                  borderRadius: BorderRadius.circular(AppRadius.md),
                  borderSide: const BorderSide(color: AppColors.cardBorder),
                ),
                focusedBorder: OutlineInputBorder(
                  borderRadius: BorderRadius.circular(AppRadius.md),
                  borderSide: const BorderSide(
                    color: AppColors.primary,
                    width: 1.5,
                  ),
                ),
              ),
              onChanged: (_) => setState(() {}),
              onSubmitted: _search,
            ),
          ),

          // Pantry Quick Chips (Uses ingredients from Firestore)
          StreamBuilder<List<FoodItem>>(
            stream: _itemsStream,
            builder: (context, snapshot) {
              if (!snapshot.hasData || snapshot.data!.isEmpty) {
                return const SizedBox.shrink();
              }
              final seenIngredients = <String>{};
              final ingredientNames = <String>[];
              for (final item in snapshot.data!) {
                if (item.alertLevel == ExpiryAlertLevel.expired) continue;
                final cleaned = FoodItem.cleanDisplayName(item.name);
                final normalized = FoodItem.normalizeName(cleaned);
                if (normalized.isEmpty || !seenIngredients.add(normalized)) {
                  continue;
                }
                ingredientNames.add(cleaned);
              }
              if (ingredientNames.isEmpty) return const SizedBox.shrink();

              return Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Padding(
                    padding: const EdgeInsets.fromLTRB(16, 4, 16, 6),
                    child: Row(
                      children: [
                        const Icon(
                          Icons.kitchen_outlined,
                          size: 16,
                          color: AppColors.primary,
                        ),
                        const SizedBox(width: 6),
                        Text(
                          'From your pantry',
                          style: AppTypography.labelMedium.copyWith(
                            fontWeight: FontWeight.bold,
                            color: AppColors.textSecondary,
                          ),
                        ),
                      ],
                    ),
                  ),
                  SizedBox(
                    height: 42,
                    child: ListView.builder(
                      scrollDirection: Axis.horizontal,
                      padding: const EdgeInsets.symmetric(horizontal: 12),
                      itemCount: ingredientNames.length,
                      itemBuilder: (context, index) {
                        final ingredient = ingredientNames[index];
                        final isSelected =
                            _selectedIngredient != null &&
                            FoodItem.normalizeName(_selectedIngredient!) ==
                                FoodItem.normalizeName(ingredient);
                        return Padding(
                          padding: const EdgeInsets.symmetric(horizontal: 4),
                          child: FilterChip(
                            avatar: Icon(
                              Icons.restaurant_menu,
                              size: 16,
                              color: isSelected
                                  ? AppColors.primary
                                  : AppColors.textSecondary,
                            ),
                            label: Text(ingredient),
                            labelStyle: AppTypography.labelMedium.copyWith(
                              fontWeight: isSelected
                                  ? FontWeight.bold
                                  : FontWeight.w500,
                              color: isSelected
                                  ? AppColors.primary
                                  : AppColors.textPrimary,
                            ),
                            selected: isSelected,
                            selectedColor: AppColors.primaryContainer,
                            backgroundColor: AppColors.surface,
                            side: BorderSide(
                              color: isSelected
                                  ? AppColors.primary
                                  : AppColors.cardBorder,
                            ),
                            shape: RoundedRectangleBorder(
                              borderRadius: BorderRadius.circular(
                                AppRadius.pill,
                              ),
                            ),
                            showCheckmark: false,
                            materialTapTargetSize:
                                MaterialTapTargetSize.shrinkWrap,
                            onSelected: (selected) {
                              if (!selected || isSelected) {
                                _clearFilterAndReload();
                              } else {
                                _filterByIngredient(ingredient);
                              }
                            },
                          ),
                        );
                      },
                    ),
                  ),
                ],
              );
            },
          ),
          const SizedBox(height: 8),

          // Recipe Results Grid / List
          Expanded(
            child: _loading
                ? const Center(
                    child: CircularProgressIndicator(color: AppColors.primary),
                  )
                : _error != null
                ? Center(
                    child: Padding(
                      padding: const EdgeInsets.all(AppSpacing.xl),
                      child: Container(
                        padding: const EdgeInsets.all(AppSpacing.lg),
                        decoration: BoxDecoration(
                          color: AppColors.surface,
                          borderRadius: BorderRadius.circular(AppRadius.lg),
                          border: Border.all(color: AppColors.cardBorder),
                        ),
                        child: Column(
                          mainAxisSize: MainAxisSize.min,
                          children: [
                            Container(
                              padding: const EdgeInsets.all(12),
                              decoration: const BoxDecoration(
                                color: AppColors.expiredContainer,
                                shape: BoxShape.circle,
                              ),
                              child: const Icon(
                                Icons.cloud_off_rounded,
                                size: 36,
                                color: AppColors.expired,
                              ),
                            ),
                            const SizedBox(height: 12),
                            Text(
                              _error!,
                              textAlign: TextAlign.center,
                              style: AppTypography.bodyMedium.copyWith(
                                color: AppColors.textPrimary,
                              ),
                            ),
                            const SizedBox(height: 16),
                            FilledButton.tonal(
                              style: FilledButton.styleFrom(
                                backgroundColor: AppColors.primaryContainer,
                                foregroundColor: AppColors.primary,
                                shape: RoundedRectangleBorder(
                                  borderRadius: BorderRadius.circular(
                                    AppRadius.md,
                                  ),
                                ),
                              ),
                              onPressed: _retryLastRequest,
                              child: const Text('Try Again'),
                            ),
                          ],
                        ),
                      ),
                    ),
                  )
                : _recipes.isEmpty
                ? Center(
                    child: Padding(
                      padding: const EdgeInsets.all(AppSpacing.xl),
                      child: Container(
                        padding: const EdgeInsets.all(AppSpacing.xl),
                        decoration: BoxDecoration(
                          color: AppColors.surface,
                          borderRadius: BorderRadius.circular(AppRadius.lg),
                          border: Border.all(color: AppColors.cardBorder),
                        ),
                        child: Column(
                          mainAxisSize: MainAxisSize.min,
                          children: [
                            Container(
                              width: 64,
                              height: 64,
                              decoration: BoxDecoration(
                                color: AppColors.primaryContainer.withValues(
                                  alpha: 0.5,
                                ),
                                shape: BoxShape.circle,
                              ),
                              child: const Icon(
                                Icons.restaurant_menu_outlined,
                                size: 32,
                                color: AppColors.primary,
                              ),
                            ),
                            const SizedBox(height: 12),
                            Text(
                              'No recipes found.\nTry searching another ingredient!',
                              style: AppTypography.titleMedium.copyWith(
                                fontWeight: FontWeight.bold,
                                color: AppColors.textPrimary,
                              ),
                              textAlign: TextAlign.center,
                            ),
                          ],
                        ),
                      ),
                    ),
                  )
                : GridView.builder(
                    padding: const EdgeInsets.fromLTRB(16, 4, 16, 24),
                    gridDelegate:
                        const SliverGridDelegateWithFixedCrossAxisCount(
                          crossAxisCount: 2,
                          crossAxisSpacing: 12,
                          mainAxisSpacing: 12,
                          childAspectRatio: 0.76,
                        ),
                    itemCount: _recipes.length,
                    itemBuilder: (context, index) {
                      final recipe = _recipes[index];
                      return Container(
                        decoration: BoxDecoration(
                          color: AppColors.surface,
                          borderRadius: BorderRadius.circular(AppRadius.lg),
                          border: Border.all(color: AppColors.cardBorder),
                        ),
                        clipBehavior: Clip.antiAlias,
                        child: Material(
                          color: Colors.transparent,
                          child: InkWell(
                            onTap: () => Navigator.push(
                              context,
                              MaterialPageRoute(
                                builder: (_) =>
                                    RecipeDetailScreen(recipe: recipe),
                              ),
                            ),
                            borderRadius: BorderRadius.circular(AppRadius.lg),
                            child: Column(
                              crossAxisAlignment: CrossAxisAlignment.start,
                              children: [
                                Expanded(
                                  child: recipe.thumbnail.isNotEmpty
                                      ? Image.network(
                                          recipe.thumbnail,
                                          width: double.infinity,
                                          fit: BoxFit.cover,
                                          errorBuilder: (_, _, _) => Container(
                                            color: AppColors.surfaceVariant,
                                            child: const Center(
                                              child: Icon(
                                                Icons.restaurant_rounded,
                                                size: 36,
                                                color: AppColors.textTertiary,
                                              ),
                                            ),
                                          ),
                                        )
                                      : Container(
                                          color: AppColors.surfaceVariant,
                                          child: const Center(
                                            child: Icon(
                                              Icons.restaurant_rounded,
                                              size: 36,
                                              color: AppColors.textTertiary,
                                            ),
                                          ),
                                        ),
                                ),
                                Padding(
                                  padding: const EdgeInsets.all(10),
                                  child: Column(
                                    crossAxisAlignment:
                                        CrossAxisAlignment.start,
                                    children: [
                                      Text(
                                        recipe.title,
                                        style: AppTypography.titleSmall
                                            .copyWith(
                                              fontWeight: FontWeight.bold,
                                              color: AppColors.textPrimary,
                                            ),
                                        maxLines: 2,
                                        overflow: TextOverflow.ellipsis,
                                      ),
                                      if (recipe.category.isNotEmpty) ...[
                                        const SizedBox(height: 6),
                                        Container(
                                          padding: const EdgeInsets.symmetric(
                                            horizontal: 7,
                                            vertical: 2,
                                          ),
                                          decoration: BoxDecoration(
                                            color: AppColors.surfaceVariant,
                                            borderRadius: BorderRadius.circular(
                                              AppRadius.xs,
                                            ),
                                          ),
                                          child: Text(
                                            recipe.category,
                                            style: AppTypography.labelSmall
                                                .copyWith(
                                                  color:
                                                      AppColors.textSecondary,
                                                  fontWeight: FontWeight.w500,
                                                ),
                                            maxLines: 1,
                                            overflow: TextOverflow.ellipsis,
                                          ),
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
                    },
                  ),
          ),
        ],
      ),
    );
  }
}
