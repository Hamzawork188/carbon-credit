import 'dart:convert';
import 'dart:typed_data';

import 'package:fl_chart/fl_chart.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:printing/printing.dart';
import 'package:share_plus/share_plus.dart';

import '../../core/localization/app_localizations.dart';
import '../../core/theme/app_theme.dart';
import '../../core/utils/formatters.dart';
import '../../data/local/app_database.dart';
import '../../data/repositories/carbon_repository_workflows.dart';
import '../../domain/models/domain_enums.dart';
import '../../domain/models/tree_summary.dart';
import '../../domain/services/authorization_service.dart';
import '../providers/app_providers.dart';
import '../widgets/carbon_cards.dart';
import '../widgets/tree_measurement_countdown.dart';

/// Society Admin Dashboard (FR-24, FR-25, FR-26, FR-27):
/// Totals, Estimated Credits card, Top Houses, Species Mix chart,
/// Trees needing re-measurement, Flagged measurements review, Species editor, PDF & CSV export.
class SocietyDashboardScreen extends ConsumerWidget {
  const SocietyDashboardScreen({super.key, this.societyId});

  final String? societyId;

  Future<void> _houseAdminAction(
    BuildContext context,
    WidgetRef ref,
    HouseSummary house,
    HouseVerificationStatus target,
  ) async {
    final reasonCtrl = TextEditingController();
    final actionLabel = switch (target) {
      HouseVerificationStatus.approved => 'Restore / Approve',
      HouseVerificationStatus.pending => 'Un-verify',
      HouseVerificationStatus.suspended => 'Suspend',
      HouseVerificationStatus.removed => 'Remove',
      _ => target.label,
    };
    try {
      final confirmed = await showDialog<bool>(
        context: context,
        builder: (ctx) => AlertDialog(
          title: Text('$actionLabel ${house.displayName}?'),
          content: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              Text(
                target == HouseVerificationStatus.removed
                    ? 'This is a soft delete. Trees in this house stop counting towards carbon. Existing sold credits are never reversed; affected listings are flagged.'
                    : 'The owner will be notified and this action is logged.',
              ),
              const SizedBox(height: 12),
              TextField(
                controller: reasonCtrl,
                maxLines: 2,
                decoration: const InputDecoration(labelText: 'Reason *'),
              ),
            ],
          ),
          actions: [
            TextButton(
              onPressed: () => Navigator.pop(ctx, false),
              child: const Text('Cancel'),
            ),
            FilledButton(
              onPressed: () {
                if (reasonCtrl.text.trim().isEmpty) return;
                Navigator.pop(ctx, true);
              },
              child: Text(actionLabel),
            ),
          ],
        ),
      );
      if (confirmed != true) return;
      final session = ref.read(sessionProvider).value;
      final actorId = session?.user?.id;
      if (actorId == null) return;
      await ref
          .read(repositoryProvider)
          .adminSetHouseStatus(
            houseId: house.houseId,
            status: target,
            reason: reasonCtrl.text,
            actorId: actorId,
          );
      final sync = ref.read(syncServiceProvider);
      final report = await sync.syncAll(societyId: house.societyId);
      if (!report.isOnline) {
        throw StateError(
          'Could not reach the server. The change is saved locally and will retry when online.',
        );
      }
      await sync.requireHouseVerificationStatus(
        houseId: house.houseId,
        status: target.dbValue,
      );
      ref.read(refreshCounterProvider.notifier).bump();
      if (context.mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(content: Text('${house.displayName}: $actionLabel done.')),
        );
      }
    } catch (e) {
      if (context.mounted) {
        ScaffoldMessenger.of(
          context,
        ).showSnackBar(SnackBar(content: Text('Could not update house: $e')));
      }
    } finally {
      reasonCtrl.dispose();
    }
  }

  Future<void> _reviewHouseDialog(
    BuildContext context,
    WidgetRef ref,
    House house,
    String reviewerId,
  ) async {
    final reasonCtrl = TextEditingController(text: house.rejectionReason ?? '');
    var status = HouseVerificationStatus.approved;
    try {
      await showDialog<void>(
        context: context,
        builder: (ctx) => StatefulBuilder(
          builder: (ctx, setLocal) => AlertDialog(
            title: Text('Verify House ${house.houseNo}'),
            content: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                Text(
                  'Owner: ${house.ownerName} (${PropertyOwnershipStatus.fromDb(house.ownershipStatus).label})\n'
                  'Block: ${house.block} • Street: ${house.streetNo}\n'
                  '${house.testingIdentitySkipped ? 'Flag: Testing / Identity Not Verified' : ''}',
                  style: Theme.of(ctx).textTheme.bodySmall,
                ),
                const SizedBox(height: 10),
                DropdownButtonFormField<HouseVerificationStatus>(
                  initialValue: status,
                  decoration: const InputDecoration(labelText: 'Decision'),
                  items: HouseVerificationStatus.values
                      .map(
                        (s) => DropdownMenuItem(value: s, child: Text(s.label)),
                      )
                      .toList(),
                  onChanged: (v) => setLocal(() => status = v ?? status),
                ),
                const SizedBox(height: 8),
                TextField(
                  controller: reasonCtrl,
                  maxLines: 2,
                  decoration: InputDecoration(
                    labelText:
                        status == HouseVerificationStatus.rejected ||
                            status == HouseVerificationStatus.needsInfo
                        ? 'Rejection Reason * (Mandatory)'
                        : 'Remarks (Optional)',
                  ),
                ),
              ],
            ),
            actions: [
              TextButton(
                onPressed: () => Navigator.pop(ctx),
                child: const Text('Cancel'),
              ),
              FilledButton(
                onPressed: () async {
                  if ((status == HouseVerificationStatus.rejected ||
                          status == HouseVerificationStatus.needsInfo) &&
                      reasonCtrl.text.trim().isEmpty) {
                    ScaffoldMessenger.of(ctx).showSnackBar(
                      const SnackBar(
                        content: Text('A rejection reason is mandatory.'),
                      ),
                    );
                    return;
                  }
                  try {
                    await ref
                        .read(repositoryProvider)
                        .reviewHouseVerification(
                          houseId: house.id,
                          status: status,
                          rejectionReason: reasonCtrl.text,
                          reviewerId: reviewerId,
                        );
                    final sync = ref.read(syncServiceProvider);
                    final report = await sync.syncAll(
                      societyId: house.societyId,
                    );
                    if (!report.isOnline) {
                      throw StateError(
                        'Could not reach the server. The decision is saved locally and will retry when online.',
                      );
                    }
                    await sync.requireHouseVerificationStatus(
                      houseId: house.id,
                      status: status.dbValue,
                    );
                    ref.read(refreshCounterProvider.notifier).bump();
                    if (ctx.mounted) Navigator.pop(ctx);
                  } catch (e) {
                    if (ctx.mounted) {
                      ScaffoldMessenger.of(
                        ctx,
                      ).showSnackBar(SnackBar(content: Text('$e')));
                    }
                  }
                },
                child: const Text('Save Decision'),
              ),
            ],
          ),
        ),
      );
    } finally {
      reasonCtrl.dispose();
    }
  }

  Future<void> _exportSocietyPdf(BuildContext context, WidgetRef ref) async {
    final summary = await ref.read(societySummaryProvider.future);
    if (summary == null) return;
    final params = await ref.read(carbonParametersProvider.future);
    final actorId = ref.read(sessionProvider).value?.user?.id ?? 'local_user';
    final bytes = await ref
        .read(reportServiceProvider)
        .buildSocietyPdf(summary, parameters: params);
    await ref
        .read(repositoryProvider)
        .recordReport(
          scope: 'society',
          scopeId: summary.societyId,
          fileUrl: 'local://${summary.name}_carbon_report.pdf',
          createdBy: actorId,
        );
    ref.read(refreshCounterProvider.notifier).bump();
    await Printing.layoutPdf(onLayout: (_) async => bytes);
  }

  Future<void> _exportSocietyCsv(BuildContext context, WidgetRef ref) async {
    final summary = await ref.read(societySummaryProvider.future);
    if (summary == null) return;
    final actorId = ref.read(sessionProvider).value?.user?.id ?? 'local_user';
    final csv = ref.read(reportServiceProvider).buildSocietyCsv(summary);
    final safeName = summary.name.replaceAll(RegExp(r'[^A-Za-z0-9_-]+'), '_');
    final fileName = '${safeName}_carbon_export.csv';
    final bytes = Uint8List.fromList(utf8.encode(csv));
    await ref
        .read(repositoryProvider)
        .recordReport(
          scope: 'society',
          scopeId: summary.societyId,
          fileUrl: 'local://$fileName',
          createdBy: actorId,
        );
    ref.read(refreshCounterProvider.notifier).bump();
    await SharePlus.instance.share(
      ShareParams(
        files: [XFile.fromData(bytes, mimeType: 'text/csv', name: fileName)],
        subject: '${summary.name} Carbon Export CSV',
      ),
    );
  }

  Future<void> _exportSocietyExcel(BuildContext context, WidgetRef ref) async {
    final summary = await ref.read(societySummaryProvider.future);
    if (summary == null) return;
    final actorId = ref.read(sessionProvider).value?.user?.id ?? 'local_user';
    final xls = ref.read(reportServiceProvider).buildSocietyExcelXml(summary);
    final safeName = summary.name.replaceAll(RegExp(r'[^A-Za-z0-9_-]+'), '_');
    final fileName = '${safeName}_carbon_workbook.xls';
    final bytes = Uint8List.fromList(utf8.encode(xls));
    await ref
        .read(repositoryProvider)
        .recordReport(
          scope: 'society',
          scopeId: summary.societyId,
          fileUrl: 'local://$fileName',
          createdBy: actorId,
        );
    ref.read(refreshCounterProvider.notifier).bump();
    await SharePlus.instance.share(
      ShareParams(
        files: [
          XFile.fromData(
            bytes,
            mimeType: 'application/vnd.ms-excel',
            name: fileName,
          ),
        ],
        subject: '${summary.name} Carbon Workbook (Excel)',
      ),
    );
  }

  Future<void> _openSpeciesEditor(BuildContext context, WidgetRef ref) async {
    final repo = ref.read(repositoryProvider);
    final species = await repo.getSpecies(activeOnly: false);
    final growthMap = await repo.getGrowthRateMap();
    final actorId = ref.read(sessionProvider).value?.user?.id ?? 'admin';

    if (!context.mounted) return;
    await showModalBottomSheet<void>(
      context: context,
      isScrollControlled: true,
      builder: (ctx) => DraggableScrollableSheet(
        expand: false,
        initialChildSize: 0.75,
        builder: (_, scrollCtrl) => ListView(
          controller: scrollCtrl,
          padding: const EdgeInsets.all(16),
          children: [
            Row(
              mainAxisAlignment: MainAxisAlignment.spaceBetween,
              children: [
                Text(
                  'Species & Growth-Rate Table',
                  style: Theme.of(ctx).textTheme.titleMedium?.copyWith(
                    fontWeight: FontWeight.bold,
                  ),
                ),
                IconButton(
                  icon: const Icon(Icons.add),
                  tooltip: 'Add species',
                  onPressed: () async {
                    await _editSingleSpeciesDialog(ctx, ref, actorId: actorId);
                    if (ctx.mounted) Navigator.pop(ctx);
                  },
                ),
              ],
            ),
            const Text(
              'Placeholder wood densities and growth assumptions can be updated with GWDD / local forestry values.',
              style: TextStyle(fontSize: 12),
            ),
            const SizedBox(height: 12),
            ...species.map(
              (s) => ListTile(
                title: Text('${s.commonName} (${s.scientificName})'),
                subtitle: Text(
                  'ρ=${s.woodDensity.toStringAsFixed(2)} g/cm³ • '
                  'Growth=${(growthMap[s.id] ?? 0.6).toStringAsFixed(2)} cm/yr\n'
                  'Source: ${s.source}',
                ),
                isThreeLine: true,
                trailing: const Icon(Icons.edit_outlined),
                onTap: () async {
                  await _editSingleSpeciesDialog(
                    ctx,
                    ref,
                    actorId: actorId,
                    existingId: s.id,
                    existingCommon: s.commonName,
                    existingLocal: s.localName,
                    existingScientific: s.scientificName,
                    existingDensity: s.woodDensity,
                    existingSource: s.source,
                    existingGrowth: growthMap[s.id] ?? 0.6,
                  );
                  if (ctx.mounted) Navigator.pop(ctx);
                },
              ),
            ),
          ],
        ),
      ),
    );
  }

  Future<void> _editSingleSpeciesDialog(
    BuildContext context,
    WidgetRef ref, {
    required String actorId,
    String? existingId,
    String existingCommon = '',
    String existingLocal = '',
    String existingScientific = '',
    double existingDensity = 0.60,
    String existingSource = 'GWDD',
    double existingGrowth = 0.8,
  }) async {
    final commonCtrl = TextEditingController(text: existingCommon);
    final localCtrl = TextEditingController(text: existingLocal);
    final sciCtrl = TextEditingController(text: existingScientific);
    final rhoCtrl = TextEditingController(text: existingDensity.toString());
    final growthCtrl = TextEditingController(text: existingGrowth.toString());
    final sourceCtrl = TextEditingController(text: existingSource);

    try {
      await showDialog<void>(
        context: context,
        builder: (ctx) => AlertDialog(
          title: Text(existingId == null ? 'Add Species' : 'Edit Species'),
          content: SingleChildScrollView(
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                TextField(
                  controller: commonCtrl,
                  decoration: const InputDecoration(labelText: 'Common Name *'),
                ),
                const SizedBox(height: 8),
                TextField(
                  controller: localCtrl,
                  decoration: const InputDecoration(
                    labelText: 'Local / Urdu Name',
                  ),
                ),
                const SizedBox(height: 8),
                TextField(
                  controller: sciCtrl,
                  decoration: const InputDecoration(
                    labelText: 'Scientific Name *',
                  ),
                ),
                const SizedBox(height: 8),
                TextField(
                  controller: rhoCtrl,
                  keyboardType: const TextInputType.numberWithOptions(
                    decimal: true,
                  ),
                  decoration: const InputDecoration(
                    labelText: 'Wood density ρ (g/cm³)',
                  ),
                ),
                const SizedBox(height: 8),
                TextField(
                  controller: growthCtrl,
                  keyboardType: const TextInputType.numberWithOptions(
                    decimal: true,
                  ),
                  decoration: const InputDecoration(
                    labelText: 'Assumed DBH growth (cm/yr)',
                  ),
                ),
                const SizedBox(height: 8),
                TextField(
                  controller: sourceCtrl,
                  decoration: const InputDecoration(labelText: 'Source'),
                ),
              ],
            ),
          ),
          actions: [
            TextButton(
              onPressed: () => Navigator.pop(ctx),
              child: const Text('Cancel'),
            ),
            ElevatedButton(
              onPressed: () async {
                final rho = double.tryParse(rhoCtrl.text.trim()) ?? 0.60;
                final growth = double.tryParse(growthCtrl.text.trim()) ?? 0.6;
                final id =
                    existingId ??
                    commonCtrl.text.trim().toLowerCase().replaceAll(
                      RegExp(r'[^a-z0-9]+'),
                      '_',
                    );
                if (commonCtrl.text.trim().isEmpty || id.isEmpty) return;

                await ref
                    .read(repositoryProvider)
                    .upsertSpecies(
                      id: id,
                      commonName: commonCtrl.text.trim(),
                      localName: localCtrl.text.trim(),
                      scientificName: sciCtrl.text.trim().isEmpty
                          ? 'N/A'
                          : sciCtrl.text.trim(),
                      woodDensity: rho,
                      source: sourceCtrl.text.trim(),
                      growthIncrementCmPerYear: growth,
                      actorId: actorId,
                    );
                ref.read(refreshCounterProvider.notifier).bump();
                if (ctx.mounted) Navigator.pop(ctx);
              },
              child: const Text('Save'),
            ),
          ],
        ),
      );
    } finally {
      commonCtrl.dispose();
      localCtrl.dispose();
      sciCtrl.dispose();
      rhoCtrl.dispose();
      growthCtrl.dispose();
      sourceCtrl.dispose();
    }
  }

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final l10n = AppLocalizations.of(context);
    final session = ref.watch(sessionProvider).value;
    final isPoolAdmin = session?.role.isPoolAdmin ?? false;
    final isAdmin = !isPoolAdmin && (session?.role.isAdmin ?? false);
    final societyAsync = societyId != null
        ? ref.watch(societySummaryByIdProvider(societyId!))
        : ref.watch(societySummaryProvider);
    final flaggedAsync = ref.watch(flaggedMeasurementsProvider);
    final pendingHousesAsync = ref.watch(housesPendingVerificationProvider);

    return Scaffold(
      appBar: AppBar(
        title: const Text('Group / Estate Dashboard'),
        actions: [
          if (!isPoolAdmin && societyId == null) ...[
            IconButton(
              tooltip: 'Sync & Refresh Requests',
              icon: const Icon(Icons.sync),
              onPressed: () async {
                final sid = session?.society?.id;
                if (sid != null) {
                  try {
                    await ref.read(syncServiceProvider).syncAll(societyId: sid);
                  } catch (_) {}
                }
                ref.read(refreshCounterProvider.notifier).bump();
              },
            ),
            IconButton(
              tooltip: l10n.t('exportPdf'),
              icon: const Icon(Icons.picture_as_pdf_outlined),
              onPressed: () => _exportSocietyPdf(context, ref),
            ),
            IconButton(
              tooltip: l10n.t('exportCsv'),
              icon: const Icon(Icons.table_view_outlined),
              onPressed: () => _exportSocietyCsv(context, ref),
            ),
            IconButton(
              tooltip: 'Export Excel Workbook (.xls)',
              icon: const Icon(Icons.grid_on_outlined),
              onPressed: () => _exportSocietyExcel(context, ref),
            ),
            if (isAdmin)
              IconButton(
                tooltip: 'Edit Species & Growth Table',
                icon: const Icon(Icons.forest_outlined),
                onPressed: () => _openSpeciesEditor(context, ref),
              ),
          ],
        ],
      ),
      body: TreeMeasurementClockBuilder(
        builder: (context, _) => societyAsync.when(
          data: (society) {
            if (society == null) {
              return const Center(child: Text('No Group / Estate selected.'));
            }
            return ListView(
              padding: const EdgeInsets.all(16),
              children: [
                StockAndFluxSummaryCard(
                  title: society.name,
                  subtitle:
                      '${society.city}, ${society.country} • Invite: ${society.inviteCode}',
                  stockTonnes: society.stockCo2eTonnes,
                  stockRange: society.stockRangeTonnes,
                  annualCaptureTonnes: society.annualCaptureTonnes,
                  hasModelledFlux: society.hasModelledFlux,
                  houseCount: society.houseCount,
                  treeCount: society.aliveTreeCount,
                ),
                EstimatedCreditCard(creditEstimate: society.creditEstimate),
                const SizedBox(height: 8),
                if (AuthorizationService.canApproveHouse(
                      session?.role ?? UserRole.resident,
                    ) &&
                    societyId == null)
                  pendingHousesAsync.when(
                    data: (allHouses) {
                      final waiting = allHouses
                          .where(
                            (h) =>
                                h.verificationStatus !=
                                HouseVerificationStatus.approved.dbValue,
                          )
                          .toList();
                      if (waiting.isEmpty) return const SizedBox.shrink();
                      return Card(
                        color: AppTheme.softTint(context, Colors.amber.shade50),
                        child: Padding(
                          padding: const EdgeInsets.all(16),
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              Text(
                                'Pending Unit Applications (${waiting.length})',
                                style: Theme.of(context).textTheme.titleMedium
                                    ?.copyWith(fontWeight: FontWeight.bold),
                              ),
                              const SizedBox(height: 6),
                              ...waiting.map(
                                (h) => Padding(
                                  padding: const EdgeInsets.only(bottom: 10),
                                  child: Column(
                                    crossAxisAlignment:
                                        CrossAxisAlignment.start,
                                    children: [
                                      Text(
                                        '${UnitType.fromDb(h.type).label} ${h.houseNo} ${h.block} • ${h.ownerName}',
                                        style: const TextStyle(
                                          fontWeight: FontWeight.w600,
                                        ),
                                      ),
                                      const SizedBox(height: 2),
                                      Text(
                                        '${HouseVerificationStatus.fromDb(h.verificationStatus).label}'
                                        '${h.testingIdentitySkipped ? ' • Testing / Identity Not Verified' : ''}',
                                        style: Theme.of(
                                          context,
                                        ).textTheme.bodySmall,
                                      ),
                                      const SizedBox(height: 6),
                                      Wrap(
                                        spacing: 8,
                                        runSpacing: 6,
                                        children: [
                                          FilledButton(
                                            onPressed: () async {
                                              try {
                                                await ref
                                                    .read(repositoryProvider)
                                                    .reviewHouseVerification(
                                                      houseId: h.id,
                                                      status:
                                                          HouseVerificationStatus
                                                              .approved,
                                                      reviewerId:
                                                          session!.user!.id,
                                                    );
                                                final sync = ref.read(
                                                  syncServiceProvider,
                                                );
                                                final report = await sync
                                                    .syncAll(
                                                      societyId: h.societyId,
                                                    );
                                                if (!report.isOnline) {
                                                  throw StateError(
                                                    'Could not reach the server. The approval is saved locally and will retry when online.',
                                                  );
                                                }
                                                await sync
                                                    .requireHouseVerificationStatus(
                                                      houseId: h.id,
                                                      status:
                                                          HouseVerificationStatus
                                                              .approved
                                                              .dbValue,
                                                    );
                                              } catch (e) {
                                                if (context.mounted) {
                                                  ScaffoldMessenger.of(
                                                    context,
                                                  ).showSnackBar(
                                                    SnackBar(
                                                      content: Text(
                                                        'Could not approve house: $e',
                                                      ),
                                                    ),
                                                  );
                                                }
                                                return;
                                              }
                                              ref
                                                  .read(
                                                    refreshCounterProvider
                                                        .notifier,
                                                  )
                                                  .bump();
                                            },
                                            child: const Text('Approve'),
                                          ),
                                          OutlinedButton(
                                            onPressed: () => _reviewHouseDialog(
                                              context,
                                              ref,
                                              h,
                                              session!.user!.id,
                                            ),
                                            child: const Text('Review'),
                                          ),
                                        ],
                                      ),
                                    ],
                                  ),
                                ),
                              ),
                            ],
                          ),
                        ),
                      );
                    },
                    loading: () => const SizedBox.shrink(),
                    error: (_, _) => const SizedBox.shrink(),
                  ),
                const SizedBox(height: 8),
                Card(
                  child: Padding(
                    padding: const EdgeInsets.all(14),
                    child: Wrap(
                      spacing: 12,
                      runSpacing: 8,
                      children: [
                        Chip(
                          avatar: const Icon(Icons.park, size: 18),
                          label: Text(
                            'Public Trees: ${society.publicTreeCount}',
                          ),
                        ),
                        Chip(
                          avatar: const Icon(Icons.home_work, size: 18),
                          label: Text(
                            'Private Trees: ${society.privateTreeCount}',
                          ),
                        ),
                        Chip(
                          avatar: const Icon(Icons.co2, size: 18),
                          label: Text(
                            'Emissions: ${AppFormatters.tonnes(society.annualEmissionsTonnes)}',
                          ),
                        ),
                        Chip(
                          avatar: const Icon(Icons.balance, size: 18),
                          label: Text(
                            'Net Footprint: ${society.netEmissionsTonnes.toStringAsFixed(2)} tCO₂e',
                          ),
                        ),
                        Chip(
                          avatar: const Icon(Icons.pending_actions, size: 18),
                          label: Text(
                            'Pending Requests: ${society.pendingRequestsCount}',
                          ),
                        ),
                        Chip(
                          avatar: const Icon(
                            Icons.report_problem_outlined,
                            size: 18,
                          ),
                          label: Text(
                            'Open Issues: ${society.openComplaintsCount}',
                          ),
                        ),
                      ],
                    ),
                  ),
                ),
                const SizedBox(height: 12),
                if (society.speciesMix.isNotEmpty)
                  Card(
                    child: Padding(
                      padding: const EdgeInsets.all(16),
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text(
                            'Species Mix (Alive Trees)',
                            style: Theme.of(context).textTheme.titleMedium
                                ?.copyWith(fontWeight: FontWeight.bold),
                          ),
                          const SizedBox(height: 12),
                          SizedBox(
                            height: 180,
                            child: _SpeciesBarChart(mix: society.speciesMix),
                          ),
                        ],
                      ),
                    ),
                  ),
                const SizedBox(height: 8),
                Card(
                  child: Padding(
                    padding: const EdgeInsets.all(16),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          'Units in Group / Estate (${society.topHouses.length})',
                          style: Theme.of(context).textTheme.titleMedium
                              ?.copyWith(fontWeight: FontWeight.bold),
                        ),
                        const SizedBox(height: 8),
                        if (society.topHouses.isEmpty)
                          const Text('No units recorded yet.')
                        else
                          ...society.topHouses.map(
                            (h) => ListTile(
                              contentPadding: EdgeInsets.zero,
                              leading: Icon(
                                h.type == UnitType.factory
                                    ? Icons.factory_outlined
                                    : Icons.home_outlined,
                                color: AppTheme.accentOf(context),
                              ),
                              title: Text(
                                '${h.displayName} (${h.type.label}) • ${h.ownerName}',
                              ),
                              subtitle: Text(
                                '${h.aliveTreeCount} alive trees • '
                                'Capture: ${AppFormatters.tonnes(h.annualCaptureTonnes)}/yr'
                                '${h.creditEstimate != null ? ' • Est. ${h.creditEstimate!.estimatedCredits.toStringAsFixed(3)} credits/yr' : ''}',
                              ),
                              trailing: Row(
                                mainAxisSize: MainAxisSize.min,
                                children: [
                                  Text(
                                    AppFormatters.kg(h.stockCo2eKg),
                                    style: TextStyle(
                                      fontWeight: FontWeight.bold,
                                      color: AppTheme.accentOf(context),
                                    ),
                                  ),
                                  if (isAdmin)
                                    PopupMenuButton<HouseVerificationStatus>(
                                      tooltip: 'House actions',
                                      icon: const Icon(Icons.more_vert),
                                      onSelected: (target) => _houseAdminAction(
                                        context,
                                        ref,
                                        h,
                                        target,
                                      ),
                                      itemBuilder: (_) => [
                                        if (h.verificationStatus !=
                                            HouseVerificationStatus.approved)
                                          const PopupMenuItem(
                                            value: HouseVerificationStatus
                                                .approved,
                                            child: Text('Restore / Approve'),
                                          ),
                                        if (h.verificationStatus ==
                                            HouseVerificationStatus.approved)
                                          const PopupMenuItem(
                                            value:
                                                HouseVerificationStatus.pending,
                                            child: Text('Un-verify'),
                                          ),
                                        if (h.verificationStatus !=
                                            HouseVerificationStatus.suspended)
                                          const PopupMenuItem(
                                            value: HouseVerificationStatus
                                                .suspended,
                                            child: Text('Suspend'),
                                          ),
                                        if (h.verificationStatus !=
                                            HouseVerificationStatus.removed)
                                          const PopupMenuItem(
                                            value:
                                                HouseVerificationStatus.removed,
                                            child: Text('Remove'),
                                          ),
                                      ],
                                    ),
                                  if (h.verificationStatus !=
                                      HouseVerificationStatus.approved)
                                    Padding(
                                      padding: const EdgeInsets.only(left: 4),
                                      child: Chip(
                                        visualDensity: VisualDensity.compact,
                                        label: Text(
                                          h.verificationStatus.label,
                                          style: const TextStyle(fontSize: 10),
                                        ),
                                      ),
                                    ),
                                ],
                              ),
                              onTap: () => context.push('/house/${h.houseId}'),
                            ),
                          ),
                      ],
                    ),
                  ),
                ),
                const SizedBox(height: 8),
                Card(
                  child: Padding(
                    padding: const EdgeInsets.all(16),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          'Trees Needing Re-measurement (${society.treesNeedingRemeasurement.length})',
                          style: Theme.of(context).textTheme.titleMedium
                              ?.copyWith(fontWeight: FontWeight.bold),
                        ),
                        const SizedBox(height: 6),
                        if (society.treesNeedingRemeasurement.isEmpty)
                          const Text(
                            'All alive trees have recent measurements.',
                          )
                        else
                          ...society.treesNeedingRemeasurement
                              .take(10)
                              .map(
                                (t) => ListTile(
                                  contentPadding: EdgeInsets.zero,
                                  leading: const Icon(
                                    Icons.schedule,
                                    color: AppTheme.warningAmber,
                                  ),
                                  title: Text('${t.label} (${t.speciesName})'),
                                  subtitle: Row(
                                    children: [
                                      Expanded(
                                        child: Text(
                                          t.latestValidMeasurement == null
                                              ? 'Never measured'
                                              : 'Last measured ${AppFormatters.date(t.lastMeasuredAt ?? t.latestValidMeasurement!.measuredAt)}',
                                        ),
                                      ),
                                      TreeMeasurementCountdown(
                                        nextDueAt: t.nextDueAt,
                                        compact: true,
                                      ),
                                    ],
                                  ),
                                  trailing: TextButton(
                                    onPressed: () => context.push(
                                      '/tree/${t.treeId}/measure',
                                    ),
                                    child: const Text('Measure'),
                                  ),
                                ),
                              ),
                      ],
                    ),
                  ),
                ),
                const SizedBox(height: 8),
                if (isAdmin)
                  pendingHousesAsync.when(
                    data: (allHouses) {
                      final waiting = allHouses
                          .where(
                            (h) =>
                                h.verificationStatus !=
                                HouseVerificationStatus.approved.dbValue,
                          )
                          .toList();
                      return Card(
                        child: Padding(
                          padding: const EdgeInsets.all(16),
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              Text(
                                'Resident House Verifications (${waiting.length} awaiting review)',
                                style: Theme.of(context).textTheme.titleMedium
                                    ?.copyWith(fontWeight: FontWeight.bold),
                              ),
                              const SizedBox(height: 6),
                              if (waiting.isEmpty)
                                const Text(
                                  'All submitted resident houses are verified.',
                                )
                              else
                                ...waiting.map(
                                  (h) => ListTile(
                                    contentPadding: EdgeInsets.zero,
                                    title: Text(
                                      'House ${h.houseNo} ${h.block} • ${h.ownerName}',
                                    ),
                                    subtitle: Text(
                                      '${HouseVerificationStatus.fromDb(h.verificationStatus).label}'
                                      '${h.testingIdentitySkipped ? ' • Testing / Identity Not Verified' : ''}',
                                    ),
                                    trailing: OutlinedButton(
                                      onPressed: () => _reviewHouseDialog(
                                        context,
                                        ref,
                                        h,
                                        session!.user!.id,
                                      ),
                                      child: const Text('Verify'),
                                    ),
                                  ),
                                ),
                            ],
                          ),
                        ),
                      );
                    },
                    loading: () => const SizedBox.shrink(),
                    error: (_, _) => const SizedBox.shrink(),
                  ),
                const SizedBox(height: 8),
                flaggedAsync.when(
                  data: (items) => Card(
                    child: Padding(
                      padding: const EdgeInsets.all(16),
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text(
                            'Flagged / Rejected Entries (${items.length})',
                            style: Theme.of(context).textTheme.titleMedium
                                ?.copyWith(fontWeight: FontWeight.bold),
                          ),
                          const SizedBox(height: 6),
                          if (items.isEmpty)
                            const Text(
                              'No flagged measurements awaiting review.',
                            )
                          else
                            ...items.map(
                              (item) => ListTile(
                                contentPadding: EdgeInsets.zero,
                                title: Text(
                                  '${item.tree.label} (House ${item.house.houseNo})',
                                ),
                                subtitle: Text(
                                  '${AppFormatters.kg(item.measurement.co2eKg)} • '
                                  '${item.measurement.flag} ${item.measurement.flagReason ?? ''}',
                                ),
                                trailing: isAdmin
                                    ? Wrap(
                                        spacing: 4,
                                        children: [
                                          IconButton(
                                            tooltip: 'Approve',
                                            icon: Icon(
                                              Icons.check_circle,
                                              color: AppTheme.accentOf(context),
                                            ),
                                            onPressed: () async {
                                              await ref
                                                  .read(repositoryProvider)
                                                  .updateMeasurementFlag(
                                                    measurementId:
                                                        item.measurement.id,
                                                    flag: MeasurementFlag.none,
                                                    actorId: session!.user!.id,
                                                  );
                                              ref
                                                  .read(
                                                    refreshCounterProvider
                                                        .notifier,
                                                  )
                                                  .bump();
                                            },
                                          ),
                                          IconButton(
                                            tooltip: 'Reject',
                                            icon: Icon(
                                              Icons.cancel,
                                              color: Colors.red.shade700,
                                            ),
                                            onPressed: () async {
                                              await ref
                                                  .read(repositoryProvider)
                                                  .updateMeasurementFlag(
                                                    measurementId:
                                                        item.measurement.id,
                                                    flag: MeasurementFlag
                                                        .rejected,
                                                    reason: 'Rejected by admin',
                                                    actorId: session!.user!.id,
                                                  );
                                              ref
                                                  .read(
                                                    refreshCounterProvider
                                                        .notifier,
                                                  )
                                                  .bump();
                                            },
                                          ),
                                        ],
                                      )
                                    : null,
                              ),
                            ),
                        ],
                      ),
                    ),
                  ),
                  loading: () => const SizedBox.shrink(),
                  error: (_, _) => const SizedBox.shrink(),
                ),
                const SizedBox(height: 24),
              ],
            );
          },
          loading: () => const Center(child: CircularProgressIndicator()),
          error: (err, _) => Center(child: Text('Error: $err')),
        ),
      ),
    );
  }
}

class _SpeciesBarChart extends StatelessWidget {
  const _SpeciesBarChart({required this.mix});

  final Map<String, int> mix;

  @override
  Widget build(BuildContext context) {
    final entries = mix.entries.toList()
      ..sort((a, b) => b.value.compareTo(a.value));
    final top = entries.take(6).toList();

    return BarChart(
      BarChartData(
        gridData: const FlGridData(show: true),
        borderData: FlBorderData(show: false),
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
              getTitlesWidget: (value, meta) {
                final idx = value.toInt();
                if (idx < 0 || idx >= top.length) {
                  return const SizedBox.shrink();
                }
                final label = top[idx].key.split(' ').first;
                return Padding(
                  padding: const EdgeInsets.only(top: 6),
                  child: Text(label, style: const TextStyle(fontSize: 10)),
                );
              },
            ),
          ),
        ),
        barGroups: [
          for (var i = 0; i < top.length; i++)
            BarChartGroupData(
              x: i,
              barRods: [
                BarChartRodData(
                  toY: top[i].value.toDouble(),
                  color: AppTheme.accentOf(context),
                  width: 18,
                  borderRadius: const BorderRadius.vertical(
                    top: Radius.circular(6),
                  ),
                ),
              ],
            ),
        ],
      ),
    );
  }
}
