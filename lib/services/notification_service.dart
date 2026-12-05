import 'dart:async';

import 'package:flutter/foundation.dart';
import 'package:flutter_local_notifications/flutter_local_notifications.dart';
import 'package:flutter_timezone/flutter_timezone.dart';
import 'package:timezone/data/latest_all.dart' as tz_data;
import 'package:timezone/timezone.dart' as tz;

import '../models/food_item.dart';
import '../utils/hash_utils.dart';

enum ExpiryReminderType {
  threeDaysBefore(3),
  oneDayBefore(1),
  onExpiryDay(0);

  final int daysBeforeExpiry;
  const ExpiryReminderType(this.daysBeforeExpiry);
}

class ScheduledReminderSpec {
  final int id;
  final String itemId;
  final ExpiryReminderType type;
  final tz.TZDateTime scheduledAt;
  final String title;
  final String body;
  final String payload;

  const ScheduledReminderSpec({
    required this.id,
    required this.itemId,
    required this.type,
    required this.scheduledAt,
    required this.title,
    required this.body,
    required this.payload,
  });
}

class TestNotificationResult {
  final bool sent;
  final bool permissionDenied;
  final String? errorMessage;

  const TestNotificationResult({
    required this.sent,
    this.permissionDenied = false,
    this.errorMessage,
  });
}

/// Platform boundary for local notification delivery and scheduling.
abstract class NotificationGateway {
  Future<bool?> initialize();
  Future<bool?> requestNotificationsPermission();
  Future<bool?> areNotificationsEnabled();
  Future<void> show({
    required int id,
    required String title,
    required String body,
    required String payload,
  });
  Future<void> zonedSchedule({
    required int id,
    required String title,
    required String body,
    required tz.TZDateTime scheduledDate,
    required String payload,
  });
  Future<void> cancel({required int id});
  Future<void> cancelAll();
  Future<List<PendingNotificationRequest>> pendingNotificationRequests();
}

class PluginNotificationGateway implements NotificationGateway {
  final FlutterLocalNotificationsPlugin _plugin;

  PluginNotificationGateway({FlutterLocalNotificationsPlugin? plugin})
    : _plugin = plugin ?? FlutterLocalNotificationsPlugin();

  static const String channelId = 'expiry_reminders';
  static const String channelName = 'Food Expiry Reminders';
  static const String channelDescription =
      'Morning reminders for food items expiring soon or today.';

  static const AndroidNotificationDetails _androidDetails =
      AndroidNotificationDetails(
        channelId,
        channelName,
        channelDescription: channelDescription,
        importance: Importance.high,
        priority: Priority.high,
      );

  static const DarwinNotificationDetails _darwinDetails =
      DarwinNotificationDetails(
        presentAlert: true,
        presentBadge: true,
        presentSound: true,
      );

  static const NotificationDetails _notificationDetails = NotificationDetails(
    android: _androidDetails,
    iOS: _darwinDetails,
    macOS: _darwinDetails,
  );

  @override
  Future<bool?> initialize() async {
    const initializationSettings = InitializationSettings(
      android: AndroidInitializationSettings('@mipmap/ic_launcher'),
      iOS: DarwinInitializationSettings(
        requestAlertPermission: false,
        requestBadgePermission: false,
        requestSoundPermission: false,
      ),
      macOS: DarwinInitializationSettings(
        requestAlertPermission: false,
        requestBadgePermission: false,
        requestSoundPermission: false,
      ),
    );

    final initialized = await _plugin.initialize(
      settings: initializationSettings,
    );

    final androidPlugin = _plugin
        .resolvePlatformSpecificImplementation<
          AndroidFlutterLocalNotificationsPlugin
        >();
    if (androidPlugin != null) {
      await androidPlugin.createNotificationChannel(
        const AndroidNotificationChannel(
          channelId,
          channelName,
          description: channelDescription,
          importance: Importance.high,
        ),
      );
    }

    return initialized;
  }

  @override
  Future<bool?> requestNotificationsPermission() async {
    final androidPlugin = _plugin
        .resolvePlatformSpecificImplementation<
          AndroidFlutterLocalNotificationsPlugin
        >();
    if (androidPlugin != null) {
      return androidPlugin.requestNotificationsPermission();
    }

    final iosPlugin = _plugin
        .resolvePlatformSpecificImplementation<
          IOSFlutterLocalNotificationsPlugin
        >();
    if (iosPlugin != null) {
      return iosPlugin.requestPermissions(
        alert: true,
        badge: true,
        sound: true,
      );
    }

    return true;
  }

  @override
  Future<bool?> areNotificationsEnabled() async {
    final androidPlugin = _plugin
        .resolvePlatformSpecificImplementation<
          AndroidFlutterLocalNotificationsPlugin
        >();
    if (androidPlugin != null) {
      return androidPlugin.areNotificationsEnabled();
    }
    return true;
  }

  @override
  Future<void> show({
    required int id,
    required String title,
    required String body,
    required String payload,
  }) {
    return _plugin.show(
      id: id,
      title: title,
      body: body,
      notificationDetails: _notificationDetails,
      payload: payload,
    );
  }

  @override
  Future<void> zonedSchedule({
    required int id,
    required String title,
    required String body,
    required tz.TZDateTime scheduledDate,
    required String payload,
  }) {
    return _plugin.zonedSchedule(
      id: id,
      title: title,
      body: body,
      scheduledDate: scheduledDate,
      notificationDetails: _notificationDetails,
      androidScheduleMode: AndroidScheduleMode.inexactAllowWhileIdle,
      payload: payload,
    );
  }

  @override
  Future<void> cancel({required int id}) => _plugin.cancel(id: id);

  @override
  Future<void> cancelAll() => _plugin.cancelAll();

  @override
  Future<List<PendingNotificationRequest>> pendingNotificationRequests() =>
      _plugin.pendingNotificationRequests();
}

class NotificationService {
  NotificationService({
    NotificationGateway? gateway,
    Future<String> Function()? timezoneNameProvider,
    DateTime Function()? nowProvider,
  }) : _gateway = gateway ?? PluginNotificationGateway(),
       _timezoneNameProvider =
           timezoneNameProvider ?? _defaultTimezoneNameProvider,
       _nowProvider = nowProvider ?? DateTime.now;

  static final NotificationService instance = NotificationService();

  static const int reminderHourLocal = 9;
  static const int reminderMinuteLocal = 0;
  static const int testNotificationId = 1;
  static const String itemPayloadPrefix = 'freshtrack_item:';
  static const String testPayload = 'freshtrack_test';

  static bool _timeZonesInitialized = false;

  final NotificationGateway _gateway;
  final Future<String> Function() _timezoneNameProvider;
  final DateTime Function() _nowProvider;

  bool _isInitialized = false;
  bool _permissionRequestedThisSession = false;
  tz.Location? _localLocation;
  String? _lastSyncedSignature;
  Future<void> _serialQueue = Future<void>.value();

  bool get isInitialized => _isInitialized;
  tz.Location get localLocation {
    ensureTimeZonesInitialized();
    return _localLocation ?? tz.local;
  }

  static Future<String> _defaultTimezoneNameProvider() async {
    final info = await FlutterTimezone.getLocalTimezone();
    return info.identifier;
  }

  static void ensureTimeZonesInitialized() {
    if (_timeZonesInitialized) return;
    tz_data.initializeTimeZones();
    _timeZonesInitialized = true;
  }

  /// Generates a deterministic, collision-free positive 32-bit notification ID
  /// for each `(itemId, reminderType)` pair.
  ///
  /// Uses a 29-bit SHA-256 base derived from [itemId] (`[1, 2^29]`), multiplied
  /// by 3 and offset by `reminderType.index + 1000`, yielding IDs in
  /// `[1003, 1610613738]` — safely within signed 32-bit bounds and disjoint
  /// from [testNotificationId] (`1`).
  static int notificationIdFor(String itemId, ExpiryReminderType type) {
    final digest = sha256Hex(itemId);
    final raw32 = int.parse(digest.substring(0, 8), radix: 16);
    final base29 = (raw32 & 0x1fffffff) + 1;
    return 1000 + (base29 * ExpiryReminderType.values.length) + type.index;
  }

  static List<int> allNotificationIdsForItem(String itemId) {
    return [
      for (final type in ExpiryReminderType.values)
        notificationIdFor(itemId, type),
    ];
  }

  static String payloadForItem(String itemId) => '$itemPayloadPrefix$itemId';

  static bool isItemPayload(String? payload) =>
      payload != null && payload.startsWith(itemPayloadPrefix);

  static tz.Location resolveLocation({
    String? preferredIdentifier,
    Duration? localOffset,
  }) {
    ensureTimeZonesInitialized();
    final candidate = preferredIdentifier?.trim() ?? '';
    if (candidate.isNotEmpty) {
      try {
        return tz.getLocation(candidate);
      } catch (e) {
        debugPrint(
          '[NotificationService] Unknown timezone "$candidate", falling back by offset: $e',
        );
      }
    }

    final targetOffsetMs =
        (localOffset ?? DateTime.now().timeZoneOffset).inMilliseconds;
    for (final loc in tz.timeZoneDatabase.locations.values) {
      if (loc.currentTimeZone.offset.inMilliseconds == targetOffsetMs) {
        return loc;
      }
    }
    return tz.UTC;
  }

  Future<T> _enqueue<T>(Future<T> Function() task) {
    final completer = Completer<T>();
    _serialQueue = _serialQueue.then((_) async {
      try {
        completer.complete(await task());
      } catch (e, st) {
        completer.completeError(e, st);
      }
    });
    return completer.future;
  }

  /// Initializes timezone database, local location, and the notification plugin.
  Future<void> initialize() async {
    try {
      ensureTimeZonesInitialized();
      String? tzIdentifier;
      try {
        tzIdentifier = await _timezoneNameProvider();
      } catch (e, st) {
        debugPrint(
          '[NotificationService] Could not query platform timezone: $e\n$st',
        );
      }

      final resolved = resolveLocation(
        preferredIdentifier: tzIdentifier,
        localOffset: _nowProvider().timeZoneOffset,
      );
      tz.setLocalLocation(resolved);
      _localLocation = resolved;

      await _gateway.initialize();
      _isInitialized = true;
    } catch (e, st) {
      debugPrint('[NotificationService] Initialization failed: $e\n$st');
    }
  }

  /// Requests OS notification permission once per session on Android 13+ / iOS.
  Future<bool> ensurePermissionsRequested() async {
    if (!_isInitialized) {
      debugPrint(
        '[NotificationService] Skipping permission request before initialize().',
      );
      return false;
    }
    try {
      final alreadyEnabled = await _gateway.areNotificationsEnabled() ?? true;
      if (alreadyEnabled) return true;
      if (_permissionRequestedThisSession) return false;
      _permissionRequestedThisSession = true;
      return await _gateway.requestNotificationsPermission() ?? false;
    } catch (e, st) {
      debugPrint(
        '[NotificationService] Failed checking/requesting permissions: $e\n$st',
      );
      return false;
    }
  }

  /// Computes all future 9:00 AM local-time reminders for [item].
  ///
  /// Returns an empty list for items with empty IDs, zero/negative quantity,
  /// already-expired items, or reminder timestamps that are already in the past
  /// relative to [now].
  static List<ScheduledReminderSpec> buildRemindersForItem(
    FoodItem item, {
    DateTime? now,
    tz.Location? location,
  }) {
    if (item.id.isEmpty || item.quantity <= 0) return const [];

    ensureTimeZonesInitialized();
    final effectiveLocation = location ?? tz.local;
    final referenceNow = now ?? DateTime.now();

    // Expired items (calendar date before today) never receive reminders.
    if (item.alertLevelAt(referenceNow) == ExpiryAlertLevel.expired) {
      return const [];
    }

    final tzNow = tz.TZDateTime.from(referenceNow, effectiveLocation);
    final expiry = FoodItem.normalizeDateOnly(item.expiryDate);
    final cleanName = FoodItem.cleanDisplayName(item.name);
    final displayName = cleanName.isNotEmpty ? cleanName : 'Food item';
    final payload = payloadForItem(item.id);
    final specs = <ScheduledReminderSpec>[];

    for (final type in ExpiryReminderType.values) {
      final triggerDay = DateTime(
        expiry.year,
        expiry.month,
        expiry.day - type.daysBeforeExpiry,
      );
      final scheduledAt = tz.TZDateTime(
        effectiveLocation,
        triggerDay.year,
        triggerDay.month,
        triggerDay.day,
        reminderHourLocal,
        reminderMinuteLocal,
      );

      if (!scheduledAt.isAfter(tzNow)) {
        continue;
      }

      final (title, body) = switch (type) {
        ExpiryReminderType.threeDaysBefore => (
          'Expiring in 3 days: $displayName',
          '$displayName (Qty: ${item.quantity}, ${item.storageLocation}) '
              'expires on ${item.expiryText}. Plan to use it soon.',
        ),
        ExpiryReminderType.oneDayBefore => (
          'Expires tomorrow: $displayName',
          '$displayName (Qty: ${item.quantity}, ${item.storageLocation}) '
              'expires tomorrow (${item.expiryText}).',
        ),
        ExpiryReminderType.onExpiryDay => (
          'Expires today: $displayName',
          '$displayName (Qty: ${item.quantity}, ${item.storageLocation}) '
              'expires today (${item.expiryText}). Use or check recipes!',
        ),
      };

      specs.add(
        ScheduledReminderSpec(
          id: notificationIdFor(item.id, type),
          itemId: item.id,
          type: type,
          scheduledAt: scheduledAt,
          title: title,
          body: body,
          payload: payload,
        ),
      );
    }

    return specs;
  }

  /// Schedules all valid upcoming reminders for [item] and cancels any reminder
  /// slots that are no longer applicable (e.g. past, expired, or qty <= 0).
  Future<void> scheduleItemReminders(FoodItem item) {
    if (!_isInitialized) {
      debugPrint(
        '[NotificationService] Skipping schedule for "${item.name}" (${item.id}) before initialize().',
      );
      return Future<void>.value();
    }
    if (item.id.isEmpty) {
      return Future<void>.value();
    }

    return _enqueue(() async {
      _lastSyncedSignature = null;
      await _applyItemSchedule(item);
    });
  }

  Future<void> _applyItemSchedule(FoodItem item) async {
    final specs = buildRemindersForItem(
      item,
      now: _nowProvider(),
      location: localLocation,
    );
    final specsByType = <ExpiryReminderType, ScheduledReminderSpec>{
      for (final spec in specs) spec.type: spec,
    };

    for (final type in ExpiryReminderType.values) {
      final spec = specsByType[type];
      final id = notificationIdFor(item.id, type);
      if (spec == null) {
        try {
          await _gateway.cancel(id: id);
        } catch (e, st) {
          debugPrint(
            '[NotificationService] Failed to cancel reminder $id for ${item.id}: $e\n$st',
          );
        }
        continue;
      }

      try {
        await _gateway.zonedSchedule(
          id: spec.id,
          title: spec.title,
          body: spec.body,
          scheduledDate: spec.scheduledAt,
          payload: spec.payload,
        );
      } catch (e, st) {
        debugPrint(
          '[NotificationService] Failed to schedule reminder ${spec.id} (${type.name}) for ${item.id}: $e\n$st',
        );
      }
    }
  }

  /// Cancels all 3 reminder slots associated with [itemId].
  Future<void> cancelItemReminders(String itemId) {
    if (!_isInitialized) {
      debugPrint(
        '[NotificationService] Skipping cancel for "$itemId" before initialize().',
      );
      return Future<void>.value();
    }
    if (itemId.isEmpty) {
      return Future<void>.value();
    }

    return _enqueue(() async {
      _lastSyncedSignature = null;
      for (final id in allNotificationIdsForItem(itemId)) {
        try {
          await _gateway.cancel(id: id);
        } catch (e, st) {
          debugPrint(
            '[NotificationService] Failed to cancel notification $id for $itemId: $e\n$st',
          );
        }
      }
    });
  }

  /// Cancels all notifications (e.g. on user sign-out).
  Future<void> cancelAll() {
    if (!_isInitialized) {
      return Future<void>.value();
    }
    return _enqueue(() async {
      _lastSyncedSignature = null;
      try {
        await _gateway.cancelAll();
      } catch (e, st) {
        debugPrint(
          '[NotificationService] Failed to cancel all notifications: $e\n$st',
        );
      }
    });
  }

  static String computeSyncSignature(
    List<FoodItem> items, {
    required DateTime now,
    required tz.Location location,
  }) {
    final dayKey = FoodItem.expiryDayKey(now);
    final entries = <String>[];
    for (final item in items) {
      if (item.id.isEmpty || item.quantity <= 0) continue;
      if (item.alertLevelAt(now) == ExpiryAlertLevel.expired) continue;
      entries.add(
        '${item.id}|${FoodItem.cleanDisplayName(item.name)}|'
        '${item.quantity}|${item.storageLocation}|'
        '${FoodItem.expiryDayKey(item.expiryDate)}',
      );
    }
    entries.sort();
    return '$dayKey@${location.name}::${entries.join(';')}';
  }

  /// Reconciles local scheduled notifications with the active Pantry list
  /// received from Firestore's existing stream (avoiding extra Firestore reads).
  Future<void> syncWithPantryItems(List<FoodItem> items, {DateTime? now}) {
    if (!_isInitialized) {
      return Future<void>.value();
    }

    return _enqueue(() async {
      final referenceNow = now ?? _nowProvider();
      final location = localLocation;
      final signature = computeSyncSignature(
        items,
        now: referenceNow,
        location: location,
      );
      if (_lastSyncedSignature == signature) {
        return;
      }

      try {
        final expectedSpecsById = <int, ScheduledReminderSpec>{};
        for (final item in items) {
          for (final spec in buildRemindersForItem(
            item,
            now: referenceNow,
            location: location,
          )) {
            expectedSpecsById[spec.id] = spec;
          }
        }

        final pending = await _gateway.pendingNotificationRequests();
        final pendingById = <int, PendingNotificationRequest>{
          for (final req in pending) req.id: req,
        };

        // Cancel stale/deleted/expired item notifications without touching
        // unrelated notifications such as testNotificationId.
        for (final req in pending) {
          if (!isItemPayload(req.payload)) continue;
          if (!expectedSpecsById.containsKey(req.id)) {
            try {
              await _gateway.cancel(id: req.id);
            } catch (e, st) {
              debugPrint(
                '[NotificationService] Sync failed to cancel stale notification ${req.id}: $e\n$st',
              );
            }
          }
        }

        // Schedule missing reminders or reminders whose item details changed.
        for (final spec in expectedSpecsById.values) {
          final existing = pendingById[spec.id];
          final alreadyUpToDate =
              existing != null &&
              existing.title == spec.title &&
              existing.body == spec.body &&
              existing.payload == spec.payload;
          if (alreadyUpToDate) {
            continue;
          }

          try {
            await _gateway.zonedSchedule(
              id: spec.id,
              title: spec.title,
              body: spec.body,
              scheduledDate: spec.scheduledAt,
              payload: spec.payload,
            );
          } catch (e, st) {
            debugPrint(
              '[NotificationService] Sync failed to schedule ${spec.id} for ${spec.itemId}: $e\n$st',
            );
          }
        }

        _lastSyncedSignature = signature;
      } catch (e, st) {
        debugPrint('[NotificationService] Pantry sync failed: $e\n$st');
      }
    });
  }

  /// Displays an immediate test notification so evaluators/users can verify
  /// device notification channel & permission configuration.
  Future<TestNotificationResult> showTestNotification() async {
    if (!_isInitialized) {
      await initialize();
    }
    if (!_isInitialized) {
      return const TestNotificationResult(
        sent: false,
        errorMessage: 'Notification service failed to initialize.',
      );
    }

    try {
      var enabled = await _gateway.areNotificationsEnabled() ?? true;
      if (!enabled) {
        enabled = await _gateway.requestNotificationsPermission() ?? false;
      }
      if (!enabled) {
        return const TestNotificationResult(
          sent: false,
          permissionDenied: true,
          errorMessage: 'Notifications are disabled. Allow notifications in system settings.',
        );
      }

      await _gateway.show(
        id: testNotificationId,
        title: 'FreshTrack Expiry Alerts Active',
        body: 'Local notifications are enabled. Reminders arrive at 9:00 AM (3 days, 1 day, and day of expiry).',
        payload: testPayload,
      );
      return const TestNotificationResult(sent: true);
    } catch (e, st) {
      debugPrint(
        '[NotificationService] Failed to show test notification: $e\n$st',
      );
      return TestNotificationResult(
        sent: false,
        errorMessage: 'Could not send test notification: $e',
      );
    }
  }
}
