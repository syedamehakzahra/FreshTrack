import 'dart:async';
import 'dart:convert';

import 'package:http/http.dart' as http;

import '../models/scanned_product.dart';

enum BarcodeLookupOutcome {
  idle,
  found,
  notFound,
  timeout,
  networkError,
  invalidResponse,
}

class OpenFoodFactsService {
  static const String userAgent =
      'FreshTrack - Android - Version 1.0.0 - https://github.com/FreshTrack';

  static const Duration defaultTimeout = Duration(seconds: 8);

  final http.Client _client;
  final bool _isCustomClient;
  final Duration timeout;
  BarcodeLookupOutcome _lastOutcome = BarcodeLookupOutcome.idle;

  BarcodeLookupOutcome get lastOutcome => _lastOutcome;

  OpenFoodFactsService({http.Client? client, this.timeout = defaultTimeout})
    : _client = client ?? http.Client(),
      _isCustomClient = client != null;

  void dispose() {
    if (!_isCustomClient) {
      _client.close();
    }
  }

  /// Looks up a product by its barcode on Open Food Facts.
  /// Returns `null` if the product is not found, the response is malformed,
  /// or a network error/timeout occurs. Check [lastOutcome] for details.
  Future<ScannedProduct?> lookupBarcode(String barcode) async {
    final cleanedBarcode = barcode.trim();
    if (cleanedBarcode.isEmpty) {
      _lastOutcome = BarcodeLookupOutcome.notFound;
      return null;
    }

    final uri = Uri.parse(
      'https://world.openfoodfacts.org/api/v2/product/$cleanedBarcode.json'
      '?fields=code,product_name,product_name_en,brands,categories_tags,categories,image_url,image_front_small_url',
    );

    try {
      final response = await _client
          .get(
            uri,
            headers: const {
              'User-Agent': userAgent,
              'Accept': 'application/json',
            },
          )
          .timeout(timeout);

      if (response.statusCode == 404) {
        _lastOutcome = BarcodeLookupOutcome.notFound;
        return null;
      }
      if (response.statusCode != 200) {
        _lastOutcome = BarcodeLookupOutcome.invalidResponse;
        return null;
      }

      final dynamic decoded = jsonDecode(response.body);
      if (decoded is! Map<String, dynamic>) {
        _lastOutcome = BarcodeLookupOutcome.invalidResponse;
        return null;
      }

      final status = decoded['status'];
      if (status != 1 && status != '1') {
        _lastOutcome = BarcodeLookupOutcome.notFound;
        return null;
      }

      final product = decoded['product'];
      if (product is! Map<String, dynamic>) {
        _lastOutcome = BarcodeLookupOutcome.notFound;
        return null;
      }

      String? name = (product['product_name'] as String?)?.trim();
      if (name == null || name.isEmpty) {
        name = (product['product_name_en'] as String?)?.trim();
      }
      final rawBrand = (product['brands'] as String?)?.trim();
      final brand = (rawBrand != null && rawBrand.isNotEmpty) ? rawBrand : null;

      if (name == null || name.isEmpty) {
        if (brand != null && brand.isNotEmpty) {
          name = brand;
        } else {
          _lastOutcome = BarcodeLookupOutcome.notFound;
          return null;
        }
      }

      final rawCategoriesTags = product['categories_tags'] as List<dynamic>?;
      final rawCategories = product['categories'] as String?;
      final category = mapCategory(rawCategoriesTags, rawCategories);

      final rawImageUrl =
          (product['image_front_small_url'] as String?)?.trim() ??
          (product['image_url'] as String?)?.trim();
      final imageUrl = (rawImageUrl != null && rawImageUrl.isNotEmpty)
          ? rawImageUrl
          : null;

      final defaultStorage = suggestStorageLocation(category);

      _lastOutcome = BarcodeLookupOutcome.found;
      return ScannedProduct(
        barcode: cleanedBarcode,
        name: name,
        brand: brand,
        category: category,
        imageUrl: imageUrl,
        defaultStorageLocation: defaultStorage,
      );
    } on TimeoutException {
      _lastOutcome = BarcodeLookupOutcome.timeout;
      return null;
    } on FormatException {
      _lastOutcome = BarcodeLookupOutcome.invalidResponse;
      return null;
    } catch (_) {
      _lastOutcome = BarcodeLookupOutcome.networkError;
      return null;
    }
  }

  /// Suggests a conservative storage location based on the mapped category.
  static String suggestStorageLocation(String category) {
    switch (category) {
      case 'Dairy':
      case 'Meat':
      case 'Vegetables':
        return 'Fridge';
      case 'Frozen':
        return 'Freezer';
      case 'Fruits':
      case 'Bakery':
      case 'Drinks':
      case 'Other':
      default:
        return 'Pantry';
    }
  }

  /// Maps Open Food Facts `categories_tags` and `categories` text to one of
  /// FreshTrack's 8 categories: 'Dairy', 'Meat', 'Vegetables', 'Fruits',
  /// 'Bakery', 'Drinks', 'Frozen', or 'Other'.
  static String mapCategory(
    List<dynamic>? categoriesTags,
    String? rawCategories,
  ) {
    final tokens = <String>{};
    final phraseBuffer = StringBuffer();

    void extractTokens(String text) {
      phraseBuffer.write(' ');
      phraseBuffer.write(text.toLowerCase());
      phraseBuffer.write(' ');

      final normalized = text.toLowerCase().replaceAll(
        RegExp(r'[^a-z0-9àâäéèêëîïôöùûüçñ-]'),
        ' ',
      );
      final parts = normalized.split(RegExp(r'\s+'));
      for (final part in parts) {
        final subparts = part.split('-');
        for (final sub in subparts) {
          final trimmed = sub.trim();
          if (trimmed.length >= 2 &&
              trimmed != 'en' &&
              trimmed != 'fr' &&
              trimmed != 'de' &&
              trimmed != 'es') {
            tokens.add(trimmed);
          }
        }
      }
    }

    if (categoriesTags != null) {
      for (final tag in categoriesTags) {
        if (tag is String) {
          extractTokens(tag);
        }
      }
    }

    if (rawCategories != null) {
      extractTokens(rawCategories);
    }

    if (tokens.isEmpty && phraseBuffer.isEmpty) {
      return 'Other';
    }

    final fullText = phraseBuffer.toString();

    // Priority matching: Frozen, Dairy, Meat, Drinks, Bakery, Vegetables, Fruits
    for (final rule in _categoryRules) {
      for (final phrase in rule.phrases) {
        if (fullText.contains(phrase)) {
          return rule.category;
        }
      }
      for (final token in rule.tokens) {
        if (tokens.contains(token)) {
          return rule.category;
        }
      }
    }

    return 'Other';
  }

  static const List<_CategoryRule> _categoryRules = [
    _CategoryRule(
      category: 'Frozen',
      phrases: ['ice cream', 'ice-cream', 'ice cream', 'creme glacee'],
      tokens: {
        'frozen',
        'surgelé',
        'surgelés',
        'surgele',
        'surgeles',
        'tiefkühl',
        'tiefkuhl',
        'glace',
        'glaces',
        'sorbet',
        'sorbets',
        'popsicle',
        'popsicles',
      },
    ),
    _CategoryRule(
      category: 'Dairy',
      tokens: {
        'dairy',
        'dairies',
        'milk',
        'milks',
        'cheese',
        'cheeses',
        'fromage',
        'fromages',
        'lait',
        'laits',
        'laitier',
        'laitiers',
        'yogurt',
        'yogurts',
        'yoghurt',
        'yoghurts',
        'yaourt',
        'yaourts',
        'butter',
        'butters',
        'beurre',
        'beurres',
        'cream',
        'creams',
        'crème',
        'crèmes',
        'creme',
        'cremes',
        'kefir',
        'curd',
        'quark',
      },
    ),
    _CategoryRule(
      category: 'Meat',
      phrases: ['fruits de mer', 'hot dog', 'hot dogs'],
      tokens: {
        'meat',
        'meats',
        'viande',
        'viandes',
        'beef',
        'boeuf',
        'pork',
        'porc',
        'poultry',
        'poultries',
        'chicken',
        'chickens',
        'volaille',
        'volailles',
        'poulet',
        'poulets',
        'turkey',
        'turkeys',
        'dinde',
        'dindes',
        'sausage',
        'sausages',
        'saucisse',
        'saucisses',
        'ham',
        'hams',
        'jambon',
        'jambons',
        'bacon',
        'bacons',
        'steak',
        'steaks',
        'fish',
        'fishes',
        'poisson',
        'poissons',
        'seafood',
        'seafoods',
        'salmon',
        'salmons',
        'saumon',
        'tuna',
        'thon',
        'shrimp',
        'shrimps',
        'crevette',
        'crevettes',
      },
    ),
    _CategoryRule(
      category: 'Drinks',
      tokens: {
        'beverage',
        'beverages',
        'drink',
        'drinks',
        'boisson',
        'boissons',
        'juice',
        'juices',
        'jus',
        'soda',
        'sodas',
        'tea',
        'teas',
        'thé',
        'thés',
        'the',
        'coffee',
        'coffees',
        'café',
        'cafés',
        'cafe',
        'water',
        'waters',
        'eau',
        'eaux',
        'beer',
        'beers',
        'bière',
        'bières',
        'biere',
        'wine',
        'wines',
        'vin',
        'vins',
        'cider',
        'ciders',
        'cidre',
        'cidres',
        'nectar',
        'nectars',
      },
    ),
    _CategoryRule(
      category: 'Bakery',
      tokens: {
        'bakery',
        'bakeries',
        'boulangerie',
        'boulangeries',
        'bread',
        'breads',
        'pain',
        'pains',
        'pastry',
        'pastries',
        'viennoiserie',
        'viennoiseries',
        'pâtisserie',
        'pâtisseries',
        'patisserie',
        'patisseries',
        'cake',
        'cakes',
        'gâteau',
        'gâteaux',
        'gateau',
        'gateaux',
        'cookie',
        'cookies',
        'biscuit',
        'biscuits',
        'flour',
        'flours',
        'farine',
        'farines',
        'croissant',
        'croissants',
        'baguette',
        'baguettes',
        'toast',
        'toasts',
        'muffin',
        'muffins',
        'bun',
        'buns',
        'tortilla',
        'tortillas',
      },
    ),
    _CategoryRule(
      category: 'Vegetables',
      phrases: ['pomme de terre', 'pommes de terre'],
      tokens: {
        'vegetable',
        'vegetables',
        'légume',
        'légumes',
        'legume',
        'legumes',
        'salad',
        'salads',
        'salade',
        'salades',
        'tomato',
        'tomatoes',
        'tomate',
        'tomates',
        'carrot',
        'carrots',
        'carotte',
        'carottes',
        'potato',
        'potatoes',
        'onion',
        'onions',
        'oignon',
        'oignons',
        'garlic',
        'ail',
        'spinach',
        'épinard',
        'épinards',
        'epinard',
        'epinards',
        'mushroom',
        'mushrooms',
        'champignon',
        'champignons',
        'cabbage',
        'cabbages',
        'chou',
        'choux',
        'broccoli',
        'broccolis',
        'cucumber',
        'cucumbers',
        'concombre',
        'concombres',
        'lettuce',
        'lettuces',
        'laitue',
        'laitues',
        'pepper',
        'peppers',
        'poivron',
        'poivrons',
        'zucchini',
        'courgette',
        'courgettes',
      },
    ),
    _CategoryRule(
      category: 'Fruits',
      tokens: {
        'fruit',
        'fruits',
        'apple',
        'apples',
        'pomme',
        'pommes',
        'banana',
        'bananas',
        'banane',
        'bananes',
        'orange',
        'oranges',
        'berry',
        'berries',
        'baie',
        'baies',
        'fraise',
        'fraises',
        'strawberry',
        'strawberries',
        'lemon',
        'lemons',
        'citron',
        'citrons',
        'citrus',
        'grape',
        'grapes',
        'raisin',
        'raisins',
        'peach',
        'peaches',
        'pêche',
        'pêches',
        'pear',
        'pears',
        'poire',
        'poires',
        'mango',
        'mangoes',
        'mangue',
        'mangues',
        'pineapple',
        'pineapples',
        'ananas',
      },
    ),
  ];
}

class _CategoryRule {
  final String category;
  final List<String> phrases;
  final Set<String> tokens;

  const _CategoryRule({
    required this.category,
    this.phrases = const [],
    this.tokens = const {},
  });
}
