import 'package:fl_chart/fl_chart.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../../core/theme/app_theme.dart';
import '../../core/utils/formatters.dart';
import '../../data/repositories/carbon_repository_workflows.dart';
import '../../data/sync/supabase_sync_service.dart';
import '../../domain/models/domain_enums.dart';
import '../../domain/models/tree_summary.dart';
import '../../domain/services/authorization_service.dart';
import '../providers/app_providers.dart';
import '../widgets/platform_image.dart';
import '../widgets/tree_measurement_countdown.dart';

/// Tree Detail screen: approved carbon stock, change since the last reading,
/// growth chart, pending approvals and the append-only measurement history.
/// Admin asks the environmental officer to re-verify a tree.
Future<void> _requestReverificationDialog(
  BuildContext context,
  WidgetRef ref,
  TreeSummary tree,
) async {
  final ctrl = TextEditingController();
  try {
    await showDialog<void>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: Text('Request re-verification: ${tree.label}'),
        content: TextField(
          controller: ctrl,
          maxLines: 2,
          decoration: const InputDecoration(labelText: 'Reason *'),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(ctx),
            child: const Text('Cancel'),
          ),
          FilledButton(
            onPressed: () async {
              if (ctrl.text.trim().isEmpty) {
                ScaffoldMessenger.of(ctx).showSnackBar(
                  const SnackBar(content: Text('A reason is required.')),
                );
                return;
              }
              try {
                await ref
                    .read(repositoryProvider)
                    .requestTreeReverification(
                      treeId: tree.treeId,
                      reason: ctrl.text,
                      requestedBy: ref.read(sessionProvider).value!.user!.id,
                    );
                ref.read(refreshCounterProvider.notifier).bump();
                if (ctx.mounted) Navigator.pop(ctx);
              } catch (e) {
                if (ctx.mounted) {
                  ScaffoldMessenger.of(ctx).showSnackBar(
                    SnackBar(content: Text('Could not request: $e')),
                  );
                }
              }
            },
            child: const Text('Send Request'),
          ),
        ],
      ),
    );
  } finally {
    ctrl.dispose();
  }
}

/// Officer re-verifies a tree directly (with or without an admin request).
Future<void> _officerReverifyDialog(
  BuildContext context,
  WidgetRef ref,
  TreeSummary tree,
) async {
  final photoCtrl = TextEditingController();
  final circCtrl = TextEditingController();
  final heightCtrl = TextEditingController();
  final notesCtrl = TextEditingController();
  var decision = 'approved';
  try {
    await showDialog<void>(
      context: context,
      builder: (ctx) => StatefulBuilder(
        builder: (ctx, setLocal) => AlertDialog(
          title: Text('Re-verify ${tree.label}'),
          content: SingleChildScrollView(
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                DropdownButtonFormField<String>(
                  initialValue: decision,
                  decoration: const InputDecoration(labelText: 'Decision'),
                  items: const [
                    DropdownMenuItem(value: 'approved', child: Text('Approve')),
                    DropdownMenuItem(value: 'rejected', child: Text('Reject')),
                  ],
                  onChanged: (v) => setLocal(() => decision = v ?? decision),
                ),
                const SizedBox(height: 10),
                TextField(
                  controller: photoCtrl,
                  decoration: const InputDecoration(
                    labelText: 'New photo URL *',
                  ),
                ),
                const SizedBox(height: 10),
                TextField(
                  controller: circCtrl,
                  keyboardType: const TextInputType.numberWithOptions(
                    decimal: true,
                  ),
                  decoration: const InputDecoration(
                    labelText: 'Circumference at 1.3 m (cm) *',
                  ),
                ),
                const SizedBox(height: 10),
                TextField(
                  controller: heightCtrl,
                  keyboardType: const TextInputType.numberWithOptions(
                    decimal: true,
                  ),
                  decoration: const InputDecoration(labelText: 'Height (m) *'),
                ),
                const SizedBox(height: 10),
                TextField(
                  controller: notesCtrl,
                  maxLines: 2,
                  decoration: const InputDecoration(
                    labelText: 'Officer remarks',
                  ),
                ),
              ],
            ),
          ),
          actions: [
            TextButton(
              onPressed: () => Navigator.pop(ctx),
              child: const Text('Cancel'),
            ),
            FilledButton(
              onPressed: () async {
                try {
                  await ref
                      .read(repositoryProvider)
                      .submitTreeReverification(
                        treeId: tree.treeId,
                        decision: decision,
                        photoUrl: photoCtrl.text,
                        circumferenceCm: double.tryParse(circCtrl.text.trim()),
                        heightM: double.tryParse(heightCtrl.text.trim()),
                        officerNotes: notesCtrl.text,
                        reviewerId: ref.read(sessionProvider).value!.user!.id,
                      );
                  ref.read(refreshCounterProvider.notifier).bump();
                  if (ctx.mounted) Navigator.pop(ctx);
                } catch (e) {
                  if (ctx.mounted) {
                    ScaffoldMessenger.of(ctx).showSnackBar(
                      SnackBar(content: Text('Could not save: $e')),
                    );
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
    photoCtrl.dispose();
    circCtrl.dispose();
    heightCtrl.dispose();
    notesCtrl.dispose();
  }
}

/// Admin removes a tree (soft delete) with a mandatory reason.
Future<void> _removeTreeDialog(
  BuildContext context,
  WidgetRef ref,
  TreeSummary tree,
) async {
  final ctrl = TextEditingController();
  try {
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: Text('Remove ${tree.label}?'),
        content: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            const Text(
              'Trees removed here stop counting towards carbon totals. '
              'Credits already sold are never reversed; active listings are '
              'frozen. The owner is notified and the action is logged.',
            ),
            const SizedBox(height: 10),
            TextField(
              controller: ctrl,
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
              if (ctrl.text.trim().isEmpty) return;
              Navigator.pop(ctx, true);
            },
            child: const Text('Remove'),
          ),
        ],
      ),
    );
    if (confirmed != true) return;
    final session = ref.read(sessionProvider).value;
    final actorId = session?.user?.id;
    if (actorId == null) return;
    await ref
        .read(syncServiceProvider)
        .removeTreeRemote(treeId: tree.treeId, reason: ctrl.text);
    ref.read(refreshCounterProvider.notifier).bump();
    if (context.mounted) {
      Navigator.of(context).pop();
      ScaffoldMessenger.of(
        context,
      ).showSnackBar(const SnackBar(content: Text('Tree removed.')));
    }
  } catch (e) {
    if (context.mounted) {
      ScaffoldMessenger.of(
        context,
      ).showSnackBar(SnackBar(content: Text('Could not remove tree: $e')));
    }
  } finally {
    ctrl.dispose();
  }
}

class TreeDetailScreen extends ConsumerWidget {
  const TreeDetailScreen({super.key, required this.treeId});

  final String treeId;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final treeAsync = ref.watch(treeSummaryProvider(treeId));
    final session = ref.watch(sessionProvider).value;
    final role = session?.role;
    final canVerify = role?.canVerifyTrees ?? false;
    final tree = treeAsync.asData?.value;
    final canMeasure =
        role != null &&
        role != UserRole.poolAdmin &&
        role != UserRole.carbonCreditBuyer &&
        (role.canVerifyTrees ||
            (role.isResidentLike && tree != null && tree.houseId != null));

    return TreeMeasurementClockBuilder(
      builder: (context, _) => Scaffold(
        appBar: AppBar(
          title: const Text('Tree Details'),
          actions: [
            treeAsync.when(
              data: (tree) {
                final canEdit =
                    role != null &&
                    tree.houseId != null &&
                    AuthorizationService.canEditTree(
                      role,
                      isVerified:
                          tree.verificationStatus ==
                          TreeVerificationStatus.verified,
                    );
                final canRequestReverify =
                    !tree.isMeasurementLocked &&
                    role != null &&
                    AuthorizationService.canApproveHouse(role);
                return Row(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    if (canRequestReverify)
                      IconButton(
                        tooltip: 'Request Re-verification',
                        icon: const Icon(Icons.restart_alt),
                        onPressed: () =>
                            _requestReverificationDialog(context, ref, tree),
                      ),
                    if (canVerify && !tree.isMeasurementLocked)
                      IconButton(
                        tooltip: 'Re-verify Tree',
                        icon: const Icon(Icons.fact_check_outlined),
                        onPressed: () =>
                            _officerReverifyDialog(context, ref, tree),
                      ),
                    if (canEdit && !tree.isMeasurementLocked)
                      IconButton(
                        tooltip: 'Edit Tree',
                        icon: const Icon(Icons.edit_outlined),
                        onPressed: () => context.push(
                          '/house/${tree.houseId}/edit-tree/${tree.treeId}',
                        ),
                      ),
                    if (role != null &&
                        AuthorizationService.canDeleteTree(role))
                      IconButton(
                        tooltip: 'Remove Tree',
                        icon: const Icon(Icons.delete_outline),
                        onPressed: () => _removeTreeDialog(context, ref, tree),
                      ),
                  ],
                );
              },
              loading: () => const SizedBox.shrink(),
              error: (_, _) => const SizedBox.shrink(),
            ),
          ],
        ),
        floatingActionButton:
            canMeasure && !(tree?.isMeasurementLocked ?? false)
            ? FloatingActionButton.extended(
                onPressed: () => context.push('/tree/$treeId/measure'),
                icon: const Icon(Icons.add_chart),
                label: const Text('Add Measurement'),
              )
            : null,
        body: treeAsync.when(
          data: (tree) {
            if (tree.isMeasurementLocked && !canVerify) {
              return Center(
                child: ConstrainedBox(
                  constraints: const BoxConstraints(maxWidth: 440),
                  child: Card(
                    margin: const EdgeInsets.all(24),
                    child: Padding(
                      padding: const EdgeInsets.all(24),
                      child: Column(
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          const Icon(
                            Icons.lock_outline,
                            color: Colors.red,
                            size: 42,
                          ),
                          const SizedBox(height: 12),
                          Text(
                            '${tree.label} is locked',
                            style: Theme.of(context).textTheme.titleLarge,
                            textAlign: TextAlign.center,
                          ),
                          const SizedBox(height: 6),
                          TreeMeasurementCountdown(nextDueAt: tree.nextDueAt),
                          if (tree.remeasurementRejectionReason != null &&
                              tree
                                  .remeasurementRejectionReason!
                                  .isNotEmpty) ...[
                            const SizedBox(height: 10),
                            Text(
                              'Last re-measurement was rejected: ${tree.remeasurementRejectionReason}',
                              textAlign: TextAlign.center,
                              style: TextStyle(color: Colors.red.shade700),
                            ),
                          ],
                          if (canMeasure) ...[
                            const SizedBox(height: 16),
                            FilledButton.icon(
                              onPressed: () =>
                                  context.push('/tree/$treeId/measure'),
                              icon: const Icon(Icons.straighten),
                              label: const Text('Measure Again'),
                            ),
                          ],
                        ],
                      ),
                    ),
                  ),
                ),
              );
            }
            final latest = tree.latestValidMeasurement;
            final approved =
                tree.allMeasurements.where((m) => m.status.isApproved).toList()
                  ..sort((a, b) => a.measuredAt.compareTo(b.measuredAt));
            final pending = tree.allMeasurements
                .where((m) => m.status == MeasurementStatus.pending)
                .toList();
            final change = tree.changeSinceLastReadingKg;
            final changeColor = change < 0
                ? Colors.red.shade700
                : change > 0
                ? Colors.green.shade700
                : AppTheme.accentOf(context);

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
                                style: Theme.of(context).textTheme.titleLarge
                                    ?.copyWith(fontWeight: FontWeight.bold),
                              ),
                            ),
                            Chip(label: Text(tree.status.label)),
                          ],
                        ),
                        Text('${tree.speciesName} (${tree.scientificName})'),
                        const SizedBox(height: 6),
                        TreeMeasurementCountdown(nextDueAt: tree.nextDueAt),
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
                Card(
                  color: Theme.of(
                    context,
                  ).colorScheme.primaryContainer.withValues(alpha: 0.35),
                  child: Padding(
                    padding: const EdgeInsets.all(16),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          'Carbon Stock (approved readings only)',
                          style: Theme.of(context).textTheme.titleMedium
                              ?.copyWith(
                                fontWeight: FontWeight.bold,
                                color: AppTheme.accentOf(context),
                              ),
                        ),
                        const SizedBox(height: 8),
                        Text(
                          'Total: ${AppFormatters.kg(tree.stockCo2eKg)} CO₂e '
                          '(${AppFormatters.tonnes(tree.stockCo2eTonnes)})',
                          style: const TextStyle(
                            fontWeight: FontWeight.bold,
                            fontSize: 16,
                          ),
                        ),
                        Text(
                          'Change since last reading: '
                          '${change >= 0 ? '+' : ''}${AppFormatters.kg(change)} CO₂e'
                          '${tree.changeSinceLastReadingPercent == null ? '' : ' '
                                    '(${tree.changeSinceLastReadingPercent! >= 0 ? '+' : ''}'
                                    '${tree.changeSinceLastReadingPercent!.toStringAsFixed(1)}%)'}',
                          style: TextStyle(
                            fontWeight: FontWeight.w600,
                            color: changeColor,
                          ),
                        ),
                        const SizedBox(height: 6),
                        Text(
                          'Annual capture: ${AppFormatters.kg(tree.annualCaptureKg)}/yr '
                          '(${tree.annualFlux.isModelled ? 'modelled fallback' : 'measured over ${tree.annualFlux.daysBetweenMeasurements} days'})',
                        ),
                        if (latest != null) ...[
                          const Divider(),
                          Text(
                            'Last approved reading: '
                            '${AppFormatters.date(latest.measuredAt)}',
                          ),
                          Text(
                            'DBH: ${AppFormatters.cm(latest.dbhCm)} • '
                            'Height: ${AppFormatters.metres(latest.heightM)}',
                          ),
                          Text(
                            'AGB: ${AppFormatters.kg(latest.agbKg)} • '
                            'Roots: ${AppFormatters.kg(latest.bgbKg)} • '
                            'Carbon: ${AppFormatters.kg(latest.carbonKg)}',
                          ),
                          Text(
                            'Formula: ${latest.formulaVersion}',
                            style: Theme.of(context).textTheme.bodySmall,
                          ),
                        ] else
                          const Padding(
                            padding: EdgeInsets.only(top: 8),
                            child: Text(
                              'No approved measurement yet. Totals are zero until an officer approves a reading.',
                            ),
                          ),
                        if (tree.pendingMeasurementsCount > 0)
                          Padding(
                            padding: const EdgeInsets.only(top: 8),
                            child: Chip(
                              avatar: const Icon(Icons.hourglass_top, size: 18),
                              label: Text(
                                '${tree.pendingMeasurementsCount} pending review',
                              ),
                            ),
                          ),
                        if (tree.hasValueDrop)
                          Padding(
                            padding: const EdgeInsets.only(top: 4),
                            child: Text(
                              'Latest approved reading is lower than the previous one — flagged for officer review.',
                              style: TextStyle(
                                color: Colors.red.shade700,
                                fontWeight: FontWeight.w600,
                              ),
                            ),
                          ),
                        if (canVerify && tree.creditableIncreaseKg > 0) ...[
                          const SizedBox(height: 10),
                          OutlinedButton.icon(
                            onPressed: () => _issueCredits(context, ref, tree),
                            icon: const Icon(Icons.workspace_premium_outlined),
                            label: Text(
                              'Issue ${AppFormatters.kg(tree.creditableIncreaseKg)} CO₂e '
                              'of new credits',
                            ),
                          ),
                        ],
                      ],
                    ),
                  ),
                ),
                if (approved.length >= 2) ...[
                  const SizedBox(height: 8),
                  Card(
                    child: Padding(
                      padding: const EdgeInsets.all(16),
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text(
                            'Approved CO₂e Stock Over Time (kg)',
                            style: Theme.of(context).textTheme.titleSmall
                                ?.copyWith(fontWeight: FontWeight.bold),
                          ),
                          const SizedBox(height: 16),
                          SizedBox(
                            height: 180,
                            child: _HistoryChart(points: approved),
                          ),
                        ],
                      ),
                    ),
                  ),
                ],
                if (canVerify && pending.isNotEmpty) ...[
                  const SizedBox(height: 12),
                  Text(
                    'Pending Approval (${pending.length})',
                    style: Theme.of(context).textTheme.titleMedium?.copyWith(
                      fontWeight: FontWeight.bold,
                    ),
                  ),
                  const SizedBox(height: 6),
                  ...pending.map(
                    (m) => Card(
                      color: AppTheme.softTint(context, Colors.amber.shade50),
                      child: Padding(
                        padding: const EdgeInsets.all(12),
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Text(
                              '${AppFormatters.date(m.measuredAt)} • '
                              '${AppFormatters.kg(m.co2eKg)} CO₂e',
                              style: const TextStyle(
                                fontWeight: FontWeight.w600,
                              ),
                            ),
                            Text(
                              'DBH ${m.dbhCm.toStringAsFixed(1)} cm • '
                              'H ${m.heightM.toStringAsFixed(1)} m • '
                              'Submitted by ${m.submittedBy ?? 'unknown'}',
                            ),
                            if (m.flagReason != null &&
                                m.flagReason!.isNotEmpty)
                              Padding(
                                padding: const EdgeInsets.only(top: 4),
                                child: Text(
                                  m.flagReason!,
                                  style: TextStyle(color: Colors.red.shade700),
                                ),
                              ),
                            const SizedBox(height: 8),
                            Wrap(
                              spacing: 8,
                              children: [
                                FilledButton.icon(
                                  onPressed: () => _reviewMeasurement(
                                    context,
                                    ref,
                                    m,
                                    MeasurementStatus.approved,
                                  ),
                                  icon: const Icon(Icons.check, size: 18),
                                  label: const Text('Approve'),
                                ),
                                OutlinedButton.icon(
                                  onPressed: () => _reviewMeasurement(
                                    context,
                                    ref,
                                    m,
                                    MeasurementStatus.rejected,
                                  ),
                                  icon: const Icon(Icons.close, size: 18),
                                  label: const Text('Reject'),
                                ),
                              ],
                            ),
                          ],
                        ),
                      ),
                    ),
                  ),
                ],
                const SizedBox(height: 12),
                Text(
                  'Measurement History (${tree.allMeasurements.length})',
                  style: Theme.of(context).textTheme.titleMedium?.copyWith(
                    fontWeight: FontWeight.bold,
                  ),
                ),
                const SizedBox(height: 6),
                if (tree.allMeasurements.isEmpty)
                  const Card(
                    child: Padding(
                      padding: EdgeInsets.all(16),
                      child: Text(
                        'No measurements recorded yet. Tap Add Measurement to record the first reading.',
                      ),
                    ),
                  )
                else
                  Card(
                    child: Column(
                      children: [
                        const _HistoryHeader(),
                        const Divider(height: 1),
                        ...tree.allMeasurements.map(
                          (m) => _HistoryRow(measurement: m),
                        ),
                      ],
                    ),
                  ),
                const SizedBox(height: 80),
              ],
            );
          },
          loading: () => const Center(child: CircularProgressIndicator()),
          error: (err, _) => Center(child: Text('Error: $err')),
        ),
      ),
    );
  }

  Future<void> _reviewMeasurement(
    BuildContext context,
    WidgetRef ref,
    MeasurementSummaryItem measurement,
    MeasurementStatus status,
  ) async {
    String? reason;
    if (status == MeasurementStatus.rejected) {
      reason = await _askReason(context);
      if (reason == null) return;
    }
    final actorId = ref.read(sessionProvider).value?.user?.id;
    if (actorId == null) return;
    try {
      await ref
          .read(repositoryProvider)
          .reviewMeasurement(
            measurementId: measurement.id,
            status: status,
            actorId: actorId,
            reason: reason,
          );
      final session = ref.read(sessionProvider).value;
      if (session?.society?.id != null) {
        await ref
            .read(syncServiceProvider)
            .syncAll(societyId: session!.society!.id);
      }
      ref.read(refreshCounterProvider.notifier).bump();
      if (context.mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(content: Text('Measurement ${status.label.toLowerCase()}.')),
        );
      }
    } catch (e) {
      if (context.mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(content: Text('Could not update measurement: $e')),
        );
      }
    }
  }

  Future<void> _issueCredits(
    BuildContext context,
    WidgetRef ref,
    TreeSummary tree,
  ) async {
    final actorId = ref.read(sessionProvider).value?.user?.id;
    if (actorId == null) return;
    final repo = ref.read(repositoryProvider);
    final sync = ref.read(syncServiceProvider);
    try {
      // Server-first so two devices can never credit the same growth twice.
      RemoteTreeCreditResult? remote;
      try {
        remote = await sync.issueTreeCreditsRemotely(
          treeId: tree.treeId,
          notes: 'Issued from tree detail',
        );
      } catch (e) {
        debugPrint('[tree] remote credit issuance failed: $e');
        remote = null;
      }

      var issued = false;
      var issuedKg = 0.0;

      if (remote != null) {
        await repo.discardUnsyncedTreeCredits(tree.treeId);
        final localHighest = await repo.getHighestCreditedCo2eKg(tree.treeId);
        if (remote.issuedCo2eKg > 0 && remote.ledgerId != null) {
          await repo.recordServerIssuedTreeCredit(
            id: remote.ledgerId,
            treeId: tree.treeId,
            societyId: tree.societyId,
            measurementId: remote.measurementId,
            creditedCo2eKg: remote.issuedCo2eKg,
            cumulativeCo2eKg: remote.cumulativeCo2eKg,
            issuedBy: actorId,
            notes: 'Issued from tree detail',
          );
        } else if (remote.cumulativeCo2eKg > localHighest) {
          // Another device already credited this growth; record the server's
          // high-water mark locally so the UI stops offering it again.
          await repo.recordServerIssuedTreeCredit(
            treeId: tree.treeId,
            societyId: tree.societyId,
            measurementId: remote.measurementId,
            creditedCo2eKg: 0,
            cumulativeCo2eKg: remote.cumulativeCo2eKg,
            issuedBy: actorId,
            notes: 'Server high-water sync',
          );
        }
        issued = remote.issuedCo2eKg > 0;
        issuedKg = remote.issuedCo2eKg;
      } else {
        final local = await repo.issueTreeCredits(
          treeId: tree.treeId,
          actorId: actorId,
          notes: 'Issued from tree detail',
        );
        issued = local.issued;
        issuedKg = local.issuedCo2eKg;
      }

      ref.read(refreshCounterProvider.notifier).bump();
      if (context.mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(
            content: Text(
              issued
                  ? 'Issued ${AppFormatters.kg(issuedKg)} CO₂e of new credits.'
                  : 'No new growth above the highest credited CO₂e.',
            ),
          ),
        );
      }
    } catch (e) {
      if (context.mounted) {
        ScaffoldMessenger.of(
          context,
        ).showSnackBar(SnackBar(content: Text('Could not issue credits: $e')));
      }
    }
  }

  Future<String?> _askReason(BuildContext context) async {
    final controller = TextEditingController();
    final result = await showDialog<String>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: const Text('Reject measurement'),
        content: TextField(
          controller: controller,
          maxLines: 3,
          decoration: const InputDecoration(
            labelText: 'Reason (required)',
            hintText: 'e.g. photo does not match the tree',
          ),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(ctx),
            child: const Text('Cancel'),
          ),
          FilledButton(
            onPressed: () {
              final text = controller.text.trim();
              Navigator.pop(ctx, text.isEmpty ? null : text);
            },
            child: const Text('Reject'),
          ),
        ],
      ),
    );
    controller.dispose();
    return result;
  }
}

class _HistoryHeader extends StatelessWidget {
  const _HistoryHeader();

  @override
  Widget build(BuildContext context) {
    const style = TextStyle(fontWeight: FontWeight.bold, fontSize: 12);
    return const Padding(
      padding: EdgeInsets.symmetric(horizontal: 12, vertical: 10),
      child: Row(
        children: [
          Expanded(flex: 3, child: Text('Date', style: style)),
          Expanded(flex: 2, child: Text('DBH cm', style: style)),
          Expanded(flex: 2, child: Text('Height m', style: style)),
          Expanded(flex: 3, child: Text('CO₂e kg', style: style)),
          Expanded(flex: 3, child: Text('Status', style: style)),
        ],
      ),
    );
  }
}

class _HistoryRow extends StatelessWidget {
  const _HistoryRow({required this.measurement});

  final MeasurementSummaryItem measurement;

  @override
  Widget build(BuildContext context) {
    final status = measurement.status;
    final color = switch (status) {
      MeasurementStatus.approved => Colors.green.shade700,
      MeasurementStatus.pending => Colors.amber.shade800,
      MeasurementStatus.rejected => Colors.red.shade700,
    };
    return Padding(
      padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 10),
      child: Row(
        children: [
          Expanded(
            flex: 3,
            child: Text(
              AppFormatters.date(measurement.measuredAt),
              style: const TextStyle(fontSize: 12),
            ),
          ),
          Expanded(
            flex: 2,
            child: Text(
              measurement.dbhCm.toStringAsFixed(1),
              style: const TextStyle(fontSize: 12),
            ),
          ),
          Expanded(
            flex: 2,
            child: Text(
              measurement.heightM.toStringAsFixed(1),
              style: const TextStyle(fontSize: 12),
            ),
          ),
          Expanded(
            flex: 3,
            child: Text(
              measurement.co2eKg.toStringAsFixed(1),
              style: const TextStyle(fontSize: 12),
            ),
          ),
          Expanded(
            flex: 3,
            child: Row(
              children: [
                Icon(
                  measurement.hasPhoto
                      ? Icons.photo_camera
                      : Icons.no_photography_outlined,
                  size: 14,
                  color: measurement.hasPhoto ? color : Colors.red,
                ),
                const SizedBox(width: 4),
                Flexible(
                  child: Text(
                    status == MeasurementStatus.approved
                        ? 'Approved'
                        : status == MeasurementStatus.pending
                        ? 'Pending'
                        : 'Rejected',
                    style: TextStyle(
                      fontSize: 11,
                      color: color,
                      fontWeight: FontWeight.w600,
                    ),
                  ),
                ),
              ],
            ),
          ),
        ],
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
