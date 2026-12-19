import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:image_picker/image_picker.dart';

import '../../core/localization/app_localizations.dart';
import '../../core/theme/app_theme.dart';
import '../../core/utils/formatters.dart';
import '../../data/repositories/carbon_repository_workflows.dart';
import '../../domain/models/carbon_calculation.dart';
import '../../domain/models/domain_enums.dart';
import '../../domain/models/tree_summary.dart';
import '../providers/app_providers.dart';
import '../widgets/carbon_cards.dart';
import '../widgets/tree_measurement_countdown.dart';

/// Home screen showing My Houses, Society Total card, and quick actions (Section 12).
class HomeScreen extends ConsumerWidget {
  const HomeScreen({super.key});

  Future<void> _showAddHouseDialog(BuildContext context, WidgetRef ref) async {
    final session = ref.read(sessionProvider).value;
    final user = session?.user;
    final society = session?.society;
    if (session == null || user == null || society == null) return;

    final houseNoCtrl = TextEditingController();
    final blockCtrl = TextEditingController();
    final streetCtrl = TextEditingController();
    final addressCtrl = TextEditingController();
    final ownerCtrl = TextEditingController(
      text: (session.role.isCommercial && user.organizationName.isNotEmpty)
          ? user.organizationName
          : user.name,
    );
    var ownership = PropertyOwnershipStatus.owner;
    var unitType = session.role.isCommercial ? UnitType.shop : UnitType.home;
    var skipCnicForTesting = true;
    final isResident = session.role.isResidentLike;
    final isCommercial = session.role.isCommercial;

    try {
      final created = await showDialog<bool>(
        context: context,
        builder: (ctx) => StatefulBuilder(
          builder: (ctx, setLocal) => AlertDialog(
            title: Text(
              isCommercial
                  ? 'Submit Commercial Unit Registration'
                  : isResident
                  ? 'Submit House Registration'
                  : 'Add Approved House',
            ),
            content: SingleChildScrollView(
              child: Column(
                mainAxisSize: MainAxisSize.min,
                children: [
                  TextField(
                    controller: houseNoCtrl,
                    decoration: InputDecoration(
                      labelText: isCommercial
                          ? 'Shop / Office Number *'
                          : 'House Number *',
                    ),
                  ),
                  const SizedBox(height: 8),
                  Row(
                    children: [
                      Expanded(
                        child: TextField(
                          controller: blockCtrl,
                          decoration: const InputDecoration(
                            labelText: 'Block / Sector',
                          ),
                        ),
                      ),
                      const SizedBox(width: 8),
                      Expanded(
                        child: TextField(
                          controller: streetCtrl,
                          decoration: const InputDecoration(
                            labelText: 'Street No',
                          ),
                        ),
                      ),
                    ],
                  ),
                  const SizedBox(height: 8),
                  TextField(
                    controller: addressCtrl,
                    decoration: const InputDecoration(
                      labelText: 'Property Address',
                    ),
                  ),
                  const SizedBox(height: 8),
                  TextField(
                    controller: ownerCtrl,
                    decoration: InputDecoration(
                      labelText: isCommercial
                          ? 'Owner / Business Name *'
                          : 'Owner Name *',
                    ),
                  ),
                  const SizedBox(height: 8),
                  DropdownButtonFormField<UnitType>(
                    initialValue: unitType,
                    decoration: const InputDecoration(labelText: 'Unit Type'),
                    items: UnitType.values
                        .map(
                          (t) =>
                              DropdownMenuItem(value: t, child: Text(t.label)),
                        )
                        .toList(),
                    onChanged: (v) => setLocal(() => unitType = v ?? unitType),
                  ),
                  const SizedBox(height: 8),
                  DropdownButtonFormField<PropertyOwnershipStatus>(
                    initialValue: ownership,
                    decoration: const InputDecoration(
                      labelText: 'Occupancy (Owner/Tenant)',
                    ),
                    items: PropertyOwnershipStatus.values
                        .map(
                          (o) =>
                              DropdownMenuItem(value: o, child: Text(o.label)),
                        )
                        .toList(),
                    onChanged: (v) =>
                        setLocal(() => ownership = v ?? ownership),
                  ),
                  if (isResident)
                    SwitchListTile(
                      contentPadding: EdgeInsets.zero,
                      title: const Text('Skip CNIC for Testing'),
                      subtitle: const Text('Testing / Identity Not Verified'),
                      value: skipCnicForTesting,
                      onChanged: (v) => setLocal(() => skipCnicForTesting = v),
                    ),
                ],
              ),
            ),
            actions: [
              TextButton(
                onPressed: () => Navigator.pop(ctx, false),
                child: const Text('Cancel'),
              ),
              ElevatedButton(
                onPressed: () async {
                  if (houseNoCtrl.text.trim().isEmpty ||
                      ownerCtrl.text.trim().isEmpty) {
                    return;
                  }
                  try {
                    // Server-first: the house and its membership are stored
                    // atomically before we claim success.
                    await ref
                        .read(syncServiceProvider)
                        .createHouseApplicationRemote(
                          societyId: society.id,
                          houseNo: houseNoCtrl.text,
                          block: blockCtrl.text,
                          streetNo: streetCtrl.text,
                          propertyAddress: addressCtrl.text,
                          ownerName: ownerCtrl.text,
                          type: unitType.dbValue,
                          ownershipStatus: ownership.dbValue,
                          testingIdentitySkipped:
                              isResident && skipCnicForTesting,
                        );
                    ref.read(refreshCounterProvider.notifier).bump();
                    if (ctx.mounted) Navigator.pop(ctx, true);
                    if (context.mounted) {
                      ScaffoldMessenger.of(context).showSnackBar(
                        SnackBar(
                          content: Text(
                            isResident
                                ? 'Unit saved to the server! Waiting for Group / Estate Admin approval before adding trees.'
                                : 'Unit saved and approved on the server.',
                          ),
                        ),
                      );
                    }
                  } catch (e) {
                    if (ctx.mounted) {
                      ScaffoldMessenger.of(ctx).showSnackBar(
                        SnackBar(
                          content: Text('Could not save: $e Please retry.'),
                        ),
                      );
                    }
                  }
                },
                child: Text(isResident ? 'Submit for Verification' : 'Save'),
              ),
            ],
          ),
        ),
      );

      if (created == true) {
        ref.read(refreshCounterProvider.notifier).bump();
      }
    } finally {
      houseNoCtrl.dispose();
      blockCtrl.dispose();
      streetCtrl.dispose();
      addressCtrl.dispose();
      ownerCtrl.dispose();
    }
  }

  Future<void> _resubmitHouseDialog(
    BuildContext context,
    WidgetRef ref,
    HouseSummary house,
  ) async {
    final user = ref.read(sessionProvider).value?.user;
    if (user == null) return;
    final houseNoCtrl = TextEditingController(text: house.houseNo);
    final blockCtrl = TextEditingController(text: house.block);
    final streetCtrl = TextEditingController(text: house.streetNo);
    final addrCtrl = TextEditingController(text: house.propertyAddress);
    final ownerCtrl = TextEditingController(text: house.ownerName);
    var unitType = house.type;
    var ownership = house.ownershipStatus;
    var skipCnic = house.testingIdentitySkipped;
    final newPhotos = <String>[];
    var saving = false;
    String? errorText;

    try {
      await showDialog<void>(
        context: context,
        builder: (ctx) => StatefulBuilder(
          builder: (ctx, setLocal) => AlertDialog(
            title: const Text('Edit & Resubmit Unit'),
            content: SingleChildScrollView(
              child: Column(
                mainAxisSize: MainAxisSize.min,
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  if (house.rejectionReason != null &&
                      house.rejectionReason!.isNotEmpty)
                    Padding(
                      padding: const EdgeInsets.only(bottom: 8),
                      child: Text(
                        'Admin Reason: ${house.rejectionReason}',
                        style: TextStyle(color: Colors.red.shade700),
                      ),
                    ),
                  TextField(
                    controller: ownerCtrl,
                    decoration: const InputDecoration(
                      labelText: 'Owner / Business Name *',
                    ),
                  ),
                  const SizedBox(height: 8),
                  DropdownButtonFormField<UnitType>(
                    initialValue: unitType,
                    decoration: const InputDecoration(labelText: 'Unit Type'),
                    items: UnitType.values
                        .map(
                          (t) =>
                              DropdownMenuItem(value: t, child: Text(t.label)),
                        )
                        .toList(),
                    onChanged: (v) => setLocal(() => unitType = v ?? unitType),
                  ),
                  const SizedBox(height: 8),
                  TextField(
                    controller: houseNoCtrl,
                    decoration: const InputDecoration(
                      labelText: 'House / Unit No *',
                    ),
                  ),
                  const SizedBox(height: 8),
                  TextField(
                    controller: blockCtrl,
                    decoration: const InputDecoration(
                      labelText: 'Block / Sector',
                    ),
                  ),
                  const SizedBox(height: 8),
                  TextField(
                    controller: streetCtrl,
                    decoration: const InputDecoration(labelText: 'Street No'),
                  ),
                  const SizedBox(height: 8),
                  TextField(
                    controller: addrCtrl,
                    decoration: const InputDecoration(
                      labelText: 'Property Address',
                    ),
                  ),
                  const SizedBox(height: 8),
                  DropdownButtonFormField<PropertyOwnershipStatus>(
                    initialValue: ownership,
                    decoration: const InputDecoration(labelText: 'Ownership'),
                    items: PropertyOwnershipStatus.values
                        .map(
                          (o) =>
                              DropdownMenuItem(value: o, child: Text(o.label)),
                        )
                        .toList(),
                    onChanged: (v) =>
                        setLocal(() => ownership = v ?? ownership),
                  ),
                  const SizedBox(height: 8),
                  OutlinedButton.icon(
                    onPressed: () async {
                      final picked = await ImagePicker().pickImage(
                        source: ImageSource.gallery,
                        imageQuality: 85,
                      );
                      if (picked != null) {
                        setLocal(() => newPhotos.add(picked.path));
                      }
                    },
                    icon: const Icon(Icons.photo_camera_outlined),
                    label: Text(
                      newPhotos.isEmpty
                          ? 'Add / Update Unit Photo'
                          : 'Added ${newPhotos.length} photo(s)',
                    ),
                  ),
                  SwitchListTile(
                    contentPadding: EdgeInsets.zero,
                    title: const Text('Skip CNIC for Testing'),
                    value: skipCnic,
                    onChanged: (v) => setLocal(() => skipCnic = v),
                  ),
                  if (errorText != null)
                    Text(
                      errorText!,
                      style: TextStyle(
                        color: Colors.red.shade700,
                        fontSize: 12,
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
                onPressed: saving
                    ? null
                    : () async {
                        if (houseNoCtrl.text.trim().isEmpty ||
                            ownerCtrl.text.trim().isEmpty) {
                          setLocal(
                            () => errorText =
                                'Unit number and owner name are required.',
                          );
                          return;
                        }
                        setLocal(() {
                          saving = true;
                          errorText = null;
                        });
                        try {
                          await ref
                              .read(repositoryProvider)
                              .resubmitHouseVerification(
                                houseId: house.houseId,
                                houseNo: houseNoCtrl.text,
                                block: blockCtrl.text,
                                streetNo: streetCtrl.text,
                                propertyAddress: addrCtrl.text,
                                ownerName: ownerCtrl.text,
                                unitType: unitType,
                                ownershipStatus: ownership,
                                testingIdentitySkipped: skipCnic,
                                photoUrls: newPhotos,
                                residentId: user.id,
                              );
                          final sync = ref.read(syncServiceProvider);
                          final report = await sync.syncAll(
                            societyId: house.societyId,
                          );
                          if (!report.isOnline) {
                            throw StateError(
                              'Could not reach the server. The resubmission is saved locally and will retry when online.',
                            );
                          }
                          await sync.requireHouseVerificationStatus(
                            houseId: house.houseId,
                            status: HouseVerificationStatus.pending.dbValue,
                          );
                          ref.read(refreshCounterProvider.notifier).bump();
                          if (ctx.mounted) Navigator.pop(ctx);
                        } catch (e) {
                          setLocal(() {
                            saving = false;
                            errorText = '$e';
                          });
                        }
                      },
                child: saving
                    ? const SizedBox(
                        width: 18,
                        height: 18,
                        child: CircularProgressIndicator(strokeWidth: 2),
                      )
                    : const Text('Edit & Resubmit'),
              ),
            ],
          ),
        ),
      );
    } finally {
      houseNoCtrl.dispose();
      blockCtrl.dispose();
      streetCtrl.dispose();
      addrCtrl.dispose();
      ownerCtrl.dispose();
    }
  }

  Future<void> _syncNow(BuildContext context, WidgetRef ref) async {
    final session = ref.read(sessionProvider).value;
    final report = await ref
        .read(syncServiceProvider)
        .syncAll(societyId: session?.society?.id);
    ref.read(refreshCounterProvider.notifier).bump();
    if (context.mounted) {
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text(report.message ?? 'Sync finished.'),
          backgroundColor: report.failedCount > 0 ? Colors.red.shade700 : null,
        ),
      );
    }
  }

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final l10n = AppLocalizations.of(context);
    final sessionAsync = ref.watch(sessionProvider);
    final housesAsync = ref.watch(myHousesProvider);
    final societyAsync = ref.watch(societySummaryProvider);
    final unsyncedAsync = ref.watch(unsyncedCountProvider);
    final showSocietyTotals = sessionAsync.value?.role.isSocietyStaff ?? false;

    return Scaffold(
      appBar: AppBar(
        title: Text(l10n.t('appTitle')),
        actions: [
          unsyncedAsync.when(
            data: (count) => TextButton.icon(
              onPressed: () => _syncNow(context, ref),
              icon: Icon(
                count > 0
                    ? Icons.cloud_upload_outlined
                    : Icons.cloud_done_outlined,
                color: Colors.white,
              ),
              label: Text(
                count > 0 ? 'Sync ($count)' : 'Synced',
                style: const TextStyle(color: Colors.white),
              ),
            ),
            loading: () => const SizedBox.shrink(),
            error: (_, _) => const SizedBox.shrink(),
          ),
        ],
      ),
      floatingActionButton: FloatingActionButton.extended(
        onPressed: () => _showAddHouseDialog(context, ref),
        icon: const Icon(Icons.add_home_outlined),
        label: Text(l10n.t('addHouse')),
      ),
      body: TreeMeasurementClockBuilder(
        builder: (context, _) => RefreshIndicator(
          onRefresh: () async {
            ref.read(refreshCounterProvider.notifier).bump();
          },
          child: ListView(
            padding: const EdgeInsets.all(16),
            children: [
              sessionAsync.when(
                data: (s) => s.society == null
                    ? const SizedBox.shrink()
                    : Padding(
                        padding: const EdgeInsets.only(bottom: 8),
                        child: Row(
                          children: [
                            Icon(
                              Icons.location_city,
                              size: 18,
                              color: AppTheme.accentOf(context),
                            ),
                            const SizedBox(width: 6),
                            Expanded(
                              child: Text(
                                '${s.society!.name} • ${s.society!.city} • Invite: ${s.society!.inviteCode}',
                                style: Theme.of(context).textTheme.bodySmall,
                              ),
                            ),
                          ],
                        ),
                      ),
                loading: () => const SizedBox.shrink(),
                error: (_, _) => const SizedBox.shrink(),
              ),
              if (showSocietyTotals)
                societyAsync.when(
                  data: (society) {
                    if (society == null) return const SizedBox.shrink();
                    return Column(
                      children: [
                        StockAndFluxSummaryCard(
                          title: '${l10n.t('societyTotal')}: ${society.name}',
                          subtitle: '${society.city}, ${society.country}',
                          stockTonnes: society.stockCo2eTonnes,
                          stockRange: society.stockRangeTonnes,
                          annualCaptureTonnes: society.annualCaptureTonnes,
                          hasModelledFlux: society.hasModelledFlux,
                          houseCount: society.houseCount,
                          treeCount: society.aliveTreeCount,
                        ),
                        EstimatedCreditCard(
                          creditEstimate: society.creditEstimate,
                        ),
                      ],
                    );
                  },
                  loading: () =>
                      const Center(child: CircularProgressIndicator()),
                  error: (err, _) => Text('Error loading society: $err'),
                )
              else
                housesAsync.when(
                  data: (houses) {
                    final totalStockKg = houses.fold<double>(
                      0,
                      (sum, h) => sum + h.stockCo2eKg,
                    );
                    final totalAnnualKg = houses.fold<double>(
                      0,
                      (sum, h) => sum + h.annualCaptureKg,
                    );
                    final totalTrees = houses.fold<int>(
                      0,
                      (sum, h) => sum + h.aliveTreeCount,
                    );
                    final minTonnes = houses.fold<double>(
                      0,
                      (sum, h) => sum + h.stockRangeTonnes.min,
                    );
                    final maxTonnes = houses.fold<double>(
                      0,
                      (sum, h) => sum + h.stockRangeTonnes.max,
                    );
                    return StockAndFluxSummaryCard(
                      title: 'My Carbon — all my units',
                      subtitle:
                          'Only your data • ${houses.length} unit${houses.length == 1 ? '' : 's'}',
                      stockTonnes: totalStockKg / 1000.0,
                      stockRange: CarbonEstimateRange(
                        value: totalStockKg / 1000.0,
                        min: minTonnes,
                        max: maxTonnes,
                        uncertaintyPercent: 20,
                      ),
                      annualCaptureTonnes: totalAnnualKg / 1000.0,
                      hasModelledFlux: houses.any((h) => h.hasModelledFlux),
                      houseCount: houses.length,
                      treeCount: totalTrees,
                    );
                  },
                  loading: () => const SizedBox.shrink(),
                  error: (_, _) => const SizedBox.shrink(),
                ),
              const SizedBox(height: 12),
              Row(
                mainAxisAlignment: MainAxisAlignment.spaceBetween,
                children: [
                  Text(
                    l10n.t('myHouses'),
                    style: Theme.of(context).textTheme.titleMedium?.copyWith(
                      fontWeight: FontWeight.bold,
                    ),
                  ),
                  TextButton.icon(
                    onPressed: () => _showAddHouseDialog(context, ref),
                    icon: const Icon(Icons.add),
                    label: Text(l10n.t('addHouse')),
                  ),
                ],
              ),
              housesAsync.when(
                data: (houses) {
                  if (houses.isEmpty) {
                    return Card(
                      child: Padding(
                        padding: const EdgeInsets.all(24),
                        child: Column(
                          children: [
                            const Icon(
                              Icons.home_work_outlined,
                              size: 40,
                              color: Colors.grey,
                            ),
                            const SizedBox(height: 8),
                            const Text(
                              'No houses yet. Add your house to start recording trees.',
                            ),
                            const SizedBox(height: 12),
                            ElevatedButton(
                              onPressed: () =>
                                  _showAddHouseDialog(context, ref),
                              child: Text(l10n.t('addHouse')),
                            ),
                          ],
                        ),
                      ),
                    );
                  }

                  final approvedUnits = houses
                      .where(
                        (h) =>
                            h.verificationStatus ==
                            HouseVerificationStatus.approved,
                      )
                      .toList();
                  final pendingApps = houses
                      .where(
                        (h) =>
                            h.verificationStatus !=
                            HouseVerificationStatus.approved,
                      )
                      .toList();

                  Widget buildUnitCard(
                    HouseSummary h, {
                    required bool isApproved,
                  }) {
                    return Card(
                      child: ListTile(
                        leading: CircleAvatar(
                          backgroundColor: isApproved
                              ? AppTheme.softTint(
                                  context,
                                  Colors.green.shade100,
                                )
                              : AppTheme.softTint(
                                  context,
                                  Colors.amber.shade100,
                                ),
                          child: Icon(
                            h.type == UnitType.factory
                                ? Icons.factory_outlined
                                : Icons.home,
                            color: isApproved
                                ? AppTheme.accentOf(context)
                                : AppTheme.warningAmber,
                          ),
                        ),
                        title: Text(
                          h.displayName,
                          style: const TextStyle(fontWeight: FontWeight.w600),
                        ),
                        subtitle: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            if (isApproved)
                              Text(
                                'Owner: ${h.ownerName} (${h.ownershipStatus.label}) • ${h.aliveTreeCount} alive trees\n'
                                'Stock: ${AppFormatters.kg(h.stockCo2eKg)} • Flux: ${AppFormatters.kg(h.annualCaptureKg)}/yr',
                              )
                            else
                              Text(
                                'Owner: ${h.ownerName} (${h.ownershipStatus.label})\n'
                                'Trees locked until Group / Estate Admin approves this unit',
                              ),
                            const SizedBox(height: 4),
                            Wrap(
                              spacing: 6,
                              runSpacing: 4,
                              children: [
                                Chip(
                                  visualDensity: VisualDensity.compact,
                                  label: Text(h.verificationStatus.label),
                                ),
                                if (h.testingIdentitySkipped)
                                  const Chip(
                                    visualDensity: VisualDensity.compact,
                                    label: Text(
                                      'Testing / Identity Not Verified',
                                    ),
                                  ),
                              ],
                            ),
                            if (h.createdBy == sessionAsync.value?.user?.id &&
                                h.rejectionReason != null &&
                                h.rejectionReason!.isNotEmpty)
                              Text(
                                'Reason: ${h.rejectionReason}',
                                style: TextStyle(color: Colors.red.shade700),
                              ),
                          ],
                        ),
                        isThreeLine: true,
                        trailing:
                            (h.createdBy == sessionAsync.value?.user?.id &&
                                (sessionAsync.value?.role.isResidentLike ??
                                    false) &&
                                (h.verificationStatus ==
                                        HouseVerificationStatus.rejected ||
                                    h.verificationStatus ==
                                        HouseVerificationStatus.needsInfo))
                            ? OutlinedButton(
                                onPressed: () =>
                                    _resubmitHouseDialog(context, ref, h),
                                child: const Text('Edit & Resubmit'),
                              )
                            : (isApproved
                                  ? const Icon(Icons.chevron_right)
                                  : const Icon(
                                      Icons.hourglass_top,
                                      color: AppTheme.warningAmber,
                                    )),
                        onTap: isApproved
                            ? () => context.push('/house/${h.houseId}')
                            : null,
                      ),
                    );
                  }

                  return Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      if (pendingApps.isNotEmpty) ...[
                        Text(
                          'Unit Applications (${pendingApps.length} awaiting approval)',
                          style: Theme.of(context).textTheme.titleSmall
                              ?.copyWith(
                                fontWeight: FontWeight.bold,
                                color: AppTheme.warningAmber,
                              ),
                        ),
                        const SizedBox(height: 6),
                        ...pendingApps.map(
                          (h) => buildUnitCard(h, isApproved: false),
                        ),
                        const SizedBox(height: 12),
                      ],
                      if (approvedUnits.isEmpty)
                        const Card(
                          child: Padding(
                            padding: EdgeInsets.all(16),
                            child: Text(
                              'No approved units yet. Approved units appear here once Group / Estate Admin approves your application.',
                            ),
                          ),
                        )
                      else
                        ...approvedUnits.map(
                          (h) => buildUnitCard(h, isApproved: true),
                        ),
                    ],
                  );
                },
                loading: () => const Center(child: CircularProgressIndicator()),
                error: (err, _) => Text('Error loading houses: $err'),
              ),
              const SizedBox(height: 80),
            ],
          ),
        ),
      ),
    );
  }
}
