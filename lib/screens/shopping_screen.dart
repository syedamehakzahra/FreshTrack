import 'package:firebase_auth/firebase_auth.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../models/food_item.dart';
import '../models/shopping_item.dart';
import '../models/waste_log.dart';
import '../services/food_service.dart';
import '../services/shopping_service.dart';
import '../services/stats_service.dart';
import '../theme/app_colors.dart';
import '../theme/app_spacing.dart';
import '../theme/app_typography.dart';
import 'add_edit_screen.dart';

class ShoppingItemDraft {
  final String name;
  final String category;
  final String storageLocation;
  final int quantity;

  const ShoppingItemDraft({
    required this.name,
    required this.category,
    required this.storageLocation,
    required this.quantity,
  });
}

class ShoppingScreen extends StatefulWidget {
  final String? userId;
  final Stream<List<ShoppingItem>>? shoppingStream;
  final Stream<List<FoodItem>>? pantryStream;
  final Stream<List<WasteLog>>? logsStream;
  final ShoppingService? shoppingService;
  final VoidCallback? onLogout;

  const ShoppingScreen({
    super.key,
    this.userId,
    this.shoppingStream,
    this.pantryStream,
    this.logsStream,
    this.shoppingService,
    this.onLogout,
  });

  @override
  State<ShoppingScreen> createState() => _ShoppingScreenState();
}

class _ShoppingScreenState extends State<ShoppingScreen> {
  final GlobalKey<ScaffoldMessengerState> _messengerKey =
      GlobalKey<ScaffoldMessengerState>();
  late ShoppingService _shoppingService;
  late FoodService _foodService;
  late StatsService _statsService;

  late Stream<List<ShoppingItem>> _shoppingStream;
  late Stream<List<FoodItem>> _pantryStream;
  late Stream<List<WasteLog>> _logsStream;

  ScaffoldMessengerState _messenger() =>
      _messengerKey.currentState ?? ScaffoldMessenger.of(context);

  @override
  void initState() {
    super.initState();
    _initServicesAndStreams();
  }

  void _initServicesAndStreams() {
    _shoppingService =
        widget.shoppingService ?? ShoppingService(userId: widget.userId);
    _foodService = FoodService(userId: widget.userId);
    _statsService = StatsService(userId: widget.userId);

    _shoppingStream = widget.shoppingStream ?? _shoppingService.streamItems();
    _pantryStream = widget.pantryStream ?? _foodService.streamItems();
    _logsStream = widget.logsStream ?? _statsService.streamLogs();
  }

  @override
  void didUpdateWidget(covariant ShoppingScreen oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.userId != widget.userId) {
      _messengerKey.currentState?.clearSnackBars();
    }
    if (oldWidget.userId != widget.userId ||
        oldWidget.shoppingStream != widget.shoppingStream ||
        oldWidget.pantryStream != widget.pantryStream ||
        oldWidget.logsStream != widget.logsStream ||
        oldWidget.shoppingService != widget.shoppingService) {
      _initServicesAndStreams();
    }
  }

  IconData _storageIcon(String location) {
    switch (location) {
      case 'Fridge':
        return Icons.kitchen_outlined;
      case 'Freezer':
        return Icons.ac_unit;
      default:
        return Icons.inventory_2_outlined;
    }
  }

  Color _locationColor(String location) {
    return AppColors.forStorageLocation(location);
  }

  Future<void> _confirmLogout() async {
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(AppRadius.lg),
        ),
        backgroundColor: AppColors.surface,
        title: Text(
          'Logout?',
          style: AppTypography.titleLarge.copyWith(
            fontWeight: FontWeight.bold,
            color: AppColors.textPrimary,
          ),
        ),
        content: Text(
          'Are you sure you want to sign out of FreshTrack?',
          style: AppTypography.bodyMedium.copyWith(
            color: AppColors.textSecondary,
          ),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(ctx, false),
            child: Text(
              'Cancel',
              style: AppTypography.labelLarge.copyWith(
                color: AppColors.textSecondary,
              ),
            ),
          ),
          FilledButton(
            style: FilledButton.styleFrom(
              backgroundColor: AppColors.expired,
              foregroundColor: AppColors.onPrimary,
              shape: RoundedRectangleBorder(
                borderRadius: BorderRadius.circular(AppRadius.md),
              ),
            ),
            onPressed: () => Navigator.pop(ctx, true),
            child: const Text('Logout'),
          ),
        ],
      ),
    );
    if (confirmed != true || !mounted) return;
    _messengerKey.currentState?.clearSnackBars();
    if (widget.onLogout != null) {
      widget.onLogout!();
    } else {
      await FirebaseAuth.instance.signOut();
    }
  }

  Future<void> _changeQuantity(ShoppingItem item, int nextQuantity) async {
    if (nextQuantity < 1) return;
    final messenger = _messenger();
    final targetUid = widget.userId;
    try {
      await _shoppingService.updateQuantity(item, nextQuantity);
    } catch (e) {
      if (!mounted || widget.userId != targetUid) return;
      messenger.clearSnackBars();
      messenger.showSnackBar(
        SnackBar(
          behavior: SnackBarBehavior.floating,
          shape: RoundedRectangleBorder(
            borderRadius: BorderRadius.circular(AppRadius.md),
          ),
          content: Text('Could not update "${item.name}" quantity: $e'),
          backgroundColor: AppColors.expired,
        ),
      );
    }
  }

  Future<void> _openAddDialog(List<ShoppingItem> currentItems) async {
    final draft = await showDialog<ShoppingItemDraft>(
      context: context,
      builder: (_) => ShoppingItemFormDialog(currentItems: currentItems),
    );
    if (draft == null || !mounted) return;

    final messenger = _messenger();
    try {
      final result = await _shoppingService.addOrMergeItem(
        name: draft.name,
        category: draft.category,
        storageLocation: draft.storageLocation,
        quantity: draft.quantity,
        source: ShoppingItem.sourceManual,
      );
      messenger.showSnackBar(
        SnackBar(
          behavior: SnackBarBehavior.floating,
          shape: RoundedRectangleBorder(
            borderRadius: BorderRadius.circular(AppRadius.md),
          ),
          backgroundColor: AppColors.surfaceVariant,
          content: Text(
            result.merged
                ? 'Updated "${result.item.name}" on Shopping List (Qty ${result.item.quantity})'
                : 'Added "${result.item.name}" to Shopping List',
            style: const TextStyle(color: AppColors.textPrimary),
          ),
        ),
      );
    } catch (e) {
      messenger.showSnackBar(
        SnackBar(
          behavior: SnackBarBehavior.floating,
          shape: RoundedRectangleBorder(
            borderRadius: BorderRadius.circular(AppRadius.md),
          ),
          content: Text('Could not add item: $e'),
          backgroundColor: AppColors.expired,
        ),
      );
    }
  }

  Future<void> _openEditDialog(
    ShoppingItem item,
    List<ShoppingItem> currentItems,
  ) async {
    final draft = await showDialog<ShoppingItemDraft>(
      context: context,
      builder: (_) =>
          ShoppingItemFormDialog(existing: item, currentItems: currentItems),
    );
    if (draft == null || !mounted) return;

    final messenger = _messenger();
    try {
      final result = await _shoppingService.updateItem(
        original: item,
        name: draft.name,
        category: draft.category,
        storageLocation: draft.storageLocation,
        quantity: draft.quantity,
      );
      messenger.showSnackBar(
        SnackBar(
          behavior: SnackBarBehavior.floating,
          shape: RoundedRectangleBorder(
            borderRadius: BorderRadius.circular(AppRadius.md),
          ),
          backgroundColor: AppColors.surfaceVariant,
          content: Text(
            result.merged
                ? 'Merged into "${result.item.name}" (Qty ${result.item.quantity})'
                : 'Updated "${result.item.name}"',
            style: const TextStyle(color: AppColors.textPrimary),
          ),
        ),
      );
    } catch (e) {
      messenger.showSnackBar(
        SnackBar(
          behavior: SnackBarBehavior.floating,
          shape: RoundedRectangleBorder(
            borderRadius: BorderRadius.circular(AppRadius.md),
          ),
          content: Text('Could not update item: $e'),
          backgroundColor: AppColors.expired,
        ),
      );
    }
  }

  Future<void> _quickAddSuggestion(BuyAgainSuggestion suggestion) async {
    final messenger = _messenger();
    try {
      final result = await _shoppingService.addOrMergeItem(
        name: suggestion.name,
        category: suggestion.category,
        storageLocation: suggestion.storageLocation,
        quantity: 1,
        source: ShoppingItem.sourceBuyAgain,
      );
      messenger.hideCurrentSnackBar();
      messenger.showSnackBar(
        SnackBar(
          behavior: SnackBarBehavior.floating,
          shape: RoundedRectangleBorder(
            borderRadius: BorderRadius.circular(AppRadius.md),
          ),
          backgroundColor: AppColors.surfaceVariant,
          content: Text(
            result.merged
                ? 'Updated "${result.item.name}" on Shopping List (Qty ${result.item.quantity})'
                : 'Added "${result.item.name}" to Shopping List',
            style: const TextStyle(color: AppColors.textPrimary),
          ),
        ),
      );
    } catch (e) {
      messenger.showSnackBar(
        SnackBar(
          behavior: SnackBarBehavior.floating,
          shape: RoundedRectangleBorder(
            borderRadius: BorderRadius.circular(AppRadius.md),
          ),
          content: Text('Could not queue item: $e'),
          backgroundColor: AppColors.expired,
        ),
      );
    }
  }

  Future<void> _restockSingleItem(
    ShoppingItem item,
    Set<String> pantryNormalizedNames,
  ) async {
    final messenger = _messenger();
    final result = await Navigator.push<RestockResult?>(
      context,
      MaterialPageRoute(
        builder: (_) => AddEditScreen(
          userId: widget.userId,
          fromShoppingItem: item,
          alreadyInPantryHint: pantryNormalizedNames.contains(
            item.normalizedName,
          ),
        ),
      ),
    );
    if (result == null || !mounted) return;

    if (result.restockedCount > 0) {
      final mergedNote = result.mergedPantryCount > 0
          ? ' (merged with matching Pantry item)'
          : '';
      messenger.showSnackBar(
        SnackBar(
          behavior: SnackBarBehavior.floating,
          shape: RoundedRectangleBorder(
            borderRadius: BorderRadius.circular(AppRadius.md),
          ),
          content: Text('Moved "${item.name}" to Pantry$mergedNote'),
          backgroundColor: AppColors.normal,
        ),
      );
    }
  }

  Future<void> _openBulkRestockDialog(
    List<ShoppingItem> checkedItems,
    Set<String> pantryNormalizedNames,
  ) async {
    if (checkedItems.isEmpty) return;
    final messenger = _messenger();
    final result = await showDialog<RestockResult>(
      context: context,
      barrierDismissible: false,
      builder: (_) => BulkRestockDialog(
        items: checkedItems,
        pantryNormalizedNames: pantryNormalizedNames,
        onSubmit: (entries) => _shoppingService.restockItems(entries),
      ),
    );
    if (result == null || !mounted) return;

    if (result.restockedCount > 0) {
      final details = <String>[
        if (result.createdPantryCount > 0) '${result.createdPantryCount} added',
        if (result.mergedPantryCount > 0) '${result.mergedPantryCount} merged',
      ].join(', ');
      messenger.showSnackBar(
        SnackBar(
          behavior: SnackBarBehavior.floating,
          shape: RoundedRectangleBorder(
            borderRadius: BorderRadius.circular(AppRadius.md),
          ),
          content: Text(
            'Moved ${result.restockedCount} item(s) to Pantry'
            '${details.isNotEmpty ? ' ($details)' : ''}',
          ),
          backgroundColor: AppColors.normal,
        ),
      );
    }
  }

  Future<void> _confirmClearChecked(List<ShoppingItem> shoppingItems) async {
    final checkedCount = shoppingItems.where((i) => i.isChecked).length;
    if (checkedCount == 0) return;

    final confirmed = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(AppRadius.lg),
        ),
        backgroundColor: AppColors.surface,
        title: Text(
          'Clear checked items?',
          style: AppTypography.titleLarge.copyWith(
            fontWeight: FontWeight.bold,
            color: AppColors.textPrimary,
          ),
        ),
        content: Text(
          'Remove $checkedCount checked item(s) from your shopping list without adding them to Pantry?',
          style: AppTypography.bodyMedium.copyWith(
            color: AppColors.textSecondary,
          ),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(ctx, false),
            child: Text(
              'Cancel',
              style: AppTypography.labelLarge.copyWith(
                color: AppColors.textSecondary,
              ),
            ),
          ),
          FilledButton(
            style: FilledButton.styleFrom(
              backgroundColor: AppColors.expired,
              foregroundColor: AppColors.onPrimary,
              shape: RoundedRectangleBorder(
                borderRadius: BorderRadius.circular(AppRadius.md),
              ),
            ),
            onPressed: () => Navigator.pop(ctx, true),
            child: const Text('Clear'),
          ),
        ],
      ),
    );
    if (confirmed != true || !mounted) return;

    final messenger = _messenger();
    try {
      await _shoppingService.clearChecked(shoppingItems);
      messenger.showSnackBar(
        SnackBar(
          behavior: SnackBarBehavior.floating,
          shape: RoundedRectangleBorder(
            borderRadius: BorderRadius.circular(AppRadius.md),
          ),
          content: Text('Cleared $checkedCount checked item(s)'),
          backgroundColor: AppColors.surfaceVariant,
        ),
      );
    } catch (e) {
      messenger.showSnackBar(
        SnackBar(
          behavior: SnackBarBehavior.floating,
          shape: RoundedRectangleBorder(
            borderRadius: BorderRadius.circular(AppRadius.md),
          ),
          content: Text('Could not clear checked items: $e'),
          backgroundColor: AppColors.expired,
        ),
      );
    }
  }

  @override
  Widget build(BuildContext context) {
    return StreamBuilder<List<ShoppingItem>>(
      stream: _shoppingStream,
      builder: (context, shoppingSnap) {
        final shoppingItems = shoppingSnap.data ?? const <ShoppingItem>[];
        final checkedItems = shoppingItems
            .where((item) => item.isChecked)
            .toList();

        return ScaffoldMessenger(
          key: _messengerKey,
          child: Scaffold(
            backgroundColor: AppColors.background,
            appBar: AppBar(
              backgroundColor: AppColors.surface,
              elevation: 0,
              centerTitle: false,
              title: Text(
                'Shopping List',
                style: AppTypography.headlineSmall.copyWith(
                  fontWeight: FontWeight.bold,
                  color: AppColors.textPrimary,
                ),
              ),
              bottom: PreferredSize(
                preferredSize: const Size.fromHeight(1),
                child: Container(color: AppColors.cardBorder, height: 1),
              ),
              actions: [
                if (checkedItems.isNotEmpty)
                  IconButton(
                    tooltip: 'Clear checked items',
                    icon: const Icon(
                      Icons.delete_sweep_outlined,
                      color: AppColors.textSecondary,
                    ),
                    onPressed: () => _confirmClearChecked(shoppingItems),
                  ),
                IconButton(
                  tooltip: 'Logout',
                  icon: const Icon(
                    Icons.logout,
                    color: AppColors.textSecondary,
                  ),
                  onPressed: _confirmLogout,
                ),
                const SizedBox(width: AppSpacing.xs),
              ],
            ),
            floatingActionButton: FloatingActionButton.extended(
              onPressed: () => _openAddDialog(shoppingItems),
              backgroundColor: AppColors.primary,
              foregroundColor: AppColors.onPrimary,
              elevation: 3,
              shape: RoundedRectangleBorder(
                borderRadius: BorderRadius.circular(AppRadius.pill),
              ),
              icon: const Icon(Icons.add_rounded),
              label: Text(
                'Add item',
                style: AppTypography.labelLarge.copyWith(
                  fontWeight: FontWeight.w600,
                  color: AppColors.onPrimary,
                ),
              ),
            ),
            body: _buildBody(
              context,
              shoppingSnap,
              shoppingItems,
              checkedItems,
            ),
          ),
        );
      },
    );
  }

  Widget _buildBody(
    BuildContext context,
    AsyncSnapshot<List<ShoppingItem>> shoppingSnap,
    List<ShoppingItem> shoppingItems,
    List<ShoppingItem> checkedItems,
  ) {
    if (shoppingSnap.hasError) {
      return Center(
        child: Padding(
          padding: const EdgeInsets.all(AppSpacing.xl),
          child: Container(
            padding: const EdgeInsets.all(AppSpacing.lg),
            decoration: BoxDecoration(
              color: AppColors.expiredContainer,
              borderRadius: BorderRadius.circular(AppRadius.lg),
              border: Border.all(
                color: AppColors.expired.withValues(alpha: 0.3),
              ),
            ),
            child: Row(
              mainAxisSize: MainAxisSize.min,
              children: [
                const Icon(Icons.error_outline, color: AppColors.expired),
                const SizedBox(width: AppSpacing.sm),
                Flexible(
                  child: Text(
                    'Error: ${shoppingSnap.error}',
                    style: AppTypography.bodyMedium.copyWith(
                      color: AppColors.expired,
                    ),
                  ),
                ),
              ],
            ),
          ),
        ),
      );
    }
    if (!shoppingSnap.hasData) {
      return const Center(
        child: CircularProgressIndicator(color: AppColors.primary),
      );
    }

    return StreamBuilder<List<FoodItem>>(
      stream: _pantryStream,
      builder: (context, pantrySnap) {
        final pantryItems = pantrySnap.data ?? const <FoodItem>[];
        final pantryNormalizedNames = <String>{
          for (final p in pantryItems)
            if (ShoppingItem.normalizeName(p.name).isNotEmpty)
              ShoppingItem.normalizeName(p.name),
        };

        return StreamBuilder<List<WasteLog>>(
          stream: _logsStream,
          builder: (context, logsSnap) {
            final logs = logsSnap.data ?? const <WasteLog>[];
            final suggestions = ShoppingService.buildBuyAgainSuggestions(
              logs: logs,
              pantryItems: pantryItems,
              shoppingItems: shoppingItems,
            );

            return Column(
              children: [
                if (suggestions.isNotEmpty)
                  _BuyAgainSection(
                    suggestions: suggestions,
                    onTapSuggestion: _quickAddSuggestion,
                  ),
                if (checkedItems.isNotEmpty)
                  Container(
                    margin: const EdgeInsets.fromLTRB(16, 8, 16, 4),
                    padding: const EdgeInsets.symmetric(
                      horizontal: AppSpacing.md,
                      vertical: AppSpacing.sm,
                    ),
                    decoration: BoxDecoration(
                      color: AppColors.primaryContainer.withValues(alpha: 0.65),
                      borderRadius: BorderRadius.circular(AppRadius.md),
                      border: Border.all(
                        color: AppColors.primary.withValues(alpha: 0.25),
                      ),
                    ),
                    child: Row(
                      children: [
                        Container(
                          padding: const EdgeInsets.all(6),
                          decoration: BoxDecoration(
                            color: AppColors.primary.withValues(alpha: 0.15),
                            shape: BoxShape.circle,
                          ),
                          child: const Icon(
                            Icons.checklist_rtl_rounded,
                            color: AppColors.primary,
                            size: 18,
                          ),
                        ),
                        const SizedBox(width: AppSpacing.sm),
                        Expanded(
                          child: Text(
                            '${checkedItems.length} checked',
                            style: AppTypography.titleSmall.copyWith(
                              fontWeight: FontWeight.w700,
                              color: AppColors.primary,
                            ),
                          ),
                        ),
                        FilledButton.icon(
                          onPressed: () => _openBulkRestockDialog(
                            checkedItems,
                            pantryNormalizedNames,
                          ),
                          style: FilledButton.styleFrom(
                            backgroundColor: AppColors.primary,
                            foregroundColor: AppColors.onPrimary,
                            shape: RoundedRectangleBorder(
                              borderRadius: BorderRadius.circular(AppRadius.sm),
                            ),
                            padding: const EdgeInsets.symmetric(
                              horizontal: AppSpacing.md,
                              vertical: 8,
                            ),
                          ),
                          icon: const Icon(Icons.kitchen_outlined, size: 18),
                          label: const Text('Move to Pantry'),
                        ),
                      ],
                    ),
                  ),
                Expanded(
                  child: shoppingItems.isEmpty
                      ? Center(
                          child: Padding(
                            padding: const EdgeInsets.all(AppSpacing.xl),
                            child: Container(
                              padding: const EdgeInsets.symmetric(
                                horizontal: AppSpacing.lg,
                                vertical: AppSpacing.xl,
                              ),
                              decoration: BoxDecoration(
                                color: AppColors.surface,
                                borderRadius: BorderRadius.circular(
                                  AppRadius.xl,
                                ),
                                border: Border.all(color: AppColors.cardBorder),
                              ),
                              child: Column(
                                mainAxisSize: MainAxisSize.min,
                                children: [
                                  Container(
                                    width: 72,
                                    height: 72,
                                    decoration: BoxDecoration(
                                      color: AppColors.primaryContainer
                                          .withValues(alpha: 0.4),
                                      shape: BoxShape.circle,
                                    ),
                                    child: const Icon(
                                      Icons.shopping_cart_outlined,
                                      size: 36,
                                      color: AppColors.primary,
                                    ),
                                  ),
                                  const SizedBox(height: AppSpacing.md),
                                  Text(
                                    'Your shopping list is empty',
                                    style: AppTypography.titleMedium.copyWith(
                                      fontWeight: FontWeight.bold,
                                      color: AppColors.textPrimary,
                                    ),
                                    textAlign: TextAlign.center,
                                  ),
                                  const SizedBox(height: AppSpacing.xs),
                                  Text(
                                    suggestions.isNotEmpty
                                        ? 'Tap a Buy Again chip above, or tap "Add item" to add groceries.'
                                        : 'Tap "Add item" or add items from your Pantry to build your next shopping trip.',
                                    textAlign: TextAlign.center,
                                    style: AppTypography.bodyMedium.copyWith(
                                      color: AppColors.textSecondary,
                                    ),
                                  ),
                                ],
                              ),
                            ),
                          ),
                        )
                      : ListView.builder(
                          padding: const EdgeInsets.fromLTRB(16, 4, 16, 96),
                          itemCount: shoppingItems.length,
                          itemBuilder: (context, index) {
                            final item = shoppingItems[index];
                            final inPantry = pantryNormalizedNames.contains(
                              item.normalizedName,
                            );

                            return Padding(
                              padding: const EdgeInsets.only(
                                bottom: AppSpacing.sm,
                              ),
                              child: Dismissible(
                                key: ValueKey(item.id),
                                direction: DismissDirection.endToStart,
                                background: Container(
                                  decoration: BoxDecoration(
                                    color: AppColors.expired,
                                    borderRadius: BorderRadius.circular(
                                      AppRadius.lg,
                                    ),
                                  ),
                                  alignment: Alignment.centerRight,
                                  padding: const EdgeInsets.only(
                                    right: AppSpacing.lg,
                                  ),
                                  child: const Row(
                                    mainAxisSize: MainAxisSize.min,
                                    children: [
                                      Text(
                                        'REMOVE',
                                        style: TextStyle(
                                          color: Colors.white,
                                          fontWeight: FontWeight.bold,
                                          letterSpacing: 0.8,
                                        ),
                                      ),
                                      SizedBox(width: AppSpacing.xs),
                                      Icon(
                                        Icons.delete_outline,
                                        color: Colors.white,
                                      ),
                                    ],
                                  ),
                                ),
                                onDismissed: (_) async {
                                  final messenger = _messenger();
                                  final targetUid = widget.userId;
                                  final shoppingService = _shoppingService;
                                  try {
                                    await shoppingService.deleteItem(item.id);
                                    if (!mounted ||
                                        widget.userId != targetUid) {
                                      return;
                                    }
                                    messenger.clearSnackBars();
                                    messenger.showSnackBar(
                                      SnackBar(
                                        behavior: SnackBarBehavior.floating,
                                        shape: RoundedRectangleBorder(
                                          borderRadius: BorderRadius.circular(
                                            AppRadius.md,
                                          ),
                                        ),
                                        content: Text(
                                          'Removed "${item.name}" from Shopping List',
                                        ),
                                        action: SnackBarAction(
                                          label: 'Undo',
                                          textColor: AppColors.primaryContainer,
                                          onPressed: () async {
                                            if (!mounted ||
                                                widget.userId != targetUid) {
                                              return;
                                            }
                                            try {
                                              await shoppingService
                                                  .addOrMergeItem(
                                                    name: item.name,
                                                    category: item.category,
                                                    storageLocation:
                                                        item.storageLocation,
                                                    quantity: item.quantity,
                                                    source: item.source,
                                                  );
                                            } catch (e) {
                                              if (!mounted ||
                                                  widget.userId != targetUid) {
                                                return;
                                              }
                                              messenger.showSnackBar(
                                                SnackBar(
                                                  behavior:
                                                      SnackBarBehavior.floating,
                                                  shape: RoundedRectangleBorder(
                                                    borderRadius:
                                                        BorderRadius.circular(
                                                          AppRadius.md,
                                                        ),
                                                  ),
                                                  content: Text(
                                                    'Could not restore "${item.name}": $e',
                                                  ),
                                                  backgroundColor:
                                                      AppColors.expired,
                                                ),
                                              );
                                            }
                                          },
                                        ),
                                      ),
                                    );
                                  } catch (e) {
                                    if (!mounted ||
                                        widget.userId != targetUid) {
                                      return;
                                    }
                                    messenger.showSnackBar(
                                      SnackBar(
                                        behavior: SnackBarBehavior.floating,
                                        shape: RoundedRectangleBorder(
                                          borderRadius: BorderRadius.circular(
                                            AppRadius.md,
                                          ),
                                        ),
                                        content: Text(
                                          'Could not remove item: $e',
                                        ),
                                        backgroundColor: AppColors.expired,
                                      ),
                                    );
                                  }
                                },
                                child: Container(
                                  decoration: BoxDecoration(
                                    color: item.isChecked
                                        ? AppColors.surfaceVariant.withValues(
                                            alpha: 0.45,
                                          )
                                        : AppColors.surface,
                                    borderRadius: BorderRadius.circular(
                                      AppRadius.lg,
                                    ),
                                    border: Border.all(
                                      color: item.isChecked
                                          ? AppColors.primary.withValues(
                                              alpha: 0.3,
                                            )
                                          : AppColors.cardBorder,
                                    ),
                                  ),
                                  child: Material(
                                    color: Colors.transparent,
                                    borderRadius: BorderRadius.circular(
                                      AppRadius.lg,
                                    ),
                                    child: InkWell(
                                      borderRadius: BorderRadius.circular(
                                        AppRadius.lg,
                                      ),
                                      onTap: () =>
                                          _openEditDialog(item, shoppingItems),
                                      child: Padding(
                                        padding: const EdgeInsets.fromLTRB(
                                          AppSpacing.xs,
                                          AppSpacing.sm,
                                          AppSpacing.md,
                                          AppSpacing.sm,
                                        ),
                                        child: Column(
                                          children: [
                                            Row(
                                              crossAxisAlignment:
                                                  CrossAxisAlignment.start,
                                              children: [
                                                Checkbox(
                                                  value: item.isChecked,
                                                  activeColor:
                                                      AppColors.primary,
                                                  shape: RoundedRectangleBorder(
                                                    borderRadius:
                                                        BorderRadius.circular(
                                                          AppRadius.xs,
                                                        ),
                                                  ),
                                                  onChanged: (val) async {
                                                    if (val == null) return;
                                                    try {
                                                      await _shoppingService
                                                          .toggleChecked(
                                                            item,
                                                            val,
                                                          );
                                                    } catch (e) {
                                                      if (!mounted) {
                                                        return;
                                                      }
                                                      _messenger().showSnackBar(
                                                        SnackBar(
                                                          behavior:
                                                              SnackBarBehavior
                                                                  .floating,
                                                          shape: RoundedRectangleBorder(
                                                            borderRadius:
                                                                BorderRadius.circular(
                                                                  AppRadius.md,
                                                                ),
                                                          ),
                                                          content: Text(
                                                            'Could not update item: $e',
                                                          ),
                                                          backgroundColor:
                                                              AppColors.expired,
                                                        ),
                                                      );
                                                    }
                                                  },
                                                ),
                                                Expanded(
                                                  child: Padding(
                                                    padding:
                                                        const EdgeInsets.only(
                                                          top: 8,
                                                        ),
                                                    child: Column(
                                                      crossAxisAlignment:
                                                          CrossAxisAlignment
                                                              .start,
                                                      children: [
                                                        Text(
                                                          item.name,
                                                          style: AppTypography.titleMedium.copyWith(
                                                            fontWeight:
                                                                FontWeight.w600,
                                                            decoration:
                                                                item.isChecked
                                                                ? TextDecoration
                                                                      .lineThrough
                                                                : null,
                                                            color:
                                                                item.isChecked
                                                                ? AppColors
                                                                      .textTertiary
                                                                : AppColors
                                                                      .textPrimary,
                                                          ),
                                                        ),
                                                        const SizedBox(
                                                          height: 6,
                                                        ),
                                                        Wrap(
                                                          spacing:
                                                              AppSpacing.xs,
                                                          runSpacing: 4,
                                                          crossAxisAlignment:
                                                              WrapCrossAlignment
                                                                  .center,
                                                          children: [
                                                            // Category tag
                                                            Container(
                                                              padding:
                                                                  const EdgeInsets.symmetric(
                                                                    horizontal:
                                                                        8,
                                                                    vertical: 3,
                                                                  ),
                                                              decoration: BoxDecoration(
                                                                color: AppColors
                                                                    .surfaceVariant,
                                                                borderRadius:
                                                                    BorderRadius.circular(
                                                                      AppRadius
                                                                          .xs,
                                                                    ),
                                                                border: Border.all(
                                                                  color: AppColors
                                                                      .cardBorder,
                                                                ),
                                                              ),
                                                              child: Text(
                                                                item.category,
                                                                style: AppTypography
                                                                    .labelSmall
                                                                    .copyWith(
                                                                      color: AppColors
                                                                          .textSecondary,
                                                                    ),
                                                              ),
                                                            ),
                                                            // Storage tag
                                                            Container(
                                                              padding:
                                                                  const EdgeInsets.symmetric(
                                                                    horizontal:
                                                                        8,
                                                                    vertical: 3,
                                                                  ),
                                                              decoration: BoxDecoration(
                                                                color:
                                                                    _locationColor(
                                                                      item.storageLocation,
                                                                    ).withValues(
                                                                      alpha:
                                                                          0.1,
                                                                    ),
                                                                borderRadius:
                                                                    BorderRadius.circular(
                                                                      AppRadius
                                                                          .xs,
                                                                    ),
                                                                border: Border.all(
                                                                  color:
                                                                      _locationColor(
                                                                        item.storageLocation,
                                                                      ).withValues(
                                                                        alpha:
                                                                            0.25,
                                                                      ),
                                                                ),
                                                              ),
                                                              child: Row(
                                                                mainAxisSize:
                                                                    MainAxisSize
                                                                        .min,
                                                                children: [
                                                                  Icon(
                                                                    _storageIcon(
                                                                      item.storageLocation,
                                                                    ),
                                                                    size: 13,
                                                                    color: _locationColor(
                                                                      item.storageLocation,
                                                                    ),
                                                                  ),
                                                                  const SizedBox(
                                                                    width: 4,
                                                                  ),
                                                                  Text(
                                                                    item.storageLocation,
                                                                    style: AppTypography.labelSmall.copyWith(
                                                                      color: _locationColor(
                                                                        item.storageLocation,
                                                                      ),
                                                                      fontWeight:
                                                                          FontWeight
                                                                              .w500,
                                                                    ),
                                                                  ),
                                                                ],
                                                              ),
                                                            ),
                                                            // In pantry tag
                                                            if (inPantry)
                                                              Container(
                                                                padding:
                                                                    const EdgeInsets.symmetric(
                                                                      horizontal:
                                                                          8,
                                                                      vertical:
                                                                          3,
                                                                    ),
                                                                decoration: BoxDecoration(
                                                                  color: AppColors
                                                                      .normalContainer,
                                                                  borderRadius:
                                                                      BorderRadius.circular(
                                                                        AppRadius
                                                                            .xs,
                                                                      ),
                                                                  border: Border.all(
                                                                    color: AppColors
                                                                        .normal
                                                                        .withValues(
                                                                          alpha:
                                                                              0.3,
                                                                        ),
                                                                  ),
                                                                ),
                                                                child: Text(
                                                                  'In pantry',
                                                                  style: AppTypography
                                                                      .labelSmall
                                                                      .copyWith(
                                                                        fontWeight:
                                                                            FontWeight.w600,
                                                                        color: AppColors
                                                                            .normal,
                                                                      ),
                                                                ),
                                                              ),
                                                          ],
                                                        ),
                                                      ],
                                                    ),
                                                  ),
                                                ),
                                              ],
                                            ),
                                            const SizedBox(
                                              height: AppSpacing.xs,
                                            ),
                                            Row(
                                              children: [
                                                const SizedBox(
                                                  width: AppSpacing.sm,
                                                ),
                                                // Quantity stepper
                                                Container(
                                                  decoration: BoxDecoration(
                                                    color: AppColors
                                                        .surfaceVariant,
                                                    borderRadius:
                                                        BorderRadius.circular(
                                                          AppRadius.pill,
                                                        ),
                                                    border: Border.all(
                                                      color:
                                                          AppColors.cardBorder,
                                                    ),
                                                  ),
                                                  child: Row(
                                                    mainAxisSize:
                                                        MainAxisSize.min,
                                                    children: [
                                                      IconButton(
                                                        tooltip:
                                                            'Decrease quantity',
                                                        visualDensity:
                                                            VisualDensity
                                                                .compact,
                                                        icon: Icon(
                                                          Icons
                                                              .remove_circle_outline,
                                                          size: 18,
                                                          color:
                                                              item.quantity > 1
                                                              ? AppColors
                                                                    .textSecondary
                                                              : AppColors
                                                                    .textTertiary,
                                                        ),
                                                        onPressed:
                                                            item.quantity > 1
                                                            ? () => _changeQuantity(
                                                                item,
                                                                item.quantity -
                                                                    1,
                                                              )
                                                            : null,
                                                      ),
                                                      Padding(
                                                        padding:
                                                            const EdgeInsets.symmetric(
                                                              horizontal:
                                                                  AppSpacing.xs,
                                                            ),
                                                        child: Text(
                                                          'Qty ${item.quantity}',
                                                          style: AppTypography
                                                              .labelLarge
                                                              .copyWith(
                                                                fontWeight:
                                                                    FontWeight
                                                                        .w700,
                                                                color: AppColors
                                                                    .textPrimary,
                                                              ),
                                                        ),
                                                      ),
                                                      IconButton(
                                                        tooltip:
                                                            'Increase quantity',
                                                        visualDensity:
                                                            VisualDensity
                                                                .compact,
                                                        icon: const Icon(
                                                          Icons
                                                              .add_circle_outline,
                                                          size: 18,
                                                          color:
                                                              AppColors.primary,
                                                        ),
                                                        onPressed: () =>
                                                            _changeQuantity(
                                                              item,
                                                              item.quantity + 1,
                                                            ),
                                                      ),
                                                    ],
                                                  ),
                                                ),
                                                const Spacer(),
                                                FilledButton.tonalIcon(
                                                  onPressed: () =>
                                                      _restockSingleItem(
                                                        item,
                                                        pantryNormalizedNames,
                                                      ),
                                                  style: FilledButton.styleFrom(
                                                    backgroundColor: AppColors
                                                        .secondaryContainer
                                                        .withValues(alpha: 0.6),
                                                    foregroundColor:
                                                        AppColors.secondary,
                                                    shape: RoundedRectangleBorder(
                                                      borderRadius:
                                                          BorderRadius.circular(
                                                            AppRadius.sm,
                                                          ),
                                                    ),
                                                    padding:
                                                        const EdgeInsets.symmetric(
                                                          horizontal:
                                                              AppSpacing.md,
                                                          vertical: 6,
                                                        ),
                                                  ),
                                                  icon: const Icon(
                                                    Icons.kitchen_outlined,
                                                    size: 16,
                                                  ),
                                                  label: const Text('Restock'),
                                                ),
                                              ],
                                            ),
                                          ],
                                        ),
                                      ),
                                    ),
                                  ),
                                ),
                              ),
                            );
                          },
                        ),
                ),
              ],
            );
          },
        );
      },
    );
  }
}

class _BuyAgainSection extends StatelessWidget {
  final List<BuyAgainSuggestion> suggestions;
  final void Function(BuyAgainSuggestion) onTapSuggestion;

  const _BuyAgainSection({
    required this.suggestions,
    required this.onTapSuggestion,
  });

  @override
  Widget build(BuildContext context) {
    return Container(
      width: double.infinity,
      padding: const EdgeInsets.fromLTRB(16, 8, 16, 8),
      decoration: const BoxDecoration(
        color: AppColors.surface,
        border: Border(bottom: BorderSide(color: AppColors.cardBorder)),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Container(
                padding: const EdgeInsets.all(5),
                decoration: BoxDecoration(
                  color: AppColors.primaryContainer.withValues(alpha: 0.5),
                  shape: BoxShape.circle,
                ),
                child: const Icon(
                  Icons.history_rounded,
                  size: 16,
                  color: AppColors.primary,
                ),
              ),
              const SizedBox(width: AppSpacing.xs),
              Text(
                'Buy Again',
                style: AppTypography.titleSmall.copyWith(
                  fontWeight: FontWeight.bold,
                  color: AppColors.textPrimary,
                ),
              ),
              const SizedBox(width: AppSpacing.sm),
              Expanded(
                child: Text(
                  'From recent pantry history',
                  overflow: TextOverflow.ellipsis,
                  style: AppTypography.bodySmall.copyWith(
                    color: AppColors.textSecondary,
                  ),
                ),
              ),
            ],
          ),
          const SizedBox(height: AppSpacing.sm),
          SizedBox(
            height: 40,
            child: ListView.separated(
              scrollDirection: Axis.horizontal,
              itemCount: suggestions.length,
              separatorBuilder: (_, _) => const SizedBox(width: AppSpacing.sm),
              itemBuilder: (context, index) {
                final suggestion = suggestions[index];
                return ActionChip(
                  avatar: const Icon(
                    Icons.add_rounded,
                    size: 16,
                    color: AppColors.primary,
                  ),
                  label: Text(
                    suggestion.name,
                    style: AppTypography.labelMedium.copyWith(
                      fontWeight: FontWeight.w600,
                      color: AppColors.textPrimary,
                    ),
                  ),
                  tooltip:
                      'Last ${suggestion.lastAction} • Tap to add to Shopping List',
                  backgroundColor: AppColors.primaryContainer.withValues(
                    alpha: 0.35,
                  ),
                  side: BorderSide(
                    color: AppColors.primary.withValues(alpha: 0.2),
                  ),
                  shape: RoundedRectangleBorder(
                    borderRadius: BorderRadius.circular(AppRadius.pill),
                  ),
                  visualDensity: VisualDensity.compact,
                  materialTapTargetSize: MaterialTapTargetSize.shrinkWrap,
                  onPressed: () => onTapSuggestion(suggestion),
                );
              },
            ),
          ),
        ],
      ),
    );
  }
}

class ShoppingItemFormDialog extends StatefulWidget {
  final ShoppingItem? existing;
  final List<ShoppingItem> currentItems;

  const ShoppingItemFormDialog({
    super.key,
    this.existing,
    this.currentItems = const [],
  });

  @override
  State<ShoppingItemFormDialog> createState() => _ShoppingItemFormDialogState();
}

class _ShoppingItemFormDialogState extends State<ShoppingItemFormDialog> {
  final _formKey = GlobalKey<FormState>();
  late final TextEditingController _nameController;
  late final TextEditingController _quantityController;
  late String _category;
  late String _storageLocation;

  bool get _isEditing => widget.existing != null;

  @override
  void initState() {
    super.initState();
    final existing = widget.existing;
    _nameController = TextEditingController(text: existing?.name ?? '');
    _quantityController = TextEditingController(
      text: (existing?.quantity ?? 1).toString(),
    );
    _category = FoodItem.normalizeCategory(existing?.category);
    _storageLocation = FoodItem.normalizeStorageLocation(
      existing?.storageLocation,
    );
  }

  @override
  void dispose() {
    _nameController.dispose();
    _quantityController.dispose();
    super.dispose();
  }

  ShoppingItem? _matchingExistingByName() {
    final normalized = ShoppingItem.normalizeName(_nameController.text);
    if (normalized.isEmpty) return null;
    for (final item in widget.currentItems) {
      if (widget.existing != null && item.id == widget.existing!.id) continue;
      if (item.normalizedName == normalized) return item;
    }
    return null;
  }

  @override
  Widget build(BuildContext context) {
    final duplicateMatch = _matchingExistingByName();

    return AlertDialog(
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(AppRadius.lg),
      ),
      backgroundColor: AppColors.surface,
      title: Row(
        children: [
          Container(
            padding: const EdgeInsets.all(AppSpacing.xs),
            decoration: BoxDecoration(
              color: AppColors.primaryContainer.withValues(alpha: 0.5),
              borderRadius: BorderRadius.circular(AppRadius.sm),
            ),
            child: Icon(
              _isEditing
                  ? Icons.edit_note_rounded
                  : Icons.add_shopping_cart_rounded,
              color: AppColors.primary,
              size: 22,
            ),
          ),
          const SizedBox(width: AppSpacing.sm),
          Expanded(
            child: Text(
              _isEditing ? 'Edit Shopping Item' : 'Add to Shopping List',
              style: AppTypography.titleLarge.copyWith(
                fontWeight: FontWeight.bold,
                color: AppColors.textPrimary,
              ),
            ),
          ),
        ],
      ),
      content: SingleChildScrollView(
        child: Form(
          key: _formKey,
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              TextFormField(
                controller: _nameController,
                textCapitalization: TextCapitalization.sentences,
                inputFormatters: [
                  LengthLimitingTextInputFormatter(FoodItem.maxNameLength),
                ],
                decoration: InputDecoration(
                  labelText: 'Food name',
                  prefixIcon: const Icon(Icons.fastfood_outlined),
                  border: OutlineInputBorder(
                    borderRadius: BorderRadius.circular(AppRadius.md),
                  ),
                ),
                onChanged: (_) => setState(() {}),
                validator: (value) {
                  final cleaned = ShoppingItem.cleanDisplayName(value ?? '');
                  if (cleaned.isEmpty) {
                    return 'Please enter the food name';
                  }
                  if (cleaned.length > FoodItem.maxNameLength) {
                    return 'Food name must be ${FoodItem.maxNameLength} characters or fewer';
                  }
                  return null;
                },
              ),
              if (duplicateMatch != null) ...[
                const SizedBox(height: AppSpacing.sm),
                Container(
                  padding: const EdgeInsets.all(AppSpacing.sm),
                  decoration: BoxDecoration(
                    color: AppColors.primaryContainer.withValues(alpha: 0.45),
                    borderRadius: BorderRadius.circular(AppRadius.sm),
                    border: Border.all(
                      color: AppColors.primary.withValues(alpha: 0.3),
                    ),
                  ),
                  child: Row(
                    children: [
                      const Icon(
                        Icons.merge_type,
                        size: 18,
                        color: AppColors.primary,
                      ),
                      const SizedBox(width: AppSpacing.xs),
                      Expanded(
                        child: Text(
                          'Already on list (Qty ${duplicateMatch.quantity}) — saving will combine quantities.',
                          style: AppTypography.bodySmall.copyWith(
                            color: AppColors.primary,
                            fontWeight: FontWeight.w600,
                          ),
                        ),
                      ),
                    ],
                  ),
                ),
              ],
              const SizedBox(height: AppSpacing.md),
              DropdownButtonFormField<String>(
                initialValue: _category,
                decoration: InputDecoration(
                  labelText: 'Category',
                  prefixIcon: const Icon(Icons.category_outlined),
                  border: OutlineInputBorder(
                    borderRadius: BorderRadius.circular(AppRadius.md),
                  ),
                ),
                items: FoodItem.categories
                    .map((c) => DropdownMenuItem(value: c, child: Text(c)))
                    .toList(),
                onChanged: (value) {
                  if (value != null) setState(() => _category = value);
                },
              ),
              const SizedBox(height: AppSpacing.md),
              DropdownButtonFormField<String>(
                initialValue: _storageLocation,
                decoration: InputDecoration(
                  labelText: 'Default storage location',
                  prefixIcon: const Icon(Icons.inventory_2_outlined),
                  border: OutlineInputBorder(
                    borderRadius: BorderRadius.circular(AppRadius.md),
                  ),
                ),
                items: FoodItem.storageLocations
                    .map(
                      (loc) => DropdownMenuItem(value: loc, child: Text(loc)),
                    )
                    .toList(),
                onChanged: (value) {
                  if (value != null) setState(() => _storageLocation = value);
                },
              ),
              const SizedBox(height: AppSpacing.md),
              TextFormField(
                controller: _quantityController,
                keyboardType: TextInputType.number,
                inputFormatters: [FilteringTextInputFormatter.digitsOnly],
                decoration: InputDecoration(
                  labelText: 'Quantity',
                  prefixIcon: const Icon(Icons.numbers),
                  border: OutlineInputBorder(
                    borderRadius: BorderRadius.circular(AppRadius.md),
                  ),
                ),
                validator: (value) {
                  final n = int.tryParse(value?.trim() ?? '');
                  if (n == null || n < 1) {
                    return 'Enter a quantity of 1 or more';
                  }
                  return null;
                },
              ),
            ],
          ),
        ),
      ),
      actions: [
        TextButton(
          onPressed: () => Navigator.pop(context),
          child: Text(
            'Cancel',
            style: AppTypography.labelLarge.copyWith(
              color: AppColors.textSecondary,
            ),
          ),
        ),
        FilledButton(
          style: FilledButton.styleFrom(
            backgroundColor: AppColors.primary,
            foregroundColor: AppColors.onPrimary,
            shape: RoundedRectangleBorder(
              borderRadius: BorderRadius.circular(AppRadius.md),
            ),
          ),
          onPressed: () {
            if (!_formKey.currentState!.validate()) return;
            Navigator.pop(
              context,
              ShoppingItemDraft(
                name: _nameController.text.trim(),
                category: _category,
                storageLocation: _storageLocation,
                quantity: int.parse(_quantityController.text.trim()),
              ),
            );
          },
          child: Text(_isEditing ? 'Save' : 'Add'),
        ),
      ],
    );
  }
}

class _RestockRowState {
  final ShoppingItem shoppingItem;
  final TextEditingController qtyController;
  final TextEditingController priceController;
  String storageLocation;
  DateTime? expiryDate;

  _RestockRowState(this.shoppingItem)
    : qtyController = TextEditingController(
        text: shoppingItem.quantity.toString(),
      ),
      priceController = TextEditingController(),
      storageLocation = FoodItem.normalizeStorageLocation(
        shoppingItem.storageLocation,
      ),
      expiryDate = null;

  void dispose() {
    qtyController.dispose();
    priceController.dispose();
  }
}

class BulkRestockDialog extends StatefulWidget {
  final List<ShoppingItem> items;
  final Set<String> pantryNormalizedNames;
  final Future<RestockResult> Function(List<RestockEntry> entries) onSubmit;
  final DateTime? referenceNow;

  const BulkRestockDialog({
    super.key,
    required this.items,
    this.pantryNormalizedNames = const {},
    required this.onSubmit,
    this.referenceNow,
  });

  @override
  State<BulkRestockDialog> createState() => _BulkRestockDialogState();
}

class _BulkRestockDialogState extends State<BulkRestockDialog> {
  final _formKey = GlobalKey<FormState>();
  late final List<_RestockRowState> _rows;
  bool _validationTriggered = false;
  bool _saving = false;
  String? _submitError;
  RestockResult? _partialResult;

  @override
  void initState() {
    super.initState();
    _rows = widget.items.map(_RestockRowState.new).toList();
  }

  @override
  void dispose() {
    for (final row in _rows) {
      row.dispose();
    }
    super.dispose();
  }

  DateTime get _today {
    final now = widget.referenceNow ?? DateTime.now();
    return DateTime(now.year, now.month, now.day);
  }

  String _formatDate(DateTime date) {
    final d = date.day.toString().padLeft(2, '0');
    final m = date.month.toString().padLeft(2, '0');
    return '$d/$m/${date.year}';
  }

  Future<void> _pickRowDate(_RestockRowState row) async {
    final today = _today;
    final initial = (row.expiryDate != null && !row.expiryDate!.isBefore(today))
        ? row.expiryDate!
        : today;
    final picked = await showDatePicker(
      context: context,
      initialDate: initial,
      firstDate: today,
      lastDate: DateTime(2100),
    );
    if (picked != null) {
      setState(() {
        row.expiryDate = DateTime(picked.year, picked.month, picked.day);
        _submitError = null;
      });
    }
  }

  Future<void> _applyDateToUnsetRows() async {
    final today = _today;
    final picked = await showDatePicker(
      context: context,
      initialDate: today,
      firstDate: today,
      lastDate: DateTime(2100),
    );
    if (picked == null) return;
    final normalized = DateTime(picked.year, picked.month, picked.day);
    setState(() {
      for (final row in _rows) {
        row.expiryDate ??= normalized;
      }
      _submitError = null;
    });
  }

  Future<void> _submit() async {
    if (_rows.isEmpty) {
      Navigator.pop(context, _partialResult);
      return;
    }

    setState(() {
      _validationTriggered = true;
      _submitError = null;
    });

    final formValid = _formKey.currentState!.validate();
    final today = _today;
    final hasInvalidDates = _rows.any(
      (r) => r.expiryDate == null || r.expiryDate!.isBefore(today),
    );

    if (!formValid || hasInvalidDates) {
      setState(() {
        if (hasInvalidDates) {
          _submitError =
              'Please choose a valid expiry date for every checked item.';
        }
      });
      return;
    }

    final entries = <RestockEntry>[];
    for (final row in _rows) {
      final qty = int.parse(row.qtyController.text.trim());
      final rawPriceText = row.priceController.text.trim();
      final price = rawPriceText.isEmpty ? null : double.tryParse(rawPriceText);
      entries.add(
        RestockEntry(
          shoppingItem: row.shoppingItem,
          quantity: qty,
          storageLocation: row.storageLocation,
          expiryDate: row.expiryDate!,
          totalPrice: price,
        ),
      );
    }

    setState(() => _saving = true);
    try {
      final result = await widget.onSubmit(entries);
      if (!mounted) return;
      final combined = _partialResult == null
          ? result
          : _partialResult!.combineWith(result);
      Navigator.pop(context, combined);
    } on PartialRestockException catch (e) {
      if (!mounted) return;
      final completedSet = e.completedShoppingIds.toSet();
      final nextPartial = _partialResult == null
          ? e.completedResult
          : _partialResult!.combineWith(e.completedResult);

      setState(() {
        _saving = false;
        _partialResult = nextPartial;
        for (var i = _rows.length - 1; i >= 0; i--) {
          if (completedSet.contains(_rows[i].shoppingItem.id)) {
            _rows[i].dispose();
            _rows.removeAt(i);
          }
        }
        _submitError = nextPartial.restockedCount > 0
            ? 'Moved ${nextPartial.restockedCount} item(s) to Pantry, but '
                  '${_rows.length} remaining item(s) failed: ${e.cause}. '
                  'Tap Retry Remaining to continue with only the remaining items.'
            : '${completedSet.length} item(s) were already removed from your list. '
                  '${_rows.length} remaining item(s) failed: ${e.cause}';
      });

      if (_rows.isEmpty && mounted) {
        Navigator.pop(context, _partialResult);
      }
    } catch (e) {
      if (!mounted) return;
      setState(() {
        _saving = false;
        _submitError =
            _partialResult != null && _partialResult!.restockedCount > 0
            ? 'Already moved ${_partialResult!.restockedCount} item(s). '
                  'Remaining ${_rows.length} item(s) failed: $e'
            : 'Could not restock items: $e';
      });
    }
  }

  @override
  Widget build(BuildContext context) {
    final hasUnsetDates = _rows.any((r) => r.expiryDate == null);
    final today = _today;
    final partialMoved = _partialResult?.restockedCount ?? 0;

    return AlertDialog(
      insetPadding: const EdgeInsets.symmetric(horizontal: 16, vertical: 24),
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(AppRadius.lg),
      ),
      backgroundColor: AppColors.surface,
      title: Row(
        children: [
          Container(
            padding: const EdgeInsets.all(AppSpacing.xs),
            decoration: BoxDecoration(
              color: AppColors.primaryContainer.withValues(alpha: 0.5),
              borderRadius: BorderRadius.circular(AppRadius.sm),
            ),
            child: const Icon(
              Icons.kitchen_outlined,
              color: AppColors.primary,
              size: 22,
            ),
          ),
          const SizedBox(width: AppSpacing.sm),
          Expanded(
            child: Text(
              'Move ${_rows.length} Item(s) to Pantry',
              style: AppTypography.titleLarge.copyWith(
                fontWeight: FontWeight.bold,
                color: AppColors.textPrimary,
              ),
            ),
          ),
        ],
      ),
      content: SizedBox(
        width: double.maxFinite,
        child: SingleChildScrollView(
          child: Form(
            key: _formKey,
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                if (partialMoved > 0) ...[
                  Container(
                    width: double.infinity,
                    margin: const EdgeInsets.only(bottom: AppSpacing.sm),
                    padding: const EdgeInsets.all(AppSpacing.sm),
                    decoration: BoxDecoration(
                      color: AppColors.normalContainer,
                      borderRadius: BorderRadius.circular(AppRadius.md),
                      border: Border.all(
                        color: AppColors.normal.withValues(alpha: 0.35),
                      ),
                    ),
                    child: Row(
                      children: [
                        const Icon(
                          Icons.check_circle_outline,
                          size: 18,
                          color: AppColors.normal,
                        ),
                        const SizedBox(width: AppSpacing.xs),
                        Expanded(
                          child: Text(
                            '$partialMoved item(s) already moved to Pantry and removed from this batch.',
                            style: AppTypography.bodySmall.copyWith(
                              fontWeight: FontWeight.w600,
                              color: AppColors.normal,
                            ),
                          ),
                        ),
                      ],
                    ),
                  ),
                ],
                Text(
                  'Choose an expiry date for each item. Optional total price (Rs.) tracks food value.',
                  style: AppTypography.bodySmall.copyWith(
                    color: AppColors.textSecondary,
                  ),
                ),
                if (hasUnsetDates && _rows.length > 1) ...[
                  const SizedBox(height: AppSpacing.xs),
                  Align(
                    alignment: Alignment.centerLeft,
                    child: TextButton.icon(
                      onPressed: _saving ? null : _applyDateToUnsetRows,
                      icon: const Icon(Icons.date_range_rounded, size: 18),
                      label: const Text('Set date for all unset items'),
                    ),
                  ),
                ],
                const SizedBox(height: AppSpacing.sm),
                ..._rows.map((row) {
                  final missingOrPastDate =
                      _validationTriggered &&
                      (row.expiryDate == null ||
                          row.expiryDate!.isBefore(today));
                  final inPantry = widget.pantryNormalizedNames.contains(
                    row.shoppingItem.normalizedName,
                  );

                  return Container(
                    margin: const EdgeInsets.only(bottom: AppSpacing.sm),
                    decoration: BoxDecoration(
                      color: AppColors.surfaceVariant,
                      borderRadius: BorderRadius.circular(AppRadius.md),
                      border: Border.all(
                        color: missingOrPastDate
                            ? AppColors.expired
                            : AppColors.cardBorder,
                      ),
                    ),
                    child: Padding(
                      padding: const EdgeInsets.all(AppSpacing.sm),
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Row(
                            children: [
                              Expanded(
                                child: Text(
                                  row.shoppingItem.name,
                                  style: AppTypography.titleMedium.copyWith(
                                    fontWeight: FontWeight.bold,
                                    color: AppColors.textPrimary,
                                  ),
                                ),
                              ),
                              Container(
                                padding: const EdgeInsets.symmetric(
                                  horizontal: 6,
                                  vertical: 2,
                                ),
                                decoration: BoxDecoration(
                                  color: AppColors.surface,
                                  borderRadius: BorderRadius.circular(
                                    AppRadius.xs,
                                  ),
                                  border: Border.all(
                                    color: AppColors.cardBorder,
                                  ),
                                ),
                                child: Text(
                                  row.shoppingItem.category,
                                  style: AppTypography.labelSmall.copyWith(
                                    color: AppColors.textSecondary,
                                  ),
                                ),
                              ),
                            ],
                          ),
                          if (inPantry) ...[
                            const SizedBox(height: 3),
                            Text(
                              'In Pantry — exact matching details will merge.',
                              style: AppTypography.bodySmall.copyWith(
                                fontSize: 11,
                                color: AppColors.normal,
                                fontWeight: FontWeight.w500,
                              ),
                            ),
                          ],
                          const SizedBox(height: AppSpacing.sm),
                          Row(
                            children: [
                              Expanded(
                                flex: 2,
                                child: TextFormField(
                                  controller: row.qtyController,
                                  keyboardType: TextInputType.number,
                                  inputFormatters: [
                                    FilteringTextInputFormatter.digitsOnly,
                                  ],
                                  decoration: InputDecoration(
                                    labelText: 'Qty',
                                    isDense: true,
                                    contentPadding: const EdgeInsets.symmetric(
                                      horizontal: 10,
                                      vertical: 10,
                                    ),
                                    border: OutlineInputBorder(
                                      borderRadius: BorderRadius.circular(
                                        AppRadius.sm,
                                      ),
                                    ),
                                  ),
                                  validator: (value) {
                                    final n = int.tryParse(value?.trim() ?? '');
                                    if (n == null || n < 1) {
                                      return 'Min 1';
                                    }
                                    return null;
                                  },
                                ),
                              ),
                              const SizedBox(width: AppSpacing.sm),
                              Expanded(
                                flex: 3,
                                child: DropdownButtonFormField<String>(
                                  initialValue: row.storageLocation,
                                  isExpanded: true,
                                  decoration: InputDecoration(
                                    labelText: 'Storage',
                                    isDense: true,
                                    contentPadding: const EdgeInsets.symmetric(
                                      horizontal: 10,
                                      vertical: 10,
                                    ),
                                    border: OutlineInputBorder(
                                      borderRadius: BorderRadius.circular(
                                        AppRadius.sm,
                                      ),
                                    ),
                                  ),
                                  items: FoodItem.storageLocations
                                      .map(
                                        (loc) => DropdownMenuItem(
                                          value: loc,
                                          child: Text(loc),
                                        ),
                                      )
                                      .toList(),
                                  onChanged: _saving
                                      ? null
                                      : (val) {
                                          if (val != null) {
                                            setState(
                                              () => row.storageLocation = val,
                                            );
                                          }
                                        },
                                ),
                              ),
                            ],
                          ),
                          const SizedBox(height: AppSpacing.sm),
                          SizedBox(
                            width: double.infinity,
                            child: OutlinedButton.icon(
                              onPressed: _saving
                                  ? null
                                  : () => _pickRowDate(row),
                              style: missingOrPastDate
                                  ? OutlinedButton.styleFrom(
                                      foregroundColor: AppColors.expired,
                                      side: const BorderSide(
                                        color: AppColors.expired,
                                      ),
                                    )
                                  : OutlinedButton.styleFrom(
                                      foregroundColor: AppColors.primary,
                                      side: BorderSide(
                                        color: AppColors.primary.withValues(
                                          alpha: 0.4,
                                        ),
                                      ),
                                    ),
                              icon: const Icon(
                                Icons.calendar_today_rounded,
                                size: 16,
                              ),
                              label: Text(
                                row.expiryDate == null
                                    ? 'Choose expiry date *'
                                    : 'Expires: ${_formatDate(row.expiryDate!)}',
                              ),
                            ),
                          ),
                          if (missingOrPastDate) ...[
                            const SizedBox(height: 4),
                            Text(
                              row.expiryDate == null
                                  ? 'Expiry date is required'
                                  : 'Expiry date cannot be in the past',
                              style: const TextStyle(
                                color: AppColors.expired,
                                fontSize: 11,
                                fontWeight: FontWeight.w600,
                              ),
                            ),
                          ],
                          const SizedBox(height: AppSpacing.sm),
                          TextFormField(
                            controller: row.priceController,
                            keyboardType: const TextInputType.numberWithOptions(
                              decimal: true,
                            ),
                            inputFormatters: [
                              FilteringTextInputFormatter.allow(
                                RegExp(r'^\d*\.?\d{0,2}'),
                              ),
                            ],
                            decoration: InputDecoration(
                              labelText: 'Total price (Rs., optional)',
                              isDense: true,
                              border: OutlineInputBorder(
                                borderRadius: BorderRadius.circular(
                                  AppRadius.sm,
                                ),
                              ),
                            ),
                            validator: (value) {
                              final text = value?.trim() ?? '';
                              if (text.isEmpty) return null;
                              final parsed = double.tryParse(text);
                              if (parsed == null || parsed <= 0) {
                                return 'Enter > 0 or leave blank';
                              }
                              return null;
                            },
                          ),
                        ],
                      ),
                    ),
                  );
                }),
                if (_submitError != null) ...[
                  const SizedBox(height: 6),
                  Text(
                    _submitError!,
                    style: const TextStyle(
                      color: AppColors.expired,
                      fontSize: 12,
                      fontWeight: FontWeight.w600,
                    ),
                  ),
                ],
              ],
            ),
          ),
        ),
      ),
      actions: [
        TextButton(
          onPressed: _saving
              ? null
              : () => Navigator.pop(context, _partialResult),
          child: Text(
            partialMoved > 0 ? 'Done' : 'Cancel',
            style: AppTypography.labelLarge.copyWith(
              color: AppColors.textSecondary,
            ),
          ),
        ),
        FilledButton(
          style: FilledButton.styleFrom(
            backgroundColor: AppColors.primary,
            foregroundColor: AppColors.onPrimary,
            shape: RoundedRectangleBorder(
              borderRadius: BorderRadius.circular(AppRadius.md),
            ),
          ),
          onPressed: _saving ? null : _submit,
          child: _saving
              ? const SizedBox(
                  height: 18,
                  width: 18,
                  child: CircularProgressIndicator(
                    strokeWidth: 2,
                    color: AppColors.onPrimary,
                  ),
                )
              : Text(
                  _partialResult != null
                      ? 'Retry Remaining (${_rows.length})'
                      : 'Move to Pantry',
                ),
        ),
      ],
    );
  }
}
