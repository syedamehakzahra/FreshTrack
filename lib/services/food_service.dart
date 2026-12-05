import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:firebase_auth/firebase_auth.dart';
import 'package:flutter/foundation.dart';

import '../models/food_item.dart';
import '../models/waste_log.dart';
import '../utils/price_formatter.dart';
import 'notification_service.dart';
import 'pantry_store.dart';

class ItemActionResult {
  final String action; // 'consumed' | 'wasted'
  final int processedQuantity;
  final int remainingQuantity;
  final bool deleted;
  final double? financialValue;
  final String? wasteLogId;

  const ItemActionResult({
    required this.action,
    required this.processedQuantity,
    required this.remainingQuantity,
    required this.deleted,
    required this.financialValue,
    this.wasteLogId,
  });
}

class PantryUndoContext {
  final String undoId;
  final String action; // 'consumed' | 'wasted' | 'deleted'
  final FoodItem originalItem;
  final int processedQuantity;
  final String? wasteLogId;
  final DateTime actionTimestamp;
  bool isExecuted;

  PantryUndoContext({
    required this.undoId,
    required this.action,
    required this.originalItem,
    required this.processedQuantity,
    this.wasteLogId,
    required this.actionTimestamp,
    this.isExecuted = false,
  });

  bool isExpired(
    DateTime now, {
    Duration timeout = const Duration(seconds: 5),
  }) {
    return now.difference(actionTimestamp) > timeout;
  }
}

class FoodUpdateResult {
  final FoodItem item;
  final bool merged;

  const FoodUpdateResult({required this.item, required this.merged});
}

class ActionTransitionPlan {
  final int nextRemainingQuantity;
  final bool shouldDeleteItem;
  final int resolvedOriginalQuantity;
  final bool shouldBackfillOriginalQuantity;
  final WasteLog log;

  const ActionTransitionPlan({
    required this.nextRemainingQuantity,
    required this.shouldDeleteItem,
    required this.resolvedOriginalQuantity,
    required this.shouldBackfillOriginalQuantity,
    required this.log,
  });
}

class FoodService {
  final String? userId;
  final PantryStore? _storeOverride;
  final NotificationService _notifications;

  FoodService({
    this.userId,
    PantryStore? store,
    NotificationService? notifications,
  }) : _storeOverride = store,
       _notifications = notifications ?? NotificationService.instance;

  PantryStore get _store => _storeOverride ?? FirestorePantryStore();

  String _requireUid() {
    final uid = userId ?? FirebaseAuth.instance.currentUser?.uid;
    if (uid == null) {
      throw StateError('No user logged in');
    }
    return uid;
  }

  // Each user has their own list: users/{userId}/items
  CollectionReference<Map<String, dynamic>> get _items {
    return FirebaseFirestore.instance
        .collection('users')
        .doc(_requireUid())
        .collection('items');
  }

  Stream<List<FoodItem>> streamItems() {
    return _items
        .orderBy('expiryDate')
        .snapshots()
        .map((snap) => snap.docs.map(FoodItem.fromDoc).toList());
  }

  static FoodItem? findMatchingLegacyItem({
    required List<FoodItem> pantryItems,
    required String name,
    required String category,
    required String storageLocation,
    required DateTime expiryDate,
    required double? totalPrice,
    required String excludeId,
  }) {
    for (final existing in pantryItems) {
      if (existing.id.isEmpty || existing.id == excludeId) continue;
      if (FoodItem.matchesAttributes(
        candidate: existing,
        name: name,
        category: category,
        storageLocation: storageLocation,
        expiryDate: expiryDate,
        totalPrice: totalPrice,
      )) {
        return existing;
      }
    }
    return null;
  }

  /// Adds a Pantry item transactionally using a deterministic batch key so
  /// concurrent direct additions and Shopping List restocks merge safely
  /// without creating duplicate Pantry entries. Preserves incompatible entries
  /// separately and permits manual past expiry dates.
  Future<void> addItem(FoodItem item) async {
    if (item.quantity < 1) {
      throw ArgumentError.value(
        item.quantity,
        'quantity',
        'Quantity must be 1 or more.',
      );
    }
    final cleanedName = FoodItem.cleanDisplayName(item.name);
    if (cleanedName.isEmpty) {
      throw ArgumentError.value(
        item.name,
        'name',
        'Item name cannot be empty.',
      );
    }
    if (cleanedName.length > FoodItem.maxNameLength) {
      throw ArgumentError.value(
        item.name,
        'name',
        'Item name must be ${FoodItem.maxNameLength} characters or fewer.',
      );
    }

    final uid = _requireUid();
    final activeStore = _store;
    final normalizedCategory = FoodItem.normalizeCategory(item.category);
    final normalizedLocation = FoodItem.normalizeStorageLocation(
      item.storageLocation,
    );
    final normalizedExpiry = FoodItem.normalizeDateOnly(item.expiryDate);

    final canonicalId = FoodItem.batchDocId(
      name: cleanedName,
      category: normalizedCategory,
      storageLocation: normalizedLocation,
      expiryDate: normalizedExpiry,
      totalPrice: item.totalPrice,
    );

    final preFetched = await activeStore.fetchPantryItems(uid);
    final legacyMatch = findMatchingLegacyItem(
      pantryItems: preFetched,
      name: cleanedName,
      category: normalizedCategory,
      storageLocation: normalizedLocation,
      expiryDate: normalizedExpiry,
      totalPrice: item.totalPrice,
      excludeId: canonicalId,
    );
    final legacyId = legacyMatch?.id;

    final savedItem = await activeStore.runTransaction<FoodItem>(uid, (
      tx,
    ) async {
      // Phase 1: Read canonical batch doc and any legacy matching doc inside tx.
      final canonicalSnap = await tx.getPantryDoc(canonicalId);
      final legacySnap = legacyId != null
          ? await tx.getPantryDoc(legacyId)
          : null;

      FoodItem? existingTarget;
      if (canonicalSnap.exists && canonicalSnap.data != null) {
        existingTarget = FoodItem.fromMap(canonicalId, canonicalSnap.data!);
      } else if (legacySnap != null &&
          legacySnap.exists &&
          legacySnap.data != null) {
        existingTarget = FoodItem.fromMap(legacyId!, legacySnap.data!);
      }

      // Phase 2: Merge into active batch or create deterministic canonical batch.
      if (existingTarget != null) {
        final merged = FoodItem.buildMergedItem(
          existing: existingTarget,
          fallbackName: cleanedName,
          category: normalizedCategory,
          storageLocation: normalizedLocation,
          addedQuantity: item.quantity,
          addedValue: item.remainingEstimatedValue,
          expiryDate: normalizedExpiry,
          barcode: item.barcode,
        );
        tx.setPantryDoc(merged.id, merged.toMap());
        return merged;
      } else {
        final created = FoodItem.buildForSave(
          name: cleanedName,
          category: normalizedCategory,
          storageLocation: normalizedLocation,
          quantity: item.quantity,
          totalPrice: item.totalPrice,
          expiryDate: normalizedExpiry,
          barcode: item.barcode,
        );
        final saved = FoodItem(
          id: canonicalId,
          name: created.name,
          category: created.category,
          storageLocation: created.storageLocation,
          quantity: created.quantity,
          originalQuantity: created.effectiveOriginalQuantity,
          totalPrice: created.totalPrice,
          expiryDate: created.expiryDate,
          barcode: created.barcode,
        );
        tx.setPantryDoc(canonicalId, created.toMap());
        return saved;
      }
    });

    try {
      await _notifications.scheduleItemReminders(savedItem);
    } catch (e, st) {
      debugPrint(
        '[FoodService] Failed to schedule reminders after addItem (${savedItem.id}): $e\n$st',
      );
    }
  }

  /// Updates an active Pantry item transactionally, re-keying its document ID
  /// to match its canonical batch attributes and merging safely with any
  /// existing matching active Pantry batch to prevent duplicates.
  Future<FoodUpdateResult> updateItem(FoodItem item) async {
    if (item.id.isEmpty) {
      throw ArgumentError('Cannot update an item without a document ID.');
    }
    if (item.quantity < 1) {
      throw ArgumentError.value(
        item.quantity,
        'quantity',
        'Quantity must be 1 or more.',
      );
    }
    final cleanedName = FoodItem.cleanDisplayName(item.name);
    if (cleanedName.isEmpty) {
      throw ArgumentError.value(
        item.name,
        'name',
        'Item name cannot be empty.',
      );
    }
    if (cleanedName.length > FoodItem.maxNameLength) {
      throw ArgumentError.value(
        item.name,
        'name',
        'Item name must be ${FoodItem.maxNameLength} characters or fewer.',
      );
    }

    final uid = _requireUid();
    final activeStore = _store;
    final normalizedCategory = FoodItem.normalizeCategory(item.category);
    final normalizedLocation = FoodItem.normalizeStorageLocation(
      item.storageLocation,
    );
    final normalizedExpiry = FoodItem.normalizeDateOnly(item.expiryDate);
    final normalizedPrice = normalizeOptionalPrice(item.totalPrice);

    final editedItem = FoodItem(
      id: item.id,
      name: cleanedName,
      category: normalizedCategory,
      storageLocation: normalizedLocation,
      quantity: item.quantity,
      originalQuantity: item.effectiveOriginalQuantity,
      totalPrice: normalizedPrice,
      expiryDate: normalizedExpiry,
      barcode: FoodItem.normalizeBarcode(item.barcode),
    );

    final canonicalId = FoodItem.batchDocId(
      name: cleanedName,
      category: normalizedCategory,
      storageLocation: normalizedLocation,
      expiryDate: normalizedExpiry,
      totalPrice: normalizedPrice,
    );

    final preFetched = await activeStore.fetchPantryItems(uid);
    final legacyMatch = findMatchingLegacyItem(
      pantryItems: preFetched,
      name: cleanedName,
      category: normalizedCategory,
      storageLocation: normalizedLocation,
      expiryDate: normalizedExpiry,
      totalPrice: normalizedPrice,
      excludeId: item.id,
    );
    final legacyId = (legacyMatch != null && legacyMatch.id != canonicalId)
        ? legacyMatch.id
        : null;

    final cancelledIds = <String>{};
    final result = await activeStore.runTransaction<FoodUpdateResult>(uid, (
      tx,
    ) async {
      cancelledIds.clear();
      // Phase 1: Read original, canonical target, and any matching legacy doc inside tx.
      final origSnap = await tx.getPantryDoc(item.id);
      final canonicalSnap = (canonicalId != item.id)
          ? await tx.getPantryDoc(canonicalId)
          : origSnap;
      final legacySnap = legacyId != null
          ? await tx.getPantryDoc(legacyId)
          : null;

      if (!origSnap.exists || origSnap.data == null) {
        throw StateError('This item is no longer in your pantry.');
      }

      FoodItem? collidingTarget;
      if (canonicalId != item.id &&
          canonicalSnap.exists &&
          canonicalSnap.data != null) {
        collidingTarget = FoodItem.fromMap(canonicalId, canonicalSnap.data!);
      } else if (legacySnap != null &&
          legacySnap.exists &&
          legacySnap.data != null) {
        collidingTarget = FoodItem.fromMap(legacyId!, legacySnap.data!);
      }

      // Phase 2: Merge into colliding active batch or write updated canonical doc.
      if (collidingTarget != null) {
        final merged = FoodItem.buildMergedItem(
          existing: collidingTarget,
          fallbackName: cleanedName,
          category: normalizedCategory,
          storageLocation: normalizedLocation,
          addedQuantity: editedItem.quantity,
          addedValue: editedItem.remainingEstimatedValue,
          expiryDate: normalizedExpiry,
          barcode: editedItem.barcode,
        );
        final saved = FoodItem(
          id: canonicalId,
          name: merged.name,
          category: merged.category,
          storageLocation: merged.storageLocation,
          quantity: merged.quantity,
          originalQuantity: merged.effectiveOriginalQuantity,
          totalPrice: merged.totalPrice,
          expiryDate: merged.expiryDate,
          barcode: merged.barcode,
        );
        tx.setPantryDoc(canonicalId, saved.toMap());
        if (item.id != canonicalId) {
          tx.deletePantryDoc(item.id);
          cancelledIds.add(item.id);
        }
        if (collidingTarget.id != canonicalId) {
          tx.deletePantryDoc(collidingTarget.id);
          cancelledIds.add(collidingTarget.id);
        }
        return FoodUpdateResult(item: saved, merged: true);
      }

      final saved = FoodItem(
        id: canonicalId,
        name: editedItem.name,
        category: editedItem.category,
        storageLocation: editedItem.storageLocation,
        quantity: editedItem.quantity,
        originalQuantity: editedItem.effectiveOriginalQuantity,
        totalPrice: editedItem.totalPrice,
        expiryDate: editedItem.expiryDate,
        barcode: editedItem.barcode,
      );
      tx.setPantryDoc(canonicalId, saved.toMap());
      if (canonicalId != item.id) {
        tx.deletePantryDoc(item.id);
        cancelledIds.add(item.id);
      }
      return FoodUpdateResult(item: saved, merged: false);
    });

    for (final obsoleteId in cancelledIds) {
      try {
        await _notifications.cancelItemReminders(obsoleteId);
      } catch (e, st) {
        debugPrint(
          '[FoodService] Notification cancel failed after updateItem($obsoleteId): $e\n$st',
        );
      }
    }
    try {
      await _notifications.scheduleItemReminders(result.item);
    } catch (e, st) {
      debugPrint(
        '[FoodService] Notification sync failed after updateItem(${result.item.id}): $e\n$st',
      );
    }
    return result;
  }

  Future<void> deleteItem(String id) async {
    await _items.doc(id).delete();
    try {
      await _notifications.cancelItemReminders(id);
    } catch (e, st) {
      debugPrint(
        '[FoodService] Notification cancel failed after deleteItem($id): $e\n$st',
      );
    }
  }

  /// Deletes an item from the pantry transactionally and returns a [PantryUndoContext]
  /// that can be used to reverse the deletion within 5 seconds.
  Future<PantryUndoContext> deleteItemWithUndo(FoodItem item) async {
    if (item.id.isEmpty) {
      throw ArgumentError('Cannot delete an item without a document ID.');
    }
    final uid = _requireUid();
    final activeStore = _store;
    await activeStore.runTransaction<void>(uid, (tx) async {
      final snap = await tx.getPantryDoc(item.id);
      if (snap.exists) {
        tx.deletePantryDoc(item.id);
      }
    });
    try {
      await _notifications.cancelItemReminders(item.id);
    } catch (e, st) {
      debugPrint(
        '[FoodService] Notification cancel failed after deleteItemWithUndo(${item.id}): $e\n$st',
      );
    }
    return PantryUndoContext(
      undoId: 'undo_${DateTime.now().microsecondsSinceEpoch}_${item.id}',
      action: 'deleted',
      originalItem: item,
      processedQuantity: item.quantity,
      actionTimestamp: DateTime.now(),
    );
  }

  static ActionTransitionPlan buildActionTransition({
    required String itemId,
    required Map<String, dynamic> liveItemData,
    required String logId,
    required String action,
    required int quantity,
    String fallbackName = '',
    String fallbackCategory = 'Other',
    DateTime? timestamp,
  }) {
    if (itemId.isEmpty) {
      throw ArgumentError('Cannot process an item without a document ID.');
    }
    if (action != 'consumed' && action != 'wasted') {
      throw ArgumentError.value(
        action,
        'action',
        'Action must be consumed or wasted.',
      );
    }
    if (quantity < 1) {
      throw ArgumentError.value(
        quantity,
        'quantity',
        'Quantity must be at least 1.',
      );
    }

    final liveRemaining = (liveItemData['quantity'] as num?)?.toInt() ?? 0;
    if (liveRemaining < 1) {
      throw StateError('Item has invalid quantity in pantry.');
    }
    if (quantity > liveRemaining) {
      throw StateError(
        'Cannot mark $quantity unit(s) as $action; only $liveRemaining remaining.',
      );
    }

    final rawOriginal = (liveItemData['originalQuantity'] as num?)?.toInt();
    final hasValidOriginal =
        rawOriginal != null && rawOriginal >= liveRemaining;
    final resolvedOriginal = hasValidOriginal ? rawOriginal : liveRemaining;
    final totalPrice = normalizeOptionalPrice(
      (liveItemData['totalPrice'] as num?)?.toDouble(),
    );
    final financialValue = WasteLog.calculateProportionalValue(
      totalPrice: totalPrice,
      originalQuantity: resolvedOriginal,
      actionQuantity: quantity,
    );

    final nextRemaining = liveRemaining - quantity;
    final rawName = FoodItem.cleanDisplayName(
      (liveItemData['name'] as String?) ?? '',
    );
    final cleanFallbackName = FoodItem.cleanDisplayName(fallbackName);
    final resolvedFoodName = rawName.isNotEmpty
        ? rawName
        : (cleanFallbackName.isNotEmpty ? cleanFallbackName : 'Food item');
    final clippedFoodName = resolvedFoodName.length > FoodItem.maxNameLength
        ? resolvedFoodName.substring(0, FoodItem.maxNameLength)
        : resolvedFoodName;
    final rawCategory = (liveItemData['category'] as String?)?.trim();
    final cleanFallbackCategory = fallbackCategory.trim();
    final resolvedCategory = (rawCategory != null && rawCategory.isNotEmpty)
        ? rawCategory
        : (cleanFallbackCategory.isNotEmpty ? cleanFallbackCategory : 'Other');

    final log = WasteLog(
      id: logId,
      foodName: clippedFoodName,
      category: resolvedCategory,
      quantity: quantity,
      action: action,
      timestamp: timestamp ?? DateTime.now(),
      sourceItemId: itemId,
      originalQuantity: resolvedOriginal,
      originalTotalPrice: totalPrice,
      financialValue: financialValue,
    );

    return ActionTransitionPlan(
      nextRemainingQuantity: nextRemaining,
      shouldDeleteItem: nextRemaining == 0,
      resolvedOriginalQuantity: resolvedOriginal,
      shouldBackfillOriginalQuantity: !hasValidOriginal,
      log: log,
    );
  }

  /// Atomically logs a partial or full consume/waste event and updates or deletes
  /// the active pantry item inside a server-authoritative Firestore transaction.
  Future<ItemActionResult> processItemAction(
    FoodItem item, {
    required String action,
    required int quantity,
  }) async {
    if (item.id.isEmpty) {
      throw ArgumentError('Cannot process an item without a document ID.');
    }
    if (action != 'consumed' && action != 'wasted') {
      throw ArgumentError.value(
        action,
        'action',
        'Action must be consumed or wasted.',
      );
    }
    if (quantity < 1) {
      throw ArgumentError.value(
        quantity,
        'quantity',
        'Quantity must be at least 1.',
      );
    }

    final uid = _requireUid();
    final activeStore = _store;
    final logId = (_storeOverride == null)
        ? FirebaseFirestore.instance
              .collection('users')
              .doc(uid)
              .collection('waste_logs')
              .doc()
              .id
        : 'log_${DateTime.now().microsecondsSinceEpoch}_${item.id}';

    final result = await activeStore.runTransaction<ItemActionResult>(uid, (
      tx,
    ) async {
      final snapshot = await tx.getPantryDoc(item.id);
      if (!snapshot.exists || snapshot.data == null) {
        throw StateError('This item is no longer in your pantry.');
      }

      final liveData = snapshot.data!;
      final plan = buildActionTransition(
        itemId: item.id,
        liveItemData: liveData,
        logId: logId,
        action: action,
        quantity: quantity,
        fallbackName: item.name,
        fallbackCategory: item.category,
      );

      tx.setWasteDoc(logId, plan.log.toMap());
      if (plan.shouldDeleteItem) {
        tx.deletePantryDoc(item.id);
      } else {
        final updatedData = Map<String, dynamic>.from(liveData);
        updatedData['quantity'] = plan.nextRemainingQuantity;
        if (plan.shouldBackfillOriginalQuantity) {
          updatedData['originalQuantity'] = plan.resolvedOriginalQuantity;
        }
        tx.setPantryDoc(item.id, updatedData);
      }

      return ItemActionResult(
        action: action,
        processedQuantity: quantity,
        remainingQuantity: plan.nextRemainingQuantity,
        deleted: plan.shouldDeleteItem,
        financialValue: plan.log.financialValue,
        wasteLogId: logId,
      );
    });

    await syncAfterItemAction(item.id, result);
    return result;
  }

  /// Atomically reverts an inventory action (consumption, waste, or deletion)
  /// using a server-authoritative Firestore transaction.
  /// If the action was consume or waste, restores item quantity and deletes
  /// the corresponding waste_logs document.
  /// If the action was delete, recreates the item.
  /// Re-schedules reminders for unexpired items.
  Future<FoodItem> undoAction(
    PantryUndoContext context, {
    DateTime? now,
  }) async {
    final effectiveNow = now ?? DateTime.now();
    if (context.isExecuted) {
      throw StateError('This action has already been undone.');
    }
    if (context.isExpired(effectiveNow)) {
      throw StateError('Undo window has expired.');
    }

    final uid = _requireUid();
    final activeStore = _store;

    final restoredItem = await activeStore.runTransaction<FoodItem>(uid, (
      tx,
    ) async {
      // Phase 1: Reads
      final pantrySnap = await tx.getPantryDoc(context.originalItem.id);
      PantryDocSnapshot? wasteSnap;
      if (context.wasteLogId != null) {
        wasteSnap = await tx.getWasteDoc(context.wasteLogId!);
      }

      // Phase 2: Writes
      FoodItem finalItem;
      if (context.action == 'deleted') {
        // Recreate deleted item in pantry
        finalItem = context.originalItem;
        tx.setPantryDoc(finalItem.id, finalItem.toMap());
      } else {
        // 'consumed' or 'wasted'
        // Delete waste log if present
        if (context.wasteLogId != null &&
            (wasteSnap == null || wasteSnap.exists)) {
          tx.deleteWasteDoc(context.wasteLogId!);
        }

        if (!pantrySnap.exists || pantrySnap.data == null) {
          // Item was completely consumed or removed, recreate it
          finalItem = context.originalItem;
          tx.setPantryDoc(finalItem.id, finalItem.toMap());
        } else {
          // Item exists in pantry, restore remaining quantity
          final liveData = pantrySnap.data!;
          final currentQty = (liveData['quantity'] as num?)?.toInt() ?? 0;
          final restoredQty = currentQty + context.processedQuantity;
          final restoredMap = Map<String, dynamic>.from(liveData);
          restoredMap['quantity'] = restoredQty;

          final origQty = (restoredMap['originalQuantity'] as num?)?.toInt();
          if (origQty != null && origQty < restoredQty) {
            restoredMap['originalQuantity'] = restoredQty;
          }
          tx.setPantryDoc(context.originalItem.id, restoredMap);
          finalItem = FoodItem.fromMap(context.originalItem.id, restoredMap);
        }
      }

      return finalItem;
    });

    context.isExecuted = true;

    // Reschedule reminders if unexpired
    if (!restoredItem.isExpiredAt(effectiveNow)) {
      try {
        await _notifications.scheduleItemReminders(restoredItem);
      } catch (e, st) {
        debugPrint(
          '[FoodService] Notification re-schedule failed after undoAction(${restoredItem.id}): $e\n$st',
        );
      }
    }

    return restoredItem;
  }

  /// Applies notification side effects after an action transaction completes:
  /// preserves reminders on partial consume/waste and cancels them only when
  /// the item is completely removed (`deleted == true`).
  @visibleForTesting
  Future<void> syncAfterItemAction(
    String itemId,
    ItemActionResult result,
  ) async {
    if (!result.deleted) return;
    try {
      await _notifications.cancelItemReminders(itemId);
    } catch (e, st) {
      debugPrint(
        '[FoodService] Notification cancel failed after processItemAction($itemId): $e\n$st',
      );
    }
  }

  /// Marks [quantity] (defaulting to full remaining stock) as consumed and logs it.
  Future<ItemActionResult> markAsConsumed(FoodItem item, {int? quantity}) =>
      processItemAction(
        item,
        action: 'consumed',
        quantity: quantity ?? item.quantity,
      );

  /// Marks [quantity] (defaulting to full remaining stock) as wasted and logs it.
  Future<ItemActionResult> markAsWasted(FoodItem item, {int? quantity}) =>
      processItemAction(
        item,
        action: 'wasted',
        quantity: quantity ?? item.quantity,
      );
}
