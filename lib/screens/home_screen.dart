import 'package:firebase_auth/firebase_auth.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../models/food_item.dart';
import '../models/shopping_item.dart';
import '../services/food_service.dart';
import '../services/notification_service.dart';
import '../services/shopping_service.dart';
import '../theme/app_colors.dart';
import '../theme/app_spacing.dart';
import '../theme/app_typography.dart';
import '../utils/price_formatter.dart';
import 'add_edit_screen.dart';
import 'recipe_screen.dart';

class HomeScreen extends StatefulWidget {
  final String? userId;
  final Stream<List<FoodItem>>? itemsStream;
  final VoidCallback? onLogout;
  final DateTime Function()? nowProvider;
  final NotificationService? notificationService;

  const HomeScreen({
    super.key,
    this.userId,
    this.itemsStream,
    this.onLogout,
    this.nowProvider,
    this.notificationService,
  });

  @override
  State<HomeScreen> createState() => _HomeScreenState();
}

class _HomeScreenState extends State<HomeScreen> with WidgetsBindingObserver {
  final GlobalKey<ScaffoldMessengerState> _messengerKey =
      GlobalKey<ScaffoldMessengerState>();
  late FoodService _service;
  late ShoppingService _shoppingService;
  late NotificationService _notificationService;
  late Stream<List<FoodItem>> _itemsStream;
  late String _currentDayKey;

  ExpiryAlertLevel? _selectedLevel; // null = 'All'
  String _selectedLocation = 'All'; // 'All', 'Fridge', 'Freezer', 'Pantry'
  String _searchQuery = '';
  final TextEditingController _searchController = TextEditingController();
  PantryUndoContext? _activeUndoContext;

  void _invalidateUndoContext() {
    if (_activeUndoContext != null) {
      _activeUndoContext!.isExecuted = true;
      _activeUndoContext = null;
    }
  }

  DateTime _now() => widget.nowProvider?.call() ?? DateTime.now();

  ScaffoldMessengerState _messenger() =>
      _messengerKey.currentState ?? ScaffoldMessenger.of(context);

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    _currentDayKey = FoodItem.expiryDayKey(_now());
    _notificationService =
        widget.notificationService ?? NotificationService.instance;
    _service = FoodService(
      userId: widget.userId,
      notifications: _notificationService,
    );
    _shoppingService = ShoppingService(
      userId: widget.userId,
      notifications: _notificationService,
    );
    _itemsStream = widget.itemsStream ?? _service.streamItems();
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state == AppLifecycleState.resumed && mounted) {
      final nextDayKey = FoodItem.expiryDayKey(_now());
      if (nextDayKey != _currentDayKey) {
        setState(() => _currentDayKey = nextDayKey);
      }
    }
  }

  @override
  void didUpdateWidget(covariant HomeScreen oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.userId != widget.userId ||
        oldWidget.itemsStream != widget.itemsStream ||
        oldWidget.notificationService != widget.notificationService) {
      _messengerKey.currentState?.clearSnackBars();
      _notificationService =
          widget.notificationService ?? NotificationService.instance;
      _service = FoodService(
        userId: widget.userId,
        notifications: _notificationService,
      );
      _shoppingService = ShoppingService(
        userId: widget.userId,
        notifications: _notificationService,
      );
      _itemsStream = widget.itemsStream ?? _service.streamItems();
      _selectedLevel = null;
      _selectedLocation = 'All';
    }
  }

  @override
  void dispose() {
    _invalidateUndoContext();
    WidgetsBinding.instance.removeObserver(this);
    _searchController.dispose();
    super.dispose();
  }

  Color _alertColor(ExpiryAlertLevel level) => AppColors.forAlertLevel(level);

  IconData _alertIcon(ExpiryAlertLevel level) {
    switch (level) {
      case ExpiryAlertLevel.normal:
        return Icons.check_circle_outline_rounded;
      case ExpiryAlertLevel.expiringSoon:
        return Icons.schedule_rounded;
      case ExpiryAlertLevel.urgent:
        return Icons.warning_amber_rounded;
      case ExpiryAlertLevel.expiresToday:
        return Icons.notifications_active_rounded;
      case ExpiryAlertLevel.expired:
        return Icons.error_outline_rounded;
    }
  }

  Color _bannerColor(ExpirySummary summary) {
    if (summary.expiredCount > 0 || summary.expiresTodayCount > 0) {
      return AppColors.expiresToday;
    }
    if (summary.urgentCount > 0) {
      return AppColors.urgent;
    }
    return AppColors.expiringSoon;
  }

  IconData _bannerIcon(ExpirySummary summary) {
    if (summary.expiredCount > 0) {
      return Icons.error_outline_rounded;
    }
    if (summary.expiresTodayCount > 0) {
      return Icons.notifications_active_rounded;
    }
    if (summary.urgentCount > 0) {
      return Icons.warning_amber_rounded;
    }
    return Icons.schedule_rounded;
  }

  IconData _locationIcon(String location) {
    switch (location) {
      case 'Fridge':
        return Icons.kitchen_outlined;
      case 'Freezer':
        return Icons.ac_unit_rounded;
      default:
        return Icons.inventory_2_outlined;
    }
  }

  Color _locationColor(String location) =>
      AppColors.forStorageLocation(location);

  String _emptyFilterMessage() {
    if (_searchQuery.isNotEmpty) {
      return 'No food items matching "$_searchQuery".';
    }
    if (_selectedLevel != null && _selectedLocation != 'All') {
      return 'No ${FoodItem.statusLabelForLevel(_selectedLevel!)} items in $_selectedLocation.';
    }
    if (_selectedLocation != 'All') {
      return 'No items in $_selectedLocation.';
    }
    if (_selectedLevel != null) {
      return 'No ${FoodItem.statusLabelForLevel(_selectedLevel!)} items found.';
    }
    return 'No food items found.';
  }

  Future<int?> _promptQuantityIfNeeded(FoodItem item, String action) async {
    if (item.quantity <= 1) return 1;
    if (!mounted) return null;
    return showDialog<int>(
      context: context,
      builder: (_) => QuantityActionDialog(item: item, action: action),
    );
  }

  Future<bool> _processItemAction(
    ScaffoldMessengerState messenger,
    FoodItem item, {
    required String action,
    required int quantity,
  }) async {
    _invalidateUndoContext();
    messenger.hideCurrentSnackBar();
    final isConsumed = action == 'consumed';
    try {
      final result = await _service.processItemAction(
        item,
        action: action,
        quantity: quantity,
      );
      final qtyLabel = result.processedQuantity > 1
          ? '${result.processedQuantity} × "${item.name}"'
          : '"${item.name}"';
      final remainingSuffix = result.deleted
          ? ''
          : ' (${result.remainingQuantity} left)';

      final undoContext = PantryUndoContext(
        undoId: 'undo_${DateTime.now().microsecondsSinceEpoch}_${item.id}',
        action: action,
        originalItem: item,
        processedQuantity: quantity,
        wasteLogId: result.wasteLogId,
        actionTimestamp: DateTime.now(),
      );
      _activeUndoContext = undoContext;

      messenger.showSnackBar(
        SnackBar(
          duration: const Duration(seconds: 5),
          behavior: SnackBarBehavior.floating,
          shape: RoundedRectangleBorder(
            borderRadius: BorderRadius.circular(AppRadius.md),
          ),
          content: Text(
            isConsumed
                ? '🎉 Consumed $qtyLabel$remainingSuffix'
                : '🗑️ Discarded $qtyLabel$remainingSuffix',
            style: const TextStyle(
              fontWeight: FontWeight.w600,
              color: Colors.white,
            ),
          ),
          backgroundColor: isConsumed ? AppColors.consumed : AppColors.wasted,
          action: SnackBarAction(
            label: 'UNDO',
            textColor: const Color(0xFFFBBF24),
            onPressed: () => _handleUndo(undoContext),
          ),
        ),
      );
      return result.deleted;
    } catch (e) {
      messenger.showSnackBar(
        SnackBar(
          duration: const Duration(seconds: 4),
          behavior: SnackBarBehavior.floating,
          shape: RoundedRectangleBorder(
            borderRadius: BorderRadius.circular(AppRadius.md),
          ),
          content: Text(
            isConsumed
                ? 'Could not mark as consumed: $e'
                : 'Could not mark as discarded: $e',
          ),
          backgroundColor: AppColors.expired,
        ),
      );
      return false;
    }
  }

  Future<void> _deletePantryItem(
    ScaffoldMessengerState messenger,
    FoodItem item,
  ) async {
    _invalidateUndoContext();
    messenger.hideCurrentSnackBar();
    try {
      final undoContext = await _service.deleteItemWithUndo(item);
      _activeUndoContext = undoContext;
      messenger.showSnackBar(
        SnackBar(
          duration: const Duration(seconds: 5),
          behavior: SnackBarBehavior.floating,
          shape: RoundedRectangleBorder(
            borderRadius: BorderRadius.circular(AppRadius.md),
          ),
          content: Text(
            '🗑️ Removed "${item.name}" from pantry',
            style: const TextStyle(
              fontWeight: FontWeight.w600,
              color: Colors.white,
            ),
          ),
          backgroundColor: AppColors.textPrimary,
          action: SnackBarAction(
            label: 'UNDO',
            textColor: const Color(0xFFFBBF24),
            onPressed: () => _handleUndo(undoContext),
          ),
        ),
      );
    } catch (e) {
      messenger.showSnackBar(
        SnackBar(
          duration: const Duration(seconds: 4),
          behavior: SnackBarBehavior.floating,
          shape: RoundedRectangleBorder(
            borderRadius: BorderRadius.circular(AppRadius.md),
          ),
          content: Text('Could not delete "${item.name}": $e'),
          backgroundColor: AppColors.expired,
        ),
      );
    }
  }

  Future<bool?> _confirmDiscardItem(BuildContext context, FoodItem item) {
    final estCost = item.remainingEstimatedValue;
    return showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(AppRadius.lg),
        ),
        title: Row(
          children: [
            Container(
              padding: const EdgeInsets.all(AppSpacing.xs + 2),
              decoration: BoxDecoration(
                color: AppColors.wasted.withValues(alpha: 0.12),
                shape: BoxShape.circle,
              ),
              child: const Icon(
                Icons.delete_outline_rounded,
                color: AppColors.wasted,
                size: 22,
              ),
            ),
            const SizedBox(width: AppSpacing.sm + 2),
            const Expanded(
              child: Text(
                'Discard Food Item?',
                style: TextStyle(fontWeight: FontWeight.bold, fontSize: 18),
              ),
            ),
          ],
        ),
        content: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(
              'Mark "${item.name}" as wasted? This will log the item to food waste statistics.',
              style: AppTypography.bodyMedium,
            ),
            if (estCost != null) ...[
              const SizedBox(height: AppSpacing.sm + 2),
              Container(
                width: double.infinity,
                padding: const EdgeInsets.symmetric(
                  horizontal: AppSpacing.md,
                  vertical: AppSpacing.sm,
                ),
                decoration: BoxDecoration(
                  color: AppColors.wasted.withValues(alpha: 0.08),
                  borderRadius: BorderRadius.circular(AppRadius.sm),
                  border: Border.all(
                    color: AppColors.wasted.withValues(alpha: 0.2),
                  ),
                ),
                child: Text(
                  'Estimated waste cost: ${formatPkr(estCost)}',
                  style: const TextStyle(
                    color: AppColors.wasted,
                    fontWeight: FontWeight.w600,
                    fontSize: 12,
                  ),
                ),
              ),
            ],
            const SizedBox(height: AppSpacing.sm),
            Text(
              'You can undo this within 5 seconds.',
              style: AppTypography.bodySmall.copyWith(
                color: AppColors.textSecondary,
              ),
            ),
          ],
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(ctx, false),
            child: const Text('Cancel'),
          ),
          FilledButton(
            style: FilledButton.styleFrom(
              backgroundColor: AppColors.wasted,
              foregroundColor: Colors.white,
            ),
            onPressed: () => Navigator.pop(ctx, true),
            child: const Text('Discard'),
          ),
        ],
      ),
    );
  }

  Future<bool?> _confirmDeleteItem(BuildContext context, FoodItem item) {
    return showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(AppRadius.lg),
        ),
        title: Row(
          children: [
            Container(
              padding: const EdgeInsets.all(AppSpacing.xs + 2),
              decoration: BoxDecoration(
                color: AppColors.expired.withValues(alpha: 0.12),
                shape: BoxShape.circle,
              ),
              child: const Icon(
                Icons.delete_forever_rounded,
                color: AppColors.expired,
                size: 22,
              ),
            ),
            const SizedBox(width: AppSpacing.sm + 2),
            const Expanded(
              child: Text(
                'Delete from Pantry?',
                style: TextStyle(fontWeight: FontWeight.bold, fontSize: 18),
              ),
            ),
          ],
        ),
        content: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(
              'Are you sure you want to remove "${item.name}" from your pantry?',
              style: AppTypography.bodyMedium,
            ),
            const SizedBox(height: AppSpacing.sm),
            Text(
              'This action permanently deletes the item from your pantry inventory, but can be undone within 5 seconds.',
              style: AppTypography.bodySmall.copyWith(
                color: AppColors.textSecondary,
              ),
            ),
          ],
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(ctx, false),
            child: const Text('Cancel'),
          ),
          FilledButton(
            style: FilledButton.styleFrom(
              backgroundColor: AppColors.expired,
              foregroundColor: Colors.white,
            ),
            onPressed: () => Navigator.pop(ctx, true),
            child: const Text('Delete'),
          ),
        ],
      ),
    );
  }

  Future<void> _handleUndo(PantryUndoContext undoContext) async {
    final messenger = _messenger();
    final now = DateTime.now();

    if (undoContext != _activeUndoContext || undoContext.isExecuted) {
      return;
    }
    if (undoContext.isExpired(now)) {
      _invalidateUndoContext();
      messenger.hideCurrentSnackBar();
      messenger.showSnackBar(
        const SnackBar(
          content: Text('Undo window has expired.'),
          duration: Duration(seconds: 2),
        ),
      );
      return;
    }

    undoContext.isExecuted = true;
    _activeUndoContext = null;
    messenger.hideCurrentSnackBar();

    try {
      final restored = await _service.undoAction(undoContext, now: now);
      messenger.showSnackBar(
        SnackBar(
          content: Text('Restored "${restored.name}" to pantry.'),
          backgroundColor: AppColors.primary,
          duration: const Duration(seconds: 3),
        ),
      );
    } catch (e) {
      messenger.showSnackBar(
        SnackBar(
          content: Text('Could not undo action: $e'),
          backgroundColor: AppColors.expired,
        ),
      );
    }
  }

  void _showItemActionSheet(BuildContext context, FoodItem item) {
    final estimatedRemaining = item.remainingEstimatedValue;
    final referenceNow = _now();
    final level = item.alertLevelAt(referenceNow);
    final statusLabel = item.statusAt(referenceNow);
    final daysText = item.daysLeftTextAt(referenceNow);
    final statusColor = _alertColor(level);

    showModalBottomSheet(
      context: context,
      isScrollControlled: true,
      shape: const RoundedRectangleBorder(
        borderRadius: AppRadius.bottomSheetBorderRadius,
      ),
      builder: (ctx) {
        return SafeArea(
          child: SingleChildScrollView(
            child: Padding(
              padding: const EdgeInsets.fromLTRB(
                AppSpacing.lg,
                AppSpacing.sm,
                AppSpacing.lg,
                AppSpacing.lg,
              ),
              child: Column(
                mainAxisSize: MainAxisSize.min,
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  // Drag Handle
                  Center(
                    child: Container(
                      width: 40,
                      height: 4,
                      margin: const EdgeInsets.only(bottom: AppSpacing.md),
                      decoration: BoxDecoration(
                        color: AppColors.cardBorder,
                        borderRadius: BorderRadius.circular(AppRadius.pill),
                      ),
                    ),
                  ),

                  // Item Detail Header Card
                  Container(
                    padding: const EdgeInsets.all(AppSpacing.md),
                    decoration: BoxDecoration(
                      color: AppColors.surface,
                      borderRadius: BorderRadius.circular(AppRadius.lg),
                      border: Border.all(color: AppColors.cardBorder),
                      boxShadow: [
                        BoxShadow(
                          color: AppColors.textPrimary.withValues(alpha: 0.03),
                          blurRadius: 8,
                          offset: const Offset(0, 2),
                        ),
                      ],
                    ),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Row(
                          children: [
                            Container(
                              width: 44,
                              height: 44,
                              decoration: BoxDecoration(
                                color: statusColor.withValues(alpha: 0.15),
                                shape: BoxShape.circle,
                              ),
                              child: Icon(
                                _alertIcon(level),
                                color: statusColor,
                                size: 24,
                              ),
                            ),
                            const SizedBox(width: AppSpacing.md),
                            Expanded(
                              child: Column(
                                crossAxisAlignment: CrossAxisAlignment.start,
                                children: [
                                  Text(
                                    item.name,
                                    style: AppTypography.titleLarge.copyWith(
                                      fontWeight: FontWeight.bold,
                                      color: AppColors.textPrimary,
                                    ),
                                  ),
                                  const SizedBox(height: 2),
                                  Text(
                                    '${item.category} • ${item.storageLocation} • Qty: ${item.quantity}'
                                    '${estimatedRemaining != null ? ' • ${formatPkr(estimatedRemaining)}' : ''}'
                                    ' • $statusLabel'
                                    '${level == ExpiryAlertLevel.expiresToday ? '' : ' ($daysText)'}',
                                    style: AppTypography.bodySmall.copyWith(
                                      color: AppColors.textSecondary,
                                    ),
                                  ),
                                ],
                              ),
                            ),
                          ],
                        ),
                        const SizedBox(height: AppSpacing.md),
                        Wrap(
                          spacing: AppSpacing.xs + 2,
                          runSpacing: AppSpacing.xs + 2,
                          children: [
                            // Status Pill
                            Container(
                              padding: const EdgeInsets.symmetric(
                                horizontal: 8,
                                vertical: 4,
                              ),
                              decoration: BoxDecoration(
                                color: statusColor.withValues(alpha: 0.12),
                                borderRadius: BorderRadius.circular(
                                  AppRadius.pill,
                                ),
                                border: Border.all(
                                  color: statusColor.withValues(alpha: 0.25),
                                ),
                              ),
                              child: Row(
                                mainAxisSize: MainAxisSize.min,
                                children: [
                                  Icon(
                                    _alertIcon(level),
                                    size: 14,
                                    color: statusColor,
                                  ),
                                  const SizedBox(width: 4),
                                  Text(
                                    '$statusLabel (${item.daysLeftTextAt(referenceNow)})',
                                    style: TextStyle(
                                      fontSize: 11,
                                      fontWeight: FontWeight.w600,
                                      color: statusColor,
                                    ),
                                  ),
                                ],
                              ),
                            ),
                            // Storage Pill
                            Container(
                              padding: const EdgeInsets.symmetric(
                                horizontal: 8,
                                vertical: 4,
                              ),
                              decoration: BoxDecoration(
                                color: _locationColor(item.storageLocation)
                                    .withValues(alpha: 0.10),
                                borderRadius: BorderRadius.circular(
                                  AppRadius.pill,
                                ),
                              ),
                              child: Row(
                                mainAxisSize: MainAxisSize.min,
                                children: [
                                  Icon(
                                    _locationIcon(item.storageLocation),
                                    size: 14,
                                    color: _locationColor(item.storageLocation),
                                  ),
                                  const SizedBox(width: 4),
                                  Text(
                                    item.storageLocation,
                                    style: TextStyle(
                                      fontSize: 11,
                                      fontWeight: FontWeight.w600,
                                      color: _locationColor(
                                        item.storageLocation,
                                      ),
                                    ),
                                  ),
                                ],
                              ),
                            ),
                            // Category Pill
                            Container(
                              padding: const EdgeInsets.symmetric(
                                horizontal: 8,
                                vertical: 4,
                              ),
                              decoration: BoxDecoration(
                                color: AppColors.surfaceVariant,
                                borderRadius: BorderRadius.circular(
                                  AppRadius.pill,
                                ),
                              ),
                              child: Row(
                                mainAxisSize: MainAxisSize.min,
                                children: [
                                  const Icon(
                                    Icons.category_outlined,
                                    size: 14,
                                    color: AppColors.textSecondary,
                                  ),
                                  const SizedBox(width: 4),
                                  Text(
                                    item.category,
                                    style: const TextStyle(
                                      fontSize: 11,
                                      fontWeight: FontWeight.w500,
                                      color: AppColors.textPrimary,
                                    ),
                                  ),
                                ],
                              ),
                            ),
                            if (estimatedRemaining != null)
                              Container(
                                padding: const EdgeInsets.symmetric(
                                  horizontal: 8,
                                  vertical: 4,
                                ),
                                decoration: BoxDecoration(
                                  color: AppColors.primaryContainer.withValues(
                                    alpha: 0.5,
                                  ),
                                  borderRadius: BorderRadius.circular(
                                    AppRadius.pill,
                                  ),
                                  border: Border.all(
                                    color: AppColors.primary.withValues(
                                      alpha: 0.2,
                                    ),
                                  ),
                                ),
                                child: Row(
                                  mainAxisSize: MainAxisSize.min,
                                  children: [
                                    const Icon(
                                      Icons.payments_outlined,
                                      size: 14,
                                      color: AppColors.primary,
                                    ),
                                    const SizedBox(width: 4),
                                    Text(
                                      formatPkr(estimatedRemaining),
                                      style: const TextStyle(
                                        fontSize: 11,
                                        fontWeight: FontWeight.w600,
                                        color: AppColors.primary,
                                      ),
                                    ),
                                  ],
                                ),
                              ),
                          ],
                        ),
                      ],
                    ),
                  ),

                  const SizedBox(height: AppSpacing.md),

                  // Section 1: Food Actions
                  Padding(
                    padding: const EdgeInsets.only(
                      left: AppSpacing.xs,
                      bottom: AppSpacing.xs,
                    ),
                    child: Text(
                      'FOOD ACTIONS',
                      style: AppTypography.labelSmall.copyWith(
                        color: AppColors.textSecondary,
                        letterSpacing: 1.1,
                        fontWeight: FontWeight.w700,
                      ),
                    ),
                  ),
                  ListTile(
                    shape: RoundedRectangleBorder(
                      borderRadius: BorderRadius.circular(AppRadius.md),
                    ),
                    leading: Container(
                      padding: const EdgeInsets.all(AppSpacing.sm),
                      decoration: BoxDecoration(
                        color: AppColors.consumed.withValues(alpha: 0.12),
                        shape: BoxShape.circle,
                      ),
                      child: const Icon(
                        Icons.check_circle_outline_rounded,
                        color: AppColors.consumed,
                        size: 22,
                      ),
                    ),
                    title: const Text(
                      'Mark as Consumed / Eaten',
                      style: TextStyle(fontWeight: FontWeight.w600),
                    ),
                    subtitle: const Text('Logs to stats as saved food'),
                    onTap: () async {
                      final messenger = _messenger();
                      Navigator.pop(ctx);
                      final qty = await _promptQuantityIfNeeded(
                        item,
                        'consumed',
                      );
                      if (qty == null) return;
                      await _processItemAction(
                        messenger,
                        item,
                        action: 'consumed',
                        quantity: qty,
                      );
                    },
                  ),
                  ListTile(
                    shape: RoundedRectangleBorder(
                      borderRadius: BorderRadius.circular(AppRadius.md),
                    ),
                    leading: Container(
                      padding: const EdgeInsets.all(AppSpacing.sm),
                      decoration: BoxDecoration(
                        color: AppColors.wasted.withValues(alpha: 0.12),
                        shape: BoxShape.circle,
                      ),
                      child: const Icon(
                        Icons.delete_outline_rounded,
                        color: AppColors.wasted,
                        size: 22,
                      ),
                    ),
                    title: const Text(
                      'Mark as Wasted / Discarded',
                      style: TextStyle(fontWeight: FontWeight.w600),
                    ),
                    subtitle: const Text('Logs to food waste statistics'),
                    onTap: () async {
                      final messenger = _messenger();
                      Navigator.pop(ctx);
                      if (item.quantity > 1) {
                        final qty = await _promptQuantityIfNeeded(
                          item,
                          'wasted',
                        );
                        if (qty == null) return;
                        await _processItemAction(
                          messenger,
                          item,
                          action: 'wasted',
                          quantity: qty,
                        );
                      } else {
                        final confirmed = await _confirmDiscardItem(
                          context,
                          item,
                        );
                        if (confirmed == true) {
                          await _processItemAction(
                            messenger,
                            item,
                            action: 'wasted',
                            quantity: 1,
                          );
                        }
                      }
                    },
                  ),

                  const Padding(
                    padding: EdgeInsets.symmetric(vertical: AppSpacing.xs),
                    child: Divider(height: 1, color: AppColors.cardBorder),
                  ),

                  // Section 2: Management
                  Padding(
                    padding: const EdgeInsets.only(
                      left: AppSpacing.xs,
                      top: AppSpacing.xs,
                      bottom: AppSpacing.xs,
                    ),
                    child: Text(
                      'PANTRY MANAGEMENT',
                      style: AppTypography.labelSmall.copyWith(
                        color: AppColors.textSecondary,
                        letterSpacing: 1.1,
                        fontWeight: FontWeight.w700,
                      ),
                    ),
                  ),
                  ListTile(
                    shape: RoundedRectangleBorder(
                      borderRadius: BorderRadius.circular(AppRadius.md),
                    ),
                    leading: Container(
                      padding: const EdgeInsets.all(AppSpacing.sm),
                      decoration: BoxDecoration(
                        color: AppColors.secondary.withValues(alpha: 0.12),
                        shape: BoxShape.circle,
                      ),
                      child: const Icon(
                        Icons.menu_book_rounded,
                        color: AppColors.secondary,
                        size: 22,
                      ),
                    ),
                    title: const Text(
                      'Find Recipes With This Ingredient',
                      style: TextStyle(fontWeight: FontWeight.w600),
                    ),
                    onTap: () {
                      Navigator.pop(ctx);
                      Navigator.push(
                        context,
                        MaterialPageRoute(
                          builder: (_) => RecipeScreen(
                            userId: widget.userId,
                            initialIngredient: item.name,
                          ),
                        ),
                      );
                    },
                  ),
                  ListTile(
                    shape: RoundedRectangleBorder(
                      borderRadius: BorderRadius.circular(AppRadius.md),
                    ),
                    leading: Container(
                      padding: const EdgeInsets.all(AppSpacing.sm),
                      decoration: BoxDecoration(
                        color: AppColors.primary.withValues(alpha: 0.12),
                        shape: BoxShape.circle,
                      ),
                      child: const Icon(
                        Icons.add_shopping_cart_rounded,
                        color: AppColors.primary,
                        size: 22,
                      ),
                    ),
                    title: const Text(
                      'Add to Shopping List',
                      style: TextStyle(fontWeight: FontWeight.w600),
                    ),
                    subtitle: const Text('Queue item to buy later'),
                    onTap: () async {
                      final messenger = _messenger();
                      final shoppingService = _shoppingService;
                      Navigator.pop(ctx);
                      try {
                        final added = await shoppingService.addOrMergeItem(
                          name: item.name,
                          category: item.category,
                          storageLocation: item.storageLocation,
                          quantity: 1,
                          source: ShoppingItem.sourcePantry,
                        );
                        messenger.showSnackBar(
                          SnackBar(
                            behavior: SnackBarBehavior.floating,
                            shape: RoundedRectangleBorder(
                              borderRadius: BorderRadius.circular(AppRadius.md),
                            ),
                            content: Text(
                              added.merged
                                  ? 'Updated "${added.item.name}" on Shopping List (Qty ${added.item.quantity})'
                                  : 'Added "${added.item.name}" to Shopping List',
                            ),
                          ),
                        );
                      } catch (e) {
                        messenger.showSnackBar(
                          SnackBar(
                            behavior: SnackBarBehavior.floating,
                            content: Text('Could not add to Shopping List: $e'),
                            backgroundColor: AppColors.expired,
                          ),
                        );
                      }
                    },
                  ),
                  ListTile(
                    shape: RoundedRectangleBorder(
                      borderRadius: BorderRadius.circular(AppRadius.md),
                    ),
                    leading: Container(
                      padding: const EdgeInsets.all(AppSpacing.sm),
                      decoration: BoxDecoration(
                        color: AppColors.textSecondary.withValues(alpha: 0.12),
                        shape: BoxShape.circle,
                      ),
                      child: const Icon(
                        Icons.edit_outlined,
                        color: AppColors.textSecondary,
                        size: 22,
                      ),
                    ),
                    title: const Text(
                      'Edit Item Details',
                      style: TextStyle(fontWeight: FontWeight.w600),
                    ),
                    onTap: () async {
                      final messenger = _messenger();
                      Navigator.pop(ctx);
                      final updateResult =
                          await Navigator.push<FoodUpdateResult?>(
                            context,
                            MaterialPageRoute(
                              builder: (_) => AddEditScreen(
                                item: item,
                                userId: widget.userId,
                              ),
                            ),
                          );
                      if (updateResult?.merged == true && mounted) {
                        messenger.showSnackBar(
                          SnackBar(
                            behavior: SnackBarBehavior.floating,
                            shape: RoundedRectangleBorder(
                              borderRadius: BorderRadius.circular(AppRadius.md),
                            ),
                            content: Text(
                              'Merged "${updateResult!.item.name}" with matching batch (Qty ${updateResult.item.quantity})',
                            ),
                            backgroundColor: AppColors.primary,
                          ),
                        );
                      }
                    },
                  ),

                  const Padding(
                    padding: EdgeInsets.symmetric(vertical: AppSpacing.xs),
                    child: Divider(height: 1, color: AppColors.cardBorder),
                  ),

                  // Section 3: Destructive
                  ListTile(
                    shape: RoundedRectangleBorder(
                      borderRadius: BorderRadius.circular(AppRadius.md),
                    ),
                    leading: Container(
                      padding: const EdgeInsets.all(AppSpacing.sm),
                      decoration: BoxDecoration(
                        color: AppColors.expired.withValues(alpha: 0.12),
                        shape: BoxShape.circle,
                      ),
                      child: const Icon(
                        Icons.delete_forever_outlined,
                        color: AppColors.expired,
                        size: 22,
                      ),
                    ),
                    title: const Text(
                      'Delete from Pantry',
                      style: TextStyle(
                        fontWeight: FontWeight.w600,
                        color: AppColors.expired,
                      ),
                    ),
                    subtitle: const Text(
                      'Permanently remove item (undoable for 5s)',
                    ),
                    onTap: () async {
                      final messenger = _messenger();
                      Navigator.pop(ctx);
                      final confirmed = await _confirmDeleteItem(context, item);
                      if (confirmed == true) {
                        await _deletePantryItem(messenger, item);
                      }
                    },
                  ),
                ],
              ),
            ),
          ),
        );
      },
    );
  }

  Future<void> _confirmLogout() async {
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: const Text('Logout?'),
        content: const Text('Are you sure you want to sign out of FreshTrack?'),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(ctx, false),
            child: const Text('Cancel'),
          ),
          FilledButton(
            onPressed: () => Navigator.pop(ctx, true),
            child: const Text('Logout'),
          ),
        ],
      ),
    );
    if (confirmed != true || !mounted) return;
    _messengerKey.currentState?.clearSnackBars();
    await _notificationService.cancelAll();
    if (!mounted) return;
    if (widget.onLogout != null) {
      widget.onLogout!();
    } else {
      await FirebaseAuth.instance.signOut();
    }
  }

  Future<void> _sendTestNotification() async {
    final messenger = _messenger();
    final result = await _notificationService.showTestNotification();
    if (!mounted) return;
    messenger.hideCurrentSnackBar();
    if (result.sent) {
      messenger.showSnackBar(
        SnackBar(
          content: const Text(
            'Test notification sent! Reminders trigger at 9:00 AM (3 days, 1 day, and day of expiry).',
          ),
          backgroundColor: AppColors.primary,
        ),
      );
    } else {
      messenger.showSnackBar(
        SnackBar(
          content: Text(
            result.errorMessage ?? 'Could not send test notification.',
          ),
          backgroundColor: result.permissionDenied
              ? AppColors.expiringSoon
              : AppColors.expired,
        ),
      );
    }
  }

  @override
  Widget build(BuildContext context) {
    return ScaffoldMessenger(
      key: _messengerKey,
      child: Scaffold(
        appBar: AppBar(
          titleSpacing: 16,
          title: Row(
            children: [
              Container(
                padding: const EdgeInsets.all(7),
                decoration: BoxDecoration(
                  color: AppColors.primaryContainer,
                  borderRadius: BorderRadius.circular(10),
                ),
                child: const Icon(
                  Icons.eco_rounded,
                  color: AppColors.primary,
                  size: 20,
                ),
              ),
              const SizedBox(width: 10),
              Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                mainAxisSize: MainAxisSize.min,
                children: [
                  const Text(
                    'FreshTrack',
                    style: TextStyle(
                      fontSize: 18,
                      fontWeight: FontWeight.w800,
                      color: AppColors.primary,
                      letterSpacing: -0.3,
                    ),
                  ),
                  Text(
                    'Pantry Inventory',
                    style: TextStyle(
                      fontSize: 12,
                      color: AppColors.textSecondary,
                      fontWeight: FontWeight.w500,
                    ),
                  ),
                ],
              ),
            ],
          ),
          actions: [
            IconButton(
              tooltip: 'Send test notification',
              icon: const Icon(Icons.notification_add_outlined),
              onPressed: _sendTestNotification,
            ),
            IconButton(
              tooltip: 'Logout',
              icon: const Icon(Icons.logout_rounded),
              onPressed: _confirmLogout,
            ),
          ],
        ),
        floatingActionButton: FloatingActionButton.extended(
          onPressed: () => Navigator.push(
            context,
            MaterialPageRoute(
              builder: (_) => AddEditScreen(userId: widget.userId),
            ),
          ),
          icon: const Icon(Icons.add),
          label: const Text('Add item'),
        ),
        body: StreamBuilder<List<FoodItem>>(
          stream: _itemsStream,
          builder: (context, snapshot) {
            if (snapshot.hasError) {
              return Center(
                child: Padding(
                  padding: const EdgeInsets.all(24),
                  child: Text('Error: ${snapshot.error}'),
                ),
              );
            }
            if (!snapshot.hasData) {
              return const Center(child: CircularProgressIndicator());
            }

            final allItems = snapshot.data!;
            final referenceNow = _now();
            WidgetsBinding.instance.addPostFrameCallback((_) {
              if (!mounted) return;
              _notificationService.syncWithPantryItems(
                allItems,
                now: referenceNow,
              );
            });

            if (allItems.isEmpty) {
              return Center(
                child: Padding(
                  padding: const EdgeInsets.all(32),
                  child: Column(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      Container(
                        width: 84,
                        height: 84,
                        decoration: BoxDecoration(
                          color: AppColors.primaryContainer,
                          shape: BoxShape.circle,
                        ),
                        child: const Icon(
                          Icons.inventory_2_outlined,
                          size: 40,
                          color: AppColors.primary,
                        ),
                      ),
                      const SizedBox(height: 18),
                      Text(
                        'No food items yet.',
                        style: AppTypography.titleLarge.copyWith(
                          fontWeight: FontWeight.bold,
                        ),
                        textAlign: TextAlign.center,
                      ),
                      const SizedBox(height: 8),
                      Text(
                        'Tap "Add item" to start.',
                        textAlign: TextAlign.center,
                        style: AppTypography.bodyMedium.copyWith(
                          color: AppColors.textSecondary,
                        ),
                      ),
                      const SizedBox(height: 20),
                      FilledButton.icon(
                        onPressed: () => Navigator.push(
                          context,
                          MaterialPageRoute(
                            builder: (_) =>
                                AddEditScreen(userId: widget.userId),
                          ),
                        ),
                        icon: const Icon(Icons.add_rounded),
                        label: const Text('Add item'),
                      ),
                    ],
                  ),
                ),
              );
            }

            final expirySummary = ExpirySummary.fromItems(
              allItems,
              referenceNow: referenceNow,
            );
            final bannerMessage = expirySummary.alertBannerMessage;
            final locationCounts = <String, int>{
              for (final loc in FoodItem.storageLocations)
                loc: allItems.where((i) => i.storageLocation == loc).length,
            };

            // Filter by selected status level, storage location, and search
            final normalizedQuery = _searchQuery.toLowerCase();
            final filteredItems = allItems.where((item) {
              final matchesFilter =
                  _selectedLevel == null ||
                  item.alertLevelAt(referenceNow) == _selectedLevel;
              final matchesLocation =
                  _selectedLocation == 'All' ||
                  item.storageLocation == _selectedLocation;
              final matchesSearch =
                  normalizedQuery.isEmpty ||
                  item.name.toLowerCase().contains(normalizedQuery) ||
                  item.category.toLowerCase().contains(normalizedQuery) ||
                  item.storageLocation.toLowerCase().contains(normalizedQuery);
              return matchesFilter && matchesLocation && matchesSearch;
            }).toList();

            return Column(
              children: [
                // Expiry Reminder Banner (Displays active alert counts together)
                if (bannerMessage != null)
                  Builder(
                    builder: (context) {
                      final bannerColor = _bannerColor(expirySummary);
                      return InkWell(
                        onTap: () {
                          // Tap banner to focus on the highest urgency level
                          setState(() {
                            if (expirySummary.expiredCount > 0) {
                              _selectedLevel = ExpiryAlertLevel.expired;
                            } else if (expirySummary.expiresTodayCount > 0) {
                              _selectedLevel = ExpiryAlertLevel.expiresToday;
                            } else if (expirySummary.urgentCount > 0) {
                              _selectedLevel = ExpiryAlertLevel.urgent;
                            } else if (expirySummary.expiringSoonCount > 0) {
                              _selectedLevel = ExpiryAlertLevel.expiringSoon;
                            }
                          });
                        },
                        borderRadius: BorderRadius.circular(AppRadius.lg),
                        child: Container(
                          margin: const EdgeInsets.fromLTRB(16, 6, 16, 6),
                          padding: const EdgeInsets.symmetric(
                            horizontal: 14,
                            vertical: 10,
                          ),
                          decoration: BoxDecoration(
                            color: bannerColor.withValues(alpha: 0.10),
                            borderRadius: BorderRadius.circular(AppRadius.lg),
                            border: Border.all(
                              color: bannerColor.withValues(alpha: 0.35),
                              width: 1.2,
                            ),
                          ),
                          child: Row(
                            children: [
                              Container(
                                padding: const EdgeInsets.all(6),
                                decoration: BoxDecoration(
                                  color: bannerColor.withValues(alpha: 0.16),
                                  shape: BoxShape.circle,
                                ),
                                child: Icon(
                                  _bannerIcon(expirySummary),
                                  color: bannerColor,
                                  size: 18,
                                ),
                              ),
                              const SizedBox(width: 10),
                              Expanded(
                                child: Text(
                                  bannerMessage,
                                  style: TextStyle(
                                    fontSize: 13,
                                    fontWeight: FontWeight.w600,
                                    color: bannerColor,
                                    height: 1.35,
                                  ),
                                ),
                              ),
                              Icon(
                                Icons.chevron_right_rounded,
                                color: bannerColor.withValues(alpha: 0.7),
                                size: 18,
                              ),
                            ],
                          ),
                        ),
                      );
                    },
                  ),

                // Non-overlapping Summary Grid (Tap a box to filter!)
                Padding(
                  padding: const EdgeInsets.fromLTRB(16, 4, 16, 4),
                  child: Column(
                    children: [
                      Row(
                        children: [
                          _SummaryBox(
                            label: 'All',
                            count: allItems.length,
                            color: AppColors.primary,
                            isSelected: _selectedLevel == null,
                            onTap: () => setState(() => _selectedLevel = null),
                          ),
                          const SizedBox(width: 8),
                          _SummaryBox(
                            label: 'Normal',
                            count: expirySummary.normalCount,
                            color: _alertColor(ExpiryAlertLevel.normal),
                            isSelected:
                                _selectedLevel == ExpiryAlertLevel.normal,
                            onTap: () => setState(
                              () => _selectedLevel = ExpiryAlertLevel.normal,
                            ),
                          ),
                          const SizedBox(width: 8),
                          _SummaryBox(
                            label: 'Expiring Soon',
                            count: expirySummary.expiringSoonCount,
                            color: _alertColor(ExpiryAlertLevel.expiringSoon),
                            isSelected:
                                _selectedLevel == ExpiryAlertLevel.expiringSoon,
                            onTap: () => setState(
                              () => _selectedLevel =
                                  ExpiryAlertLevel.expiringSoon,
                            ),
                          ),
                        ],
                      ),
                      const SizedBox(height: 8),
                      Row(
                        children: [
                          _SummaryBox(
                            label: 'Urgent',
                            count: expirySummary.urgentCount,
                            color: _alertColor(ExpiryAlertLevel.urgent),
                            isSelected:
                                _selectedLevel == ExpiryAlertLevel.urgent,
                            onTap: () => setState(
                              () => _selectedLevel = ExpiryAlertLevel.urgent,
                            ),
                          ),
                          const SizedBox(width: 8),
                          _SummaryBox(
                            label: 'Expires Today',
                            count: expirySummary.expiresTodayCount,
                            color: _alertColor(ExpiryAlertLevel.expiresToday),
                            isSelected:
                                _selectedLevel == ExpiryAlertLevel.expiresToday,
                            onTap: () => setState(
                              () => _selectedLevel =
                                  ExpiryAlertLevel.expiresToday,
                            ),
                          ),
                          const SizedBox(width: 8),
                          _SummaryBox(
                            label: 'Expired',
                            count: expirySummary.expiredCount,
                            color: _alertColor(ExpiryAlertLevel.expired),
                            isSelected:
                                _selectedLevel == ExpiryAlertLevel.expired,
                            onTap: () => setState(
                              () => _selectedLevel = ExpiryAlertLevel.expired,
                            ),
                          ),
                        ],
                      ),
                    ],
                  ),
                ),

                // Search field
                Padding(
                  padding: const EdgeInsets.fromLTRB(16, 6, 16, 6),
                  child: TextField(
                    controller: _searchController,
                    decoration: InputDecoration(
                      hintText: 'Search pantry items, categories...',
                      prefixIcon: const Icon(
                        Icons.search_rounded,
                        size: 20,
                        color: AppColors.textSecondary,
                      ),
                      suffixIcon: _searchQuery.isNotEmpty
                          ? IconButton(
                              icon: const Icon(
                                Icons.clear_rounded,
                                size: 18,
                                color: AppColors.textSecondary,
                              ),
                              onPressed: () {
                                _searchController.clear();
                                setState(() => _searchQuery = '');
                              },
                            )
                          : null,
                      isDense: true,
                      contentPadding: const EdgeInsets.symmetric(
                        vertical: 10,
                        horizontal: 14,
                      ),
                    ),
                    onChanged: (val) =>
                        setState(() => _searchQuery = val.trim()),
                  ),
                ),

                // Storage location filter chips
                SizedBox(
                  height: 40,
                  child: ListView(
                    scrollDirection: Axis.horizontal,
                    padding: const EdgeInsets.symmetric(horizontal: 16),
                    children: [
                      Padding(
                        padding: const EdgeInsets.only(right: 6),
                        child: ChoiceChip(
                          showCheckmark: false,
                          visualDensity: VisualDensity.compact,
                          materialTapTargetSize:
                              MaterialTapTargetSize.shrinkWrap,
                          labelPadding: const EdgeInsets.symmetric(
                            horizontal: 6,
                          ),
                          label: Text(
                            'All (${allItems.length})',
                            style: const TextStyle(fontSize: 12),
                          ),
                          selected: _selectedLocation == 'All',
                          onSelected: (_) =>
                              setState(() => _selectedLocation = 'All'),
                        ),
                      ),
                      ...FoodItem.storageLocations.map((location) {
                        final count = locationCounts[location] ?? 0;
                        return Padding(
                          padding: const EdgeInsets.only(right: 6),
                          child: ChoiceChip(
                            showCheckmark: false,
                            visualDensity: VisualDensity.compact,
                            materialTapTargetSize:
                                MaterialTapTargetSize.shrinkWrap,
                            labelPadding: const EdgeInsets.symmetric(
                              horizontal: 4,
                            ),
                            avatar: Icon(_locationIcon(location), size: 15),
                            label: Text(
                              '$location ($count)',
                              style: const TextStyle(fontSize: 12),
                            ),
                            selected: _selectedLocation == location,
                            onSelected: (_) =>
                                setState(() => _selectedLocation = location),
                          ),
                        );
                      }),
                    ],
                  ),
                ),
                const SizedBox(height: 6),

                // Food items list
                Expanded(
                  child: filteredItems.isEmpty
                      ? Center(
                          child: Padding(
                            padding: const EdgeInsets.all(24),
                            child: Text(
                              _emptyFilterMessage(),
                              style: const TextStyle(
                                color: AppColors.textTertiary,
                              ),
                              textAlign: TextAlign.center,
                            ),
                          ),
                        )
                      : ListView.builder(
                          padding: const EdgeInsets.fromLTRB(16, 2, 16, 90),
                          itemCount: filteredItems.length,
                          itemBuilder: (context, index) {
                            final item = filteredItems[index];
                            final level = item.alertLevelAt(referenceNow);
                            final statusLabel = item.statusAt(referenceNow);
                            final daysText = item.daysLeftTextAt(referenceNow);
                            final color = _alertColor(level);

                            return Padding(
                              padding: const EdgeInsets.only(bottom: 8),
                              child: Dismissible(
                                key: ValueKey(item.id),
                                direction: DismissDirection.horizontal,
                                // Swipe right to consume
                                background: Container(
                                  decoration: BoxDecoration(
                                    color: AppColors.consumed,
                                    borderRadius: BorderRadius.circular(
                                      AppRadius.lg,
                                    ),
                                  ),
                                  alignment: Alignment.centerLeft,
                                  padding: const EdgeInsets.only(left: 20),
                                  child: const Row(
                                    children: [
                                      Icon(
                                        Icons.check_rounded,
                                        color: Colors.white,
                                      ),
                                      SizedBox(width: 8),
                                      Text(
                                        'CONSUMED',
                                        style: TextStyle(
                                          color: Colors.white,
                                          fontWeight: FontWeight.bold,
                                        ),
                                      ),
                                    ],
                                  ),
                                ),
                                // Swipe left to discard
                                secondaryBackground: Container(
                                  decoration: BoxDecoration(
                                    color: AppColors.wasted,
                                    borderRadius: BorderRadius.circular(
                                      AppRadius.lg,
                                    ),
                                  ),
                                  alignment: Alignment.centerRight,
                                  padding: const EdgeInsets.only(right: 20),
                                  child: const Row(
                                    mainAxisAlignment: MainAxisAlignment.end,
                                    children: [
                                      Text(
                                        'WASTED',
                                        style: TextStyle(
                                          color: Colors.white,
                                          fontWeight: FontWeight.bold,
                                        ),
                                      ),
                                      SizedBox(width: 8),
                                      Icon(
                                        Icons.delete_rounded,
                                        color: Colors.white,
                                      ),
                                    ],
                                  ),
                                ),
                                confirmDismiss: (direction) async {
                                  final messenger = _messenger();
                                  final action =
                                      direction == DismissDirection.startToEnd
                                      ? 'consumed'
                                      : 'wasted';
                                  final qty = await _promptQuantityIfNeeded(
                                    item,
                                    action,
                                  );
                                  if (qty == null) return false;
                                  return _processItemAction(
                                    messenger,
                                    item,
                                    action: action,
                                    quantity: qty,
                                  );
                                },
                                child: InkWell(
                                  onTap: () =>
                                      _showItemActionSheet(context, item),
                                  borderRadius: BorderRadius.circular(
                                    AppRadius.lg,
                                  ),
                                  child: Container(
                                    padding: const EdgeInsets.all(12),
                                    decoration: BoxDecoration(
                                      color: AppColors.surface,
                                      borderRadius: BorderRadius.circular(
                                        AppRadius.lg,
                                      ),
                                      border: Border.all(
                                        color:
                                            (level == ExpiryAlertLevel.urgent ||
                                                level ==
                                                    ExpiryAlertLevel
                                                        .expiresToday ||
                                                level ==
                                                    ExpiryAlertLevel.expired)
                                            ? color.withValues(alpha: 0.35)
                                            : AppColors.cardBorder,
                                        width:
                                            (level == ExpiryAlertLevel.urgent ||
                                                level ==
                                                    ExpiryAlertLevel
                                                        .expiresToday)
                                            ? 1.4
                                            : 1.0,
                                      ),
                                    ),
                                    child: Row(
                                      children: [
                                        // Leading Alert Avatar
                                        Container(
                                          width: 44,
                                          height: 44,
                                          decoration: BoxDecoration(
                                            color: color.withValues(
                                              alpha:
                                                  level ==
                                                      ExpiryAlertLevel.normal
                                                  ? 0.10
                                                  : 0.16,
                                            ),
                                            borderRadius: BorderRadius.circular(
                                              AppRadius.md,
                                            ),
                                          ),
                                          child: Icon(
                                            _alertIcon(level),
                                            color: color,
                                            size: 22,
                                          ),
                                        ),
                                        const SizedBox(width: 12),

                                        // Item Details Column
                                        Expanded(
                                          child: Column(
                                            crossAxisAlignment:
                                                CrossAxisAlignment.start,
                                            children: [
                                              Row(
                                                children: [
                                                  Expanded(
                                                    child: Text(
                                                      item.name,
                                                      maxLines: 1,
                                                      overflow:
                                                          TextOverflow.ellipsis,
                                                      style: AppTypography
                                                          .titleMedium
                                                          .copyWith(
                                                            fontWeight:
                                                                FontWeight.w700,
                                                          ),
                                                    ),
                                                  ),
                                                  const SizedBox(width: 6),
                                                  Container(
                                                    padding:
                                                        const EdgeInsets.symmetric(
                                                          horizontal: 6,
                                                          vertical: 2,
                                                        ),
                                                    decoration: BoxDecoration(
                                                      color: AppColors
                                                          .surfaceVariant,
                                                      borderRadius:
                                                          BorderRadius.circular(
                                                            6,
                                                          ),
                                                    ),
                                                    child: Text(
                                                      'Qty ${item.quantity}',
                                                      style: const TextStyle(
                                                        fontSize: 11,
                                                        fontWeight:
                                                            FontWeight.w600,
                                                        color: AppColors
                                                            .textSecondary,
                                                      ),
                                                    ),
                                                  ),
                                                ],
                                              ),
                                              const SizedBox(height: 3),
                                              Row(
                                                children: [
                                                  Text(
                                                    item.category,
                                                    style: AppTypography
                                                        .bodySmall
                                                        .copyWith(
                                                          color: AppColors
                                                              .textSecondary,
                                                        ),
                                                  ),
                                                  if (item.remainingEstimatedValue !=
                                                      null) ...[
                                                    Text(
                                                      ' • ${formatPkr(item.remainingEstimatedValue!)}',
                                                      style: AppTypography
                                                          .bodySmall
                                                          .copyWith(
                                                            color: AppColors
                                                                .secondary,
                                                            fontWeight:
                                                                FontWeight.w600,
                                                          ),
                                                    ),
                                                  ],
                                                ],
                                              ),
                                              const SizedBox(height: 4),
                                              Row(
                                                children: [
                                                  Container(
                                                    padding:
                                                        const EdgeInsets.symmetric(
                                                          horizontal: 7,
                                                          vertical: 2,
                                                        ),
                                                    decoration: BoxDecoration(
                                                      color: _locationColor(
                                                        item.storageLocation,
                                                      ).withValues(alpha: 0.12),
                                                      borderRadius:
                                                          BorderRadius.circular(
                                                            10,
                                                          ),
                                                    ),
                                                    child: Row(
                                                      mainAxisSize:
                                                          MainAxisSize.min,
                                                      children: [
                                                        Icon(
                                                          _locationIcon(
                                                            item.storageLocation,
                                                          ),
                                                          size: 12,
                                                          color: _locationColor(
                                                            item.storageLocation,
                                                          ),
                                                        ),
                                                        const SizedBox(
                                                          width: 3,
                                                        ),
                                                        Text(
                                                          item.storageLocation,
                                                          style: TextStyle(
                                                            fontSize: 11,
                                                            fontWeight:
                                                                FontWeight.w600,
                                                            color: _locationColor(
                                                              item.storageLocation,
                                                            ),
                                                          ),
                                                        ),
                                                      ],
                                                    ),
                                                  ),
                                                  const SizedBox(width: 8),
                                                  Text(
                                                    'Expires: ${item.expiryText}',
                                                    style: AppTypography
                                                        .bodySmall
                                                        .copyWith(
                                                          color: AppColors
                                                              .textTertiary,
                                                          fontSize: 11,
                                                        ),
                                                  ),
                                                ],
                                              ),
                                            ],
                                          ),
                                        ),

                                        const SizedBox(width: 8),
                                        // Trailing Expiry Status Pill
                                        _buildExpiryTrailing(
                                          context,
                                          level: level,
                                          statusLabel: statusLabel,
                                          daysText: daysText,
                                          color: color,
                                        ),
                                      ],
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
        ),
      ),
    );
  }

  Widget _buildExpiryTrailing(
    BuildContext context, {
    required ExpiryAlertLevel level,
    required String statusLabel,
    required String daysText,
    required Color color,
  }) {
    switch (level) {
      case ExpiryAlertLevel.normal:
        return Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.end,
          children: [
            Text(
              statusLabel,
              style: TextStyle(
                color: color,
                fontWeight: FontWeight.w700,
                fontSize: 12,
              ),
            ),
            Text(
              daysText,
              style: const TextStyle(
                color: AppColors.textTertiary,
                fontSize: 11,
              ),
            ),
          ],
        );
      case ExpiryAlertLevel.expiresToday:
        return Container(
          padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 6),
          decoration: BoxDecoration(
            color: color,
            borderRadius: BorderRadius.circular(20),
          ),
          child: Row(
            mainAxisSize: MainAxisSize.min,
            children: [
              const Icon(
                Icons.priority_high_rounded,
                size: 14,
                color: Colors.white,
              ),
              const SizedBox(width: 2),
              Text(
                statusLabel,
                style: const TextStyle(
                  color: Colors.white,
                  fontWeight: FontWeight.bold,
                  fontSize: 11,
                ),
              ),
            ],
          ),
        );
      case ExpiryAlertLevel.expiringSoon:
      case ExpiryAlertLevel.urgent:
      case ExpiryAlertLevel.expired:
        final isUrgent = level == ExpiryAlertLevel.urgent;
        return Container(
          padding: const EdgeInsets.symmetric(horizontal: 9, vertical: 5),
          decoration: BoxDecoration(
            color: color.withValues(alpha: isUrgent ? 0.16 : 0.10),
            borderRadius: BorderRadius.circular(20),
            border: Border.all(color: color, width: isUrgent ? 1.4 : 1.0),
          ),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              Text(
                statusLabel,
                style: TextStyle(
                  color: color,
                  fontWeight: FontWeight.bold,
                  fontSize: 11,
                ),
              ),
              Text(
                daysText,
                style: TextStyle(
                  color: color,
                  fontSize: 10,
                  fontWeight: isUrgent ? FontWeight.w600 : FontWeight.normal,
                ),
              ),
            ],
          ),
        );
    }
  }
}

class _SummaryBox extends StatelessWidget {
  final String label;
  final int count;
  final Color color;
  final bool isSelected;
  final VoidCallback onTap;

  const _SummaryBox({
    required this.label,
    required this.count,
    required this.color,
    this.isSelected = false,
    required this.onTap,
  });

  @override
  Widget build(BuildContext context) {
    return Expanded(
      child: InkWell(
        onTap: onTap,
        borderRadius: BorderRadius.circular(AppRadius.md),
        child: Container(
          padding: const EdgeInsets.symmetric(vertical: 8, horizontal: 4),
          decoration: BoxDecoration(
            color: isSelected
                ? color.withValues(alpha: 0.16)
                : AppColors.surface,
            borderRadius: BorderRadius.circular(AppRadius.md),
            border: Border.all(
              color: isSelected ? color : AppColors.cardBorder,
              width: isSelected ? 1.8 : 1.0,
            ),
          ),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              Text(
                '$count',
                style: TextStyle(
                  fontSize: 18,
                  fontWeight: FontWeight.w800,
                  color: isSelected ? color : AppColors.textPrimary,
                ),
              ),
              const SizedBox(height: 2),
              FittedBox(
                fit: BoxFit.scaleDown,
                child: Text(
                  label,
                  maxLines: 1,
                  style: TextStyle(
                    color: isSelected ? color : AppColors.textSecondary,
                    fontWeight: isSelected ? FontWeight.bold : FontWeight.w600,
                    fontSize: 11,
                  ),
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

class QuantityActionDialog extends StatefulWidget {
  final FoodItem item;
  final String action; // 'consumed' | 'wasted'

  const QuantityActionDialog({
    super.key,
    required this.item,
    required this.action,
  });

  @override
  State<QuantityActionDialog> createState() => _QuantityActionDialogState();
}

class _QuantityActionDialogState extends State<QuantityActionDialog> {
  late final TextEditingController _controller;

  @override
  void initState() {
    super.initState();
    _controller = TextEditingController(text: '1');
  }

  @override
  void dispose() {
    _controller.dispose();
    super.dispose();
  }

  int? get _parsedQuantity => int.tryParse(_controller.text.trim());

  bool get _isValid {
    final qty = _parsedQuantity;
    return qty != null && qty >= 1 && qty <= widget.item.quantity;
  }

  String? get _validationError {
    final raw = _controller.text.trim();
    if (raw.isEmpty) {
      return 'Enter 1 to ${widget.item.quantity}';
    }
    final qty = int.tryParse(raw);
    if (qty == null || qty < 1) {
      return 'Quantity must be at least 1';
    }
    if (qty > widget.item.quantity) {
      return 'Cannot exceed available stock (${widget.item.quantity})';
    }
    return null;
  }

  void _setQuantity(int next) {
    final clamped = next.clamp(1, widget.item.quantity);
    _controller.value = TextEditingValue(
      text: '$clamped',
      selection: TextSelection.collapsed(offset: '$clamped'.length),
    );
    setState(() {});
  }

  @override
  Widget build(BuildContext context) {
    final isConsumed = widget.action == 'consumed';
    final maxQty = widget.item.quantity;
    final currentQty = _parsedQuantity;
    final previewValue = _isValid
        ? widget.item.proportionalValueFor(currentQty!)
        : null;
    final accentColor = isConsumed ? AppColors.consumed : AppColors.wasted;

    return AlertDialog(
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(AppRadius.lg),
      ),
      title: Row(
        children: [
          Container(
            padding: const EdgeInsets.all(AppSpacing.xs + 2),
            decoration: BoxDecoration(
              color: accentColor.withValues(alpha: 0.14),
              shape: BoxShape.circle,
            ),
            child: Icon(
              isConsumed
                  ? Icons.check_circle_outline_rounded
                  : Icons.delete_outline_rounded,
              color: accentColor,
              size: 22,
            ),
          ),
          const SizedBox(width: AppSpacing.sm + 2),
          Expanded(
            child: Text(
              isConsumed
                  ? 'Consume ${widget.item.name}'
                  : 'Discard ${widget.item.name}',
              overflow: TextOverflow.ellipsis,
              style: AppTypography.titleMedium.copyWith(
                fontWeight: FontWeight.bold,
              ),
            ),
          ),
        ],
      ),
      content: SingleChildScrollView(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Container(
              padding: const EdgeInsets.all(AppSpacing.md),
              decoration: BoxDecoration(
                color: AppColors.surfaceVariant.withValues(alpha: 0.45),
                borderRadius: BorderRadius.circular(AppRadius.md),
                border: Border.all(color: AppColors.cardBorder),
              ),
              child: Column(
                children: [
                  Row(
                    mainAxisAlignment: MainAxisAlignment.spaceBetween,
                    children: [
                      Text(
                        'Available: $maxQty',
                        style: AppTypography.bodyMedium.copyWith(
                          fontWeight: FontWeight.w600,
                          color: AppColors.textSecondary,
                        ),
                      ),
                      TextButton(
                        style: TextButton.styleFrom(
                          padding: const EdgeInsets.symmetric(
                            horizontal: 8,
                            vertical: 4,
                          ),
                          minimumSize: Size.zero,
                          tapTargetSize: MaterialTapTargetSize.shrinkWrap,
                        ),
                        onPressed: currentQty == maxQty
                            ? null
                            : () => _setQuantity(maxQty),
                        child: Text(
                          'All ($maxQty)',
                          style: TextStyle(
                            color: currentQty == maxQty
                                ? AppColors.textSecondary.withValues(alpha: 0.5)
                                : AppColors.primary,
                            fontWeight: FontWeight.bold,
                          ),
                        ),
                      ),
                    ],
                  ),
                  const SizedBox(height: AppSpacing.md),
                  Row(
                    mainAxisAlignment: MainAxisAlignment.center,
                    children: [
                      IconButton(
                        tooltip: 'Decrease quantity',
                        onPressed: (currentQty != null && currentQty > 1)
                            ? () => _setQuantity(currentQty - 1)
                            : null,
                        icon: const Icon(Icons.remove_circle_outline_rounded),
                        color: AppColors.primary,
                        iconSize: 32,
                      ),
                      const SizedBox(width: AppSpacing.sm),
                      SizedBox(
                        width: 92,
                        child: TextField(
                          controller: _controller,
                          keyboardType: TextInputType.number,
                          textAlign: TextAlign.center,
                          style: AppTypography.headlineSmall.copyWith(
                            fontWeight: FontWeight.bold,
                            color: AppColors.textPrimary,
                          ),
                          inputFormatters: [
                            FilteringTextInputFormatter.digitsOnly,
                          ],
                          decoration: InputDecoration(
                            isDense: true,
                            contentPadding: const EdgeInsets.symmetric(
                              horizontal: 8,
                              vertical: 10,
                            ),
                            filled: true,
                            fillColor: AppColors.surface,
                            border: OutlineInputBorder(
                              borderRadius: BorderRadius.circular(AppRadius.sm),
                              borderSide: const BorderSide(
                                color: AppColors.cardBorder,
                              ),
                            ),
                            enabledBorder: OutlineInputBorder(
                              borderRadius: BorderRadius.circular(AppRadius.sm),
                              borderSide: const BorderSide(
                                color: AppColors.cardBorder,
                              ),
                            ),
                            focusedBorder: OutlineInputBorder(
                              borderRadius: BorderRadius.circular(AppRadius.sm),
                              borderSide: BorderSide(
                                color: accentColor,
                                width: 1.5,
                              ),
                            ),
                          ),
                          onChanged: (_) => setState(() {}),
                        ),
                      ),
                      const SizedBox(width: AppSpacing.sm),
                      IconButton(
                        tooltip: 'Increase quantity',
                        onPressed: (currentQty == null || currentQty < maxQty)
                            ? () => _setQuantity((currentQty ?? 0) + 1)
                            : null,
                        icon: const Icon(Icons.add_circle_outline_rounded),
                        color: AppColors.primary,
                        iconSize: 32,
                      ),
                    ],
                  ),
                ],
              ),
            ),
            if (_validationError != null) ...[
              const SizedBox(height: AppSpacing.sm),
              Row(
                children: [
                  const Icon(
                    Icons.error_outline_rounded,
                    size: 14,
                    color: AppColors.expired,
                  ),
                  const SizedBox(width: 4),
                  Expanded(
                    child: Text(
                      _validationError!,
                      style: const TextStyle(
                        color: AppColors.expired,
                        fontSize: 12,
                        fontWeight: FontWeight.w500,
                      ),
                    ),
                  ),
                ],
              ),
            ],
            if (previewValue != null) ...[
              const SizedBox(height: AppSpacing.md),
              Container(
                width: double.infinity,
                padding: const EdgeInsets.symmetric(
                  horizontal: AppSpacing.md,
                  vertical: AppSpacing.sm,
                ),
                decoration: BoxDecoration(
                  color: accentColor.withValues(alpha: 0.08),
                  borderRadius: BorderRadius.circular(AppRadius.sm),
                  border: Border.all(
                    color: accentColor.withValues(alpha: 0.25),
                  ),
                ),
                child: Row(
                  children: [
                    Icon(
                      isConsumed
                          ? Icons.savings_outlined
                          : Icons.trending_down_rounded,
                      size: 18,
                      color: accentColor,
                    ),
                    const SizedBox(width: 8),
                    Expanded(
                      child: Text(
                        isConsumed
                            ? 'Estimated value consumed: ${formatPkr(previewValue)}'
                            : 'Estimated waste cost: ${formatPkr(previewValue)}',
                        style: TextStyle(
                          color: accentColor,
                          fontWeight: FontWeight.w600,
                          fontSize: 12,
                        ),
                      ),
                    ),
                  ],
                ),
              ),
            ],
          ],
        ),
      ),
      actions: [
        TextButton(
          onPressed: () => Navigator.pop(context),
          child: const Text('Cancel'),
        ),
        FilledButton(
          style: FilledButton.styleFrom(
            backgroundColor: accentColor,
            foregroundColor: Colors.white,
            shape: RoundedRectangleBorder(
              borderRadius: BorderRadius.circular(AppRadius.sm),
            ),
          ),
          onPressed: _isValid ? () => Navigator.pop(context, currentQty) : null,
          child: Text(isConsumed ? 'Consume' : 'Discard'),
        ),
      ],
    );
  }
}
