import 'dart:async';
import 'dart:convert';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;

import 'package:freshtrack/models/food_item.dart';
import 'package:freshtrack/screens/add_edit_screen.dart';
import 'package:freshtrack/screens/barcode_scanner_screen.dart';
import 'package:freshtrack/services/food_service.dart';
import 'package:freshtrack/services/notification_service.dart';
import 'package:freshtrack/services/open_food_facts_service.dart';

import 'helpers/in_memory_pantry_store.dart';

class _FakeHttpClient extends http.BaseClient {
  final Future<http.StreamedResponse> Function(http.BaseRequest request)
  _handler;

  _FakeHttpClient(this._handler);

  @override
  Future<http.StreamedResponse> send(http.BaseRequest request) {
    return _handler(request);
  }
}

class _NoopNotificationService extends Fake implements NotificationService {
  @override
  Future<void> scheduleItemReminders(FoodItem item) async {}

  @override
  Future<void> cancelItemReminders(String itemId) async {}
}

class _RecordingNavigatorObserver extends NavigatorObserver {
  final List<Route<dynamic>> pushedRoutes = [];

  @override
  void didPush(Route<dynamic> route, Route<dynamic>? previousRoute) {
    pushedRoutes.add(route);
    super.didPush(route, previousRoute);
  }
}

http.StreamedResponse _jsonResponse(String body, {int statusCode = 200}) {
  return http.StreamedResponse(
    Stream.value(utf8.encode(body)),
    statusCode,
    headers: {'content-type': 'application/json; charset=utf-8'},
  );
}

Future<void> _selectTodayExpiry(WidgetTester tester) async {
  final dateBtn = find.text('Choose expiry date');
  await tester.drag(find.byType(SingleChildScrollView), const Offset(0, -250));
  await tester.pumpAndSettle();
  await tester.ensureVisible(dateBtn);
  await tester.pumpAndSettle();
  await tester.tap(dateBtn);
  await tester.pumpAndSettle();
  await tester.tap(find.text('OK'));
  await tester.pumpAndSettle();
}

Future<void> _tapScanBarcodeButton(WidgetTester tester) async {
  final scanBtn = find.byKey(const Key('scan_barcode_button'));
  await tester.drag(find.byType(SingleChildScrollView), const Offset(0, 300));
  await tester.pumpAndSettle();
  await tester.ensureVisible(scanBtn);
  await tester.pumpAndSettle();
  await tester.tap(scanBtn);
}

void main() {
  group('AddEditScreen Barcode Integration Tests', () {
    testWidgets(
      'tapping scanner icon opens BarcodeScannerScreen when no override is set',
      (tester) async {
        final observer = _RecordingNavigatorObserver();

        await tester.pumpWidget(
          MaterialApp(
            navigatorObservers: [observer],
            home: const AddEditScreen(userId: 'uid_test'),
          ),
        );

        final scanBtn = find.byKey(const Key('scan_barcode_button'));
        expect(scanBtn, findsOneWidget);

        await tester.tap(scanBtn);
        await tester.pump();

        expect(
          observer.pushedRoutes.any(
            (r) =>
                r is MaterialPageRoute &&
                r.builder(tester.element(find.byType(Navigator)))
                    is BarcodeScannerScreen,
          ),
          isTrue,
        );
      },
    );

    testWidgets('cancelling scanner makes no changes to form fields', (
      tester,
    ) async {
      var apiCalled = false;
      final apiService = OpenFoodFactsService(
        client: _FakeHttpClient((_) async {
          apiCalled = true;
          return _jsonResponse('{}');
        }),
      );

      await tester.pumpWidget(
        MaterialApp(
          home: AddEditScreen(
            userId: 'uid_test',
            openFoodFactsService: apiService,
            scanBarcodeOverride: (_) async => null,
          ),
        ),
      );

      final nameField = find.widgetWithText(TextFormField, 'Food name');
      await tester.enterText(nameField, 'Manual Pasta');
      await tester.pump();

      await tester.tap(find.byKey(const Key('scan_barcode_button')));
      await tester.pumpAndSettle();

      expect(apiCalled, isFalse);
      expect(find.text('Manual Pasta'), findsOneWidget);
      expect(find.byKey(const Key('barcode_lookup_feedback')), findsNothing);
      expect(find.byKey(const Key('attached_barcode_badge')), findsNothing);
    });

    testWidgets(
      'successful lookup shows loading state, populates name/category/storage, and leaves expiry/qty/price untouched',
      (tester) async {
        final responseCompleter = Completer<http.StreamedResponse>();
        final apiService = OpenFoodFactsService(
          client: _FakeHttpClient((request) => responseCompleter.future),
        );

        await tester.pumpWidget(
          MaterialApp(
            home: AddEditScreen(
              userId: 'uid_test',
              openFoodFactsService: apiService,
              scanBarcodeOverride: (_) async => '3017620422003',
            ),
          ),
        );

        // Pre-fill quantity and price; leave name empty
        await tester.enterText(
          find.widgetWithText(TextFormField, 'Quantity'),
          '3',
        );
        await tester.enterText(
          find.widgetWithText(TextFormField, 'Total price (Rs., optional)'),
          '450',
        );
        await tester.pumpAndSettle();

        await _tapScanBarcodeButton(tester);
        await tester.pump();

        // Loading indicator & feedback visible during lookup
        expect(find.byKey(const Key('barcode_lookup_spinner')), findsOneWidget);
        expect(
          find.text('Looking up product (3017620422003)...'),
          findsOneWidget,
        );

        // Complete lookup with a Dairy product
        responseCompleter.complete(
          _jsonResponse(
            jsonEncode({
              'code': '3017620422003',
              'status': 1,
              'product': {
                'product_name': 'Greek Yogurt',
                'brands': 'Fage',
                'categories_tags': ['en:dairies', 'en:yogurts'],
              },
            }),
          ),
        );
        await tester.pumpAndSettle();

        expect(find.byKey(const Key('barcode_lookup_spinner')), findsNothing);
        expect(find.text('Greek Yogurt'), findsOneWidget);
        expect(find.text('Dairy'), findsOneWidget);
        expect(find.text('Fridge'), findsOneWidget);
        expect(find.text('Product found: Greek Yogurt • Fage'), findsOneWidget);
        expect(find.text('Barcode: 3017620422003'), findsOneWidget);

        // Quantity, price, and expiry date remain untouched
        final qtyWidget = tester.widget<TextFormField>(
          find.widgetWithText(TextFormField, 'Quantity'),
        );
        expect(qtyWidget.controller?.text, '3');

        final priceWidget = tester.widget<TextFormField>(
          find.widgetWithText(TextFormField, 'Total price (Rs., optional)'),
        );
        expect(priceWidget.controller?.text, '450');

        expect(find.text('Choose expiry date'), findsOneWidget);
      },
    );

    testWidgets(
      'unknown barcode keeps barcode in state, displays friendly message, and allows manual save with barcode persistence',
      (tester) async {
        final store = InMemoryPantryStore();
        final foodService = FoodService(
          userId: 'uid_test',
          store: store,
          notifications: _NoopNotificationService(),
        );
        final apiService = OpenFoodFactsService(
          client: _FakeHttpClient((_) async {
            return _jsonResponse(
              jsonEncode({'code': '999000111222', 'status': 0}),
            );
          }),
        );

        await tester.pumpWidget(
          MaterialApp(
            home: AddEditScreen(
              userId: 'uid_test',
              foodService: foodService,
              openFoodFactsService: apiService,
              scanBarcodeOverride: (_) async => '999000111222',
            ),
          ),
        );

        await tester.tap(find.byKey(const Key('scan_barcode_button')));
        await tester.pumpAndSettle();

        expect(apiService.lastOutcome, BarcodeLookupOutcome.notFound);
        expect(
          find.textContaining('Product not found in Open Food Facts'),
          findsOneWidget,
        );
        expect(find.text('Barcode: 999000111222'), findsOneWidget);

        // Enter product name manually and save
        await tester.enterText(
          find.widgetWithText(TextFormField, 'Food name'),
          'Local Honey Jar',
        );
        await _selectTodayExpiry(tester);

        final saveBtn = find.widgetWithText(FilledButton, 'Save');
        await tester.ensureVisible(saveBtn);
        await tester.pumpAndSettle();
        await tester.tap(saveBtn);
        await tester.pumpAndSettle();

        final items = store.snapshotPantry('uid_test');
        expect(items.length, 1);
        expect(items.single.name, 'Local Honey Jar');
        expect(items.single.barcode, '999000111222');
      },
    );

    testWidgets(
      'network failure fallback preserves barcode, shows lookup failed message, and does not block saving',
      (tester) async {
        final store = InMemoryPantryStore();
        final foodService = FoodService(
          userId: 'uid_test',
          store: store,
          notifications: _NoopNotificationService(),
        );
        final apiService = OpenFoodFactsService(
          client: _FakeHttpClient((_) async {
            throw http.ClientException('No internet');
          }),
        );

        await tester.pumpWidget(
          MaterialApp(
            home: AddEditScreen(
              userId: 'uid_test',
              foodService: foodService,
              openFoodFactsService: apiService,
              scanBarcodeOverride: (_) async => '123456789012',
            ),
          ),
        );

        await tester.tap(find.byKey(const Key('scan_barcode_button')));
        await tester.pumpAndSettle();

        expect(apiService.lastOutcome, BarcodeLookupOutcome.networkError);
        expect(
          find.textContaining('Lookup failed (check internet connection)'),
          findsOneWidget,
        );
        expect(find.text('Barcode: 123456789012'), findsOneWidget);

        // User can still enter details manually and save
        await tester.enterText(
          find.widgetWithText(TextFormField, 'Food name'),
          'Offline Oats',
        );
        await _selectTodayExpiry(tester);

        final saveBtn = find.widgetWithText(FilledButton, 'Save');
        await tester.ensureVisible(saveBtn);
        await tester.pumpAndSettle();
        await tester.tap(saveBtn);
        await tester.pumpAndSettle();

        final items = store.snapshotPantry('uid_test');
        expect(items.length, 1);
        expect(items.single.name, 'Offline Oats');
        expect(items.single.barcode, '123456789012');
      },
    );

    testWidgets(
      'timeout fallback shows timeout feedback without blocking manual entry',
      (tester) async {
        final apiService = OpenFoodFactsService(
          timeout: const Duration(milliseconds: 10),
          client: _FakeHttpClient((_) async {
            await Future<void>.delayed(const Duration(milliseconds: 50));
            return _jsonResponse('{}');
          }),
        );

        await tester.pumpWidget(
          MaterialApp(
            home: AddEditScreen(
              userId: 'uid_test',
              openFoodFactsService: apiService,
              scanBarcodeOverride: (_) async => '555666777888',
            ),
          ),
        );

        await tester.tap(find.byKey(const Key('scan_barcode_button')));
        await tester.pumpAndSettle();

        expect(apiService.lastOutcome, BarcodeLookupOutcome.timeout);
        expect(find.textContaining('Product lookup timed out'), findsOneWidget);
        expect(find.text('Barcode: 555666777888'), findsOneWidget);
      },
    );

    testWidgets(
      'requests confirmation before replacing existing user-entered data and preserves qty and price',
      (tester) async {
        final apiService = OpenFoodFactsService(
          client: _FakeHttpClient((_) async {
            return _jsonResponse(
              jsonEncode({
                'code': '888777666555',
                'status': 1,
                'product': {
                  'product_name': 'Sparkling Apple Juice',
                  'categories_tags': ['en:beverages', 'en:fruit-juices'],
                },
              }),
            );
          }),
        );

        await tester.pumpWidget(
          MaterialApp(
            home: AddEditScreen(
              userId: 'uid_test',
              openFoodFactsService: apiService,
              scanBarcodeOverride: (_) async => '888777666555',
            ),
          ),
        );

        await tester.enterText(
          find.widgetWithText(TextFormField, 'Food name'),
          'My Custom Drink',
        );
        await tester.enterText(
          find.widgetWithText(TextFormField, 'Quantity'),
          '5',
        );
        await tester.enterText(
          find.widgetWithText(TextFormField, 'Total price (Rs., optional)'),
          '900',
        );
        await tester.pumpAndSettle();

        // First scan -> Decline replacement
        await _tapScanBarcodeButton(tester);
        await tester.pumpAndSettle();

        expect(find.text('Replace existing details?'), findsOneWidget);
        await tester.tap(find.text('Keep current'));
        await tester.pumpAndSettle();

        expect(find.text('My Custom Drink'), findsOneWidget);
        expect(find.byKey(const Key('attached_barcode_badge')), findsNothing);

        // Second scan -> Confirm replacement
        await _tapScanBarcodeButton(tester);
        await tester.pumpAndSettle();

        expect(find.text('Replace existing details?'), findsOneWidget);
        await tester.tap(find.text('Replace'));
        await tester.pumpAndSettle();

        expect(find.text('Sparkling Apple Juice'), findsOneWidget);
        expect(find.text('Drinks'), findsOneWidget);
        expect(find.text('Barcode: 888777666555'), findsOneWidget);

        // Existing quantity and price are preserved
        final qtyWidget = tester.widget<TextFormField>(
          find.widgetWithText(TextFormField, 'Quantity'),
        );
        expect(qtyWidget.controller?.text, '5');

        final priceWidget = tester.widget<TextFormField>(
          find.widgetWithText(TextFormField, 'Total price (Rs., optional)'),
        );
        expect(priceWidget.controller?.text, '900');
      },
    );

    testWidgets(
      'editing an existing item preserves barcode when not re-scanned and updates only after confirmation',
      (tester) async {
        final store = InMemoryPantryStore();
        final foodService = FoodService(
          userId: 'uid_test',
          store: store,
          notifications: _NoopNotificationService(),
        );

        final existing = FoodItem.buildForSave(
          name: 'Whole Milk',
          category: 'Dairy',
          storageLocation: 'Fridge',
          quantity: 2,
          totalPrice: 500,
          expiryDate: DateTime(2026, 12, 20),
          barcode: '111222333444',
        );
        await foodService.addItem(existing);
        final savedBefore = store.snapshotPantry('uid_test').single;
        expect(savedBefore.barcode, '111222333444');

        final apiService = OpenFoodFactsService(
          client: _FakeHttpClient((_) async {
            return _jsonResponse(
              jsonEncode({
                'code': '555444333222',
                'status': 1,
                'product': {
                  'product_name': 'Almond Milk',
                  'categories_tags': ['en:dairies'],
                },
              }),
            );
          }),
        );

        // 1) Push in edit mode, decline scanned replacement, change qty, save -> keeps 111222333444
        await tester.pumpWidget(
          MaterialApp(
            home: Scaffold(
              body: Builder(
                builder: (ctx) => ElevatedButton(
                  onPressed: () {
                    Navigator.of(ctx).push(
                      MaterialPageRoute(
                        builder: (_) => AddEditScreen(
                          userId: 'uid_test',
                          item: savedBefore,
                          foodService: foodService,
                          openFoodFactsService: apiService,
                          scanBarcodeOverride: (_) async => '555444333222',
                        ),
                      ),
                    );
                  },
                  child: const Text('Edit Step 1'),
                ),
              ),
            ),
          ),
        );
        await tester.tap(find.text('Edit Step 1'));
        await tester.pumpAndSettle();

        expect(find.text('Barcode: 111222333444'), findsOneWidget);

        await tester.tap(find.byKey(const Key('scan_barcode_button')));
        await tester.pumpAndSettle();
        await tester.tap(find.text('Keep current'));
        await tester.pumpAndSettle();

        expect(find.text('Whole Milk'), findsOneWidget);
        expect(find.text('Barcode: 111222333444'), findsOneWidget);

        await tester.enterText(
          find.widgetWithText(TextFormField, 'Quantity'),
          '4',
        );
        await tester.pump();

        final updateBtn = find.widgetWithText(FilledButton, 'Update');
        await tester.ensureVisible(updateBtn);
        await tester.pumpAndSettle();
        await tester.tap(updateBtn);
        await tester.pumpAndSettle();

        var afterFirstUpdate = store.snapshotPantry('uid_test').single;
        expect(afterFirstUpdate.name, 'Whole Milk');
        expect(afterFirstUpdate.quantity, 4);
        expect(afterFirstUpdate.barcode, '111222333444');

        // 2) Push again, scan new barcode and confirm -> updates barcode and details
        await tester.pumpWidget(
          MaterialApp(
            key: const ValueKey('edit_2_app'),
            home: Scaffold(
              body: Builder(
                builder: (ctx) => ElevatedButton(
                  onPressed: () {
                    Navigator.of(ctx).push(
                      MaterialPageRoute(
                        builder: (_) => AddEditScreen(
                          userId: 'uid_test',
                          item: afterFirstUpdate,
                          foodService: foodService,
                          openFoodFactsService: apiService,
                          scanBarcodeOverride: (_) async => '555444333222',
                        ),
                      ),
                    );
                  },
                  child: const Text('Edit Step 2'),
                ),
              ),
            ),
          ),
        );
        await tester.tap(find.text('Edit Step 2'));
        await tester.pumpAndSettle();

        await _tapScanBarcodeButton(tester);
        await tester.pumpAndSettle();
        await tester.tap(find.text('Replace'));
        await tester.pumpAndSettle();

        expect(find.text('Almond Milk'), findsOneWidget);
        expect(find.text('Barcode: 555444333222'), findsOneWidget);

        final updateBtn2 = find.widgetWithText(FilledButton, 'Update');
        await tester.ensureVisible(updateBtn2);
        await tester.pumpAndSettle();
        await tester.tap(updateBtn2);
        await tester.pumpAndSettle();

        final afterSecondUpdate = store.snapshotPantry('uid_test').single;
        expect(afterSecondUpdate.name, 'Almond Milk');
        expect(afterSecondUpdate.quantity, 4);
        expect(afterSecondUpdate.totalPrice, 500);
        expect(afterSecondUpdate.barcode, '555444333222');
      },
    );

    testWidgets(
      'manual entry without scanning saves cleanly without barcode and keeps expiry batch separation',
      (tester) async {
        final store = InMemoryPantryStore();
        final foodService = FoodService(
          userId: 'uid_test',
          store: store,
          notifications: _NoopNotificationService(),
        );

        await tester.pumpWidget(
          MaterialApp(
            home: AddEditScreen(userId: 'uid_test', foodService: foodService),
          ),
        );

        await tester.enterText(
          find.widgetWithText(TextFormField, 'Food name'),
          'Fresh Tomatoes',
        );
        await tester.enterText(
          find.widgetWithText(TextFormField, 'Quantity'),
          '6',
        );
        await _selectTodayExpiry(tester);

        final saveBtn = find.widgetWithText(FilledButton, 'Save');
        await tester.ensureVisible(saveBtn);
        await tester.pumpAndSettle();
        await tester.tap(saveBtn);
        await tester.pumpAndSettle();

        final items = store.snapshotPantry('uid_test');
        expect(items.length, 1);
        expect(items.single.name, 'Fresh Tomatoes');
        expect(items.single.barcode, isNull);
        expect(items.single.toMap().containsKey('barcode'), isFalse);

        // Verify same scanned product with two different expiry dates stays separate batches
        final batch1 = FoodItem.buildForSave(
          name: 'Greek Yogurt',
          category: 'Dairy',
          storageLocation: 'Fridge',
          quantity: 1,
          expiryDate: DateTime(2026, 12, 20),
          barcode: '3017620422003',
        );
        final batch2 = FoodItem.buildForSave(
          name: 'Greek Yogurt',
          category: 'Dairy',
          storageLocation: 'Fridge',
          quantity: 2,
          expiryDate: DateTime(2026, 12, 28),
          barcode: '3017620422003',
        );
        await foodService.addItem(batch1);
        await foodService.addItem(batch2);

        final allItems = store.snapshotPantry('uid_test');
        expect(allItems.length, 3);
        expect(allItems.where((i) => i.barcode == '3017620422003').length, 2);
      },
    );
  });
}
