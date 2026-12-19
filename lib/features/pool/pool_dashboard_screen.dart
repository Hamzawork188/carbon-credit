import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../../core/constants/app_constants.dart';
import '../../core/theme/app_theme.dart';
import '../../core/utils/formatters.dart';
import '../../domain/models/domain_enums.dart';
import '../../domain/models/tree_summary.dart';
import '../../domain/services/pool_location_filter.dart';
import '../providers/app_providers.dart';
import '../widgets/carbon_cards.dart';
import '../widgets/tree_measurement_countdown.dart';

/// Pool Overview screen (visible to Pool Admins and Super Admins):
/// Displays Pool totals, estimated credits with range, and a read-only list of
/// Groups / Estates with their stock, annual capture, and estimated credits.
class PoolDashboardScreen extends ConsumerWidget {
  const PoolDashboardScreen({super.key, this.poolId});

  final String? poolId;

  Future<void> _openAddGroupsByLocationDialog(
    BuildContext context,
    WidgetRef ref,
    PoolSummary pool,
    String actorId,
  ) async {
    final allSocieties = await ref.read(repositoryProvider).getAllSocieties();
    if (!context.mounted) return;

    final queryCtrl = TextEditingController(text: pool.region);
    final selectedIds = <String>{};
    final quickFilters = <String>{
      '',
      if (pool.region.trim().isNotEmpty) pool.region.trim(),
      'Lahore',
      'Punjab',
      'Islamabad',
      'Karachi',
      'Sindh',
    }.toList();

    try {
      await showDialog<void>(
        context: context,
        builder: (ctx) => StatefulBuilder(
          builder: (ctx, setLocal) {
            final filtered =
                allSocieties
                    .where(
                      (s) => PoolLocationFilter.matches(
                        name: s.name,
                        city: s.city,
                        country: s.country,
                        query: queryCtrl.text,
                      ),
                    )
                    .toList()
                  ..sort((a, b) => a.city.compareTo(b.city));

            final availableToSelect = filtered
                .where((s) => s.poolId != pool.poolId)
                .map((s) => s.id)
                .toList();

            return AlertDialog(
              title: Text('Add Groups to ${pool.name}'),
              content: SizedBox(
                width: 480,
                height: 440,
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    TextField(
                      controller: queryCtrl,
                      decoration: const InputDecoration(
                        labelText: 'Filter by City, Region, or Name',
                        hintText: 'e.g. Lahore, Punjab, Islamabad, Sindh',
                        prefixIcon: Icon(Icons.search),
                      ),
                      onChanged: (_) => setLocal(() {}),
                    ),
                    const SizedBox(height: 8),
                    Wrap(
                      spacing: 6,
                      runSpacing: 4,
                      children: quickFilters.map((f) {
                        final label = f.isEmpty ? 'All' : f;
                        final isSelected =
                            queryCtrl.text.trim().toLowerCase() ==
                            f.toLowerCase();
                        return ChoiceChip(
                          label: Text(label),
                          selected: isSelected,
                          onSelected: (_) => setLocal(() => queryCtrl.text = f),
                        );
                      }).toList(),
                    ),
                    const SizedBox(height: 8),
                    Row(
                      mainAxisAlignment: MainAxisAlignment.spaceBetween,
                      children: [
                        Text(
                          '${filtered.length} matching groups',
                          style: Theme.of(ctx).textTheme.bodySmall,
                        ),
                        if (availableToSelect.isNotEmpty)
                          TextButton(
                            onPressed: () => setLocal(() {
                              selectedIds.addAll(availableToSelect);
                            }),
                            child: const Text('Select All Visible'),
                          ),
                      ],
                    ),
                    const Divider(height: 8),
                    Expanded(
                      child: filtered.isEmpty
                          ? const Center(
                              child: Text(
                                'No groups / estates match this city or region.',
                              ),
                            )
                          : ListView.builder(
                              itemCount: filtered.length,
                              itemBuilder: (_, i) {
                                final s = filtered[i];
                                final alreadyInPool = s.poolId == pool.poolId;
                                final checked =
                                    alreadyInPool || selectedIds.contains(s.id);
                                return CheckboxListTile(
                                  value: checked,
                                  onChanged: alreadyInPool
                                      ? null
                                      : (val) => setLocal(() {
                                          if (val == true) {
                                            selectedIds.add(s.id);
                                          } else {
                                            selectedIds.remove(s.id);
                                          }
                                        }),
                                  title: Text(s.name),
                                  subtitle: Text(
                                    '${s.city}, ${s.country}'
                                    '${alreadyInPool ? ' • Already in this pool' : (s.poolId != null ? ' • Assigned to another pool' : '')}',
                                  ),
                                );
                              },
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
                  onPressed: selectedIds.isEmpty
                      ? null
                      : () async {
                          await ref
                              .read(repositoryProvider)
                              .assignSocietiesToPool(
                                societyIds: selectedIds.toList(),
                                poolId: pool.poolId,
                                actorId: actorId,
                              );
                          try {
                            await ref.read(syncServiceProvider).syncAll();
                          } catch (_) {}
                          ref.read(refreshCounterProvider.notifier).bump();
                          if (ctx.mounted) Navigator.pop(ctx);
                        },
                  child: Text('Add (${selectedIds.length}) to Pool'),
                ),
              ],
            );
          },
        ),
      );
    } finally {
      queryCtrl.dispose();
    }
  }

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final session = ref.watch(sessionProvider).value;
    final isSuperAdmin = session?.role == UserRole.superAdmin;
    final AsyncValue<PoolSummary?> poolAsync = poolId != null
        ? ref.watch(poolSummaryByIdProvider(poolId!))
        : ref.watch(poolSummaryProvider);

    return Scaffold(
      appBar: AppBar(
        title: const Text('Pool Overview'),
        actions: [
          if (isSuperAdmin)
            poolAsync.whenOrNull(
                  data: (pool) => pool == null
                      ? null
                      : IconButton(
                          tooltip: 'Add Groups by City / Region',
                          icon: const Icon(Icons.add_location_alt_outlined),
                          onPressed: () => _openAddGroupsByLocationDialog(
                            context,
                            ref,
                            pool,
                            session!.user!.id,
                          ),
                        ),
                ) ??
                const SizedBox.shrink(),
        ],
      ),
      floatingActionButton: isSuperAdmin
          ? poolAsync.whenOrNull(
              data: (pool) => pool == null
                  ? null
                  : FloatingActionButton.extended(
                      onPressed: () => _openAddGroupsByLocationDialog(
                        context,
                        ref,
                        pool,
                        session!.user!.id,
                      ),
                      icon: const Icon(Icons.add_location_alt_outlined),
                      label: const Text('Add Groups'),
                    ),
            )
          : null,
      body: TreeMeasurementClockBuilder(
        builder: (context, _) => poolAsync.when(
          data: (pool) {
            if (pool == null) {
              return const Center(
                child: Padding(
                  padding: EdgeInsets.all(24),
                  child: Text(
                    'No pool assigned to this account yet. Contact a Super Admin.',
                    textAlign: TextAlign.center,
                  ),
                ),
              );
            }

            return ListView(
              padding: const EdgeInsets.all(16),
              children: [
                StockAndFluxSummaryCard(
                  title: pool.name,
                  subtitle: pool.region.isEmpty
                      ? pool.country
                      : '${pool.region}, ${pool.country}',
                  stockTonnes: pool.stockCo2eTonnes,
                  stockRange: pool.stockRangeTonnes,
                  annualCaptureTonnes: pool.annualCaptureTonnes,
                  hasModelledFlux: pool.hasModelledFlux,
                  treeCount: pool.aliveTreeCount,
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
                          avatar: const Icon(
                            Icons.workspaces_outlined,
                            size: 18,
                          ),
                          label: Text('Groups / Estates: ${pool.groupCount}'),
                        ),
                        Chip(
                          avatar: const Icon(
                            Icons.home_work_outlined,
                            size: 18,
                          ),
                          label: Text('Units: ${pool.unitCount}'),
                        ),
                        Chip(
                          avatar: const Icon(Icons.park_outlined, size: 18),
                          label: Text('Alive Trees: ${pool.aliveTreeCount}'),
                        ),
                      ],
                    ),
                  ),
                ),
                const SizedBox(height: 8),
                EstimatedCreditCard(creditEstimate: pool.creditEstimate),
                const SizedBox(height: 12),
                Text(
                  'Groups / Estates (${pool.groups.length})',
                  style: Theme.of(context).textTheme.titleMedium?.copyWith(
                    fontWeight: FontWeight.bold,
                  ),
                ),
                const SizedBox(height: 8),
                if (pool.groups.isEmpty)
                  const Card(
                    child: Padding(
                      padding: EdgeInsets.all(20),
                      child: Text('No groups assigned to this pool yet.'),
                    ),
                  )
                else
                  ...pool.groups.map(
                    (group) => _PoolGroupCard(
                      group: group,
                      onTap: () => context.push('/group/${group.societyId}'),
                      onRemove: isSuperAdmin
                          ? () async {
                              await ref
                                  .read(repositoryProvider)
                                  .assignSocietyToPool(
                                    societyId: group.societyId,
                                    poolId: null,
                                    actorId: session!.user!.id,
                                  );
                              try {
                                await ref.read(syncServiceProvider).syncAll();
                              } catch (_) {}
                              ref.read(refreshCounterProvider.notifier).bump();
                            }
                          : null,
                    ),
                  ),
                const SizedBox(height: 24),
              ],
            );
          },
          loading: () => const Center(child: CircularProgressIndicator()),
          error: (err, _) => Center(child: Text('Error loading pool: $err')),
        ),
      ),
    );
  }
}

class _PoolGroupCard extends StatelessWidget {
  const _PoolGroupCard({
    required this.group,
    required this.onTap,
    this.onRemove,
  });

  final SocietySummary group;
  final VoidCallback onTap;
  final VoidCallback? onRemove;

  @override
  Widget build(BuildContext context) {
    final est = group.creditEstimate;
    return Card(
      child: InkWell(
        borderRadius: BorderRadius.circular(12),
        onTap: onTap,
        child: Padding(
          padding: const EdgeInsets.all(14),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Row(
                children: [
                  Icon(
                    Icons.location_city_outlined,
                    color: AppTheme.accentOf(context),
                  ),
                  const SizedBox(width: 8),
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          group.name,
                          style: Theme.of(context).textTheme.titleSmall
                              ?.copyWith(fontWeight: FontWeight.bold),
                        ),
                        Text(
                          '${group.city}, ${group.country} • '
                          '${group.houseCount} units • '
                          '${group.aliveTreeCount} alive trees',
                          style: Theme.of(context).textTheme.bodySmall,
                        ),
                      ],
                    ),
                  ),
                  if (onRemove != null)
                    IconButton(
                      tooltip: 'Remove from Pool',
                      icon: const Icon(Icons.link_off, size: 20),
                      onPressed: onRemove,
                    ),
                  const Icon(Icons.chevron_right),
                ],
              ),
              const Divider(height: 18),
              Row(
                children: [
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          'Stock',
                          style: Theme.of(context).textTheme.labelSmall,
                        ),
                        Text(
                          '${AppFormatters.tonnes(group.stockCo2eTonnes)} CO₂e',
                          style: const TextStyle(fontWeight: FontWeight.w600),
                        ),
                      ],
                    ),
                  ),
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          'Annual Capture',
                          style: Theme.of(context).textTheme.labelSmall,
                        ),
                        Text(
                          '${AppFormatters.tonnes(group.annualCaptureTonnes)}/yr',
                          style: const TextStyle(fontWeight: FontWeight.w600),
                        ),
                      ],
                    ),
                  ),
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          'Est. Credits',
                          style: Theme.of(context).textTheme.labelSmall,
                        ),
                        Text(
                          '${est.estimatedCredits.toStringAsFixed(3)}/yr',
                          style: const TextStyle(
                            fontWeight: FontWeight.bold,
                            color: AppTheme.warningAmber,
                          ),
                        ),
                      ],
                    ),
                  ),
                ],
              ),
              const SizedBox(height: 6),
              Text(
                '${AppConstants.estimatedCreditLabel} • '
                'Range: ${est.creditsRange.min.toStringAsFixed(3)} – '
                '${est.creditsRange.max.toStringAsFixed(3)} credits/yr',
                style: Theme.of(context).textTheme.bodySmall,
              ),
            ],
          ),
        ),
      ),
    );
  }
}
