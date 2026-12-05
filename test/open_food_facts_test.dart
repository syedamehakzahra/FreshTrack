import 'dart:convert';

import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;

import 'package:freshtrack/models/food_item.dart';
import 'package:freshtrack/models/scanned_product.dart';
import 'package:freshtrack/services/open_food_facts_service.dart';

class FakeHttpClient extends http.BaseClient {
  final Future<http.StreamedResponse> Function(http.BaseRequest request)
  _handler;

  FakeHttpClient(this._handler);

  @override
  Future<http.StreamedResponse> send(http.BaseRequest request) {
    return _handler(request);
  }
}

http.StreamedResponse _jsonResponse(
  String body, {
  int statusCode = 200,
  Map<String, String>? headers,
}) {
  return http.StreamedResponse(
    Stream.value(utf8.encode(body)),
    statusCode,
    headers: headers ?? {'content-type': 'application/json; charset=utf-8'},
  );
}

void main() {
  group('ScannedProduct model', () {
    test('instantiates with all fields and computes equality', () {
      const p1 = ScannedProduct(
        barcode: '3017620422003',
        name: 'Nutella',
        brand: 'Ferrero',
        category: 'Other',
        imageUrl: 'https://images.openfoodfacts.org/nutella.jpg',
        defaultStorageLocation: 'Pantry',
      );

      const p2 = ScannedProduct(
        barcode: '3017620422003',
        name: 'Nutella',
        brand: 'Ferrero',
        category: 'Other',
        imageUrl: 'https://images.openfoodfacts.org/nutella.jpg',
        defaultStorageLocation: 'Pantry',
      );

      const p3 = ScannedProduct(
        barcode: '3017620422003',
        name: 'Different Name',
        category: 'Other',
        defaultStorageLocation: 'Pantry',
      );

      expect(p1, equals(p2));
      expect(p1.hashCode, equals(p2.hashCode));
      expect(p1, isNot(equals(p3)));
      expect(p1.toMap(), {
        'barcode': '3017620422003',
        'name': 'Nutella',
        'brand': 'Ferrero',
        'category': 'Other',
        'imageUrl': 'https://images.openfoodfacts.org/nutella.jpg',
        'defaultStorageLocation': 'Pantry',
      });
    });
  });

  group('OpenFoodFactsService - Category & Storage Mapping', () {
    test('suggestStorageLocation maps conservatively', () {
      expect(OpenFoodFactsService.suggestStorageLocation('Dairy'), 'Fridge');
      expect(OpenFoodFactsService.suggestStorageLocation('Meat'), 'Fridge');
      expect(
        OpenFoodFactsService.suggestStorageLocation('Vegetables'),
        'Fridge',
      );
      expect(OpenFoodFactsService.suggestStorageLocation('Frozen'), 'Freezer');
      expect(OpenFoodFactsService.suggestStorageLocation('Fruits'), 'Pantry');
      expect(OpenFoodFactsService.suggestStorageLocation('Bakery'), 'Pantry');
      expect(OpenFoodFactsService.suggestStorageLocation('Drinks'), 'Pantry');
      expect(OpenFoodFactsService.suggestStorageLocation('Other'), 'Pantry');
      expect(OpenFoodFactsService.suggestStorageLocation('Unknown'), 'Pantry');
    });

    test('mapCategory handles diverse tags and categories', () {
      // Dairy
      expect(
        OpenFoodFactsService.mapCategory(['en:dairies', 'en:milks'], null),
        'Dairy',
      );
      expect(
        OpenFoodFactsService.mapCategory([
          'en:cheeses',
        ], 'Fromages au lait cru'),
        'Dairy',
      );
      expect(
        OpenFoodFactsService.mapCategory(null, 'Greek yogurt, low fat'),
        'Dairy',
      );

      // Meat & Fish
      expect(
        OpenFoodFactsService.mapCategory(['en:meats', 'en:beef'], null),
        'Meat',
      );
      expect(
        OpenFoodFactsService.mapCategory(['en:poultries', 'en:chickens'], null),
        'Meat',
      );
      expect(
        OpenFoodFactsService.mapCategory(['en:seafood', 'en:fishes'], null),
        'Meat',
      );
      expect(
        OpenFoodFactsService.mapCategory([
          'en:charcuterie',
          'en:sausages',
        ], null),
        'Meat',
      );

      // Vegetables
      expect(
        OpenFoodFactsService.mapCategory([
          'en:fresh-vegetables',
          'en:carrots',
        ], null),
        'Vegetables',
      );
      expect(
        OpenFoodFactsService.mapCategory(['en:salads', 'en:lettuces'], null),
        'Vegetables',
      );
      expect(
        OpenFoodFactsService.mapCategory(null, 'Pommes de terre fraîches'),
        'Vegetables',
      );

      // Fruits
      expect(
        OpenFoodFactsService.mapCategory(['en:fruits', 'en:apples'], null),
        'Fruits',
      );
      expect(
        OpenFoodFactsService.mapCategory([
          'en:fresh-fruits',
          'en:strawberries',
        ], null),
        'Fruits',
      );

      // Bakery
      expect(
        OpenFoodFactsService.mapCategory(['en:breads', 'en:baguettes'], null),
        'Bakery',
      );
      expect(
        OpenFoodFactsService.mapCategory(['en:biscuits', 'en:cookies'], null),
        'Bakery',
      );
      expect(
        OpenFoodFactsService.mapCategory([
          'en:pastries',
          'en:croissants',
        ], null),
        'Bakery',
      );

      // Drinks
      expect(
        OpenFoodFactsService.mapCategory(['en:beverages', 'en:sodas'], null),
        'Drinks',
      );
      expect(
        OpenFoodFactsService.mapCategory(['en:coffees'], 'Ground coffee'),
        'Drinks',
      );
      expect(
        OpenFoodFactsService.mapCategory(['en:teas'], 'Green tea leaves'),
        'Drinks',
      );

      // Frozen
      expect(
        OpenFoodFactsService.mapCategory([
          'en:frozen-foods',
          'en:frozen-pizzas',
        ], null),
        'Frozen',
      );
      expect(
        OpenFoodFactsService.mapCategory([
          'en:ice-creams',
        ], 'Vanilla ice cream'),
        'Frozen',
      );

      // Other fallback
      expect(
        OpenFoodFactsService.mapCategory(['en:unrecognized-item'], null),
        'Other',
      );
      expect(OpenFoodFactsService.mapCategory(null, null), 'Other');
      expect(OpenFoodFactsService.mapCategory([], ''), 'Other');
    });

    test('mapCategory prioritizes specialized classifications correctly', () {
      // Ice cream -> Frozen (before Dairy)
      expect(
        OpenFoodFactsService.mapCategory([
          'en:dairies',
          'en:desserts',
          'en:ice-creams',
        ], 'Ice cream with fresh cream'),
        'Frozen',
      );

      // Fruit juice -> Drinks (before Fruits)
      expect(
        OpenFoodFactsService.mapCategory([
          'en:plant-based-foods-and-beverages',
          'en:beverages',
          'en:fruit-juices',
        ], 'Pure orange juice'),
        'Drinks',
      );

      // Frozen vegetables -> Frozen (before Vegetables)
      expect(
        OpenFoodFactsService.mapCategory([
          'en:plant-based-foods',
          'en:frozen-foods',
          'en:frozen-vegetables',
        ], 'Frozen peas and carrots'),
        'Frozen',
      );

      // False positive prevention: graham crackers shouldn't match ham
      expect(
        OpenFoodFactsService.mapCategory([
          'en:biscuits',
          'en:crackers',
        ], 'Honey graham crackers'),
        'Bakery',
      );

      // False positive prevention: rice shouldn't match ice
      expect(
        OpenFoodFactsService.mapCategory([
          'en:cereals',
          'en:rices',
        ], 'Basmati rice'),
        'Other',
      );

      // False positive prevention: steak shouldn't match tea
      expect(
        OpenFoodFactsService.mapCategory([
          'en:meats',
          'en:beef-steaks',
        ], 'Sirloin steak'),
        'Meat',
      );
    });
  });

  group('OpenFoodFactsService - HTTP API lookup', () {
    test(
      'lookupBarcode successfully parses valid product with full data',
      () async {
        final fakeClient = FakeHttpClient((request) async {
          expect(
            request.url.toString(),
            'https://world.openfoodfacts.org/api/v2/product/737628064502.json'
            '?fields=code,product_name,product_name_en,brands,categories_tags,categories,image_url,image_front_small_url',
          );
          expect(request.headers['User-Agent'], OpenFoodFactsService.userAgent);

          return _jsonResponse(
            jsonEncode({
              'code': '737628064502',
              'status': 1,
              'product': {
                'product_name': 'Thai Peanut Noodle Kit',
                'product_name_en': 'Thai Peanut Noodle Kit',
                'brands': 'Simply Asia',
                'categories_tags': ['en:groceries', 'en:noodles'],
                'categories': 'Groceries, Noodles',
                'image_url': 'https://images.openfoodfacts.org/large.jpg',
                'image_front_small_url':
                    'https://images.openfoodfacts.org/small.jpg',
              },
            }),
          );
        });

        final service = OpenFoodFactsService(client: fakeClient);
        final product = await service.lookupBarcode('737628064502');

        expect(product, isNotNull);
        expect(product!.barcode, '737628064502');
        expect(product.name, 'Thai Peanut Noodle Kit');
        expect(product.brand, 'Simply Asia');
        expect(product.category, 'Other');
        expect(product.defaultStorageLocation, 'Pantry');
        expect(product.imageUrl, 'https://images.openfoodfacts.org/small.jpg');
      },
    );

    test(
      'lookupBarcode falls back to product_name_en when product_name is empty',
      () async {
        final fakeClient = FakeHttpClient((request) async {
          return _jsonResponse(
            jsonEncode({
              'code': '123456',
              'status': 1,
              'product': {
                'product_name': '',
                'product_name_en': 'English Cheddar Cheese',
                'brands': 'Cathedral City',
                'categories_tags': ['en:cheeses'],
              },
            }),
          );
        });

        final service = OpenFoodFactsService(client: fakeClient);
        final product = await service.lookupBarcode('123456');

        expect(product, isNotNull);
        expect(product!.name, 'English Cheddar Cheese');
        expect(product.brand, 'Cathedral City');
        expect(product.category, 'Dairy');
        expect(product.defaultStorageLocation, 'Fridge');
        expect(product.imageUrl, isNull);
      },
    );

    test(
      'lookupBarcode falls back to brand when name is completely missing',
      () async {
        final fakeClient = FakeHttpClient((request) async {
          return _jsonResponse(
            jsonEncode({
              'code': '999999',
              'status': 1,
              'product': {
                'brands': 'Organic Valley Milk',
                'categories_tags': ['en:milks'],
              },
            }),
          );
        });

        final service = OpenFoodFactsService(client: fakeClient);
        final product = await service.lookupBarcode('999999');

        expect(product, isNotNull);
        expect(product!.name, 'Organic Valley Milk');
        expect(product.category, 'Dairy');
        expect(product.defaultStorageLocation, 'Fridge');
      },
    );

    test(
      'lookupBarcode returns null when status is 0 (product not found)',
      () async {
        final fakeClient = FakeHttpClient((request) async {
          return _jsonResponse(
            jsonEncode({
              'code': '0000000000000',
              'status': 0,
              'status_verbose': 'product not found',
            }),
          );
        });

        final service = OpenFoodFactsService(client: fakeClient);
        final product = await service.lookupBarcode('0000000000000');

        expect(product, isNull);
      },
    );

    test('lookupBarcode returns null on 404 HTTP status', () async {
      final fakeClient = FakeHttpClient((request) async {
        return _jsonResponse('{"error": "not found"}', statusCode: 404);
      });

      final service = OpenFoodFactsService(client: fakeClient);
      final product = await service.lookupBarcode('404040404');

      expect(product, isNull);
    });

    test('lookupBarcode returns null on 500 HTTP status', () async {
      final fakeClient = FakeHttpClient((request) async {
        return _jsonResponse('Internal Server Error', statusCode: 500);
      });

      final service = OpenFoodFactsService(client: fakeClient);
      final product = await service.lookupBarcode('500500500');

      expect(product, isNull);
    });

    test('lookupBarcode returns null on malformed JSON', () async {
      final fakeClient = FakeHttpClient((request) async {
        return _jsonResponse('{"incomplete_json:');
      });

      final service = OpenFoodFactsService(client: fakeClient);
      final product = await service.lookupBarcode('111222');

      expect(product, isNull);
    });

    test('lookupBarcode returns null on network exception', () async {
      final fakeClient = FakeHttpClient((request) async {
        throw http.ClientException('Network connection failed');
      });

      final service = OpenFoodFactsService(client: fakeClient);
      final product = await service.lookupBarcode('111222');

      expect(product, isNull);
    });

    test('lookupBarcode returns null on timeout', () async {
      final fakeClient = FakeHttpClient((request) async {
        await Future.delayed(const Duration(milliseconds: 50));
        return _jsonResponse(
          jsonEncode({
            'status': 1,
            'product': {'product_name': 'Slow Product'},
          }),
        );
      });

      final service = OpenFoodFactsService(
        client: fakeClient,
        timeout: const Duration(milliseconds: 10),
      );
      final product = await service.lookupBarcode('111222');

      expect(product, isNull);
    });

    test('lookupBarcode returns null on empty or blank barcode without calling network', () async {
      var called = false;
      final fakeClient = FakeHttpClient((request) async {
        called = true;
        return _jsonResponse('{}');
      });

      final service = OpenFoodFactsService(client: fakeClient);
      final res1 = await service.lookupBarcode('');
      final res2 = await service.lookupBarcode('   ');

      expect(res1, isNull);
      expect(res2, isNull);
      expect(called, isFalse);
    });

    test('lookupBarcode returns null if product object is missing or has no name/brand', () async {
      final fakeClient = FakeHttpClient((request) async {
        return _jsonResponse(
          jsonEncode({
            'code': '123',
            'status': 1,
            'product': {
              'categories_tags': ['en:milks'],
            },
          }),
        );
      });

      final service = OpenFoodFactsService(client: fakeClient);
      final product = await service.lookupBarcode('123');

      expect(product, isNull);
    });
  });

  group('FoodItem Barcode Integration & Backward Compatibility', () {
    test('serializes and deserializes barcode cleanly', () {
      final itemWithBarcode = FoodItem(
        id: 'item_1',
        name: 'Whole Milk',
        category: 'Dairy',
        storageLocation: 'Fridge',
        quantity: 2,
        expiryDate: DateTime(2026, 12, 1),
        barcode: '012345678901',
      );

      final map = itemWithBarcode.toMap();
      expect(map['barcode'], '012345678901');

      final reconstructed = FoodItem.fromMap('item_1', map);
      expect(reconstructed.barcode, '012345678901');
      expect(reconstructed.name, 'Whole Milk');
      expect(reconstructed.quantity, 2);
    });

    test('backward compatibility: handles maps without barcode field', () {
      final legacyMap = <String, dynamic>{
        'name': 'Old Legacy Bread',
        'category': 'Bakery',
        'storageLocation': 'Pantry',
        'quantity': 1,
        'expiryDate': DateTime(2026, 11, 30),
      };

      final item = FoodItem.fromMap('legacy_1', legacyMap);
      expect(item.barcode, isNull);

      final exportedMap = item.toMap();
      expect(exportedMap.containsKey('barcode'), isFalse);
    });

    test('buildForSave assigns new barcode or preserves existing barcode', () {
      final initialItem = FoodItem.buildForSave(
        name: 'Greek Yogurt',
        category: 'Dairy',
        storageLocation: 'Fridge',
        quantity: 1,
        expiryDate: DateTime(2026, 12, 5),
        barcode: '3017620422003',
      );
      expect(initialItem.barcode, '3017620422003');

      // Edit without specifying barcode: preserves existing
      final editedItem = FoodItem.buildForSave(
        existing: initialItem,
        name: 'Greek Yogurt (Updated)',
        category: 'Dairy',
        storageLocation: 'Fridge',
        quantity: 2,
        expiryDate: DateTime(2026, 12, 5),
      );
      expect(editedItem.barcode, '3017620422003');

      // Edit with updated barcode
      final updatedBarcodeItem = FoodItem.buildForSave(
        existing: editedItem,
        name: 'Greek Yogurt (Updated)',
        category: 'Dairy',
        storageLocation: 'Fridge',
        quantity: 2,
        expiryDate: DateTime(2026, 12, 5),
        barcode: '999888777666',
      );
      expect(updatedBarcodeItem.barcode, '999888777666');

      // Edit with empty barcode string clears it
      final clearedBarcodeItem = FoodItem.buildForSave(
        existing: updatedBarcodeItem,
        name: 'Greek Yogurt (Updated)',
        category: 'Dairy',
        storageLocation: 'Fridge',
        quantity: 2,
        expiryDate: DateTime(2026, 12, 5),
        barcode: '',
      );
      expect(clearedBarcodeItem.barcode, isNull);
    });

    test(
      'buildMergedItem preserves existing barcode or adopts provided barcode',
      () {
        final existingItem = FoodItem(
          id: 'existing_1',
          name: 'Cheddar',
          category: 'Dairy',
          storageLocation: 'Fridge',
          quantity: 2,
          expiryDate: DateTime(2026, 12, 10),
          barcode: '111222333',
        );

        // Merging without new barcode preserves existing barcode
        final merged1 = FoodItem.buildMergedItem(
          existing: existingItem,
          fallbackName: 'Cheddar',
          category: 'Dairy',
          storageLocation: 'Fridge',
          addedQuantity: 1,
          addedValue: null,
          expiryDate: DateTime(2026, 12, 10),
        );
        expect(merged1.barcode, '111222333');
        expect(merged1.quantity, 3);

        // Existing without barcode adopts new barcode
        final unbarcodedItem = FoodItem(
          id: 'existing_2',
          name: 'Apples',
          category: 'Fruits',
          storageLocation: 'Pantry',
          quantity: 4,
          expiryDate: DateTime(2026, 12, 10),
        );
        final merged2 = FoodItem.buildMergedItem(
          existing: unbarcodedItem,
          fallbackName: 'Apples',
          category: 'Fruits',
          storageLocation: 'Pantry',
          addedQuantity: 2,
          addedValue: null,
          expiryDate: DateTime(2026, 12, 10),
          barcode: '444555666',
        );
        expect(merged2.barcode, '444555666');
        expect(merged2.quantity, 6);
      },
    );
  });
}
