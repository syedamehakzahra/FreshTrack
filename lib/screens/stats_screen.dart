import 'package:flutter/material.dart';
import 'package:intl/intl.dart';

import '../models/waste_log.dart';
import '../services/stats_service.dart';
import '../theme/app_colors.dart';
import '../theme/app_spacing.dart';
import '../theme/app_typography.dart';
import '../utils/price_formatter.dart';

class StatsSummary {
  final int totalConsumed;
  final int totalWasted;
  final int efficiency;
  final Map<String, int> wasteByCategory;
  final int pricedConsumedCount;
  final int pricedWastedCount;
  final int unpricedLogCount;
  final double? estimatedConsumedValue;
  final double? wasteCost;

  const StatsSummary({
    required this.totalConsumed,
    required this.totalWasted,
    required this.efficiency,
    required this.wasteByCategory,
    required this.pricedConsumedCount,
    required this.pricedWastedCount,
    required this.unpricedLogCount,
    required this.estimatedConsumedValue,
    required this.wasteCost,
  });

  factory StatsSummary.fromLogs(List<WasteLog> logs) {
    final consumedLogs = logs.where((l) => l.action == 'consumed').toList();
    final wastedLogs = logs.where((l) => l.action == 'wasted').toList();

    final totalConsumed = consumedLogs.fold<int>(
      0,
      (sum, l) => sum + l.quantity,
    );
    final totalWasted = wastedLogs.fold<int>(0, (sum, l) => sum + l.quantity);
    final totalAll = totalConsumed + totalWasted;
    final efficiency = totalAll > 0
        ? ((totalConsumed / totalAll) * 100).round()
        : 100;

    final wasteByCategory = <String, int>{};
    for (final log in wastedLogs) {
      wasteByCategory[log.category] =
          (wasteByCategory[log.category] ?? 0) + log.quantity;
    }

    final pricedConsumed = consumedLogs
        .where((l) => l.financialValue != null)
        .toList();
    final pricedWasted = wastedLogs
        .where((l) => l.financialValue != null)
        .toList();

    final consumedValue = pricedConsumed.isEmpty
        ? null
        : roundPrice(
            pricedConsumed.fold<double>(0, (sum, l) => sum + l.financialValue!),
          );
    final wasteValue = pricedWasted.isEmpty
        ? null
        : roundPrice(
            pricedWasted.fold<double>(0, (sum, l) => sum + l.financialValue!),
          );

    return StatsSummary(
      totalConsumed: totalConsumed,
      totalWasted: totalWasted,
      efficiency: efficiency,
      wasteByCategory: wasteByCategory,
      pricedConsumedCount: pricedConsumed.length,
      pricedWastedCount: pricedWasted.length,
      unpricedLogCount:
          logs.length - pricedConsumed.length - pricedWasted.length,
      estimatedConsumedValue: consumedValue,
      wasteCost: wasteValue,
    );
  }
}

class StatsScreen extends StatefulWidget {
  final String? userId;

  const StatsScreen({super.key, this.userId});

  @override
  State<StatsScreen> createState() => _StatsScreenState();
}

class _StatsScreenState extends State<StatsScreen> {
  late StatsService _statsService;
  late Stream<List<WasteLog>> _logsStream;

  @override
  void initState() {
    super.initState();
    _statsService = StatsService(userId: widget.userId);
    _logsStream = _statsService.streamLogs();
  }

  @override
  void didUpdateWidget(covariant StatsScreen oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.userId != widget.userId) {
      _statsService = StatsService(userId: widget.userId);
      _logsStream = _statsService.streamLogs();
    }
  }

  Color _categoryColor(String category) {
    switch (category) {
      case 'Produce':
      case 'Vegetables':
      case 'Fruits':
        return AppColors.normal;
      case 'Dairy':
        return AppColors.storageFridge;
      case 'Meat':
        return AppColors.urgent;
      case 'Bakery':
        return AppColors.expiringSoon;
      case 'Pantry':
        return AppColors.storagePantry;
      case 'Frozen':
        return AppColors.storageFreezer;
      default:
        return AppColors.secondary;
    }
  }

  IconData _categoryIcon(String category) {
    switch (category) {
      case 'Produce':
      case 'Vegetables':
      case 'Fruits':
        return Icons.eco_outlined;
      case 'Dairy':
        return Icons.water_drop_outlined;
      case 'Meat':
        return Icons.set_meal_outlined;
      case 'Bakery':
        return Icons.bakery_dining_outlined;
      case 'Pantry':
        return Icons.inventory_2_outlined;
      case 'Frozen':
        return Icons.ac_unit;
      default:
        return Icons.category_outlined;
    }
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      backgroundColor: AppColors.background,
      appBar: AppBar(
        backgroundColor: AppColors.surface,
        elevation: 0,
        centerTitle: false,
        title: Text(
          'Waste & Consumption Stats',
          style: AppTypography.headlineSmall.copyWith(
            fontWeight: FontWeight.bold,
            color: AppColors.textPrimary,
          ),
        ),
        bottom: PreferredSize(
          preferredSize: const Size.fromHeight(1),
          child: Container(color: AppColors.cardBorder, height: 1),
        ),
      ),
      body: StreamBuilder<List<WasteLog>>(
        stream: _logsStream,
        builder: (context, snapshot) {
          if (snapshot.hasError) {
            return Center(
              child: Padding(
                padding: const EdgeInsets.all(AppSpacing.xl),
                child: Container(
                  padding: const EdgeInsets.all(AppSpacing.lg),
                  decoration: BoxDecoration(
                    color: AppColors.expiredContainer,
                    borderRadius: BorderRadius.circular(AppRadius.lg),
                    border: Border.all(
                      color: AppColors.expired.withValues(alpha: 0.3),
                    ),
                  ),
                  child: Row(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      const Icon(Icons.error_outline, color: AppColors.expired),
                      const SizedBox(width: AppSpacing.sm),
                      Flexible(
                        child: Text(
                          'Error: ${snapshot.error}',
                          style: AppTypography.bodyMedium.copyWith(
                            color: AppColors.expired,
                          ),
                        ),
                      ),
                    ],
                  ),
                ),
              ),
            );
          }

          if (snapshot.connectionState == ConnectionState.waiting &&
              !snapshot.hasData) {
            return const Center(
              child: CircularProgressIndicator(color: AppColors.primary),
            );
          }

          final logs = snapshot.data ?? [];
          if (logs.isEmpty) {
            return Center(
              child: Padding(
                padding: const EdgeInsets.all(AppSpacing.xl),
                child: Container(
                  padding: const EdgeInsets.symmetric(
                    horizontal: AppSpacing.lg,
                    vertical: AppSpacing.xl,
                  ),
                  decoration: BoxDecoration(
                    color: AppColors.surface,
                    borderRadius: BorderRadius.circular(AppRadius.xl),
                    border: Border.all(color: AppColors.cardBorder),
                  ),
                  child: Column(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      Container(
                        width: 72,
                        height: 72,
                        decoration: BoxDecoration(
                          color: AppColors.primaryContainer.withValues(
                            alpha: 0.5,
                          ),
                          shape: BoxShape.circle,
                        ),
                        child: const Icon(
                          Icons.bar_chart_outlined,
                          size: 36,
                          color: AppColors.primary,
                        ),
                      ),
                      const SizedBox(height: AppSpacing.md),
                      Text(
                        'No consumption data yet',
                        style: AppTypography.titleMedium.copyWith(
                          fontWeight: FontWeight.bold,
                          color: AppColors.textPrimary,
                        ),
                        textAlign: TextAlign.center,
                      ),
                      const SizedBox(height: AppSpacing.xs),
                      Text(
                        'When you consume or discard items from your pantry, FreshTrack tracks your stats here to help reduce food waste.',
                        textAlign: TextAlign.center,
                        style: AppTypography.bodyMedium.copyWith(
                          color: AppColors.textSecondary,
                        ),
                      ),
                    ],
                  ),
                ),
              ),
            );
          }

          final summary = StatsSummary.fromLogs(logs);
          final totalConsumed = summary.totalConsumed;
          final totalWasted = summary.totalWasted;
          final totalAll = totalConsumed + totalWasted;
          final efficiency = summary.efficiency;
          final wasteByCategory = summary.wasteByCategory;

          final Color efficiencyColor = totalAll == 0
              ? AppColors.textTertiary
              : efficiency >= 80
              ? AppColors.normal
              : efficiency >= 50
              ? AppColors.expiringSoon
              : AppColors.expired;

          final String efficiencyFeedback = totalAll == 0
              ? 'No items consumed or wasted yet.'
              : efficiency >= 80
              ? '🌟 Excellent! You are minimizing food waste.'
              : efficiency >= 50
              ? '👍 Good progress! Keep utilizing expiring items.'
              : '⚠️ High food waste detected. Check your expiring list!';

          return ListView(
            padding: const EdgeInsets.fromLTRB(16, 16, 16, 32),
            children: [
              // All-time statistics scope pill
              Row(
                children: [
                  Container(
                    padding: const EdgeInsets.symmetric(
                      horizontal: 10,
                      vertical: 5,
                    ),
                    decoration: BoxDecoration(
                      color: AppColors.surfaceVariant,
                      borderRadius: BorderRadius.circular(AppRadius.pill),
                      border: Border.all(color: AppColors.cardBorder),
                    ),
                    child: Row(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        const Icon(
                          Icons.insights_rounded,
                          size: 14,
                          color: AppColors.primary,
                        ),
                        const SizedBox(width: 6),
                        Text(
                          'All-time statistics',
                          style: AppTypography.labelSmall.copyWith(
                            fontWeight: FontWeight.bold,
                            color: AppColors.textPrimary,
                          ),
                        ),
                      ],
                    ),
                  ),
                ],
              ),
              const SizedBox(height: AppSpacing.sm),

              // Hero Summary Card: Food Efficiency Score
              Container(
                decoration: BoxDecoration(
                  color: AppColors.surface,
                  borderRadius: BorderRadius.circular(AppRadius.xl),
                  border: Border.all(color: AppColors.cardBorder),
                ),
                padding: const EdgeInsets.all(20),
                child: Column(
                  children: [
                    Row(
                      mainAxisAlignment: MainAxisAlignment.center,
                      children: [
                        Container(
                          padding: const EdgeInsets.all(6),
                          decoration: BoxDecoration(
                            color: AppColors.primaryContainer.withValues(
                              alpha: 0.6,
                            ),
                            shape: BoxShape.circle,
                          ),
                          child: const Icon(
                            Icons.eco_rounded,
                            size: 16,
                            color: AppColors.primary,
                          ),
                        ),
                        const SizedBox(width: 8),
                        Text(
                          'Food Efficiency Score',
                          style: AppTypography.titleSmall.copyWith(
                            color: AppColors.textPrimary,
                            fontWeight: FontWeight.bold,
                          ),
                        ),
                      ],
                    ),
                    const SizedBox(height: 12),
                    Text(
                      totalAll > 0 ? '$efficiency%' : '--%',
                      style: AppTypography.displayMedium.copyWith(
                        color: efficiencyColor,
                        fontWeight: FontWeight.bold,
                      ),
                    ),
                    const SizedBox(height: 6),
                    Text(
                      efficiencyFeedback,
                      textAlign: TextAlign.center,
                      style: AppTypography.bodyMedium.copyWith(
                        color: AppColors.textSecondary,
                        fontWeight: FontWeight.w500,
                      ),
                    ),
                    const SizedBox(height: 16),
                    ClipRRect(
                      borderRadius: BorderRadius.circular(AppRadius.pill),
                      child: LinearProgressIndicator(
                        value: totalAll > 0 ? (totalConsumed / totalAll) : 1.0,
                        minHeight: 12,
                        backgroundColor: AppColors.expiredContainer,
                        valueColor: const AlwaysStoppedAnimation<Color>(
                          AppColors.normal,
                        ),
                      ),
                    ),
                    const SizedBox(height: 8),
                    Row(
                      mainAxisAlignment: MainAxisAlignment.spaceBetween,
                      children: [
                        Row(
                          children: [
                            Container(
                              width: 8,
                              height: 8,
                              decoration: const BoxDecoration(
                                color: AppColors.normal,
                                shape: BoxShape.circle,
                              ),
                            ),
                            const SizedBox(width: 6),
                            Text(
                              'Consumed ($totalConsumed)',
                              style: AppTypography.labelSmall.copyWith(
                                color: AppColors.textSecondary,
                              ),
                            ),
                          ],
                        ),
                        Row(
                          children: [
                            Container(
                              width: 8,
                              height: 8,
                              decoration: const BoxDecoration(
                                color: AppColors.expired,
                                shape: BoxShape.circle,
                              ),
                            ),
                            const SizedBox(width: 6),
                            Text(
                              'Wasted ($totalWasted)',
                              style: AppTypography.labelSmall.copyWith(
                                color: AppColors.textSecondary,
                              ),
                            ),
                          ],
                        ),
                      ],
                    ),
                  ],
                ),
              ),
              const SizedBox(height: AppSpacing.md),

              // KPI Row: Consumed vs Wasted
              Row(
                children: [
                  Expanded(
                    child: Container(
                      decoration: BoxDecoration(
                        color: AppColors.surface,
                        borderRadius: BorderRadius.circular(AppRadius.lg),
                        border: Border.all(
                          color: AppColors.normal.withValues(alpha: 0.25),
                        ),
                      ),
                      padding: const EdgeInsets.symmetric(
                        horizontal: 16,
                        vertical: 18,
                      ),
                      child: Column(
                        children: [
                          Container(
                            padding: const EdgeInsets.all(8),
                            decoration: const BoxDecoration(
                              color: AppColors.normalContainer,
                              shape: BoxShape.circle,
                            ),
                            child: const Icon(
                              Icons.check_circle_outline,
                              color: AppColors.normal,
                              size: 26,
                            ),
                          ),
                          const SizedBox(height: 8),
                          Text(
                            '$totalConsumed',
                            style: AppTypography.headlineMedium.copyWith(
                              color: AppColors.normal,
                              fontWeight: FontWeight.bold,
                            ),
                          ),
                          const SizedBox(height: 2),
                          const Text(
                            'Items Consumed',
                            style: TextStyle(
                              color: AppColors.normal,
                              fontWeight: FontWeight.w600,
                              fontSize: 13,
                            ),
                          ),
                        ],
                      ),
                    ),
                  ),
                  const SizedBox(width: 12),
                  Expanded(
                    child: Container(
                      decoration: BoxDecoration(
                        color: AppColors.surface,
                        borderRadius: BorderRadius.circular(AppRadius.lg),
                        border: Border.all(
                          color: AppColors.expired.withValues(alpha: 0.25),
                        ),
                      ),
                      padding: const EdgeInsets.symmetric(
                        horizontal: 16,
                        vertical: 18,
                      ),
                      child: Column(
                        children: [
                          Container(
                            padding: const EdgeInsets.all(8),
                            decoration: const BoxDecoration(
                              color: AppColors.expiredContainer,
                              shape: BoxShape.circle,
                            ),
                            child: const Icon(
                              Icons.delete_outline,
                              color: AppColors.expired,
                              size: 26,
                            ),
                          ),
                          const SizedBox(height: 8),
                          Text(
                            '$totalWasted',
                            style: AppTypography.headlineMedium.copyWith(
                              color: AppColors.expired,
                              fontWeight: FontWeight.bold,
                            ),
                          ),
                          const SizedBox(height: 2),
                          const Text(
                            'Items Wasted',
                            style: TextStyle(
                              color: AppColors.expired,
                              fontWeight: FontWeight.w600,
                              fontSize: 13,
                            ),
                          ),
                        ],
                      ),
                    ),
                  ),
                ],
              ),
              const SizedBox(height: 12),

              // Financial KPI Row: Estimated Food Value Consumed vs Waste Cost
              IntrinsicHeight(
                child: Row(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    Expanded(
                      child: Container(
                        decoration: BoxDecoration(
                          color: AppColors.surface,
                          borderRadius: BorderRadius.circular(AppRadius.lg),
                          border: Border.all(color: AppColors.cardBorder),
                        ),
                        padding: const EdgeInsets.symmetric(
                          horizontal: 12,
                          vertical: 16,
                        ),
                        child: Column(
                          mainAxisAlignment: MainAxisAlignment.center,
                          children: [
                            Container(
                              padding: const EdgeInsets.all(6),
                              decoration: BoxDecoration(
                                color: AppColors.primaryContainer.withValues(
                                  alpha: 0.6,
                                ),
                                shape: BoxShape.circle,
                              ),
                              child: const Icon(
                                Icons.savings_outlined,
                                color: AppColors.primary,
                                size: 22,
                              ),
                            ),
                            const SizedBox(height: 6),
                            FittedBox(
                              fit: BoxFit.scaleDown,
                              child: Text(
                                summary.estimatedConsumedValue != null
                                    ? formatPkr(summary.estimatedConsumedValue!)
                                    : '--',
                                style: AppTypography.titleLarge.copyWith(
                                  color: AppColors.textPrimary,
                                  fontWeight: FontWeight.bold,
                                ),
                              ),
                            ),
                            const SizedBox(height: 4),
                            Text(
                              'Estimated Food Value Consumed',
                              textAlign: TextAlign.center,
                              style: AppTypography.labelSmall.copyWith(
                                color: AppColors.textSecondary,
                                fontWeight: FontWeight.w600,
                              ),
                            ),
                          ],
                        ),
                      ),
                    ),
                    const SizedBox(width: 12),
                    Expanded(
                      child: Container(
                        decoration: BoxDecoration(
                          color: AppColors.surface,
                          borderRadius: BorderRadius.circular(AppRadius.lg),
                          border: Border.all(color: AppColors.cardBorder),
                        ),
                        padding: const EdgeInsets.symmetric(
                          horizontal: 12,
                          vertical: 16,
                        ),
                        child: Column(
                          mainAxisAlignment: MainAxisAlignment.center,
                          children: [
                            Container(
                              padding: const EdgeInsets.all(6),
                              decoration: const BoxDecoration(
                                color: AppColors.expiredContainer,
                                shape: BoxShape.circle,
                              ),
                              child: const Icon(
                                Icons.money_off_csred_outlined,
                                color: AppColors.expired,
                                size: 22,
                              ),
                            ),
                            const SizedBox(height: 6),
                            FittedBox(
                              fit: BoxFit.scaleDown,
                              child: Text(
                                summary.wasteCost != null
                                    ? formatPkr(summary.wasteCost!)
                                    : '--',
                                style: AppTypography.titleLarge.copyWith(
                                  color: AppColors.expired,
                                  fontWeight: FontWeight.bold,
                                ),
                              ),
                            ),
                            const SizedBox(height: 4),
                            Text(
                              'Waste Cost',
                              textAlign: TextAlign.center,
                              style: AppTypography.labelSmall.copyWith(
                                color: AppColors.textSecondary,
                                fontWeight: FontWeight.w600,
                              ),
                            ),
                          ],
                        ),
                      ),
                    ),
                  ],
                ),
              ),
              if (summary.unpricedLogCount > 0) ...[
                const SizedBox(height: 8),
                Container(
                  padding: const EdgeInsets.symmetric(
                    horizontal: 12,
                    vertical: 6,
                  ),
                  decoration: BoxDecoration(
                    color: AppColors.surfaceVariant,
                    borderRadius: BorderRadius.circular(AppRadius.sm),
                    border: Border.all(color: AppColors.cardBorder),
                  ),
                  child: Row(
                    children: [
                      const Icon(
                        Icons.info_outline,
                        size: 14,
                        color: AppColors.textTertiary,
                      ),
                      const SizedBox(width: 6),
                      Expanded(
                        child: Text(
                          'Excludes ${summary.unpricedLogCount} unpriced '
                          '${summary.unpricedLogCount == 1 ? 'entry' : 'entries'} from Rs. totals.',
                          style: AppTypography.bodySmall.copyWith(
                            color: AppColors.textSecondary,
                          ),
                        ),
                      ),
                    ],
                  ),
                ),
              ],
              const SizedBox(height: AppSpacing.lg),

              // Waste by Category
              if (wasteByCategory.isNotEmpty) ...[
                Text(
                  'Waste by Category',
                  style: AppTypography.titleMedium.copyWith(
                    fontWeight: FontWeight.bold,
                    color: AppColors.textPrimary,
                  ),
                ),
                const SizedBox(height: 8),
                Container(
                  decoration: BoxDecoration(
                    color: AppColors.surface,
                    borderRadius: BorderRadius.circular(AppRadius.lg),
                    border: Border.all(color: AppColors.cardBorder),
                  ),
                  padding: const EdgeInsets.all(16),
                  child: Column(
                    children: wasteByCategory.entries.map((entry) {
                      final percentage = totalWasted > 0
                          ? (entry.value / totalWasted)
                          : 0.0;
                      final accent = _categoryColor(entry.key);
                      final icon = _categoryIcon(entry.key);

                      return Padding(
                        padding: const EdgeInsets.symmetric(vertical: 6),
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Row(
                              mainAxisAlignment: MainAxisAlignment.spaceBetween,
                              children: [
                                Row(
                                  children: [
                                    Icon(icon, size: 16, color: accent),
                                    const SizedBox(width: 6),
                                    Text(
                                      entry.key,
                                      style: AppTypography.bodyMedium.copyWith(
                                        fontWeight: FontWeight.w600,
                                        color: AppColors.textPrimary,
                                      ),
                                    ),
                                  ],
                                ),
                                Text(
                                  '${entry.value} items (${(percentage * 100).round()}%)',
                                  style: AppTypography.labelSmall.copyWith(
                                    fontWeight: FontWeight.w600,
                                    color: AppColors.textSecondary,
                                  ),
                                ),
                              ],
                            ),
                            const SizedBox(height: 6),
                            ClipRRect(
                              borderRadius: BorderRadius.circular(
                                AppRadius.pill,
                              ),
                              child: LinearProgressIndicator(
                                value: percentage,
                                minHeight: 7,
                                backgroundColor: AppColors.surfaceVariant,
                                valueColor: AlwaysStoppedAnimation<Color>(
                                  accent,
                                ),
                              ),
                            ),
                          ],
                        ),
                      );
                    }).toList(),
                  ),
                ),
                const SizedBox(height: AppSpacing.lg),
              ],

              // Recent Activity Log
              Text(
                'Recent Activity History',
                style: AppTypography.titleMedium.copyWith(
                  fontWeight: FontWeight.bold,
                  color: AppColors.textPrimary,
                ),
              ),
              const SizedBox(height: 8),
              ...logs.take(15).map((log) {
                final isConsumed = log.action == 'consumed';
                final dateFormatted = DateFormat('dd MMM yyyy, hh:mm a')
                    .format(log.timestamp);

                return Container(
                  margin: const EdgeInsets.only(bottom: 8),
                  decoration: BoxDecoration(
                    color: AppColors.surface,
                    borderRadius: BorderRadius.circular(AppRadius.md),
                    border: Border.all(color: AppColors.cardBorder),
                  ),
                  child: ListTile(
                    contentPadding: const EdgeInsets.symmetric(
                      horizontal: 14,
                      vertical: 2,
                    ),
                    leading: CircleAvatar(
                      backgroundColor: isConsumed
                          ? AppColors.normalContainer
                          : AppColors.expiredContainer,
                      child: Icon(
                        isConsumed
                            ? Icons.restaurant_rounded
                            : Icons.delete_outline_rounded,
                        color: isConsumed
                            ? AppColors.normal
                            : AppColors.expired,
                        size: 20,
                      ),
                    ),
                    title: Text(
                      log.foodName,
                      style: AppTypography.titleSmall.copyWith(
                        fontWeight: FontWeight.bold,
                        color: AppColors.textPrimary,
                      ),
                    ),
                    subtitle: Text(
                      '${log.category} • Qty: ${log.quantity}'
                      '${log.financialValue != null ? ' • ${formatPkr(log.financialValue!)}' : ''}'
                      '\n$dateFormatted',
                      style: AppTypography.bodySmall.copyWith(
                        color: AppColors.textSecondary,
                      ),
                    ),
                    trailing: Container(
                      padding: const EdgeInsets.symmetric(
                        horizontal: 8,
                        vertical: 3,
                      ),
                      decoration: BoxDecoration(
                        color: isConsumed
                            ? AppColors.normalContainer
                            : AppColors.expiredContainer,
                        borderRadius: BorderRadius.circular(AppRadius.xs),
                      ),
                      child: Text(
                        isConsumed ? 'Consumed' : 'Wasted',
                        style: TextStyle(
                          color: isConsumed
                              ? AppColors.normal
                              : AppColors.expired,
                          fontSize: 11,
                          fontWeight: FontWeight.bold,
                        ),
                      ),
                    ),
                  ),
                );
              }),
            ],
          );
        },
      ),
    );
  }
}
