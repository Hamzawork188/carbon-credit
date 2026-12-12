import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:printing/printing.dart';

import '../../core/localization/app_localizations.dart';
import '../../core/theme/app_theme.dart';
import '../../core/utils/formatters.dart';
import '../../domain/models/domain_enums.dart';
import '../../domain/services/authorization_service.dart';
import '../providers/app_providers.dart';
import '../widgets/carbon_cards.dart';

/// House Detail screen (FR-7): tree list with per-tree CO2e, house totals, PDF export.
class HouseDetailScreen extends ConsumerWidget {
  const HouseDetailScreen({super.key, required this.houseId});

  final String houseId;

  Future<void> _exportPdf(BuildContext context, WidgetRef ref) async {
    final houseAsync = await ref.read(houseSummaryProvider(houseId).future);
    final session = ref.read(sessionProvider).value;
    final societyName = session?.society?.name ?? 'Residential Society';
    final actorId = session?.user?.id ?? 'local_user';
    final bytes =
        await ref.read(reportServiceProvider).buildHousePdf(houseAsync, societyName);
    await ref.read(repositoryProvider).recordReport(
          scope: 'house',
          scopeId: houseAsync.houseId,
          fileUrl: 'local://house_${houseAsync.houseNo}_report.pdf',
          createdBy: actorId,
        );
    ref.read(refreshCounterProvider.notifier).bump();
    await Printing.layoutPdf(onLayout: (_) async => bytes);
  }

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final l10n = AppLocalizations.of(context);
    final houseAsync = ref.watch(houseSummaryProvider(houseId));
    final role = ref.watch(sessionProvider).value?.role ?? UserRole.resident;
    final canMeasure = AuthorizationService.canRecordOfficialMeasurement(role);
    final canRequestTree = AuthorizationService.canSubmitTreeRequest(role);
    final canAddDirectly =
        AuthorizationService.canAddInventoryTreeDirectly(role);

    return Scaffold(
      appBar: AppBar(
        title: const Text('Unit Details'),
        actions: [
          IconButton(
            tooltip: l10n.t('exportPdf'),
            icon: const Icon(Icons.picture_as_pdf_outlined),
            onPressed: () => _exportPdf(context, ref),
          ),
        ],
      ),
      floatingActionButton: houseAsync.whenOrNull(
        data: (house) {
          final allowed = canRequestTree &&
              (canAddDirectly ||
                  house.verificationStatus == HouseVerificationStatus.approved);
          if (!allowed) return null;
          return FloatingActionButton.extended(
            onPressed: () => context.push('/house/$houseId/add-tree'),
            icon: const Icon(Icons.add),
            label: Text(canAddDirectly ? l10n.t('addTree') : 'Request Tree'),
          );
        },
      ),
      body: houseAsync.when(
        data: (house) {
          return ListView(
            padding: const EdgeInsets.all(16),
            children: [
              StockAndFluxSummaryCard(
                title: house.displayName,
                subtitle: 'Type: ${house.type.label} • Owner: ${house.ownerName}',
                stockTonnes: house.stockCo2eTonnes,
                stockRange: house.stockRangeTonnes,
                annualCaptureTonnes: house.annualCaptureTonnes,
                hasModelledFlux: house.hasModelledFlux,
                treeCount: house.aliveTreeCount,
              ),
              if (house.creditEstimate != null) ...[
                const SizedBox(height: 8),
                EstimatedCreditCard(creditEstimate: house.creditEstimate!),
              ],
              const SizedBox(height: 12),
              Text(
                'Trees (${house.trees.length})',
                style: Theme.of(context)
                    .textTheme
                    .titleMedium
                    ?.copyWith(fontWeight: FontWeight.bold),
              ),
              const SizedBox(height: 6),
              if (house.trees.isEmpty)
                Card(
                  child: Padding(
                    padding: const EdgeInsets.all(24),
                    child: Column(
                      children: [
                        const Icon(Icons.park_outlined,
                            size: 42, color: Colors.grey),
                        const SizedBox(height: 8),
                        const Text('No trees recorded for this house yet.'),
                        const SizedBox(height: 12),
                        ElevatedButton.icon(
                          onPressed: () =>
                              context.push('/house/$houseId/add-tree'),
                          icon: const Icon(Icons.add),
                          label: Text(l10n.t('addTree')),
                        ),
                      ],
                    ),
                  ),
                )
              else
                ...house.trees.map((tree) {
                  final latest = tree.latestValidMeasurement;
                  final status = tree.status;
                  final statusColor = switch (status) {
                    TreeStatus.alive => AppTheme.accentOf(context),
                    TreeStatus.dead => Colors.brown,
                    TreeStatus.removed => Colors.red.shade700,
                  };
                  return Card(
                    child: ListTile(
                      leading: CircleAvatar(
                        backgroundColor: statusColor.withValues(alpha: 0.14),
                        child: Icon(Icons.park, color: statusColor),
                      ),
                      title: Row(
                        children: [
                          Expanded(
                            child: Text(
                              '${tree.label} (${tree.speciesName})',
                              style:
                                  const TextStyle(fontWeight: FontWeight.w600),
                            ),
                          ),
                          if (tree.needsRemeasurement)
                            const Tooltip(
                              message: 'Needs measurement / re-measurement',
                              child: Icon(
                                Icons.schedule,
                                size: 18,
                                color: AppTheme.warningAmber,
                              ),
                            ),
                        ],
                      ),
                      subtitle: Text(
                        latest == null
                            ? '${tree.status.label} • No measurement yet'
                            : '${tree.status.label} • DBH ${latest.dbhCm.toStringAsFixed(1)} cm, H ${latest.heightM.toStringAsFixed(1)} m\n'
                                'Stock: ${AppFormatters.kg(tree.stockCo2eKg)} • Flux: ${AppFormatters.kg(tree.annualCaptureKg)}/yr (${tree.annualFlux.isModelled ? 'Modelled' : 'Measured'})',
                      ),
                      isThreeLine: latest != null,
                      trailing: !canMeasure
                          ? null
                          : IconButton(
                              tooltip: l10n.t('measureTree'),
                              icon: const Icon(Icons.straighten),
                              onPressed: () =>
                                  context.push('/tree/${tree.treeId}/measure'),
                            ),
                      onTap: () => context.push('/tree/${tree.treeId}'),
                    ),
                  );
                }),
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
