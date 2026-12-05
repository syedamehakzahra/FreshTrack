import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../models/food_item.dart';
import '../models/scanned_product.dart';
import '../models/shopping_item.dart';
import '../services/food_service.dart';
import '../services/open_food_facts_service.dart';
import '../services/shopping_service.dart';
import '../theme/app_colors.dart';
import '../theme/app_spacing.dart';
import '../theme/app_typography.dart';
import '../utils/price_formatter.dart';
import 'barcode_scanner_screen.dart';

class AddEditScreen extends StatefulWidget {
  final FoodItem? item; // null = add new, not null = edit
  final ShoppingItem? fromShoppingItem; // non-null = single-item restock
  final bool alreadyInPantryHint;
  final String? userId;
  final FoodService? foodService;
  final ShoppingService? shoppingService;
  final OpenFoodFactsService? openFoodFactsService;
  final Future<String?> Function(BuildContext context)? scanBarcodeOverride;

  const AddEditScreen({
    super.key,
    this.item,
    this.fromShoppingItem,
    this.alreadyInPantryHint = false,
    this.userId,
    this.foodService,
    this.shoppingService,
    this.openFoodFactsService,
    this.scanBarcodeOverride,
  });

  @override
  State<AddEditScreen> createState() => _AddEditScreenState();
}

enum _LookupFeedbackKind { lookingUp, found, notFound, failed }

class _BarcodeLookupFeedback {
  final _LookupFeedbackKind kind;
  final String barcode;
  final String message;

  const _BarcodeLookupFeedback({
    required this.kind,
    required this.barcode,
    required this.message,
  });

  factory _BarcodeLookupFeedback.lookingUp(String barcode) =>
      _BarcodeLookupFeedback(
        kind: _LookupFeedbackKind.lookingUp,
        barcode: barcode,
        message: 'Looking up product ($barcode)...',
      );

  factory _BarcodeLookupFeedback.found(ScannedProduct product) {
    final brandSuffix =
        (product.brand != null &&
            product.brand!.isNotEmpty &&
            !product.name.toLowerCase().contains(product.brand!.toLowerCase()))
        ? ' • ${product.brand}'
        : '';
    return _BarcodeLookupFeedback(
      kind: _LookupFeedbackKind.found,
      barcode: product.barcode,
      message: 'Product found: ${product.name}$brandSuffix',
    );
  }

  factory _BarcodeLookupFeedback.notFound(String barcode, String message) =>
      _BarcodeLookupFeedback(
        kind: _LookupFeedbackKind.notFound,
        barcode: barcode,
        message: message,
      );

  factory _BarcodeLookupFeedback.failed(String barcode, String message) =>
      _BarcodeLookupFeedback(
        kind: _LookupFeedbackKind.failed,
        barcode: barcode,
        message: message,
      );
}

class _AddEditScreenState extends State<AddEditScreen> {
  final _formKey = GlobalKey<FormState>();
  final _nameController = TextEditingController();
  final _quantityController = TextEditingController(text: '1');
  final _priceController = TextEditingController();
  late final FoodService _service;
  late final ShoppingService _shoppingService;
  late final OpenFoodFactsService _openFoodFactsService;
  late final bool _ownsOpenFoodFactsService;

  String _category = 'Other';
  String _storageLocation = FoodItem.defaultStorageLocation;
  DateTime? _expiryDate;
  String? _dateError;
  String? _barcode;
  bool _saving = false;
  bool _lookingUpBarcode = false;
  int _lookupToken = 0;
  _BarcodeLookupFeedback? _lookupFeedback;

  bool get _isEditing => widget.item != null;
  bool get _isRestocking =>
      widget.fromShoppingItem != null && widget.item == null;

  @override
  void initState() {
    super.initState();
    _service = widget.foodService ?? FoodService(userId: widget.userId);
    _shoppingService =
        widget.shoppingService ?? ShoppingService(userId: widget.userId);
    _openFoodFactsService =
        widget.openFoodFactsService ?? OpenFoodFactsService();
    _ownsOpenFoodFactsService = widget.openFoodFactsService == null;
    final item = widget.item;
    final shopItem = widget.fromShoppingItem;
    if (item != null) {
      _nameController.text = item.name;
      _quantityController.text = item.quantity.toString();
      if (item.totalPrice != null) {
        final price = item.totalPrice!;
        _priceController.text = (price - price.roundToDouble()).abs() < 0.005
            ? price.round().toString()
            : price.toStringAsFixed(2);
      }
      _category = FoodItem.normalizeCategory(item.category);
      _storageLocation = FoodItem.normalizeStorageLocation(
        item.storageLocation,
      );
      _expiryDate = item.expiryDate;
      _barcode = FoodItem.normalizeBarcode(item.barcode);
    } else if (shopItem != null) {
      _nameController.text = shopItem.name;
      _quantityController.text = shopItem.quantity.toString();
      _category = FoodItem.normalizeCategory(shopItem.category);
      _storageLocation = FoodItem.normalizeStorageLocation(
        shopItem.storageLocation,
      );
      _expiryDate = null;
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

  @override
  void dispose() {
    _lookupToken++;
    if (_ownsOpenFoodFactsService) {
      _openFoodFactsService.dispose();
    }
    _nameController.dispose();
    _quantityController.dispose();
    _priceController.dispose();
    super.dispose();
  }

  String? _priceHelperText() {
    final enteredQty = int.tryParse(_quantityController.text.trim());
    final rawPriceText = _priceController.text.trim();
    final parsedPrice = rawPriceText.isEmpty
        ? null
        : double.tryParse(rawPriceText);
    final hasInvalidPrice =
        rawPriceText.isNotEmpty && (parsedPrice == null || parsedPrice <= 0);
    if (hasInvalidPrice) return null;

    final existing = widget.item;
    if (existing != null && existing.isPartiallyConsumed) {
      final qtyChanged = enteredQty != null && enteredQty != existing.quantity;
      final priceChanged = !optionalPricesEqual(
        parsedPrice,
        existing.totalPrice,
      );
      if (!qtyChanged && !priceChanged) {
        if (existing.totalPrice != null &&
            existing.estimatedUnitPrice != null) {
          return 'Original entry: ${existing.effectiveOriginalQuantity} units • '
              '${formatPkr(existing.totalPrice!)} '
              '(${formatPkr(existing.estimatedUnitPrice!)}/unit). '
              'Kept unless quantity or price changes.';
        }
        return 'Originally ${existing.effectiveOriginalQuantity} units '
            '(${existing.quantity} remaining).';
      }
      if (enteredQty != null && enteredQty >= 1) {
        if (parsedPrice != null && parsedPrice > 0) {
          return 'New baseline on save: $enteredQty unit(s) at '
              '${formatPkr(parsedPrice)} '
              '(${formatPkr(parsedPrice / enteredQty)}/unit). Past logs unchanged.';
        }
        return 'New baseline on save: $enteredQty unit(s) (no price tracked). '
            'Past logs unchanged.';
      }
      return null;
    }

    if (enteredQty != null &&
        enteredQty >= 1 &&
        parsedPrice != null &&
        parsedPrice > 0) {
      return 'Estimated unit value: ${formatPkr(parsedPrice / enteredQty)}';
    }
    return null;
  }

  Future<void> _pickDate() async {
    final now = DateTime.now();
    final today = DateTime(now.year, now.month, now.day);
    final initial = _isRestocking
        ? ((_expiryDate != null && !_expiryDate!.isBefore(today))
              ? _expiryDate!
              : today)
        : (_expiryDate ?? now);
    final picked = await showDatePicker(
      context: context,
      initialDate: initial,
      firstDate: _isRestocking ? today : DateTime(2020),
      lastDate: DateTime(2100),
    );
    if (picked != null) {
      setState(() {
        _expiryDate = picked;
        _dateError = null;
      });
    }
  }

  String _dateText() {
    final d = _expiryDate;
    if (d == null) {
      return _isRestocking ? 'Choose expiry date *' : 'Choose expiry date';
    }
    final day = d.day.toString().padLeft(2, '0');
    final month = d.month.toString().padLeft(2, '0');
    return '$day/$month/${d.year}';
  }

  bool get _hasUserEnteredProductFields {
    return _nameController.text.trim().isNotEmpty ||
        _category != 'Other' ||
        _storageLocation != FoodItem.defaultStorageLocation;
  }

  Future<bool> _confirmReplaceProduct(ScannedProduct product) async {
    final hasConfidentCategory =
        product.category != 'Other' &&
        FoodItem.categories.contains(product.category);
    final brandLabel = (product.brand != null && product.brand!.isNotEmpty)
        ? ' (${product.brand})'
        : '';
    final fieldsList = hasConfidentCategory
        ? 'food name, category (${product.category}), and storage suggestion (${product.defaultStorageLocation})'
        : 'food name';

    final confirmed = await showDialog<bool>(
      context: context,
      builder: (dialogContext) {
        return AlertDialog(
          title: const Text('Replace existing details?'),
          content: Text(
            'Found "${product.name}"$brandLabel.\n\n'
            'Replace the current $fieldsList? '
            'Your quantity, expiry date, and price will be preserved.',
          ),
          actions: [
            TextButton(
              onPressed: () => Navigator.of(dialogContext).pop(false),
              child: const Text('Keep current'),
            ),
            FilledButton(
              onPressed: () => Navigator.of(dialogContext).pop(true),
              child: const Text('Replace'),
            ),
          ],
        );
      },
    );
    return confirmed ?? false;
  }

  Future<bool> _confirmReplaceBarcodeOnly(String scannedBarcode) async {
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (dialogContext) {
        return AlertDialog(
          title: const Text('Update attached barcode?'),
          content: Text(
            'This item already has barcode $_barcode.\n\n'
            'Replace it with the newly scanned barcode $scannedBarcode?',
          ),
          actions: [
            TextButton(
              onPressed: () => Navigator.of(dialogContext).pop(false),
              child: const Text('Keep current'),
            ),
            FilledButton(
              onPressed: () => Navigator.of(dialogContext).pop(true),
              child: const Text('Update'),
            ),
          ],
        );
      },
    );
    return confirmed ?? false;
  }

  Future<void> _handleScanBarcode() async {
    if (_saving || _lookingUpBarcode) return;

    final rawScanned = widget.scanBarcodeOverride != null
        ? await widget.scanBarcodeOverride!(context)
        : await Navigator.of(context).push<String>(
            MaterialPageRoute(builder: (_) => const BarcodeScannerScreen()),
          );
    if (!mounted) return;

    final scannedBarcode = FoodItem.normalizeBarcode(rawScanned);
    if (scannedBarcode == null) {
      return;
    }

    final token = ++_lookupToken;
    setState(() {
      _lookingUpBarcode = true;
      _lookupFeedback = _BarcodeLookupFeedback.lookingUp(scannedBarcode);
    });

    ScannedProduct? product;
    BarcodeLookupOutcome outcome;
    try {
      product = await _openFoodFactsService.lookupBarcode(scannedBarcode);
      outcome = product != null
          ? BarcodeLookupOutcome.found
          : _openFoodFactsService.lastOutcome;
    } catch (_) {
      product = null;
      outcome = BarcodeLookupOutcome.networkError;
    }

    if (!mounted || token != _lookupToken) return;

    if (product != null) {
      final needsConfirmation =
          _hasUserEnteredProductFields ||
          (_barcode != null && _barcode != product.barcode);

      if (needsConfirmation) {
        setState(() {
          _lookingUpBarcode = false;
          _lookupFeedback = null;
        });
        final confirmed = await _confirmReplaceProduct(product);
        if (!mounted || token != _lookupToken) return;
        if (!confirmed) {
          return;
        }
      }

      var cleanedProductName = FoodItem.cleanDisplayName(product.name);
      if (cleanedProductName.length > FoodItem.maxNameLength) {
        cleanedProductName = cleanedProductName.substring(
          0,
          FoodItem.maxNameLength,
        );
      }

      setState(() {
        _lookingUpBarcode = false;
        _barcode = product!.barcode;
        if (cleanedProductName.isNotEmpty) {
          _nameController.text = cleanedProductName;
        }
        if (product.category != 'Other' &&
            FoodItem.categories.contains(product.category)) {
          _category = product.category;
          _storageLocation = FoodItem.normalizeStorageLocation(
            product.defaultStorageLocation,
          );
        }
        _lookupFeedback = _BarcodeLookupFeedback.found(product);
      });
      return;
    }

    // Product not found or lookup failed
    final bool isLookupFailure;
    final String message;
    switch (outcome) {
      case BarcodeLookupOutcome.timeout:
        isLookupFailure = true;
        message =
            'Product lookup timed out. Barcode saved — enter details manually.';
      case BarcodeLookupOutcome.networkError:
        isLookupFailure = true;
        message = 'Lookup failed (check internet connection). Barcode saved — enter details manually.';
      case BarcodeLookupOutcome.invalidResponse:
        isLookupFailure = true;
        message = 'Lookup failed due to an unexpected response. Barcode saved — enter details manually.';
      case BarcodeLookupOutcome.notFound:
      case BarcodeLookupOutcome.idle:
      case BarcodeLookupOutcome.found:
        isLookupFailure = false;
        message = 'Product not found in Open Food Facts. Barcode saved — please enter the food name manually.';
    }

    if (_barcode != null && _barcode != scannedBarcode) {
      setState(() {
        _lookingUpBarcode = false;
        _lookupFeedback = null;
      });
      final confirmed = await _confirmReplaceBarcodeOnly(scannedBarcode);
      if (!mounted || token != _lookupToken) return;
      if (!confirmed) {
        return;
      }
    }

    setState(() {
      _lookingUpBarcode = false;
      _barcode = scannedBarcode;
      _lookupFeedback = isLookupFailure
          ? _BarcodeLookupFeedback.failed(scannedBarcode, message)
          : _BarcodeLookupFeedback.notFound(scannedBarcode, message);
    });
  }

  Future<void> _save() async {
    final validForm = _formKey.currentState!.validate();
    final now = DateTime.now();
    final today = DateTime(now.year, now.month, now.day);
    if (_expiryDate == null) {
      setState(() => _dateError = 'Please choose an expiry date');
      if (validForm) {
        ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(content: Text('Please choose an expiry date')),
        );
      }
      return;
    }
    if (_isRestocking &&
        DateTime(
          _expiryDate!.year,
          _expiryDate!.month,
          _expiryDate!.day,
        ).isBefore(today)) {
      setState(() => _dateError = 'Expiry date cannot be in the past');
      return;
    }
    if (!validForm) return;

    setState(() {
      _saving = true;
      _dateError = null;
    });
    try {
      final d = _expiryDate!;
      final expiryOnly = DateTime(d.year, d.month, d.day);
      final rawPriceText = _priceController.text.trim();
      final rawPrice = rawPriceText.isEmpty
          ? null
          : double.tryParse(rawPriceText);
      final enteredQty = int.parse(_quantityController.text.trim());

      final cleanedName = FoodItem.cleanDisplayName(_nameController.text);

      if (_isRestocking) {
        final result = await _shoppingService.restockItems([
          RestockEntry(
            shoppingItem: widget.fromShoppingItem!,
            name: cleanedName,
            category: _category,
            quantity: enteredQty,
            storageLocation: _storageLocation,
            expiryDate: expiryOnly,
            totalPrice: rawPrice,
          ),
        ]);
        if (!mounted) return;
        Navigator.pop(context, result);
        return;
      }

      final item = FoodItem.buildForSave(
        existing: widget.item,
        name: cleanedName,
        category: _category,
        storageLocation: _storageLocation,
        quantity: enteredQty,
        totalPrice: rawPrice,
        expiryDate: expiryOnly,
        barcode: _barcode,
      );

      // Await the Firestore transaction so it is committed before popping
      FoodUpdateResult? updateResult;
      if (_isEditing) {
        updateResult = await _service.updateItem(item);
      } else {
        await _service.addItem(item);
      }

      if (!mounted) return;
      Navigator.pop(context, updateResult);
    } catch (e) {
      if (!mounted) return;
      setState(() => _saving = false);
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text('Could not save item: $e'),
          backgroundColor: Colors.red.shade700,
        ),
      );
    }
  }

  double? get _pricePerUnitPreview {
    final enteredQty = int.tryParse(_quantityController.text.trim());
    final rawPriceText = _priceController.text.trim();
    final parsedPrice = rawPriceText.isEmpty
        ? null
        : double.tryParse(rawPriceText);
    if (enteredQty != null &&
        enteredQty >= 1 &&
        parsedPrice != null &&
        parsedPrice > 0) {
      return parsedPrice / enteredQty;
    }
    return null;
  }

  Widget _buildLookupFeedbackBanner(_BarcodeLookupFeedback feedback) {
    final Color backgroundColor;
    final Color borderColor;
    final Color accentColor;
    final IconData icon;

    switch (feedback.kind) {
      case _LookupFeedbackKind.lookingUp:
        backgroundColor = AppColors.primaryContainer.withValues(alpha: 0.65);
        borderColor = AppColors.primary.withValues(alpha: 0.25);
        accentColor = AppColors.primary;
        icon = Icons.qr_code_scanner_rounded;
      case _LookupFeedbackKind.found:
        backgroundColor = AppColors.normalContainer;
        borderColor = AppColors.normal.withValues(alpha: 0.3);
        accentColor = AppColors.normal;
        icon = Icons.check_circle_outline_rounded;
      case _LookupFeedbackKind.notFound:
        backgroundColor = AppColors.expiringSoonContainer;
        borderColor = AppColors.expiringSoon.withValues(alpha: 0.35);
        accentColor = AppColors.expiringSoon;
        icon = Icons.info_outline_rounded;
      case _LookupFeedbackKind.failed:
        backgroundColor = AppColors.surfaceVariant;
        borderColor = AppColors.cardBorder;
        accentColor = AppColors.textSecondary;
        icon = Icons.cloud_off_outlined;
    }

    return Container(
      key: const Key('barcode_lookup_feedback'),
      width: double.infinity,
      padding: const EdgeInsets.symmetric(
        horizontal: AppSpacing.md,
        vertical: AppSpacing.sm + 2,
      ),
      decoration: BoxDecoration(
        color: backgroundColor,
        borderRadius: BorderRadius.circular(AppRadius.md),
        border: Border.all(color: borderColor),
      ),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          if (feedback.kind == _LookupFeedbackKind.lookingUp)
            Padding(
              padding: const EdgeInsets.only(top: 2),
              child: SizedBox(
                width: 16,
                height: 16,
                child: CircularProgressIndicator(
                  strokeWidth: 2,
                  color: accentColor,
                ),
              ),
            )
          else
            Icon(icon, size: 18, color: accentColor),
          const SizedBox(width: AppSpacing.sm + 2),
          Expanded(
            child: Text(
              feedback.message,
              style: AppTypography.bodySmall.copyWith(
                color: AppColors.textPrimary,
                height: 1.35,
              ),
            ),
          ),
          if (feedback.kind != _LookupFeedbackKind.lookingUp)
            GestureDetector(
              key: const Key('dismiss_lookup_feedback'),
              onTap: () => setState(() => _lookupFeedback = null),
              child: const Padding(
                padding: EdgeInsets.only(left: AppSpacing.xs),
                child: Icon(
                  Icons.close,
                  size: 16,
                  color: AppColors.textSecondary,
                ),
              ),
            ),
        ],
      ),
    );
  }

  Widget _buildSectionCard({
    required String title,
    required IconData icon,
    required List<Widget> children,
  }) {
    return Container(
      width: double.infinity,
      padding: const EdgeInsets.all(AppSpacing.lg),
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
                padding: const EdgeInsets.all(AppSpacing.xs + 2),
                decoration: BoxDecoration(
                  color: AppColors.primaryContainer,
                  borderRadius: BorderRadius.circular(AppRadius.sm),
                ),
                child: Icon(icon, size: 18, color: AppColors.primary),
              ),
              const SizedBox(width: AppSpacing.sm + 2),
              Text(
                title,
                style: AppTypography.titleMedium.copyWith(
                  fontWeight: FontWeight.w700,
                  color: AppColors.textPrimary,
                ),
              ),
            ],
          ),
          const SizedBox(height: AppSpacing.md),
          ...children,
        ],
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final screenTitle = _isEditing
        ? 'Edit item'
        : _isRestocking
        ? 'Move to Pantry'
        : 'Add item';
    final submitLabel = _isEditing
        ? 'Update'
        : _isRestocking
        ? 'Add to Pantry'
        : 'Save';
    final unitPreview = _pricePerUnitPreview;

    return Scaffold(
      backgroundColor: AppColors.background,
      appBar: AppBar(
        title: Text(
          screenTitle,
          style: AppTypography.titleLarge.copyWith(
            fontWeight: FontWeight.bold,
            color: AppColors.textPrimary,
          ),
        ),
        backgroundColor: AppColors.surface,
        elevation: 0,
        surfaceTintColor: Colors.transparent,
        iconTheme: const IconThemeData(color: AppColors.textPrimary),
        bottom: const PreferredSize(
          preferredSize: Size.fromHeight(1),
          child: Divider(height: 1, thickness: 1, color: AppColors.cardBorder),
        ),
      ),
      body: SingleChildScrollView(
        padding: const EdgeInsets.all(AppSpacing.lg),
        child: Form(
          key: _formKey,
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              if (_isRestocking && widget.alreadyInPantryHint) ...[
                Container(
                  width: double.infinity,
                  margin: const EdgeInsets.only(bottom: AppSpacing.lg),
                  padding: const EdgeInsets.all(AppSpacing.md),
                  decoration: BoxDecoration(
                    color: AppColors.primaryContainer.withValues(alpha: 0.6),
                    borderRadius: BorderRadius.circular(AppRadius.md),
                    border: Border.all(
                      color: AppColors.primary.withValues(alpha: 0.25),
                    ),
                  ),
                  child: Row(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      const Icon(
                        Icons.info_outline_rounded,
                        color: AppColors.primary,
                        size: 20,
                      ),
                      const SizedBox(width: AppSpacing.sm + 2),
                      Expanded(
                        child: Text(
                          '"${widget.fromShoppingItem!.name}" is already in your Pantry. '
                          'Same storage, expiry date, and price mode will merge quantities cleanly.',
                          style: AppTypography.bodySmall.copyWith(
                            color: AppColors.textPrimary,
                            height: 1.35,
                          ),
                        ),
                      ),
                    ],
                  ),
                ),
              ],

              // Section 1: Food Information
              _buildSectionCard(
                title: 'Food Information',
                icon: Icons.restaurant_menu_rounded,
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
                      suffixIcon: _lookingUpBarcode
                          ? const Padding(
                              padding: EdgeInsets.all(12),
                              child: SizedBox(
                                width: 20,
                                height: 20,
                                child: CircularProgressIndicator(
                                  key: Key('barcode_lookup_spinner'),
                                  strokeWidth: 2,
                                ),
                              ),
                            )
                          : IconButton(
                              key: const Key('scan_barcode_button'),
                              icon: const Icon(Icons.qr_code_scanner_rounded),
                              tooltip: 'Scan barcode',
                              color: AppColors.primary,
                              onPressed: _saving ? null : _handleScanBarcode,
                            ),
                      border: const OutlineInputBorder(),
                    ),
                    validator: (value) {
                      final cleaned = FoodItem.cleanDisplayName(value ?? '');
                      if (cleaned.isEmpty) {
                        return 'Please enter the food name';
                      }
                      if (cleaned.length > FoodItem.maxNameLength) {
                        return 'Food name must be ${FoodItem.maxNameLength} characters or fewer';
                      }
                      return null;
                    },
                  ),
                  if (_lookupFeedback != null) ...[
                    const SizedBox(height: AppSpacing.sm),
                    _buildLookupFeedbackBanner(_lookupFeedback!),
                  ],
                  if (_barcode != null && _barcode!.isNotEmpty) ...[
                    const SizedBox(height: AppSpacing.sm),
                    Align(
                      alignment: Alignment.centerLeft,
                      child: Container(
                        key: const Key('attached_barcode_badge'),
                        padding: const EdgeInsets.symmetric(
                          horizontal: AppSpacing.sm + 2,
                          vertical: AppSpacing.xs + 2,
                        ),
                        decoration: BoxDecoration(
                          color: AppColors.surfaceVariant,
                          borderRadius: BorderRadius.circular(AppRadius.sm),
                          border: Border.all(color: AppColors.cardBorder),
                        ),
                        child: Row(
                          mainAxisSize: MainAxisSize.min,
                          children: [
                            const Icon(
                              Icons.qr_code_2_rounded,
                              size: 16,
                              color: AppColors.textSecondary,
                            ),
                            const SizedBox(width: AppSpacing.xs + 2),
                            Text(
                              'Barcode: $_barcode',
                              style: AppTypography.bodySmall.copyWith(
                                color: AppColors.textSecondary,
                                fontWeight: FontWeight.w500,
                              ),
                            ),
                          ],
                        ),
                      ),
                    ),
                  ],
                  const SizedBox(height: AppSpacing.md),
                  DropdownButtonFormField<String>(
                    initialValue: _category,
                    decoration: const InputDecoration(
                      labelText: 'Category',
                      prefixIcon: Icon(Icons.category_outlined),
                      border: OutlineInputBorder(),
                    ),
                    items: FoodItem.categories
                        .map((c) => DropdownMenuItem(value: c, child: Text(c)))
                        .toList(),
                    onChanged: (value) {
                      if (value != null) setState(() => _category = value);
                    },
                  ),
                  const SizedBox(height: AppSpacing.md),
                  TextFormField(
                    controller: _quantityController,
                    keyboardType: TextInputType.number,
                    inputFormatters: [FilteringTextInputFormatter.digitsOnly],
                    decoration: const InputDecoration(
                      labelText: 'Quantity',
                      prefixIcon: Icon(Icons.numbers),
                      border: OutlineInputBorder(),
                    ),
                    onChanged: (_) => setState(() {}),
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
              const SizedBox(height: AppSpacing.lg),

              // Section 2: Storage & Expiry
              _buildSectionCard(
                title: 'Storage & Expiry',
                icon: Icons.inventory_2_outlined,
                children: [
                  DropdownButtonFormField<String>(
                    initialValue: _storageLocation,
                    decoration: InputDecoration(
                      labelText: 'Storage location',
                      prefixIcon: Icon(_storageIcon(_storageLocation)),
                      border: const OutlineInputBorder(),
                    ),
                    selectedItemBuilder: (context) => FoodItem.storageLocations
                        .map((loc) => Text(loc))
                        .toList(),
                    items: FoodItem.storageLocations
                        .map(
                          (loc) => DropdownMenuItem(
                            value: loc,
                            child: Row(
                              mainAxisSize: MainAxisSize.min,
                              children: [
                                Icon(_storageIcon(loc), size: 20),
                                const SizedBox(width: 8),
                                Text(loc),
                              ],
                            ),
                          ),
                        )
                        .toList(),
                    onChanged: (value) {
                      if (value != null) {
                        setState(() => _storageLocation = value);
                      }
                    },
                  ),
                  const SizedBox(height: AppSpacing.md),
                  SizedBox(
                    width: double.infinity,
                    height: 56,
                    child: OutlinedButton(
                      onPressed: _pickDate,
                      style: OutlinedButton.styleFrom(
                        padding: const EdgeInsets.symmetric(
                          horizontal: AppSpacing.md,
                        ),
                        shape: RoundedRectangleBorder(
                          borderRadius: BorderRadius.circular(AppRadius.md),
                          side: BorderSide(
                            color: _dateError != null
                                ? AppColors.expired
                                : AppColors.cardBorder,
                            width: _dateError != null ? 1.5 : 1.0,
                          ),
                        ),
                        backgroundColor: _expiryDate != null
                            ? AppColors.primaryContainer.withValues(alpha: 0.3)
                            : AppColors.surface,
                      ),
                      child: Row(
                        children: [
                          Icon(
                            Icons.calendar_today,
                            size: 20,
                            color: _dateError != null
                                ? AppColors.expired
                                : (_expiryDate != null
                                      ? AppColors.primary
                                      : AppColors.textSecondary),
                          ),
                          const SizedBox(width: AppSpacing.md),
                          Expanded(
                            child: Text(
                              _dateText(),
                              style: TextStyle(
                                fontSize: 15,
                                fontWeight: _expiryDate != null
                                    ? FontWeight.w600
                                    : FontWeight.normal,
                                color: _dateError != null
                                    ? AppColors.expired
                                    : (_expiryDate != null
                                          ? AppColors.textPrimary
                                          : AppColors.textSecondary),
                              ),
                            ),
                          ),
                          if (_expiryDate != null)
                            Container(
                              padding: const EdgeInsets.symmetric(
                                horizontal: 8,
                                vertical: 3,
                              ),
                              decoration: BoxDecoration(
                                color: AppColors.primaryContainer,
                                borderRadius: BorderRadius.circular(
                                  AppRadius.sm,
                                ),
                              ),
                              child: const Text(
                                'Change',
                                style: TextStyle(
                                  fontSize: 12,
                                  fontWeight: FontWeight.w600,
                                  color: AppColors.primary,
                                ),
                              ),
                            ),
                        ],
                      ),
                    ),
                  ),
                  if (_dateError != null) ...[
                    const SizedBox(height: 6),
                    Padding(
                      padding: const EdgeInsets.only(left: 4),
                      child: Row(
                        children: [
                          const Icon(
                            Icons.error_outline_rounded,
                            size: 14,
                            color: AppColors.expired,
                          ),
                          const SizedBox(width: 4),
                          Text(
                            _dateError!,
                            style: const TextStyle(
                              color: AppColors.expired,
                              fontSize: 12,
                              fontWeight: FontWeight.w500,
                            ),
                          ),
                        ],
                      ),
                    ),
                  ],
                ],
              ),
              const SizedBox(height: AppSpacing.lg),

              // Section 3: Estimated Value
              _buildSectionCard(
                title: 'Estimated Value',
                icon: Icons.payments_outlined,
                children: [
                  TextFormField(
                    controller: _priceController,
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
                      hintText: 'Leave blank if unknown',
                      prefixIcon: const Icon(Icons.payments_outlined),
                      border: const OutlineInputBorder(),
                      helperText: _priceHelperText(),
                      helperMaxLines: 3,
                    ),
                    onChanged: (_) => setState(() {}),
                    validator: (value) {
                      final text = value?.trim() ?? '';
                      if (text.isEmpty) return null;
                      final parsed = double.tryParse(text);
                      if (parsed == null || parsed <= 0) {
                        return 'Enter a valid price above 0 or leave blank';
                      }
                      return null;
                    },
                  ),
                  if (unitPreview != null) ...[
                    const SizedBox(height: AppSpacing.sm),
                    Container(
                      padding: const EdgeInsets.symmetric(
                        horizontal: AppSpacing.md,
                        vertical: AppSpacing.xs + 2,
                      ),
                      decoration: BoxDecoration(
                        color: AppColors.primaryContainer.withValues(
                          alpha: 0.5,
                        ),
                        borderRadius: BorderRadius.circular(AppRadius.sm),
                        border: Border.all(
                          color: AppColors.primary.withValues(alpha: 0.2),
                        ),
                      ),
                      child: Row(
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          const Icon(
                            Icons.calculate_outlined,
                            size: 16,
                            color: AppColors.primary,
                          ),
                          const SizedBox(width: 6),
                          Text(
                            'Estimated ${formatPkr(unitPreview)} per unit',
                            style: const TextStyle(
                              fontSize: 12,
                              fontWeight: FontWeight.w600,
                              color: AppColors.primary,
                            ),
                          ),
                        ],
                      ),
                    ),
                  ],
                ],
              ),
            ],
          ),
        ),
      ),
      bottomNavigationBar: SafeArea(
        child: Padding(
          padding: const EdgeInsets.fromLTRB(
            AppSpacing.lg,
            AppSpacing.xs,
            AppSpacing.lg,
            AppSpacing.md,
          ),
          child: SizedBox(
            width: double.infinity,
            height: 48,
            child: FilledButton(
              onPressed: _saving ? null : _save,
              style: FilledButton.styleFrom(
                shape: RoundedRectangleBorder(
                  borderRadius: BorderRadius.circular(AppRadius.md),
                ),
              ),
              child: _saving
                  ? const SizedBox(
                      height: 22,
                      width: 22,
                      child: CircularProgressIndicator(
                        strokeWidth: 2.5,
                        color: Colors.white,
                      ),
                    )
                  : Text(
                      submitLabel,
                      style: AppTypography.labelLarge.copyWith(
                        color: Colors.white,
                        fontWeight: FontWeight.bold,
                      ),
                    ),
            ),
          ),
        ),
      ),
    );
  }
}
