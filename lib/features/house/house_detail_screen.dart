import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:printing/printing.dart';

import '../../core/localization/app_localizations.dart';
import '../../core/theme/app_theme.dart';
import '../../core/utils/formatters.dart';
import '../../domain/models/carbon_calculation.dart';
import '../../domain/models/domain_enums.dart';
import '../../domain/services/authorization_service.dart';
import '../../domain/services/carbon_calculator.dart';
import '../providers/app_providers.dart';
import '../widgets/carbon_cards.dart';
import '../widgets/platform_image.dart';
import '../widgets/tree_measurement_countdown.dart';

/// House Detail screen (FR-7): tree list with per-tree CO2e, house totals, PDF export.
class HouseDetailScreen extends ConsumerWidget {
  const HouseDetailScreen({super.key, required this.houseId});

  final String houseId;

  Future<void> _exportPdf(BuildContext context, WidgetRef ref) async {
    final houseAsync = await ref.read(houseSummaryProvider(houseId).future);
    final session = ref.read(sessionProvider).value;
    final societyName = session?.society?.name ?? 'Residential Society';
    final actorId = session?.user?.id ?? 'local_user';
    final bytes = await ref
        .read(reportServiceProvider)
        .buildHousePdf(houseAsync, societyName);
    await ref
        .read(repositoryProvider)
        .recordReport(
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
    final requestsAsync = ref.watch(treeRequestsForHouseProvider(houseId));
    final role = ref.watch(sessionProvider).value?.role ?? UserRole.resident;
    final canMeasure =
        AuthorizationService.canRecordOfficialMeasurement(role) ||
        role.isResidentLike;
    final canVerify = role.canVerifyTrees;
    final canRequestTree = AuthorizationService.canSubmitTreeRequest(role);
    final canAddDirectly = AuthorizationService.canAddInventoryTreeDirectly(
      role,
    );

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
          final allowed =
              canRequestTree &&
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
      body: TreeMeasurementClockBuilder(
        builder: (context, _) => houseAsync.when(
          loading: () => const Center(child: CircularProgressIndicator()),
          error: (err, _) => Center(child: Text('Error: $err')),
          data: (house) {
            return requestsAsync.when(
              loading: () => const Center(child: CircularProgressIndicator()),
              error: (err, _) => Center(child: Text('Error: $err')),
              data: (requests) {
                final pendingCount = requests.length;
                final totalCount = house.trees.length + pendingCount;
                return ListView(
                  padding: const EdgeInsets.all(16),
                  children: [
                    StockAndFluxSummaryCard(
                      title: house.displayName,
                      subtitle:
                          'Type: ${house.type.label} • Owner: ${house.ownerName}',
                      stockTonnes: house.stockCo2eTonnes,
                      stockRange: house.stockRangeTonnes,
                      annualCaptureTonnes: house.annualCaptureTonnes,
                      hasModelledFlux: house.hasModelledFlux,
                      treeCount: house.aliveTreeCount,
                    ),
                    if (house.creditEstimate != null) ...[
                      const SizedBox(height: 8),
                      EstimatedCreditCard(
                        creditEstimate: house.creditEstimate!,
                      ),
                    ],
                    const SizedBox(height: 12),
                    Text(
                      'Trees ($totalCount)',
                      style: Theme.of(context).textTheme.titleMedium?.copyWith(
                        fontWeight: FontWeight.bold,
                      ),
                    ),
                    if (pendingCount > 0)
                      Padding(
                        padding: const EdgeInsets.only(top: 4),
                        child: Text(
                          '$pendingCount pending approval',
                          style: TextStyle(
                            color: Colors.orange.shade800,
                            fontSize: 12,
                          ),
                        ),
                      ),
                    const SizedBox(height: 6),
                    if (house.trees.isEmpty && requests.isEmpty)
                      Card(
                        child: Padding(
                          padding: const EdgeInsets.all(24),
                          child: Column(
                            children: [
                              const Icon(
                                Icons.park_outlined,
                                size: 42,
                                color: Colors.grey,
                              ),
                              const SizedBox(height: 8),
                              const Text(
                                'No trees recorded for this house yet.',
                              ),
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
                        final photoUrl = latest?.photoUrl;
                        return TreeMeasurementExpiryBuilder(
                          nextDueAt: tree.nextDueAt,
                          builder: (context, dueLock, _) {
                            final locked = tree.isMeasurementLocked || dueLock;
                            if (locked && !canVerify) {
                              return Card(
                                child: Padding(
                                  padding: const EdgeInsets.all(12),
                                  child: Column(
                                    crossAxisAlignment:
                                        CrossAxisAlignment.stretch,
                                    children: [
                                      Row(
                                        children: [
                                          const Icon(
                                            Icons.lock_outline,
                                            color: Colors.red,
                                          ),
                                          const SizedBox(width: 8),
                                          Expanded(
                                            child: Text(
                                              '${tree.label} (${tree.speciesName})',
                                              style: const TextStyle(
                                                fontWeight: FontWeight.w600,
                                              ),
                                            ),
                                          ),
                                          TreeMeasurementCountdown(
                                            nextDueAt: tree.nextDueAt,
                                            compact: true,
                                          ),
                                        ],
                                      ),
                                      if (tree.remeasurementRejectionReason !=
                                              null &&
                                          tree
                                              .remeasurementRejectionReason!
                                              .isNotEmpty)
                                        Padding(
                                          padding: const EdgeInsets.only(
                                            top: 6,
                                          ),
                                          child: Text(
                                            'Re-measurement rejected: ${tree.remeasurementRejectionReason}',
                                            style: TextStyle(
                                              color: Colors.red.shade700,
                                            ),
                                          ),
                                        ),
                                      if (canMeasure) ...[
                                        const SizedBox(height: 8),
                                        FilledButton.icon(
                                          onPressed: () => context.push(
                                            '/tree/${tree.treeId}/measure',
                                          ),
                                          icon: const Icon(Icons.straighten),
                                          label: const Text('Measure Again'),
                                        ),
                                      ],
                                    ],
                                  ),
                                ),
                              );
                            }
                            return Card(
                              child: ListTile(
                                leading: photoUrl != null && photoUrl.isNotEmpty
                                    ? ClipRRect(
                                        borderRadius: BorderRadius.circular(6),
                                        child: SizedBox(
                                          width: 44,
                                          height: 44,
                                          child: buildPlatformImage(
                                            photoUrl,
                                            fit: BoxFit.cover,
                                            fallback: CircleAvatar(
                                              backgroundColor: statusColor
                                                  .withValues(alpha: 0.14),
                                              child: Icon(
                                                Icons.park,
                                                color: statusColor,
                                              ),
                                            ),
                                          ),
                                        ),
                                      )
                                    : CircleAvatar(
                                        backgroundColor: statusColor.withValues(
                                          alpha: 0.14,
                                        ),
                                        child: Icon(
                                          Icons.park,
                                          color: statusColor,
                                        ),
                                      ),
                                title: Row(
                                  children: [
                                    Expanded(
                                      child: Text(
                                        '${tree.label} (${tree.speciesName})',
                                        style: const TextStyle(
                                          fontWeight: FontWeight.w600,
                                        ),
                                      ),
                                    ),
                                    TreeMeasurementCountdown(
                                      nextDueAt: tree.nextDueAt,
                                      compact: true,
                                    ),
                                  ],
                                ),
                                subtitle: Text(
                                  latest == null
                                      ? '${tree.status.label} • ${tree.verificationStatus.label} • No measurement yet'
                                      : '${tree.status.label} • ${tree.verificationStatus.label} • ${AppFormatters.date(latest.measuredAt)}\n'
                                            'DBH ${latest.dbhCm.toStringAsFixed(1)} cm, H ${latest.heightM.toStringAsFixed(1)} m • '
                                            'CO₂e: ${AppFormatters.kg(tree.stockCo2eKg)} (${AppFormatters.kg(tree.annualCaptureKg)}/yr)'
                                            '${latest.flagReason != null && latest.flagReason!.isNotEmpty ? '\nOfficer: ${latest.flagReason}' : ''}',
                                ),
                                isThreeLine: latest != null,
                                trailing: !canMeasure
                                    ? null
                                    : locked
                                    ? FilledButton.tonal(
                                        onPressed: () => context.push(
                                          '/tree/${tree.treeId}/measure',
                                        ),
                                        child: const Text('Measure Again'),
                                      )
                                    : IconButton(
                                        tooltip: l10n.t('measureTree'),
                                        icon: const Icon(Icons.straighten),
                                        onPressed: () => context.push(
                                          '/tree/${tree.treeId}/measure',
                                        ),
                                      ),
                                onTap: locked && !canVerify
                                    ? null
                                    : () =>
                                          context.push('/tree/${tree.treeId}'),
                              ),
                            );
                          },
                        );
                      }),
                    if (requests.isNotEmpty) ...[
                      const SizedBox(height: 16),
                      Text(
                        'Tree Requests (${requests.length})',
                        style: Theme.of(context).textTheme.titleSmall?.copyWith(
                          fontWeight: FontWeight.bold,
                        ),
                      ),
                      const SizedBox(height: 6),
                      ...requests.map((req) {
                        final status = TreeRequestStatus.fromDb(req.status);
                        final statusColor = status == TreeRequestStatus.approved
                            ? Colors.green.shade700
                            : (status == TreeRequestStatus.rejected ||
                                      status == TreeRequestStatus.needsInfo
                                  ? Colors.red.shade700
                                  : Colors.orange.shade800);
                        final speciesList =
                            ref.watch(speciesListProvider).value ?? const [];
                        final species = speciesList
                            .where((s) => s.id == req.speciesId)
                            .firstOrNull;
                        final speciesLabel =
                            species?.commonName ?? req.speciesId;
                        final params =
                            ref.watch(carbonParametersProvider).value ??
                            const CarbonParameters();
                        final estCo2eKg =
                            (req.estimatedCircumferenceCm > 0 &&
                                req.estimatedHeightM > 0)
                            ? CarbonCalculator(parameters: params)
                                  .calculateFromCircumference(
                                    circumferenceCm:
                                        req.estimatedCircumferenceCm,
                                    heightM: req.estimatedHeightM,
                                    woodDensityGPerCm3: species?.woodDensity,
                                  )
                                  .co2eKg
                            : 0.0;
                        final currentUserId = ref
                            .read(sessionProvider)
                            .value
                            ?.user
                            ?.id;
                        final canEditResubmit =
                            role.isResidentLike &&
                            req.requestedBy == currentUserId &&
                            (status == TreeRequestStatus.rejected ||
                                status == TreeRequestStatus.needsInfo);
                        return Card(
                          clipBehavior: Clip.antiAlias,
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.stretch,
                            children: [
                              Container(
                                color: statusColor.withValues(alpha: 0.12),
                                padding: const EdgeInsets.symmetric(
                                  horizontal: 12,
                                  vertical: 6,
                                ),
                                child: Row(
                                  children: [
                                    Icon(
                                      status == TreeRequestStatus.approved
                                          ? Icons.verified
                                          : (status ==
                                                        TreeRequestStatus
                                                            .rejected ||
                                                    status ==
                                                        TreeRequestStatus
                                                            .needsInfo
                                                ? Icons.cancel_outlined
                                                : Icons.hourglass_top),
                                      size: 16,
                                      color: statusColor,
                                    ),
                                    const SizedBox(width: 6),
                                    Expanded(
                                      child: Text(
                                        status.label,
                                        style: TextStyle(
                                          color: statusColor,
                                          fontWeight: FontWeight.w700,
                                          fontSize: 12,
                                        ),
                                      ),
                                    ),
                                    if (canEditResubmit)
                                      TextButton.icon(
                                        onPressed: () => context.push(
                                          '/house/$houseId/edit-request/${req.id}',
                                        ),
                                        icon: const Icon(Icons.edit, size: 16),
                                        label: const Text('Edit & Resubmit'),
                                      ),
                                  ],
                                ),
                              ),
                              ListTile(
                                leading:
                                    req.photoUrl != null &&
                                        req.photoUrl!.isNotEmpty
                                    ? ClipRRect(
                                        borderRadius: BorderRadius.circular(6),
                                        child: SizedBox(
                                          width: 44,
                                          height: 44,
                                          child: buildPlatformImage(
                                            req.photoUrl!,
                                            fit: BoxFit.cover,
                                            fallback: const Icon(Icons.park),
                                          ),
                                        ),
                                      )
                                    : const Icon(Icons.park),
                                title: Text('${req.label} ($speciesLabel)'),
                                subtitle: Text(
                                  'Est. Girth ${req.estimatedCircumferenceCm} cm, H ${req.estimatedHeightM} m'
                                  '${estCo2eKg > 0 ? ' • Est. Carbon: ${AppFormatters.kg(estCo2eKg)}' : ''}\n'
                                  'Date: ${AppFormatters.date(req.createdAt)}'
                                  '${req.officerNotes.isNotEmpty ? '\nOfficer Remarks: ${req.officerNotes}' : ''}',
                                ),
                                isThreeLine: true,
                              ),
                            ],
                          ),
                        );
                      }),
                    ],
                    const SizedBox(height: 80),
                  ],
                );
              },
            );
          },
        ),
      ),
    );
  }
}
