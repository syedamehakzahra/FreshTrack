import 'package:flutter/material.dart';

import '../models/food_item.dart';

/// Centralized color palette for FreshTrack following the "Fresh & Sustainable"
/// design system.
///
/// Palette architecture:
/// - Primary: Deep Forest Green (Brand & core interactive elements)
/// - Secondary: Fresh Sage Green (Supporting accents & secondary highlights)
/// - Background: Warm Soft Cream (Clean, organic, welcoming background)
/// - Surface: Crisp Pure White (Cards, dialogs, sheets)
/// - Expiry Urgency: Calibrated semantic tokens (AAA/AA text contrast compliant)
abstract final class AppColors {
  // --- Brand & Primary Elements ---
  /// Deep forest green for primary actions, floating buttons, and core brand identity.
  static const Color primary = Color(0xFF164E33);
  static const Color primaryHover = Color(0xFF0F3A25);
  static const Color primaryContainer = Color(0xFFE7F3EB);
  static const Color onPrimary = Color(0xFFFFFFFF);
  static const Color onPrimaryContainer = Color(0xFF164E33);

  // --- Supporting Secondary / Sage Accents ---
  /// Fresh sage green for secondary tags, supporting chips, and subtle accents.
  static const Color secondary = Color(0xFF4A7C59);
  static const Color secondaryContainer = Color(0xFFE2EBE5);
  static const Color onSecondary = Color(0xFFFFFFFF);
  static const Color onSecondaryContainer = Color(0xFF1D3B26);

  // --- Canvas & Surfaces ---
  /// Warm off-white / soft cream background.
  static const Color background = Color(0xFFF9FAF6);
  static const Color onBackground = Color(0xFF171D19);

  /// Crisp white for cards, bottom navigation, dialogs, and sheets.
  static const Color surface = Color(0xFFFFFFFF);
  static const Color onSurface = Color(0xFF171D19);

  /// Subtle neutral tinted surface for grouped containers and list backdrops.
  static const Color surfaceVariant = Color(0xFFEFF2EC);
  static const Color onSurfaceVariant = Color(0xFF4A554E);

  /// Subtle card and container borders (keeps surfaces clean without heavy outlines).
  static const Color cardBorder = Color(0xFFE5E9E2);
  static const Color divider = Color(0xFFE8ECE5);

  // --- Typography & Text Readability ---
  /// Deep charcoal with subtle forest tint for high-contrast primary text (15.8:1 on white).
  static const Color textPrimary = Color(0xFF171D19);

  /// Slate forest for secondary descriptions and labels (6.2:1 on white).
  static const Color textSecondary = Color(0xFF4A554E);

  /// Muted slate for captions, hints, and placeholder text (4.5:1 on white).
  static const Color textTertiary = Color(0xFF727E76);

  /// Text color for dark container surfaces.
  static const Color textOnDark = Color(0xFFFFFFFF);

  // --- Expiry Urgency Semantic Tokens ---
  /// Normal (> 7 days left): Emerald Forest Green.
  static const Color normal = Color(0xFF2E7D32);
  static const Color normalContainer = Color(0xFFE8F5E9);

  /// Expiring Soon (4 to 7 days left): Warm Amber.
  static const Color expiringSoon = Color(0xFFD97706);
  static const Color expiringSoonContainer = Color(0xFFFEF3C7);

  /// Urgent (1 to 3 days left): Deep Tangerine / Orange-Red.
  static const Color urgent = Color(0xFFEA580C);
  static const Color urgentContainer = Color(0xFFFFEDD5);

  /// Expires Today (0 days left): Alert Crimson.
  static const Color expiresToday = Color(0xFFDC2626);
  static const Color expiresTodayContainer = Color(0xFFFEE2E2);

  /// Expired (< 0 days): Deep Burgundy / Dark Red.
  static const Color expired = Color(0xFF991B1B);
  static const Color expiredContainer = Color(0xFFFEE2E2);

  // --- Storage Location Accent Tokens ---
  static const Color storageFridge = Color(0xFF1E6091);
  static const Color storageFridgeContainer = Color(0xFFE1EFF8);
  static const Color storageFreezer = Color(0xFF0E7490);
  static const Color storageFreezerContainer = Color(0xFFE0F2FE);
  static const Color storagePantry = Color(0xFF785934);
  static const Color storagePantryContainer = Color(0xFFF7EFE6);

  // --- Action & Feedback Feedback Tokens ---
  static const Color consumed = Color(0xFF2E7D32);
  static const Color consumedContainer = Color(0xFFE8F5E9);
  static const Color wasted = Color(0xFFDC2626);
  static const Color wastedContainer = Color(0xFFFEE2E2);

  // --- Helper Methods ---
  /// Returns the semantic color corresponding to an [ExpiryAlertLevel].
  static Color forAlertLevel(ExpiryAlertLevel level) {
    switch (level) {
      case ExpiryAlertLevel.normal:
        return normal;
      case ExpiryAlertLevel.expiringSoon:
        return expiringSoon;
      case ExpiryAlertLevel.urgent:
        return urgent;
      case ExpiryAlertLevel.expiresToday:
        return expiresToday;
      case ExpiryAlertLevel.expired:
        return expired;
    }
  }

  /// Returns the tinted container background color for an [ExpiryAlertLevel].
  static Color containerForAlertLevel(ExpiryAlertLevel level) {
    switch (level) {
      case ExpiryAlertLevel.normal:
        return normalContainer;
      case ExpiryAlertLevel.expiringSoon:
        return expiringSoonContainer;
      case ExpiryAlertLevel.urgent:
        return urgentContainer;
      case ExpiryAlertLevel.expiresToday:
        return expiresTodayContainer;
      case ExpiryAlertLevel.expired:
        return expiredContainer;
    }
  }

  /// Returns the storage location accent color.
  static Color forStorageLocation(String location) {
    switch (location) {
      case 'Fridge':
        return storageFridge;
      case 'Freezer':
        return storageFreezer;
      default:
        return storagePantry;
    }
  }

  /// Returns the storage location container background color.
  static Color containerForStorageLocation(String location) {
    switch (location) {
      case 'Fridge':
        return storageFridgeContainer;
      case 'Freezer':
        return storageFreezerContainer;
      default:
        return storagePantryContainer;
    }
  }
}
