import 'package:flutter/material.dart';
import 'package:go_router/go_router.dart';

import '../../core/constants/app_constants.dart';
import '../../core/localization/app_localizations.dart';
import '../../core/theme/app_theme.dart';
import '../../core/utils/formatters.dart';
import '../../domain/models/carbon_calculation.dart';

/// Shared widget displaying Stock (tCO2e) and Annual Capture (tCO2e/yr) separately (FR-21).
class StockAndFluxSummaryCard extends StatelessWidget {
  const StockAndFluxSummaryCard({
    super.key,
    required this.title,
    this.subtitle,
    required this.stockTonnes,
    required this.stockRange,
    required this.annualCaptureTonnes,
    required this.hasModelledFlux,
    this.treeCount,
    this.houseCount,
    this.trailing,
  });

  final String title;
  final String? subtitle;
  final double stockTonnes;
  final CarbonEstimateRange stockRange;
  final double annualCaptureTonnes;
  final bool hasModelledFlux;
  final int? treeCount;
  final int? houseCount;
  final Widget? trailing;

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context);
    final isDark = Theme.of(context).brightness == Brightness.dark;
    final stockCarbonTonnes = stockTonnes / AppConstants.co2ToCarbonFactor;
    return Card(
      color: isDark
          ? Theme.of(context).colorScheme.primaryContainer.withValues(alpha: 0.25)
          : Colors.green.shade50,
      child: Padding(
        padding: const EdgeInsets.all(16),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              children: [
                Icon(Icons.forest, color: AppTheme.accentOf(context)),
                const SizedBox(width: 8),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        title,
                        style: Theme.of(context).textTheme.titleMedium?.copyWith(
                              fontWeight: FontWeight.bold,
                              color: AppTheme.accentOf(context),
                            ),
                      ),
                      if (subtitle != null)
                        Text(
                          subtitle!,
                          style: Theme.of(context).textTheme.bodySmall,
                        ),
                    ],
                  ),
                ),
                ?trailing,
              ],
            ),
            const SizedBox(height: 12),
            Row(
              children: [
                Expanded(
                  child: _StatTile(
                    label: l10n.t('stock'),
                    value: '${AppFormatters.tonnes(stockTonnes)} CO₂e',
                    helper:
                        'Carbon: ${AppFormatters.tonnes(stockCarbonTonnes)} C • ±${stockRange.uncertaintyPercent.toStringAsFixed(0)}%',
                  ),
                ),
                const SizedBox(width: 10),
                Expanded(
                  child: _StatTile(
                    label: l10n.t('annualCapture'),
                    value: '${AppFormatters.tonnes(annualCaptureTonnes)}/yr',
                    helper: hasModelledFlux
                        ? 'Includes ${l10n.t('modelled').toLowerCase()} growth'
                        : l10n.t('measured'),
                  ),
                ),
              ],
            ),
            if (treeCount != null || houseCount != null) ...[
              const SizedBox(height: 10),
              Wrap(
                spacing: 8,
                runSpacing: 6,
                children: [
                  if (houseCount != null)
                    Chip(
                      avatar: const Icon(Icons.home_outlined, size: 16),
                      label: Text('$houseCount houses'),
                    ),
                  if (treeCount != null)
                    Chip(
                      avatar: const Icon(Icons.park_outlined, size: 16),
                      label: Text('$treeCount alive trees'),
                    ),
                ],
              ),
            ],
          ],
        ),
      ),
    );
  }
}

class _StatTile extends StatelessWidget {
  const _StatTile({
    required this.label,
    required this.value,
    required this.helper,
  });

  final String label;
  final String value;
  final String helper;

  @override
  Widget build(BuildContext context) {
    final isDark = Theme.of(context).brightness == Brightness.dark;
    return Container(
      padding: const EdgeInsets.all(12),
      decoration: BoxDecoration(
        color: isDark ? Theme.of(context).colorScheme.surface : Colors.white,
        borderRadius: BorderRadius.circular(10),
        border: Border.all(
          color: isDark
              ? Theme.of(context).colorScheme.outlineVariant
              : Colors.green.shade100,
        ),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(label, style: Theme.of(context).textTheme.labelMedium),
          const SizedBox(height: 4),
          Text(
            value,
            style: Theme.of(context).textTheme.titleMedium?.copyWith(
                  fontWeight: FontWeight.bold,
                ),
          ),
          const SizedBox(height: 2),
          Text(
            helper,
            style: Theme.of(context).textTheme.bodySmall,
          ),
        ],
      ),
    );
  }
}

/// Mandatory honest credit estimate banner/card (FR-22, FR-23).
class EstimatedCreditCard extends StatelessWidget {
  const EstimatedCreditCard({
    super.key,
    required this.creditEstimate,
  });

  final CreditEstimateResult creditEstimate;

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context);
    final isDark = Theme.of(context).brightness == Brightness.dark;
    return Card(
      color: isDark
          ? Colors.amber.withValues(alpha: 0.14)
          : Colors.amber.shade50,
      child: Padding(
        padding: const EdgeInsets.all(16),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              children: [
                const Icon(Icons.eco_outlined, color: AppTheme.warningAmber),
                const SizedBox(width: 8),
                Expanded(
                  child: Text(
                    l10n.t('estimatedCreditsLabel'),
                    style: Theme.of(context).textTheme.titleSmall?.copyWith(
                          fontWeight: FontWeight.bold,
                          color: AppTheme.warningAmber,
                        ),
                  ),
                ),
                IconButton(
                  tooltip: l10n.t('whyNotCertified'),
                  icon: const Icon(Icons.help_outline),
                  onPressed: () => context.push('/credits-info'),
                ),
              ],
            ),
            const SizedBox(height: 8),
            Text(
              '${creditEstimate.estimatedCredits.toStringAsFixed(3)} credits / year',
              style: Theme.of(context).textTheme.headlineSmall?.copyWith(
                    fontWeight: FontWeight.bold,
                  ),
            ),
            const SizedBox(height: 4),
            Text(
              'Range (±${creditEstimate.creditsRange.uncertaintyPercent.toStringAsFixed(0)}%): '
              '${creditEstimate.creditsRange.min.toStringAsFixed(3)} – '
              '${creditEstimate.creditsRange.max.toStringAsFixed(3)} credits/yr • '
              'After ${creditEstimate.bufferPercent.toStringAsFixed(0)}% illustrative buffer',
              style: Theme.of(context).textTheme.bodySmall,
            ),
            const SizedBox(height: 8),
            TextButton.icon(
              onPressed: () => context.push('/credits-info'),
              icon: const Icon(Icons.info_outline, size: 18),
              label: Text(l10n.t('whyNotCertified')),
            ),
            Text(
              AppConstants.estimatedCreditLabel,
              style: Theme.of(context).textTheme.labelSmall,
            ),
          ],
        ),
      ),
    );
  }
}
