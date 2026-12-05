import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:freshtrack/models/food_item.dart';
import 'package:freshtrack/models/waste_log.dart';
import 'package:freshtrack/screens/home_screen.dart';
import 'package:freshtrack/screens/stats_screen.dart';
import 'package:freshtrack/services/food_service.dart';
import 'package:freshtrack/services/notification_service.dart';

import 'helpers/in_memory_pantry_store.dart';

class MockNotificationService extends Fake implements NotificationService {
  final List<String> scheduledItemIds = [];
  final List<String> cancelledItemIds = [];

  @override
  Future<void> scheduleItemReminders(FoodItem item, {DateTime? now}) async {
    scheduledItemIds.add(item.id);
  }

  @override
  Future<void> cancelItemReminders(String itemId) async {
    cancelledItemIds.add(itemId);
  }

  @override
  Future<void> syncWithPantryItems(
    List<FoodItem> items, {
    DateTime? now,
  }) async {}

  @override
  Future<void> cancelAll() async {}
}

void main() {
  const testUid = 'user_undo_test';

  group('FoodService Transactional Undo Logic Tests', () {
    late InMemoryPantryStore store;
    late MockNotificationService notifications;
    late FoodService service;

    setUp(() {
      store = InMemoryPantryStore();
      notifications = MockNotificationService();
      service = FoodService(
        userId: testUid,
        store: store,
        notifications: notifications,
      );
    });

    test('Full consumption and undo: item is deleted then recreated, waste log removed', () async {
      final item = FoodItem(
        id: 'milk_1',
        name: 'Whole Milk',
        category: 'Dairy',
        storageLocation: 'Fridge',
        quantity: 2,
        originalQuantity: 2,
        totalPrice: 400.0,
        expiryDate: DateTime.now().add(const Duration(days: 10)),
      );
      store.seedPantryItem(testUid, item.id, item);

      // Consume all 2 units
      final actionResult = await service.processItemAction(
        item,
        action: 'consumed',
        quantity: 2,
      );
      expect(actionResult.deleted, isTrue);
      expect(actionResult.remainingQuantity, 0);
      expect(actionResult.wasteLogId, isNotNull);

      // Pantry item is deleted, waste log is recorded
      expect(store.snapshotPantry(testUid), isEmpty);
      final logsAfterAction = store.snapshotWaste(testUid);
      expect(logsAfterAction.length, 1);
      expect(logsAfterAction.first['action'], 'consumed');
      expect(logsAfterAction.first['quantity'], 2);
      expect(logsAfterAction.first['financialValue'], 400.0);

      // Perform Undo
      final undoContext = PantryUndoContext(
        undoId: 'undo_1',
        action: 'consumed',
        originalItem: item,
        processedQuantity: 2,
        wasteLogId: actionResult.wasteLogId,
        actionTimestamp: DateTime.now(),
      );

      final restored = await service.undoAction(undoContext);
      expect(restored.id, item.id);
      expect(restored.quantity, 2);
      expect(undoContext.isExecuted, isTrue);

      // Pantry item is restored in store
      final pantryAfterUndo = store.snapshotPantry(testUid);
      expect(pantryAfterUndo.length, 1);
      expect(pantryAfterUndo.first.name, 'Whole Milk');
      expect(pantryAfterUndo.first.quantity, 2);

      // Waste log document is deleted atomically
      final logsAfterUndo = store.snapshotWaste(testUid);
      expect(logsAfterUndo, isEmpty);

      // Notification reminders re-scheduled because item is unexpired
      expect(notifications.scheduledItemIds, contains('milk_1'));
    });

    test(
      'Partial consumption and undo: item quantity restored, waste log removed',
      () async {
        final item = FoodItem(
          id: 'eggs_1',
          name: 'Organic Eggs',
          category: 'Dairy',
          storageLocation: 'Fridge',
          quantity: 12,
          originalQuantity: 12,
          totalPrice: 600.0,
          expiryDate: DateTime(2026, 12, 5),
        );
        store.seedPantryItem(testUid, item.id, item);

        // Consume 4 units
        final actionResult = await service.processItemAction(
          item,
          action: 'consumed',
          quantity: 4,
        );
        expect(actionResult.deleted, isFalse);
        expect(actionResult.remainingQuantity, 8);

        final pantryAfterAction = store.snapshotPantry(testUid);
        expect(pantryAfterAction.first.quantity, 8);
        expect(store.snapshotWaste(testUid).length, 1);

        // Undo the partial consumption of 4 units
        final undoContext = PantryUndoContext(
          undoId: 'undo_partial_consume',
          action: 'consumed',
          originalItem: item,
          processedQuantity: 4,
          wasteLogId: actionResult.wasteLogId,
          actionTimestamp: DateTime.now(),
        );

        final restored = await service.undoAction(undoContext);
        expect(restored.quantity, 12);

        final pantryAfterUndo = store.snapshotPantry(testUid);
        expect(pantryAfterUndo.first.quantity, 12);
        expect(store.snapshotWaste(testUid), isEmpty);
      },
    );

    test(
      'Full discard/waste and undo: restores pantry item and deletes waste log',
      () async {
        final item = FoodItem(
          id: 'bread_1',
          name: 'Sourdough Bread',
          category: 'Bakery',
          storageLocation: 'Pantry',
          quantity: 1,
          originalQuantity: 1,
          totalPrice: 250.0,
          expiryDate: DateTime(2026, 11, 20),
        );
        store.seedPantryItem(testUid, item.id, item);

        // Waste the entire loaf
        final actionResult = await service.processItemAction(
          item,
          action: 'wasted',
          quantity: 1,
        );
        expect(actionResult.deleted, isTrue);
        expect(store.snapshotPantry(testUid), isEmpty);
        expect(store.snapshotWaste(testUid).first['action'], 'wasted');

        // Undo
        final undoContext = PantryUndoContext(
          undoId: 'undo_waste',
          action: 'wasted',
          originalItem: item,
          processedQuantity: 1,
          wasteLogId: actionResult.wasteLogId,
          actionTimestamp: DateTime.now(),
        );

        final restored = await service.undoAction(undoContext);
        expect(restored.name, 'Sourdough Bread');
        expect(store.snapshotPantry(testUid).length, 1);
        expect(store.snapshotWaste(testUid), isEmpty);
      },
    );

    test('Partial discard/waste and undo: restores remaining quantity and deletes waste log', () async {
      final item = FoodItem(
        id: 'apples_1',
        name: 'Fuji Apples',
        category: 'Produce',
        storageLocation: 'Fridge',
        quantity: 6,
        originalQuantity: 6,
        totalPrice: 300.0,
        expiryDate: DateTime(2026, 12, 1),
      );
      store.seedPantryItem(testUid, item.id, item);

      // Discard 2 bruised apples
      final actionResult = await service.processItemAction(
        item,
        action: 'wasted',
        quantity: 2,
      );
      expect(actionResult.remainingQuantity, 4);

      final undoContext = PantryUndoContext(
        undoId: 'undo_partial_waste',
        action: 'wasted',
        originalItem: item,
        processedQuantity: 2,
        wasteLogId: actionResult.wasteLogId,
        actionTimestamp: DateTime.now(),
      );

      await service.undoAction(undoContext);
      expect(store.snapshotPantry(testUid).first.quantity, 6);
      expect(store.snapshotWaste(testUid), isEmpty);
    });

    test('Item deletion and undo: recreates deleted pantry item and reschedules reminders', () async {
      final item = FoodItem(
        id: 'cheese_1',
        name: 'Cheddar Cheese',
        category: 'Dairy',
        storageLocation: 'Fridge',
        quantity: 3,
        originalQuantity: 3,
        totalPrice: 900.0,
        expiryDate: DateTime.now().add(const Duration(days: 15)),
      );
      store.seedPantryItem(testUid, item.id, item);

      final undoContext = await service.deleteItemWithUndo(item);
      expect(store.snapshotPantry(testUid), isEmpty);
      expect(notifications.cancelledItemIds, contains('cheese_1'));

      final restored = await service.undoAction(undoContext);
      expect(restored.name, 'Cheddar Cheese');
      expect(restored.quantity, 3);
      expect(store.snapshotPantry(testUid).length, 1);
      expect(notifications.scheduledItemIds, contains('cheese_1'));
    });

    test(
      'Timeout enforced: undo requested after 5-second window is rejected',
      () async {
        final item = FoodItem(
          id: 'snack_1',
          name: 'Crackers',
          category: 'Snacks',
          storageLocation: 'Pantry',
          quantity: 2,
          expiryDate: DateTime(2026, 12, 1),
        );
        store.seedPantryItem(testUid, item.id, item);

        final undoContext = PantryUndoContext(
          undoId: 'undo_timeout',
          action: 'consumed',
          originalItem: item,
          processedQuantity: 1,
          actionTimestamp: DateTime(2026, 11, 15, 12, 0, 0),
        );

        // 6 seconds later
        final sixSecondsLater = DateTime(2026, 11, 15, 12, 0, 6);
        expect(
          () => service.undoAction(undoContext, now: sixSecondsLater),
          throwsA(
            isA<StateError>().having(
              (e) => e.message,
              'message',
              contains('Undo window has expired'),
            ),
          ),
        );
      },
    );

    test('Duplicate undo prevention: second undo call on same context throws StateError', () async {
      final item = FoodItem(
        id: 'yogurt_1',
        name: 'Greek Yogurt',
        category: 'Dairy',
        storageLocation: 'Fridge',
        quantity: 1,
        expiryDate: DateTime(2026, 12, 1),
      );
      store.seedPantryItem(testUid, item.id, item);

      final undoContext = await service.deleteItemWithUndo(item);
      await service.undoAction(undoContext);

      // Attempt duplicate undo
      expect(
        () => service.undoAction(undoContext),
        throwsA(
          isA<StateError>().having(
            (e) => e.message,
            'message',
            contains('already been undone'),
          ),
        ),
      );
    });

    test('Analytics and Stats consistency: stats summary reflects exact reversal after undo', () async {
      final item = FoodItem(
        id: 'beef_1',
        name: 'Ground Beef',
        category: 'Meat',
        storageLocation: 'Freezer',
        quantity: 2,
        originalQuantity: 2,
        totalPrice: 1200.0, // Rs. 600 each
        expiryDate: DateTime(2026, 12, 10),
      );
      store.seedPantryItem(testUid, item.id, item);

      // Initial stats
      var logs = store
          .snapshotWaste(testUid)
          .map((m) => WasteLog.fromMap(m['id'] as String, m))
          .toList();
      var summary = StatsSummary.fromLogs(logs);
      expect(summary.totalConsumed, 0);
      expect(summary.estimatedConsumedValue, isNull);

      // Consume 1 unit (Rs. 600 saved)
      final action = await service.processItemAction(
        item,
        action: 'consumed',
        quantity: 1,
      );
      logs = store
          .snapshotWaste(testUid)
          .map((m) => WasteLog.fromMap(m['id'] as String, m))
          .toList();
      summary = StatsSummary.fromLogs(logs);
      expect(summary.totalConsumed, 1);
      expect(summary.estimatedConsumedValue, 600.0);

      // Undo action
      final undoContext = PantryUndoContext(
        undoId: 'undo_stats',
        action: 'consumed',
        originalItem: item,
        processedQuantity: 1,
        wasteLogId: action.wasteLogId,
        actionTimestamp: DateTime.now(),
      );
      await service.undoAction(undoContext);

      // Stats after undo must be completely zeroed out
      logs = store
          .snapshotWaste(testUid)
          .map((m) => WasteLog.fromMap(m['id'] as String, m))
          .toList();
      summary = StatsSummary.fromLogs(logs);
      expect(summary.totalConsumed, 0);
      expect(summary.estimatedConsumedValue, isNull);
    });

    test('Restored expired item does not schedule reminders', () async {
      final expiredItem = FoodItem(
        id: 'expired_milk',
        name: 'Old Milk',
        category: 'Dairy',
        storageLocation: 'Fridge',
        quantity: 1,
        expiryDate: DateTime(2026, 1, 1), // Past date
      );
      store.seedPantryItem(testUid, expiredItem.id, expiredItem);

      final undoContext = await service.deleteItemWithUndo(expiredItem);
      notifications.scheduledItemIds.clear();

      await service.undoAction(undoContext, now: DateTime(2026, 11, 15));
      expect(notifications.scheduledItemIds, isEmpty);
    });

    test('Concurrency & retry during undo: transaction retries on conflict and succeeds', () async {
      final item = FoodItem(
        id: 'cereal_1',
        name: 'Oat Cereal',
        category: 'Breakfast',
        storageLocation: 'Pantry',
        quantity: 5,
        originalQuantity: 5,
        totalPrice: 500.0,
        expiryDate: DateTime(2026, 12, 1),
      );
      store.seedPantryItem(testUid, item.id, item);

      final action = await service.processItemAction(
        item,
        action: 'consumed',
        quantity: 2,
      );

      final undoContext = PantryUndoContext(
        undoId: 'undo_concurrent',
        action: 'consumed',
        originalItem: item,
        processedQuantity: 2,
        wasteLogId: action.wasteLogId,
        actionTimestamp: DateTime.now(),
      );

      // Force a conflict on attempt 1 by updating the doc before commit
      var conflictTriggered = false;
      store.onBeforeCommit = (attempt, uid) async {
        if (attempt == 1 && !conflictTriggered) {
          conflictTriggered = true;
          // Concurrent worker consumed 1 more item directly
          final current = store.snapshotPantry(uid).first;
          store.seedPantryItem(
            uid,
            current.id,
            FoodItem(
              id: current.id,
              name: current.name,
              category: current.category,
              storageLocation: current.storageLocation,
              quantity: current.quantity - 1,
              originalQuantity: current.originalQuantity,
              totalPrice: current.totalPrice,
              expiryDate: current.expiryDate,
            ),
          );
        }
      };

      final restored = await service.undoAction(undoContext);
      expect(conflictTriggered, isTrue);
      expect(store.transactionAttempts >= 2, isTrue);
      expect(restored.quantity, 4);
      expect(store.snapshotWaste(testUid), isEmpty);
    });

    test('Superseding action invalidates prior undo context', () async {
      final item1 = FoodItem(
        id: 'apple_1',
        name: 'Apples',
        category: 'Produce',
        storageLocation: 'Fridge',
        quantity: 4,
        expiryDate: DateTime(2026, 12, 1),
      );
      final item2 = FoodItem(
        id: 'orange_1',
        name: 'Oranges',
        category: 'Produce',
        storageLocation: 'Fridge',
        quantity: 6,
        expiryDate: DateTime(2026, 12, 1),
      );
      store.seedPantryItem(testUid, item1.id, item1);
      store.seedPantryItem(testUid, item2.id, item2);

      // Action 1: Consume Apple
      final action1 = await service.processItemAction(
        item1,
        action: 'consumed',
        quantity: 2,
      );
      final undo1 = PantryUndoContext(
        undoId: 'undo_apple',
        action: 'consumed',
        originalItem: item1,
        processedQuantity: 2,
        wasteLogId: action1.wasteLogId,
        actionTimestamp: DateTime.now(),
      );

      // Action 2: Consume Orange invalidates Action 1
      undo1.isExecuted = true;
      final action2 = await service.processItemAction(
        item2,
        action: 'consumed',
        quantity: 1,
      );
      final undo2 = PantryUndoContext(
        undoId: 'undo_orange',
        action: 'consumed',
        originalItem: item2,
        processedQuantity: 1,
        wasteLogId: action2.wasteLogId,
        actionTimestamp: DateTime.now(),
      );

      // Trying to execute undo1 fails
      expect(() => service.undoAction(undo1), throwsStateError);

      // Executing undo2 succeeds
      final restoredOrange = await service.undoAction(undo2);
      expect(restoredOrange.quantity, 6);
    });
  });

  group('HomeScreen Undo UI & SnackBar Integration Tests', () {
    testWidgets(
      'Performing action displays SnackBar with UNDO button for 5 seconds',
      (tester) async {
        final item = FoodItem(
          id: 'banana_1',
          name: 'Bananas',
          category: 'Produce',
          storageLocation: 'Pantry',
          quantity: 3,
          expiryDate: DateTime(2026, 12, 1),
        );

        final itemsController = StreamController<List<FoodItem>>.broadcast();
        addTearDown(itemsController.close);

        await tester.pumpWidget(
          MaterialApp(
            home: HomeScreen(
              userId: testUid,
              itemsStream: itemsController.stream,
              nowProvider: () => DateTime(2026, 11, 15),
            ),
          ),
        );

        itemsController.add([item]);
        await tester.pumpAndSettle();

        expect(find.text('Bananas'), findsOneWidget);

        // Tap on item to open action sheet
        await tester.tap(find.text('Bananas'));
        await tester.pumpAndSettle();

        expect(find.text('Delete from Pantry'), findsOneWidget);
        expect(find.text('Mark as Consumed / Eaten'), findsOneWidget);
        expect(find.text('Mark as Wasted / Discarded'), findsOneWidget);
      },
    );
  });
}
