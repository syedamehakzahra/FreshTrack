import 'package:flutter_local_notifications/flutter_local_notifications.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:freshtrack/models/food_item.dart';
import 'package:freshtrack/models/shopping_item.dart';
import 'package:freshtrack/services/food_service.dart';
import 'package:freshtrack/services/notification_service.dart';
import 'package:freshtrack/services/pantry_store.dart';
import 'package:freshtrack/services/shopping_service.dart';
import 'package:timezone/timezone.dart' as tz;

import 'helpers/in_memory_pantry_store.dart';

class _ScheduledCall {
  final int id;
  final String title;
  final String body;
  final tz.TZDateTime scheduledDate;
  final String payload;

  const _ScheduledCall({
    required this.id,
    required this.title,
    required this.body,
    required this.scheduledDate,
    required this.payload,
  });
}

class _ShownCall {
  final int id;
  final String title;
  final String body;
  final String payload;

  const _ShownCall({
    required this.id,
    required this.title,
    required this.body,
    required this.payload,
  });
}

/// Test-only in-memory [NotificationGateway] implementation (never shipped in lib/).
class _RecordingNotificationGateway implements NotificationGateway {
  bool notificationsEnabled;
  bool permissionGrantResult;
  bool throwOnSchedule = false;
  bool throwOnCancel = false;
  bool throwOnShow = false;

  int initializeCalls = 0;
  int permissionRequestCalls = 0;
  int pendingQueryCalls = 0;
  int cancelAllCalls = 0;

  final List<_ScheduledCall> scheduledHistory = [];
  final List<_ShownCall> shownCalls = [];
  final List<int> cancelledIds = [];
  final Map<int, PendingNotificationRequest> pendingById = {};

  _RecordingNotificationGateway({
    this.notificationsEnabled = true,
    this.permissionGrantResult = true,
  });

  @override
  Future<bool?> initialize() async {
    initializeCalls++;
    return true;
  }

  @override
  Future<bool?> areNotificationsEnabled() async => notificationsEnabled;

  @override
  Future<bool?> requestNotificationsPermission() async {
    permissionRequestCalls++;
    notificationsEnabled = permissionGrantResult;
    return permissionGrantResult;
  }

  @override
  Future<void> show({
    required int id,
    required String title,
    required String body,
    required String payload,
  }) async {
    if (throwOnShow) {
      throw StateError('Simulated platform show error');
    }
    shownCalls.add(
      _ShownCall(id: id, title: title, body: body, payload: payload),
    );
  }

  @override
  Future<void> zonedSchedule({
    required int id,
    required String title,
    required String body,
    required tz.TZDateTime scheduledDate,
    required String payload,
  }) async {
    if (throwOnSchedule) {
      throw StateError('Simulated platform schedule error');
    }
    scheduledHistory.add(
      _ScheduledCall(
        id: id,
        title: title,
        body: body,
        scheduledDate: scheduledDate,
        payload: payload,
      ),
    );
    pendingById[id] = PendingNotificationRequest(id, title, body, payload);
  }

  @override
  Future<void> cancel({required int id}) async {
    if (throwOnCancel) {
      throw StateError('Simulated platform cancel error');
    }
    cancelledIds.add(id);
    pendingById.remove(id);
  }

  @override
  Future<void> cancelAll() async {
    cancelAllCalls++;
    pendingById.clear();
  }

  @override
  Future<List<PendingNotificationRequest>> pendingNotificationRequests() async {
    pendingQueryCalls++;
    return pendingById.values.toList();
  }
}

class _FailingChunkPantryStore implements PantryStore {
  final InMemoryPantryStore inner;
  final int failOnAttempt;
  int _attempts = 0;

  _FailingChunkPantryStore(this.inner, {required this.failOnAttempt});

  @override
  Future<List<FoodItem>> fetchPantryItems(String uid) =>
      inner.fetchPantryItems(uid);

  @override
  Future<T> runTransaction<T>(
    String uid,
    Future<T> Function(PantryTransactionContext tx) action,
  ) {
    _attempts++;
    if (_attempts == failOnAttempt) {
      return Future<T>.error(StateError('Simulated chunk $_attempts failure'));
    }
    return inner.runTransaction(uid, action);
  }
}

void main() {
  const uid = 'uid_notif_test';

  setUpAll(() {
    NotificationService.ensureTimeZonesInitialized();
  });

  group('Notification ID Generation', () {
    test('Generates deterministic, collision-free positive 32-bit IDs distinct from test ID', () {
      final milkId = FoodItem.batchDocId(
        name: 'Fresh Milk',
        category: 'Dairy',
        storageLocation: 'Fridge',
        expiryDate: DateTime(2026, 11, 20),
        totalPrice: 300,
      );

      final id3d = NotificationService.notificationIdFor(
        milkId,
        ExpiryReminderType.threeDaysBefore,
      );
      final id1d = NotificationService.notificationIdFor(
        milkId,
        ExpiryReminderType.oneDayBefore,
      );
      final id0d = NotificationService.notificationIdFor(
        milkId,
        ExpiryReminderType.onExpiryDay,
      );

      expect(
        NotificationService.notificationIdFor(
          milkId,
          ExpiryReminderType.threeDaysBefore,
        ),
        id3d,
      );
      expect({id3d, id1d, id0d}, hasLength(3));

      final seen = <int>{NotificationService.testNotificationId};
      for (var i = 0; i < 200; i++) {
        final itemId = i.isEven
            ? FoodItem.batchDocId(
                name: 'Food $i',
                category: 'Dairy',
                storageLocation: 'Fridge',
                expiryDate: DateTime(2026, 12, 1).add(Duration(days: i % 30)),
                totalPrice: i.toDouble(),
              )
            : 'legacy_random_doc_$i';

        final ids = NotificationService.allNotificationIdsForItem(itemId);
        expect(ids, hasLength(3));
        for (final id in ids) {
          expect(id, greaterThan(1));
          expect(id, lessThanOrEqualTo(0x7fffffff));
          expect(seen.add(id), isTrue);
        }
      }
    });
  });

  group('Reminder Scheduling Calculations', () {
    test('Schedules 3 reminders at 9:00 AM local time across 3d, 1d, and day-of expiry', () {
      final location = tz.getLocation('Asia/Karachi');
      final now = DateTime(2026, 11, 10, 10, 15);
      final item = FoodItem(
        id: 'batch_milk_1',
        name: '  Fresh Milk ',
        category: 'Dairy',
        storageLocation: 'Fridge',
        quantity: 2,
        expiryDate: DateTime(2026, 11, 15),
      );

      final specs = NotificationService.buildRemindersForItem(
        item,
        now: now,
        location: location,
      );

      expect(specs, hasLength(3));
      expect(specs.map((s) => s.type).toList(), [
        ExpiryReminderType.threeDaysBefore,
        ExpiryReminderType.oneDayBefore,
        ExpiryReminderType.onExpiryDay,
      ]);

      expect(specs[0].scheduledAt, tz.TZDateTime(location, 2026, 11, 12, 9, 0));
      expect(specs[0].title, 'Expiring in 3 days: Fresh Milk');
      expect(specs[0].body, contains('Qty: 2, Fridge'));
      expect(specs[0].payload, 'freshtrack_item:batch_milk_1');

      expect(specs[1].scheduledAt, tz.TZDateTime(location, 2026, 11, 14, 9, 0));
      expect(specs[1].title, 'Expires tomorrow: Fresh Milk');

      expect(specs[2].scheduledAt, tz.TZDateTime(location, 2026, 11, 15, 9, 0));
      expect(specs[2].title, 'Expires today: Fresh Milk');
    });

    test('Handles month/year boundaries, today before/after 9 AM, expired, and zero quantity', () {
      final location = tz.getLocation('Asia/Karachi');

      // Year boundary: Jan 1 -> Dec 29, Dec 31, Jan 1.
      final janItem = FoodItem(
        id: 'year_boundary',
        name: 'Butter',
        category: 'Dairy',
        storageLocation: 'Fridge',
        quantity: 1,
        expiryDate: DateTime(2027, 1, 1),
      );
      final janSpecs = NotificationService.buildRemindersForItem(
        janItem,
        now: DateTime(2026, 12, 25, 12, 0),
        location: location,
      );
      expect(janSpecs.map((s) => s.scheduledAt).toList(), [
        tz.TZDateTime(location, 2026, 12, 29, 9, 0),
        tz.TZDateTime(location, 2026, 12, 31, 9, 0),
        tz.TZDateTime(location, 2027, 1, 1, 9, 0),
      ]);

      // Expires in 2 days -> skips 3-days-before.
      final twoDaysItem = FoodItem(
        id: 'two_days',
        name: 'Yogurt',
        category: 'Dairy',
        storageLocation: 'Fridge',
        quantity: 1,
        expiryDate: DateTime(2026, 11, 12),
      );
      final twoDaysSpecs = NotificationService.buildRemindersForItem(
        twoDaysItem,
        now: DateTime(2026, 11, 10, 12, 0),
        location: location,
      );
      expect(twoDaysSpecs.map((s) => s.type).toList(), [
        ExpiryReminderType.oneDayBefore,
        ExpiryReminderType.onExpiryDay,
      ]);

      // Expires today at 8:30 AM -> day-of 9:00 AM still scheduled.
      final todayItem = FoodItem(
        id: 'today_item',
        name: 'Bread',
        category: 'Bakery',
        storageLocation: 'Pantry',
        quantity: 1,
        expiryDate: DateTime(2026, 11, 10),
      );
      final morningSpecs = NotificationService.buildRemindersForItem(
        todayItem,
        now: DateTime(2026, 11, 10, 8, 30),
        location: location,
      );
      expect(morningSpecs, hasLength(1));
      expect(morningSpecs.single.type, ExpiryReminderType.onExpiryDay);

      // Expires today at 9:00 AM or later -> skipped.
      expect(
        NotificationService.buildRemindersForItem(
          todayItem,
          now: DateTime(2026, 11, 10, 9, 0),
          location: location,
        ),
        isEmpty,
      );

      // Expired yesterday -> empty.
      final expiredItem = FoodItem(
        id: 'expired_item',
        name: 'Cheese',
        category: 'Dairy',
        storageLocation: 'Fridge',
        quantity: 2,
        expiryDate: DateTime(2026, 11, 9),
      );
      expect(
        NotificationService.buildRemindersForItem(
          expiredItem,
          now: DateTime(2026, 11, 10, 8, 0),
          location: location,
        ),
        isEmpty,
      );

      // Zero quantity -> empty.
      final zeroQty = FoodItem(
        id: 'zero_qty',
        name: 'Milk',
        category: 'Dairy',
        storageLocation: 'Fridge',
        quantity: 0,
        expiryDate: DateTime(2026, 11, 15),
      );
      expect(
        NotificationService.buildRemindersForItem(
          zeroQty,
          now: DateTime(2026, 11, 10, 8, 0),
          location: location,
        ),
        isEmpty,
      );
    });
  });

  group('NotificationService Operations & Sync', () {
    test('Schedules valid slots, cancels obsolete slots, and supports cancelItemReminders & cancelAll', () async {
      final gateway = _RecordingNotificationGateway();
      final currentNow = DateTime(2026, 11, 10, 12, 0);
      final service = NotificationService(
        gateway: gateway,
        timezoneNameProvider: () async => 'Asia/Karachi',
        nowProvider: () => currentNow,
      );
      await service.initialize();
      expect(service.isInitialized, isTrue);
      expect(service.localLocation.name, 'Asia/Karachi');

      final twoDaysItem = FoodItem(
        id: 'yogurt_1',
        name: 'Yogurt',
        category: 'Dairy',
        storageLocation: 'Fridge',
        quantity: 2,
        expiryDate: DateTime(2026, 11, 12),
      );

      await service.scheduleItemReminders(twoDaysItem);

      final slot3d = NotificationService.notificationIdFor(
        'yogurt_1',
        ExpiryReminderType.threeDaysBefore,
      );
      final slot1d = NotificationService.notificationIdFor(
        'yogurt_1',
        ExpiryReminderType.oneDayBefore,
      );
      final slot0d = NotificationService.notificationIdFor(
        'yogurt_1',
        ExpiryReminderType.onExpiryDay,
      );

      expect(gateway.cancelledIds, contains(slot3d));
      expect(gateway.pendingById.keys, containsAll([slot1d, slot0d]));
      expect(gateway.pendingById.containsKey(slot3d), isFalse);

      await service.cancelItemReminders('yogurt_1');
      expect(gateway.pendingById, isEmpty);
      expect(gateway.cancelledIds, containsAll([slot3d, slot1d, slot0d]));

      await service.scheduleItemReminders(
        FoodItem(
          id: 'milk_future',
          name: 'Milk',
          category: 'Dairy',
          storageLocation: 'Fridge',
          quantity: 1,
          expiryDate: DateTime(2026, 11, 20),
        ),
      );
      expect(gateway.pendingById, hasLength(3));

      await service.cancelAll();
      expect(gateway.cancelAllCalls, 1);
      expect(gateway.pendingById, isEmpty);
    });

    test('syncWithPantryItems reconciles remote additions/updates/deletions, avoids redundant syncs, and preserves test notifications', () async {
      final gateway = _RecordingNotificationGateway();
      final currentNow = DateTime(2026, 11, 10, 8, 0);
      final service = NotificationService(
        gateway: gateway,
        timezoneNameProvider: () async => 'Asia/Karachi',
        nowProvider: () => currentNow,
      );
      await service.initialize();

      // Simulate an unrelated pending notification + stale deleted item notification.
      gateway.pendingById[NotificationService.testNotificationId] =
          const PendingNotificationRequest(
            NotificationService.testNotificationId,
            'FreshTrack Expiry Alerts Active',
            'Test notification',
            NotificationService.testPayload,
          );
      gateway.pendingById[NotificationService.notificationIdFor(
        'remote_deleted',
        ExpiryReminderType.onExpiryDay,
      )] = PendingNotificationRequest(
        NotificationService.notificationIdFor(
          'remote_deleted',
          ExpiryReminderType.onExpiryDay,
        ),
        'Old',
        'Old body',
        NotificationService.payloadForItem('remote_deleted'),
      );

      final milk = FoodItem(
        id: 'milk_doc',
        name: 'Milk',
        category: 'Dairy',
        storageLocation: 'Fridge',
        quantity: 1,
        expiryDate: DateTime(2026, 11, 15),
      );

      await service.syncWithPantryItems([milk], now: currentNow);

      // Stale remote item removed, Milk's 3 slots added, test notification preserved!
      expect(
        gateway.pendingById.containsKey(NotificationService.testNotificationId),
        isTrue,
      );
      expect(
        gateway.pendingById.keys,
        containsAll(NotificationService.allNotificationIdsForItem('milk_doc')),
      );
      expect(
        gateway.pendingById.containsKey(
          NotificationService.notificationIdFor(
            'remote_deleted',
            ExpiryReminderType.onExpiryDay,
          ),
        ),
        isFalse,
      );

      // Repeated identical stream emissions short-circuit via signature cache.
      final pendingQueriesBefore = gateway.pendingQueryCalls;
      final scheduledBefore = gateway.scheduledHistory.length;
      await service.syncWithPantryItems([milk], now: currentNow);
      expect(gateway.pendingQueryCalls, pendingQueriesBefore);
      expect(gateway.scheduledHistory.length, scheduledBefore);

      // Empty pantry cancels all item reminders cleanly while preserving test notification.
      await service.syncWithPantryItems(const [], now: currentNow);
      expect(gateway.pendingById.keys.toList(), [
        NotificationService.testNotificationId,
      ]);
    });

    test('showTestNotification reports sent, permissionDenied, and platform error states cleanly', () async {
      final gateway = _RecordingNotificationGateway(
        notificationsEnabled: false,
        permissionGrantResult: false,
      );
      final service = NotificationService(
        gateway: gateway,
        timezoneNameProvider: () async => 'Asia/Karachi',
      );

      // Calling showTestNotification auto-initializes when needed.
      final deniedResult = await service.showTestNotification();
      expect(deniedResult.sent, isFalse);
      expect(deniedResult.permissionDenied, isTrue);
      expect(gateway.shownCalls, isEmpty);

      gateway.permissionGrantResult = true;
      final sentResult = await service.showTestNotification();
      expect(sentResult.sent, isTrue);
      expect(sentResult.permissionDenied, isFalse);
      expect(
        gateway.shownCalls.single.id,
        NotificationService.testNotificationId,
      );

      gateway.throwOnShow = true;
      final errorResult = await service.showTestNotification();
      expect(errorResult.sent, isFalse);
      expect(
        errorResult.errorMessage,
        contains('Could not send test notification'),
      );
    });
  });

  group('FoodService & ShoppingService Notification Integration', () {
    test('FoodService addItem and updateItem schedule new batch IDs, cancel obsolete IDs, and preserve/cancel on consume/waste', () async {
      final store = InMemoryPantryStore();
      final gateway = _RecordingNotificationGateway();
      final now = DateTime(2026, 11, 10, 10, 0);
      final notifications = NotificationService(
        gateway: gateway,
        timezoneNameProvider: () async => 'Asia/Karachi',
        nowProvider: () => now,
      );
      await notifications.initialize();

      final foodService = FoodService(
        userId: uid,
        store: store,
        notifications: notifications,
      );

      await foodService.addItem(
        FoodItem(
          id: '',
          name: 'Organic Milk',
          category: 'Dairy',
          storageLocation: 'Fridge',
          quantity: 3,
          totalPrice: 450,
          expiryDate: DateTime(2026, 11, 18),
        ),
      );
      final originalId = (await store.fetchPantryItems(uid)).single.id;
      expect(
        gateway.pendingById.keys,
        containsAll(NotificationService.allNotificationIdsForItem(originalId)),
      );

      // Moving to Freezer changes canonical doc ID -> old IDs cancelled, new IDs scheduled.
      final updateResult = await foodService.updateItem(
        FoodItem(
          id: originalId,
          name: 'Organic Milk',
          category: 'Dairy',
          storageLocation: 'Freezer',
          quantity: 3,
          originalQuantity: 3,
          totalPrice: 450,
          expiryDate: DateTime(2026, 11, 18),
        ),
      );
      final newId = updateResult.item.id;
      expect(newId, isNot(originalId));
      for (final oldSlot in NotificationService.allNotificationIdsForItem(
        originalId,
      )) {
        expect(gateway.pendingById.containsKey(oldSlot), isFalse);
      }
      expect(
        gateway.pendingById.keys,
        containsAll(NotificationService.allNotificationIdsForItem(newId)),
      );

      // Partial consume (3 -> 1) MUST preserve reminders.
      final partialPlan = FoodService.buildActionTransition(
        itemId: newId,
        liveItemData: updateResult.item.toMap(),
        logId: 'log_partial',
        action: 'consumed',
        quantity: 2,
        timestamp: now,
      );
      await foodService.syncAfterItemAction(
        newId,
        ItemActionResult(
          action: 'consumed',
          processedQuantity: 2,
          remainingQuantity: partialPlan.nextRemainingQuantity,
          deleted: partialPlan.shouldDeleteItem,
          financialValue: partialPlan.log.financialValue,
        ),
      );
      expect(partialPlan.shouldDeleteItem, isFalse);
      expect(
        gateway.pendingById.keys,
        containsAll(NotificationService.allNotificationIdsForItem(newId)),
      );

      // Final waste/consume (1 -> 0) MUST cancel all 3 reminders.
      final fullPlan = FoodService.buildActionTransition(
        itemId: newId,
        liveItemData: {...updateResult.item.toMap(), 'quantity': 1},
        logId: 'log_full',
        action: 'wasted',
        quantity: 1,
        timestamp: now,
      );
      await foodService.syncAfterItemAction(
        newId,
        ItemActionResult(
          action: 'wasted',
          processedQuantity: 1,
          remainingQuantity: fullPlan.nextRemainingQuantity,
          deleted: fullPlan.shouldDeleteItem,
          financialValue: fullPlan.log.financialValue,
        ),
      );
      expect(fullPlan.shouldDeleteItem, isTrue);
      expect(gateway.pendingById, isEmpty);
    });

    test('ShoppingService.restockItems schedules reminders for committed chunks and ignores notification failures', () async {
      final store = InMemoryPantryStore();
      final failingStore = _FailingChunkPantryStore(store, failOnAttempt: 2);
      final gateway = _RecordingNotificationGateway();
      final now = DateTime(2026, 11, 10, 10, 0);
      final notifications = NotificationService(
        gateway: gateway,
        timezoneNameProvider: () async => 'Asia/Karachi',
        nowProvider: () => now,
      );
      await notifications.initialize();

      final expiry = DateTime.now().add(const Duration(days: 10));
      final entries = <RestockEntry>[];
      for (final name in ['Apples', 'Bananas', 'Carrots']) {
        final shop = ShoppingItem(
          id: ShoppingItem.docIdForName(name),
          name: name,
          category: 'Produce',
          storageLocation: 'Fridge',
          quantity: 2,
          isChecked: true,
        );
        store.seedShoppingItem(uid, shop);
        entries.add(
          RestockEntry(
            shoppingItem: shop,
            quantity: 2,
            storageLocation: 'Fridge',
            expiryDate: expiry,
            totalPrice: 200,
          ),
        );
      }

      final shoppingService = ShoppingService(
        userId: uid,
        store: failingStore,
        notifications: notifications,
      );

      // Chunk 1 (Apples, Bananas) commits; Chunk 2 (Carrots) throws PartialRestockException.
      await expectLater(
        () => shoppingService.restockItems(entries, transactionChunkSize: 2),
        throwsA(isA<PartialRestockException>()),
      );

      final applesId = FoodItem.batchDocId(
        name: 'Apples',
        category: 'Produce',
        storageLocation: 'Fridge',
        expiryDate: expiry,
        totalPrice: 200,
      );
      final carrotsId = FoodItem.batchDocId(
        name: 'Carrots',
        category: 'Produce',
        storageLocation: 'Fridge',
        expiryDate: expiry,
        totalPrice: 200,
      );

      expect(
        gateway.pendingById.keys,
        containsAll(NotificationService.allNotificationIdsForItem(applesId)),
      );
      for (final slot in NotificationService.allNotificationIdsForItem(
        carrotsId,
      )) {
        expect(gateway.pendingById.containsKey(slot), isFalse);
      }

      // Notification platform errors MUST NOT roll back or fail Firestore writes.
      gateway.throwOnSchedule = true;
      gateway.throwOnCancel = true;

      final resilientShopping = ShoppingService(
        userId: uid,
        store: store,
        notifications: notifications,
      );
      final retryResult = await resilientShopping.restockItems([entries[2]]);
      expect(retryResult.restockedCount, 1);

      final foodService = FoodService(
        userId: uid,
        store: store,
        notifications: notifications,
      );
      await foodService.addItem(
        FoodItem(
          id: '',
          name: 'Eggs',
          category: 'Dairy',
          storageLocation: 'Fridge',
          quantity: 6,
          expiryDate: expiry,
        ),
      );
      expect(
        (await store.fetchPantryItems(uid)).any((i) => i.name == 'Eggs'),
        isTrue,
      );
    });
  });
}
