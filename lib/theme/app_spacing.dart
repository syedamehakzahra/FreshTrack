import 'package:flutter/material.dart';

/// Centralized spacing and border radius constants for FreshTrack.
///
/// Ensures consistent 4px/8px layout rhythm and visual harmony across screens.
abstract final class AppSpacing {
  /// 2px - Micro padding, badge offsets.
  static const double xxs = 2.0;

  /// 4px - Tight spacing, icon-to-text gaps.
  static const double xs = 4.0;

  /// 8px - Compact spacing, chip padding, inner card elements.
  static const double sm = 8.0;

  /// 12px - Medium spacing, card internal elements, chip margins.
  static const double md = 12.0;

  /// 16px - Standard spacing, screen horizontal margins, card padding.
  static const double lg = 16.0;

  /// 20px - Generous padding, bottom sheet padding, form sections.
  static const double xl = 20.0;

  /// 24px - Large section gaps, auth container padding.
  static const double xxl = 24.0;

  /// 32px - Hero section spacing, empty state gaps.
  static const double xxxl = 32.0;

  /// 48px - Top fold and prominent bottom spacing.
  static const double huge = 48.0;

  // --- Common Insets ---
  /// Standard screen body padding (horizontal 16, vertical 12).
  static const EdgeInsets screenPadding = EdgeInsets.fromLTRB(16, 12, 16, 24);

  /// Standard screen horizontal padding (16px).
  static const EdgeInsets screenHorizontal = EdgeInsets.symmetric(
    horizontal: 16,
  );

  /// Standard card internal padding (16px all sides).
  static const EdgeInsets cardPadding = EdgeInsets.all(16);

  /// Compact card internal padding (12px all sides).
  static const EdgeInsets cardPaddingCompact = EdgeInsets.all(12);

  /// Form field vertical separation.
  static const SizedBox formGap = SizedBox(height: 16);

  /// Section vertical separation.
  static const SizedBox sectionGap = SizedBox(height: 20);
}

/// Standard border radius constants.
abstract final class AppRadius {
  /// 6px - Inner badge accents.
  static const double xs = 6.0;

  /// 8px - Small badges, tag chips, progress bar corners.
  static const double sm = 8.0;

  /// 12px - Text fields, small cards, action buttons.
  static const double md = 12.0;

  /// 16px - Primary cards, dialogs, floating action elements.
  static const double lg = 16.0;

  /// 20px - Large cards, bottom sheets, hero banners.
  static const double xl = 20.0;

  /// 24px - Modal sheet top corners.
  static const double xxl = 24.0;

  /// 999px - Full pill / capsule (chips, filter capsules, floating pills).
  static const double pill = 999.0;

  // --- Pre-constructed BorderRadius Objects ---
  static final BorderRadius smBorderRadius = BorderRadius.circular(sm);
  static final BorderRadius mdBorderRadius = BorderRadius.circular(md);
  static final BorderRadius lgBorderRadius = BorderRadius.circular(lg);
  static final BorderRadius xlBorderRadius = BorderRadius.circular(xl);
  static final BorderRadius xxlBorderRadius = BorderRadius.circular(xxl);
  static final BorderRadius pillBorderRadius = BorderRadius.circular(pill);

  /// Bottom sheet top rounded corners (24px).
  static const BorderRadius bottomSheetBorderRadius = BorderRadius.vertical(
    top: Radius.circular(xxl),
  );
}
