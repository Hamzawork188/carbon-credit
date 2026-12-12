import 'package:fl_chart/fl_chart.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../../core/theme/app_theme.dart';
import '../../core/utils/formatters.dart';
import '../../domain/models/domain_enums.dart';
import '../../domain/models/tree_summary.dart';
import '../providers/app_providers.dart';
import '../widgets/platform_image.dart';

/// Tree Detail screen: latest result, measurement history chart, and append-only log (Section 12).
class TreeDetailScreen extends ConsumerWidget {
  const TreeDetailScreen({super.key, required this.treeId});

  final String treeId;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final treeAsync = ref.watch(treeSummaryProvider(treeId));
    final session = ref.watch(sessionProvider).value;
    final canVerify = session?.role.canVerifyTrees ?? false;

    return Scaffold(
      appBar: AppBar(
        title: const Text('Tree Details'),
        actions: [
          treeAsync.when(
            data: (tree) {
              final isPoolAdmin = session?.role.isPoolAdmin ?? false;
              final residentLocked =
                  (session?.role.isResidentLike ?? false) &&
                      tree.verificationStatus == TreeVerificationStatus.verified;
              if (isPoolAdmin || residentLocked || tree.houseId == null) {
                return const SizedBox.shrink();
              }
              return IconButton(
                tooltip: 'Edit Tree',
                icon: const Icon(Icons.edit_outlined),
                onPressed: () =>
                    context.push('/house/${tree.houseId}/edit-tree/${tree.treeId}'),
              );
            },
            loading: () => const SizedBox.shrink(),
            error: (_, _) => const SizedBox.shrink(),
          ),
        ],
      ),
      floatingActionButton: canVerify
          ? FloatingActionButton.extended(
              onPressed: () => context.push('/tree/$treeId/measure'),
              icon: const Icon(Icons.straighten),
              label: const Text('Measure'),
            )
          : null,
      body: treeAsync.when(
        data: (tree) {
          final latest = tree.latestValidMeasurement;
          final chronologicalValid = tree.allMeasurements
              .where((m) => !m.flag.isExcludedFromTotals)
              .toList()
            ..sort((a, b) => a.measuredAt.compareTo(b.measuredAt));

          return ListView(
            padding: const EdgeInsets.all(16),
            children: [
              Card(
                child: Padding(
                  padding: const EdgeInsets.all(16),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Row(
                        children: [
                          Expanded(
                            child: Text(
                              tree.label,
                              style: Theme.of(context)
                                  .textTheme
                                  .titleLarge
                                  ?.copyWith(fontWeight: FontWeight.bold),
                            ),
                          ),
                          Chip(label: Text(tree.status.label)),
                        ],
                      ),
                      Text('${tree.speciesName} (${tree.scientificName})'),
                      const SizedBox(height: 4),
                      Wrap(
                        spacing: 6,
                        children: [
                          Chip(
                            label: Text(tree.ownershipType.label),
                            visualDensity: VisualDensity.compact,
                          ),
                          Chip(
                            label: Text(tree.verificationStatus.label),
                            visualDensity: VisualDensity.compact,
                          ),
                          Chip(
                            label: Text(tree.healthStatus.label),
                            visualDensity: VisualDensity.compact,
                          ),
                        ],
                      ),
                      if (tree.plantedYear != null)
                        Text('Planted: ${tree.plantedYear}'),
                      if (tree.lat != null && tree.lng != null)
                        Text(
                          'GPS: ${tree.lat!.toStringAsFixed(5)}, ${tree.lng!.toStringAsFixed(5)}',
                          style: Theme.of(context).textTheme.bodySmall,
                        ),
                      if (tree.notes.isNotEmpty) ...[
                        const SizedBox(height: 6),
                        Text('Notes: ${tree.notes}'),
                      ],
                      if (tree.photoUrl != null &&
                          tree.photoUrl!.isNotEmpty) ...[
                        const SizedBox(height: 10),
                        ClipRRect(
                          borderRadius: BorderRadius.circular(10),
                          child: buildPlatformImage(
                            tree.photoUrl!,
                            height: 160,
                          ),
                        ),
                      ],
                    ],
                  ),
                ),
              ),
              if (latest != null)
                Card(
                  color: Theme.of(context)
                      .colorScheme
                      .primaryContainer
                      .withValues(alpha: 0.35),
                  child: Padding(
                    padding: const EdgeInsets.all(16),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          'Latest Carbon Estimate',
                          style:
                              Theme.of(context).textTheme.titleMedium?.copyWith(
                                    fontWeight: FontWeight.bold,
                                    color: AppTheme.accentOf(context),
                                  ),
                        ),
                        const SizedBox(height: 8),
                        Text(
                          'Stock: ${AppFormatters.kg(tree.stockCo2eKg)} CO₂e '
                          '(${AppFormatters.tonnes(tree.stockCo2eTonnes)})',
                          style: const TextStyle(fontWeight: FontWeight.bold),
                        ),
                        Text(
                          'Annual Capture: ${AppFormatters.kg(tree.annualCaptureKg)}/yr '
                          '(${tree.annualFlux.isModelled ? 'Modelled fallback' : 'Measured over ${tree.annualFlux.daysBetweenMeasurements} days'})',
                        ),
                        const Divider(),
                        Text(
                          'DBH: ${AppFormatters.cm(latest.dbhCm)} • Height: ${AppFormatters.metres(latest.heightM)}',
                        ),
                        Text(
                          'AGB: ${AppFormatters.kg(latest.agbKg)} • Roots: ${AppFormatters.kg(latest.bgbKg)} • Carbon: ${AppFormatters.kg(latest.carbonKg)}',
                        ),
                        Text(
                          'Formula: ${latest.formulaVersion}',
                          style: Theme.of(context).textTheme.bodySmall,
                        ),
                      ],
                    ),
                  ),
                ),
              if (chronologicalValid.length >= 2) ...[
                const SizedBox(height: 8),
                Card(
                  child: Padding(
                    padding: const EdgeInsets.all(16),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          'CO₂e Stock Over Time (kg)',
                          style:
                              Theme.of(context).textTheme.titleSmall?.copyWith(
                                    fontWeight: FontWeight.bold,
                                  ),
                        ),
                        const SizedBox(height: 16),
                        SizedBox(
                          height: 180,
                          child: _HistoryChart(points: chronologicalValid),
                        ),
                      ],
                    ),
                  ),
                ),
              ],
              const SizedBox(height: 12),
              Text(
                'Measurement History (${tree.allMeasurements.length})',
                style: Theme.of(context)
                    .textTheme
                    .titleMedium
                    ?.copyWith(fontWeight: FontWeight.bold),
              ),
              const SizedBox(height: 6),
              if (tree.allMeasurements.isEmpty)
                const Card(
                  child: Padding(
                    padding: EdgeInsets.all(16),
                    child: Text('No measurements recorded yet. Tap Measure to add one.'),
                  ),
                )
              else
                ...tree.allMeasurements.map(
                  (m) => Card(
                    color: m.flag != MeasurementFlag.none
                        ? AppTheme.softTint(context, Colors.amber.shade50)
                        : null,
                    child: ListTile(
                      title: Text(
                        '${AppFormatters.kg(m.co2eKg)} CO₂e • ${AppFormatters.date(m.measuredAt)}',
                        style: const TextStyle(fontWeight: FontWeight.w600),
                      ),
                      subtitle: Text(
                        'Circ: ${m.circumferenceCm.toStringAsFixed(1)} cm (DBH ${m.dbhCm.toStringAsFixed(1)} cm) • '
                        'H: ${m.heightM.toStringAsFixed(1)} m • ${m.method.label}'
                        '${m.flag != MeasurementFlag.none ? '\nFlagged: ${m.flag.label} ${m.flagReason ?? ''}' : ''}',
                      ),
                      isThreeLine: m.flag != MeasurementFlag.none,
                      trailing: canVerify
                          ? PopupMenuButton<MeasurementFlag>(
                              onSelected: (flag) async {
                                await ref
                                    .read(repositoryProvider)
                                    .updateMeasurementFlag(
                                      measurementId: m.id,
                                      flag: flag,
                                      reason: flag == MeasurementFlag.none
                                          ? null
                                          : 'Admin review',
                                      actorId: session!.user!.id,
                                    );
                                ref.read(refreshCounterProvider.notifier).bump();
                              },
                              itemBuilder: (_) => MeasurementFlag.values
                                  .map(
                                    (f) => PopupMenuItem(
                                      value: f,
                                      child: Text('Mark ${f.label}'),
                                    ),
                                  )
                                  .toList(),
                            )
                          : null,
                    ),
                  ),
                ),
              const SizedBox(height: 80),
            ],
          );
        },
        loading: () => const Center(child: CircularProgressIndicator()),
        error: (err, _) => Center(child: Text('Error: $err')),
      ),
    );
  }
}

class _HistoryChart extends StatelessWidget {
  const _HistoryChart({required this.points});

  final List<MeasurementSummaryItem> points;

  @override
  Widget build(BuildContext context) {
    final spots = <FlSpot>[
      for (var i = 0; i < points.length; i++)
        FlSpot(i.toDouble(), points[i].co2eKg),
    ];

    return LineChart(
      LineChartData(
        gridData: const FlGridData(show: true),
        titlesData: FlTitlesData(
          topTitles: const AxisTitles(
            sideTitles: SideTitles(showTitles: false),
          ),
          rightTitles: const AxisTitles(
            sideTitles: SideTitles(showTitles: false),
          ),
          bottomTitles: AxisTitles(
            sideTitles: SideTitles(
              showTitles: true,
              interval: 1,
              getTitlesWidget: (value, meta) {
                final idx = value.toInt();
                if (idx < 0 || idx >= points.length) {
                  return const SizedBox.shrink();
                }
                return Padding(
                  padding: const EdgeInsets.only(top: 6),
                  child: Text(
                    AppFormatters.date(points[idx].measuredAt).substring(2, 7),
                    style: const TextStyle(fontSize: 10),
                  ),
                );
              },
            ),
          ),
        ),
        lineBarsData: [
          LineChartBarData(
            spots: spots,
            isCurved: true,
            color: AppTheme.accentOf(context),
            barWidth: 3,
            dotData: const FlDotData(show: true),
          ),
        ],
      ),
    );
  }
}
