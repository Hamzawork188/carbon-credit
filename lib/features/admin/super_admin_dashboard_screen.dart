import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../../core/utils/formatters.dart';
import '../../data/local/app_database.dart';
import '../../data/repositories/carbon_repository_workflows.dart';
import '../../domain/models/domain_enums.dart';
import '../auth/country_region_picker.dart';
import '../providers/app_providers.dart';
import '../widgets/password_field.dart';
import 'society_management_screen.dart';

class _PlatformOverviewData {
  const _PlatformOverviewData({
    required this.stats,
    required this.societies,
    required this.pools,
  });

  final PlatformOverviewStats stats;
  final List<Society> societies;
  final List<Pool> pools;
}

final _platformOverviewDataProvider = FutureProvider<_PlatformOverviewData>((
  ref,
) async {
  ref.watch(refreshCounterProvider);
  final repository = ref.watch(repositoryProvider);
  final results = await Future.wait<Object>([
    repository.getPlatformOverview(),
    repository.getAllSocieties(),
    repository.getAllPools(),
  ]);
  return _PlatformOverviewData(
    stats: results[0] as PlatformOverviewStats,
    societies: results[1] as List<Society>,
    pools: results[2] as List<Pool>,
  );
});

/// Platform-wide Super Admin Dashboard for society approval/suspension,
/// user activation/role governance, marketplace oversight, and audit logs.
class SuperAdminDashboardScreen extends ConsumerStatefulWidget {
  const SuperAdminDashboardScreen({super.key});

  @override
  ConsumerState<SuperAdminDashboardScreen> createState() =>
      _SuperAdminDashboardScreenState();
}

class _SuperAdminDashboardScreenState
    extends ConsumerState<SuperAdminDashboardScreen>
    with SingleTickerProviderStateMixin {
  late final TabController _tabController;

  @override
  void initState() {
    super.initState();
    _tabController = TabController(length: 4, vsync: this);
    // Login warm-up is fire-and-forget. If this console is the first screen
    // after login, run one foreground sync so the overview never renders an
    // empty cache while the background warm-up is still racing it.
    WidgetsBinding.instance.addPostFrameCallback((_) {
      _syncPlatformData();
    });
  }

  Future<void> _syncPlatformData() async {
    try {
      final session = await ref.read(sessionProvider.future);
      if (session.role != UserRole.superAdmin) return;
      await ref.read(syncServiceProvider).syncAll();
    } catch (e) {
      debugPrint('[super-admin] platform sync failed: $e');
    }
    if (!mounted) return;
    ref.read(refreshCounterProvider.notifier).bump();
  }

  @override
  void dispose() {
    _tabController.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final sessionAsync = ref.watch(sessionProvider);
    return sessionAsync.when(
      loading: () =>
          const Scaffold(body: Center(child: CircularProgressIndicator())),
      error: (e, _) => Scaffold(body: Center(child: Text('Error: $e'))),
      data: (session) {
        if (session.user == null || session.role != UserRole.superAdmin) {
          return const Scaffold(
            body: Center(
              child: Text('Super Admin privileges required for this console.'),
            ),
          );
        }

        return Scaffold(
          appBar: AppBar(
            title: const Text('Platform Super Admin Console'),
            bottom: TabBar(
              controller: _tabController,
              labelColor: Colors.white,
              unselectedLabelColor: Colors.white70,
              indicatorColor: Colors.white,
              tabs: const [
                Tab(icon: Icon(Icons.public), text: 'Overview'),
                Tab(icon: Icon(Icons.location_city), text: 'Societies'),
                Tab(icon: Icon(Icons.manage_accounts), text: 'Users & Roles'),
                Tab(icon: Icon(Icons.security), text: 'Audit & Security'),
              ],
            ),
          ),
          body: TabBarView(
            controller: _tabController,
            children: const [
              _PlatformOverviewTab(),
              SocietyManagementScreen(),
              _UsersGovernanceTab(),
              _AuditLogsTab(),
            ],
          ),
        );
      },
    );
  }
}

class _PlatformOverviewTab extends ConsumerWidget {
  const _PlatformOverviewTab();

  Future<void> _createSocietyDialog(
    BuildContext context,
    WidgetRef ref,
    String actorId,
  ) async {
    final nameCtrl = TextEditingController();
    final cityCtrl = TextEditingController();
    final countryCtrl = TextEditingController(text: 'Pakistan');
    final regionCtrl = TextEditingController();
    final districtCtrl = TextEditingController();
    try {
      await showDialog<void>(
        context: context,
        builder: (ctx) {
          var creating = false;
          String? error;
          return StatefulBuilder(
            builder: (ctx, setDialogState) => AlertDialog(
              title: const Text('Create Housing Society'),
              content: SizedBox(
                width: 480,
                height: 520,
                child: SingleChildScrollView(
                  child: Column(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      TextField(
                        controller: nameCtrl,
                        decoration: const InputDecoration(
                          labelText: 'Society Name *',
                          prefixIcon: Icon(Icons.apartment_outlined),
                        ),
                      ),
                      const SizedBox(height: 12),
                      CountryRegionPicker(
                        country: countryCtrl.text,
                        region: regionCtrl.text,
                        district: districtCtrl.text,
                        city: cityCtrl.text,
                        cityController: cityCtrl,
                        onCountryChanged: (value) => setDialogState(() {
                          countryCtrl.text = value;
                          regionCtrl.clear();
                          districtCtrl.clear();
                          cityCtrl.clear();
                        }),
                        onRegionChanged: (value) => setDialogState(() {
                          regionCtrl.text = value;
                          districtCtrl.clear();
                          cityCtrl.clear();
                        }),
                        onDistrictChanged: (value) => setDialogState(() {
                          districtCtrl.text = value;
                          cityCtrl.clear();
                        }),
                      ),
                      if (error != null) ...[
                        const SizedBox(height: 8),
                        Align(
                          alignment: Alignment.centerLeft,
                          child: Text(
                            error!,
                            style: TextStyle(
                              color: Theme.of(ctx).colorScheme.error,
                            ),
                          ),
                        ),
                      ],
                    ],
                  ),
                ),
              ),
              actions: [
                TextButton(
                  onPressed: creating ? null : () => Navigator.pop(ctx),
                  child: const Text('Cancel'),
                ),
                FilledButton(
                  onPressed: creating
                      ? null
                      : () async {
                          final valid =
                              nameCtrl.text.trim().isNotEmpty &&
                              countryCtrl.text.trim().isNotEmpty &&
                              regionCtrl.text.trim().isNotEmpty &&
                              cityCtrl.text.trim().isNotEmpty &&
                              (countryCtrl.text.trim() != 'Pakistan' ||
                                  districtCtrl.text.trim().isNotEmpty);
                          if (!valid) {
                            setDialogState(
                              () => error =
                                  'Enter the society name and complete location (country, region, district and city).',
                            );
                            return;
                          }
                          setDialogState(() {
                            creating = true;
                            error = null;
                          });
                          try {
                            await ref
                                .read(repositoryProvider)
                                .createSociety(
                                  name: nameCtrl.text,
                                  city: cityCtrl.text,
                                  region: regionCtrl.text,
                                  district: districtCtrl.text,
                                  country: countryCtrl.text,
                                  actorId: actorId,
                                );
                            try {
                              await ref.read(syncServiceProvider).syncAll();
                            } catch (_) {
                              // The local row remains queued for the next sync.
                            }
                            ref.read(refreshCounterProvider.notifier).bump();
                            if (ctx.mounted) Navigator.pop(ctx);
                          } catch (e) {
                            if (ctx.mounted) {
                              setDialogState(() {
                                creating = false;
                                error = 'Could not create society: $e';
                              });
                            }
                          }
                        },
                  child: creating
                      ? const SizedBox(
                          width: 18,
                          height: 18,
                          child: CircularProgressIndicator(strokeWidth: 2),
                        )
                      : const Text('Create'),
                ),
              ],
            ),
          );
        },
      );
    } finally {
      nameCtrl.dispose();
      cityCtrl.dispose();
      countryCtrl.dispose();
      regionCtrl.dispose();
      districtCtrl.dispose();
    }
  }

  Future<void> _createPoolDialog(
    BuildContext context,
    WidgetRef ref,
    String actorId,
  ) async {
    Pool? createdPool;
    String? syncWarning;
    await showDialog<void>(
      context: context,
      builder: (ctx) => _CreatePoolDialog(
        onCreate: (name, region, country) async {
          createdPool = await ref
              .read(repositoryProvider)
              .createPool(
                name: name,
                region: region,
                country: country,
                actorId: actorId,
              );
          try {
            final report = await ref.read(syncServiceProvider).syncAll();
            if (report.failedCount > 0) {
              syncWarning =
                  report.message ??
                  'Pool created locally. Cloud sync will retry.';
            }
          } catch (error) {
            syncWarning = 'Pool created locally. Cloud sync will retry: $error';
          }
          ref.read(refreshCounterProvider.notifier).bump();
        },
      ),
    );

    if (!context.mounted || createdPool == null) return;
    context.push('/pool/${createdPool!.id}');
    if (syncWarning != null) {
      ScaffoldMessenger.of(
        context,
      ).showSnackBar(SnackBar(content: Text(syncWarning!)));
    }
  }

  Future<void> _editPoolDialog(
    BuildContext context,
    WidgetRef ref,
    Pool pool,
  ) async {
    await showDialog<void>(
      context: context,
      builder: (dialogContext) => _EditPoolDialog(
        pool: pool,
        onSave: (name, region, country) async {
          await ref
              .read(syncServiceProvider)
              .updatePoolRemote(
                poolId: pool.id,
                name: name,
                region: region,
                country: country,
              );
          ref.read(refreshCounterProvider.notifier).bump();
        },
      ),
    );
  }

  Future<void> _assignPoolDialog(
    BuildContext context,
    WidgetRef ref,
    Society soc,
    List<Pool> pools,
    String actorId,
  ) async {
    var selectedPoolId = soc.poolId;
    await showDialog<void>(
      context: context,
      builder: (ctx) => StatefulBuilder(
        builder: (ctx, setLocal) => AlertDialog(
          title: Text('Assign Pool for ${soc.name}'),
          content: DropdownButtonFormField<String?>(
            initialValue: selectedPoolId,
            decoration: const InputDecoration(labelText: 'Pool'),
            items: [
              const DropdownMenuItem<String?>(
                value: null,
                child: Text('No Pool'),
              ),
              ...pools.map(
                (p) =>
                    DropdownMenuItem<String?>(value: p.id, child: Text(p.name)),
              ),
            ],
            onChanged: (v) => setLocal(() => selectedPoolId = v),
          ),
          actions: [
            TextButton(
              onPressed: () => Navigator.pop(ctx),
              child: const Text('Cancel'),
            ),
            FilledButton(
              onPressed: () async {
                await ref
                    .read(repositoryProvider)
                    .assignSocietyToPool(
                      societyId: soc.id,
                      poolId: selectedPoolId,
                      actorId: actorId,
                    );
                ref.read(refreshCounterProvider.notifier).bump();
                if (ctx.mounted) Navigator.pop(ctx);
              },
              child: const Text('Save'),
            ),
          ],
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final overviewAsync = ref.watch(_platformOverviewDataProvider);
    final session = ref.watch(sessionProvider).value;
    final actorId = session?.user?.id ?? 'super_admin';

    return overviewAsync.when(
      skipLoadingOnReload: true,
      skipLoadingOnRefresh: true,
      loading: () => const Align(
        alignment: Alignment.topCenter,
        child: Padding(
          padding: EdgeInsets.only(top: 20),
          child: CircularProgressIndicator(),
        ),
      ),
      error: (error, _) => Center(child: Text('Error: $error')),
      data: (overview) => _buildOverview(context, ref, actorId, overview),
    );
  }

  Widget _buildOverview(
    BuildContext context,
    WidgetRef ref,
    String actorId,
    _PlatformOverviewData overview,
  ) {
    return ListView(
      padding: const EdgeInsets.all(16),
      children: [
        GridView.count(
          crossAxisCount: MediaQuery.of(context).size.width > 800 ? 4 : 2,
          shrinkWrap: true,
          physics: const NeverScrollableScrollPhysics(),
          childAspectRatio: 1.7,
          crossAxisSpacing: 8,
          mainAxisSpacing: 8,
          children: [
            _StatCard(
              label: 'Societies (Approved)',
              value:
                  '${overview.stats.totalSocieties} (${overview.stats.approvedSocieties})',
              icon: Icons.apartment,
            ),
            _StatCard(
              label: 'Platform Users',
              value: '${overview.stats.totalUsers}',
              icon: Icons.people,
            ),
            _StatCard(
              label: 'Verified / Total Trees',
              value: '${overview.stats.totalTrees}',
              icon: Icons.park,
            ),
            _StatCard(
              label: 'Marketplace Revenue',
              value: '\$${overview.stats.totalRevenueUsd.toStringAsFixed(0)}',
              icon: Icons.payments,
            ),
          ],
        ),
        const SizedBox(height: 16),
        Consumer(
          builder: (context, ref, _) {
            final maint = ref.watch(maintenanceModeProvider).value;
            final enabled = maint?.enabled ?? false;
            return Card(
              color: enabled ? Colors.orange.withValues(alpha: 0.12) : null,
              child: SwitchListTile(
                secondary: Icon(
                  Icons.construction,
                  color: enabled ? Colors.orange : null,
                ),
                title: const Text('Platform Maintenance Mode'),
                subtitle: Text(
                  enabled
                      ? (maint?.message.isNotEmpty == true
                            ? maint!.message
                            : 'Active: non-superadmin users are locked out')
                      : 'Off: all active users can access the app',
                ),
                value: enabled,
                onChanged: (next) async {
                  await ref
                      .read(repositoryProvider)
                      .setMaintenanceMode(
                        enabled: next,
                        message: next
                            ? 'Platform is under scheduled maintenance. Please try again later.'
                            : '',
                        actorId: actorId,
                        syncService: ref.read(syncServiceProvider),
                      );
                  ref.read(refreshCounterProvider.notifier).bump();
                },
              ),
            );
          },
        ),
        const SizedBox(height: 16),
        Row(
          children: [
            Expanded(
              child: Text(
                'Carbon Pools',
                style: Theme.of(
                  context,
                ).textTheme.titleMedium?.copyWith(fontWeight: FontWeight.bold),
              ),
            ),
            FilledButton.icon(
              onPressed: () => _createPoolDialog(context, ref, actorId),
              icon: const Icon(Icons.add),
              label: const Text('New Pool'),
            ),
          ],
        ),
        const SizedBox(height: 8),
        if (overview.pools.isEmpty)
          const Card(
            child: Padding(
              padding: EdgeInsets.all(16),
              child: Text('No pools created yet.'),
            ),
          )
        else
          Column(
            children: overview.pools
                .map(
                  (pool) => Card(
                    child: ListTile(
                      leading: const Icon(Icons.workspaces_outlined),
                      title: Text(pool.name),
                      subtitle: Text(
                        pool.region.isEmpty
                            ? pool.country
                            : '${pool.region}, ${pool.country}',
                      ),
                      trailing: Wrap(
                        spacing: 4,
                        children: [
                          IconButton(
                            tooltip: 'Edit pool information',
                            icon: const Icon(Icons.edit_outlined),
                            onPressed: () =>
                                _editPoolDialog(context, ref, pool),
                          ),
                          IconButton(
                            tooltip: 'Delete pool (archive)',
                            icon: const Icon(Icons.archive_outlined),
                            onPressed: () async {
                              final confirmed = await showDialog<bool>(
                                context: context,
                                builder: (dialogContext) => AlertDialog(
                                  title: const Text('Delete pool?'),
                                  content: Text(
                                    'Remove ${pool.name} from active pools? Its records and credit history will be preserved.',
                                  ),
                                  actions: [
                                    TextButton(
                                      onPressed: () =>
                                          Navigator.pop(dialogContext, false),
                                      child: const Text('Cancel'),
                                    ),
                                    FilledButton(
                                      onPressed: () =>
                                          Navigator.pop(dialogContext, true),
                                      child: const Text('Delete'),
                                    ),
                                  ],
                                ),
                              );
                              if (confirmed != true) return;
                              try {
                                await ref
                                    .read(syncServiceProvider)
                                    .archivePoolRemote(pool.id);
                                ref
                                    .read(refreshCounterProvider.notifier)
                                    .bump();
                                if (context.mounted) {
                                  ScaffoldMessenger.of(context).showSnackBar(
                                    const SnackBar(
                                      content: Text(
                                        'Pool archived; its history is preserved.',
                                      ),
                                    ),
                                  );
                                }
                              } catch (e) {
                                if (context.mounted) {
                                  ScaffoldMessenger.of(context).showSnackBar(
                                    SnackBar(
                                      content: Text(
                                        'Could not archive pool: $e',
                                      ),
                                    ),
                                  );
                                }
                              }
                            },
                          ),
                        ],
                      ),
                      onTap: () => context.push('/pool/${pool.id}'),
                    ),
                  ),
                )
                .toList(),
          ),
        const SizedBox(height: 16),
        Row(
          children: [
            Expanded(
              child: Text(
                'Registered Groups / Estates',
                style: Theme.of(
                  context,
                ).textTheme.titleMedium?.copyWith(fontWeight: FontWeight.bold),
              ),
            ),
            FilledButton.icon(
              onPressed: () => _createSocietyDialog(context, ref, actorId),
              icon: const Icon(Icons.add),
              label: const Text('New Society'),
            ),
          ],
        ),
        const SizedBox(height: 8),
        if (overview.societies.isEmpty)
          const Card(
            child: Padding(
              padding: EdgeInsets.all(16),
              child: Text('No societies registered yet.'),
            ),
          )
        else
          Column(
            children: overview.societies.map((soc) {
              final st = SocietyStatus.fromDb(soc.status);
              return Card(
                child: ListTile(
                  leading: Icon(
                    Icons.location_city,
                    color: st == SocietyStatus.approved
                        ? Colors.green
                        : (st == SocietyStatus.suspended
                              ? Colors.red
                              : Colors.orange),
                  ),
                  title: Text('${soc.name} (${soc.city})'),
                  subtitle: Text(
                    'Invite Code: ${soc.inviteCode} • Status: ${st.label}',
                  ),
                  trailing: Row(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      IconButton(
                        tooltip: 'Assign Pool',
                        icon: const Icon(Icons.workspaces_outlined),
                        onPressed: () => _assignPoolDialog(
                          context,
                          ref,
                          soc,
                          overview.pools,
                          actorId,
                        ),
                      ),
                      PopupMenuButton<SocietyStatus>(
                        onSelected: (next) async {
                          await ref
                              .read(repositoryProvider)
                              .updateSocietyStatus(
                                societyId: soc.id,
                                status: next,
                                actorId: actorId,
                              );
                          ref.read(refreshCounterProvider.notifier).bump();
                        },
                        itemBuilder: (_) => SocietyStatus.values
                            .map(
                              (v) => PopupMenuItem(
                                value: v,
                                child: Text(
                                  v == SocietyStatus.suspended
                                      ? 'Block / Suspend Society'
                                      : (v == SocietyStatus.approved &&
                                                st == SocietyStatus.suspended
                                            ? 'Unblock / Approve Society'
                                            : 'Set ${v.label}'),
                                ),
                              ),
                            )
                            .toList(),
                      ),
                    ],
                  ),
                ),
              );
            }).toList(),
          ),
      ],
    );
  }
}

class _StatCard extends StatelessWidget {
  const _StatCard({
    required this.label,
    required this.value,
    required this.icon,
  });

  final String label;
  final String value;
  final IconData icon;

  @override
  Widget build(BuildContext context) {
    return Card(
      child: Padding(
        padding: const EdgeInsets.all(12),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          mainAxisAlignment: MainAxisAlignment.center,
          children: [
            Icon(icon, color: Theme.of(context).colorScheme.primary, size: 22),
            const SizedBox(height: 6),
            Text(
              value,
              style: Theme.of(
                context,
              ).textTheme.titleLarge?.copyWith(fontWeight: FontWeight.bold),
            ),
            Text(label, style: Theme.of(context).textTheme.bodySmall),
          ],
        ),
      ),
    );
  }
}

class _UsersGovernanceTab extends ConsumerStatefulWidget {
  const _UsersGovernanceTab();

  @override
  ConsumerState<_UsersGovernanceTab> createState() =>
      _UsersGovernanceTabState();
}

class _UsersGovernanceTabState extends ConsumerState<_UsersGovernanceTab> {
  String? _societyFilter;

  Future<bool?> _showDeleteConfirm(
    BuildContext context,
    String userName,
  ) async {
    return showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: const Text('Delete Account?'),
        content: Text(
          'Are you sure you want to permanently delete $userName and all their associated data? This cannot be undone.',
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(ctx, false),
            child: const Text('Cancel'),
          ),
          FilledButton(
            style: FilledButton.styleFrom(backgroundColor: Colors.red),
            onPressed: () => Navigator.pop(ctx, true),
            child: const Text('Delete Permanently'),
          ),
        ],
      ),
    );
  }

  Future<void> _createStaffDialog(BuildContext context, WidgetRef ref) async {
    final societiesAsync = ref.read(allSocietiesProvider);
    final all = societiesAsync.value ?? [];
    // Offline demo seeds and pulled cloud rows can share a name. When a cloud
    // session is active, offer only real UUID societies so the RPC gets a
    // valid `uuid` parameter.
    final cloudOnly = all.where((s) => isUuidValue(s.id)).toList();
    final societies =
        ref.read(syncServiceProvider).hasCloudSession && cloudOnly.isNotEmpty
        ? cloudOnly
        : all;
    if (!context.mounted) return;
    if (societies.isEmpty) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text('Create a Housing Society first.')),
      );
      return;
    }

    await showDialog<void>(
      context: context,
      barrierDismissible: false,
      builder: (_) => _StaffProvisionDialog(societies: societies),
    );
  }

  @override
  Widget build(BuildContext context) {
    final usersAsync = ref.watch(allUsersProvider);
    final societiesAsync = ref.watch(allSocietiesProvider);
    final session = ref.watch(sessionProvider).value;
    final actorId = session?.user?.id ?? 'super_admin';
    final societies = societiesAsync.value ?? const <Society>[];
    final societyNames = <String, String>{
      for (final s in societies) s.id: s.name,
    };

    return Column(
      children: [
        Padding(
          padding: const EdgeInsets.all(16),
          child: Row(
            children: [
              const Expanded(
                child: Text('Platform Governance: Users & Staff per Society'),
              ),
              FilledButton.icon(
                onPressed: () => _createStaffDialog(context, ref),
                icon: const Icon(Icons.person_add),
                label: const Text('Add Staff'),
              ),
            ],
          ),
        ),
        Padding(
          padding: const EdgeInsets.symmetric(horizontal: 16),
          child: DropdownButtonFormField<String?>(
            initialValue: _societyFilter,
            decoration: const InputDecoration(
              labelText: 'Filter by Society',
              prefixIcon: Icon(Icons.filter_list),
              isDense: true,
            ),
            items: [
              const DropdownMenuItem<String?>(
                value: null,
                child: Text('All Societies & Platform-wide'),
              ),
              const DropdownMenuItem<String?>(
                value: 'platform',
                child: Text('Platform-wide / No Society'),
              ),
              ...societies.map(
                (s) =>
                    DropdownMenuItem<String?>(value: s.id, child: Text(s.name)),
              ),
            ],
            onChanged: (v) => setState(() => _societyFilter = v),
          ),
        ),
        const SizedBox(height: 8),
        Expanded(
          child: usersAsync.when(
            loading: () => const Center(child: CircularProgressIndicator()),
            error: (e, _) => Center(child: Text('Error: $e')),
            data: (allUsers) {
              final users = _societyFilter == null
                  ? allUsers
                  : _societyFilter == 'platform'
                  ? allUsers.where((u) => u.societyId == null).toList()
                  : allUsers
                        .where((u) => u.societyId == _societyFilter)
                        .toList();
              if (users.isEmpty) {
                return const Center(child: Text('No users found.'));
              }
              return ListView.builder(
                padding: const EdgeInsets.symmetric(horizontal: 16),
                itemCount: users.length,
                itemBuilder: (context, index) {
                  final u = users[index];
                  final role = UserRole.fromDb(u.role);
                  final societyName = u.societyId == null
                      ? null
                      : societyNames[u.societyId!];
                  final status = UserAccountStatus.fromDb(u.status);
                  final statusColor = status == UserAccountStatus.suspended
                      ? Colors.red
                      : Colors.green;
                  return Card(
                    child: ListTile(
                      title: Text('${u.name} (${role.label})'),
                      subtitle: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text(u.emailOrPhone),
                          const SizedBox(height: 2),
                          Text(
                            societyName != null
                                ? 'Society: $societyName'
                                : role.requiresSociety
                                ? 'Society: Not joined yet'
                                : 'Society: Platform-wide',
                            style: TextStyle(
                              fontSize: 12,
                              color: societyName == null
                                  ? Colors.orange.shade800
                                  : null,
                            ),
                          ),
                          if (u.organizationName.isNotEmpty)
                            Text(
                              'Business: ${u.organizationName}',
                              style: const TextStyle(fontSize: 12),
                            ),
                          Text(
                            'Status: ${status.label}',
                            style: TextStyle(fontSize: 12, color: statusColor),
                          ),
                        ],
                      ),
                      trailing: PopupMenuButton<String>(
                        onSelected: (action) async {
                          final repo = ref.read(repositoryProvider);
                          final sync = ref.read(syncServiceProvider);
                          try {
                            switch (action) {
                              case 'delete':
                                final ok = await _showDeleteConfirm(
                                  context,
                                  u.name,
                                );
                                if (ok != true) return;
                                await repo.deleteUserAccountByAdmin(
                                  targetUserId: u.id,
                                  actorId: actorId,
                                  syncService: sync,
                                );
                              case 'block':
                                await repo.updateUserStatusAndRole(
                                  userId: u.id,
                                  status: UserAccountStatus.suspended,
                                  actorId: actorId,
                                  syncService: sync,
                                );
                              case 'activate':
                                await repo.updateUserStatusAndRole(
                                  userId: u.id,
                                  status: UserAccountStatus.active,
                                  actorId: actorId,
                                  syncService: sync,
                                );
                              case 'verify_buyer':
                                await repo.updateUserStatusAndRole(
                                  userId: u.id,
                                  buyerVerified: true,
                                  actorId: actorId,
                                  syncService: sync,
                                );
                              case 'unverify_buyer':
                                await repo.updateUserStatusAndRole(
                                  userId: u.id,
                                  buyerVerified: false,
                                  actorId: actorId,
                                  syncService: sync,
                                );
                              case 'reset_password':
                                await repo.sendPasswordReset(
                                  targetUserId: u.id,
                                  email: u.emailOrPhone,
                                  actorId: actorId,
                                  syncService: sync,
                                );
                                if (context.mounted) {
                                  ScaffoldMessenger.of(context).showSnackBar(
                                    SnackBar(
                                      content: Text(
                                        'Password reset email sent to ${u.emailOrPhone}',
                                      ),
                                    ),
                                  );
                                }
                              default:
                                await repo.updateUserStatusAndRole(
                                  userId: u.id,
                                  role: UserRole.fromDb(action),
                                  actorId: actorId,
                                  syncService: sync,
                                );
                            }
                            ref.read(refreshCounterProvider.notifier).bump();
                          } catch (e) {
                            if (context.mounted) {
                              ScaffoldMessenger.of(
                                context,
                              ).showSnackBar(SnackBar(content: Text('$e')));
                            }
                          }
                        },
                        itemBuilder: (_) => u.id == actorId
                            ? const [
                                PopupMenuItem(
                                  enabled: false,
                                  child: Text('This is your account'),
                                ),
                              ]
                            : [
                                ...UserRole.values.map(
                                  (r) => PopupMenuItem(
                                    value: r.dbValue,
                                    child: Text('Set ${r.label}'),
                                  ),
                                ),
                                const PopupMenuDivider(),
                                if (role == UserRole.carbonCreditBuyer)
                                  PopupMenuItem(
                                    value: u.buyerVerified
                                        ? 'unverify_buyer'
                                        : 'verify_buyer',
                                    child: Text(
                                      u.buyerVerified
                                          ? 'Remove Buyer Verification'
                                          : 'Verify Buyer',
                                    ),
                                  ),
                                PopupMenuItem(
                                  value: status == UserAccountStatus.suspended
                                      ? 'activate'
                                      : 'block',
                                  child: Text(
                                    status == UserAccountStatus.suspended
                                        ? 'Activate Account'
                                        : 'Block Account',
                                  ),
                                ),
                                if (u.emailOrPhone.contains('@'))
                                  const PopupMenuItem(
                                    value: 'reset_password',
                                    child: Text('Send Password Reset'),
                                  ),
                                const PopupMenuItem(
                                  value: 'delete',
                                  child: Text(
                                    'Delete Account',
                                    style: TextStyle(color: Colors.red),
                                  ),
                                ),
                              ],
                      ),
                    ),
                  );
                },
              );
            },
          ),
        ),
      ],
    );
  }
}

/// Owns the staff-provisioning form state so its controllers are disposed only
/// when the dialog route is actually removed (not while it animates closed).
class _StaffProvisionDialog extends ConsumerStatefulWidget {
  const _StaffProvisionDialog({required this.societies});

  final List<Society> societies;

  @override
  ConsumerState<_StaffProvisionDialog> createState() =>
      _StaffProvisionDialogState();
}

class _StaffProvisionDialogState extends ConsumerState<_StaffProvisionDialog> {
  final _nameCtrl = TextEditingController();
  final _emailCtrl = TextEditingController();
  final _usernameCtrl = TextEditingController();
  final _passwordCtrl = TextEditingController();
  final _confirmCtrl = TextEditingController();
  final _phoneCtrl = TextEditingController();

  late UserRole _role;
  late String _societyId;
  bool _saving = false;
  String? _errorText;

  @override
  void initState() {
    super.initState();
    _role = UserRole.environmentalOfficer;
    _societyId = widget.societies.first.id;
  }

  @override
  void dispose() {
    _nameCtrl.dispose();
    _emailCtrl.dispose();
    _usernameCtrl.dispose();
    _passwordCtrl.dispose();
    _confirmCtrl.dispose();
    _phoneCtrl.dispose();
    super.dispose();
  }

  Future<void> _submit() async {
    final name = _nameCtrl.text.trim();
    final email = _emailCtrl.text.trim().toLowerCase();
    final username = _usernameCtrl.text.trim().toLowerCase();
    final password = _passwordCtrl.text;
    if (name.isEmpty || email.isEmpty || username.isEmpty || password.isEmpty) {
      setState(
        () => _errorText = 'Name, username, email and password are required.',
      );
      return;
    }
    if (!email.contains('@')) {
      setState(() => _errorText = 'Enter a valid email address.');
      return;
    }
    if (password.length < 8) {
      setState(() => _errorText = 'Password must be at least 8 characters.');
      return;
    }
    if (password != _confirmCtrl.text) {
      setState(() => _errorText = 'Passwords do not match.');
      return;
    }

    setState(() {
      _saving = true;
      _errorText = null;
    });
    try {
      await ref
          .read(sessionProvider.notifier)
          .createStaffAccount(
            name: name,
            email: email,
            username: username,
            initialPassword: password,
            phone: _phoneCtrl.text.trim(),
            role: _role,
            societyId: _societyId,
          );
      ref.read(refreshCounterProvider.notifier).bump();
      if (!mounted) return;
      final messenger = ScaffoldMessenger.of(context);
      Navigator.pop(context);
      messenger.showSnackBar(
        SnackBar(content: Text('$name can now sign in with $email.')),
      );
    } catch (e) {
      if (!mounted) return;
      setState(() {
        _saving = false;
        _errorText = e is StateError
            ? e.message
            : 'Could not create staff account: $e';
      });
    }
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return AlertDialog(
      title: const Text('Provision Society Staff Account'),
      content: SingleChildScrollView(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            TextField(
              controller: _nameCtrl,
              textInputAction: TextInputAction.next,
              decoration: const InputDecoration(
                labelText: 'Full Name *',
                prefixIcon: Icon(Icons.person),
              ),
            ),
            const SizedBox(height: 8),
            TextField(
              controller: _usernameCtrl,
              textInputAction: TextInputAction.next,
              decoration: const InputDecoration(
                labelText: 'Username *',
                prefixIcon: Icon(Icons.alternate_email),
              ),
            ),
            const SizedBox(height: 8),
            TextField(
              controller: _emailCtrl,
              keyboardType: TextInputType.emailAddress,
              textInputAction: TextInputAction.next,
              decoration: const InputDecoration(
                labelText: 'Email Address *',
                prefixIcon: Icon(Icons.email_outlined),
              ),
            ),
            const SizedBox(height: 8),
            PasswordField(
              controller: _passwordCtrl,
              labelText: 'Initial Password *',
              textInputAction: TextInputAction.next,
            ),
            const SizedBox(height: 8),
            PasswordField(
              controller: _confirmCtrl,
              labelText: 'Confirm Password *',
              prefixIcon: const Icon(Icons.lock_reset),
              textInputAction: TextInputAction.done,
              onFieldSubmitted: (_) {
                if (!_saving) _submit();
              },
            ),
            const SizedBox(height: 8),
            TextField(
              controller: _phoneCtrl,
              keyboardType: TextInputType.phone,
              decoration: const InputDecoration(
                labelText: 'Phone (optional)',
                prefixIcon: Icon(Icons.phone),
              ),
            ),
            const SizedBox(height: 12),
            DropdownButtonFormField<UserRole>(
              initialValue: _role,
              decoration: const InputDecoration(labelText: 'Staff Role'),
              items: const [
                DropdownMenuItem(
                  value: UserRole.societyAdmin,
                  child: Text('Society Admin'),
                ),
                DropdownMenuItem(
                  value: UserRole.environmentalOfficer,
                  child: Text('Environmental Officer'),
                ),
              ],
              onChanged: _saving
                  ? null
                  : (v) => setState(() => _role = v ?? _role),
            ),
            const SizedBox(height: 8),
            DropdownButtonFormField<String>(
              initialValue: _societyId,
              decoration: const InputDecoration(labelText: 'Assigned Society'),
              items: widget.societies
                  .map(
                    (s) => DropdownMenuItem(
                      value: s.id,
                      child: Text('${s.name} (${s.city})'),
                    ),
                  )
                  .toList(),
              onChanged: _saving
                  ? null
                  : (v) => setState(() => _societyId = v ?? _societyId),
            ),
            if (_errorText != null) ...[
              const SizedBox(height: 12),
              Text(
                _errorText!,
                style: TextStyle(color: theme.colorScheme.error),
              ),
            ],
          ],
        ),
      ),
      actions: [
        TextButton(
          onPressed: _saving ? null : () => Navigator.pop(context),
          child: const Text('Cancel'),
        ),
        FilledButton(
          onPressed: _saving ? null : _submit,
          child: _saving
              ? const SizedBox(
                  height: 18,
                  width: 18,
                  child: CircularProgressIndicator(strokeWidth: 2),
                )
              : const Text('Create Staff'),
        ),
      ],
    );
  }
}

class _AuditLogsTab extends ConsumerWidget {
  const _AuditLogsTab();

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    return FutureBuilder<List<AuditLog>>(
      future: ref.read(repositoryProvider).getRecentAuditLogs(limit: 100),
      builder: (context, snapshot) {
        if (!snapshot.hasData) {
          return const Center(child: CircularProgressIndicator());
        }
        final logs = snapshot.data!;
        if (logs.isEmpty) {
          return const Center(child: Text('No security events logged.'));
        }
        return ListView.builder(
          padding: const EdgeInsets.all(16),
          itemCount: logs.length,
          itemBuilder: (context, index) {
            final l = logs[index];
            return Card(
              child: ListTile(
                dense: true,
                title: Text('${l.action} • ${l.entity}'),
                subtitle: Text(
                  'Actor: ${l.userId} • ${AppFormatters.dateTime(l.timestamp)}',
                ),
              ),
            );
          },
        );
      },
    );
  }
}

class _CreatePoolDialog extends StatefulWidget {
  const _CreatePoolDialog({required this.onCreate});

  final Future<void> Function(String name, String region, String country)
  onCreate;

  @override
  State<_CreatePoolDialog> createState() => _CreatePoolDialogState();
}

class _CreatePoolDialogState extends State<_CreatePoolDialog> {
  final _nameController = TextEditingController();
  final _regionController = TextEditingController();
  final _countryController = TextEditingController(text: 'Pakistan');
  bool _isCreating = false;

  @override
  void dispose() {
    _nameController.dispose();
    _regionController.dispose();
    _countryController.dispose();
    super.dispose();
  }

  Future<void> _submit() async {
    final name = _nameController.text.trim();
    if (name.isEmpty || _isCreating) return;
    setState(() => _isCreating = true);
    try {
      await widget.onCreate(
        name,
        _regionController.text.trim(),
        _countryController.text.trim().isEmpty
            ? 'Pakistan'
            : _countryController.text.trim(),
      );
      if (mounted) Navigator.of(context).pop();
    } catch (error) {
      if (!mounted) return;
      setState(() => _isCreating = false);
      ScaffoldMessenger.of(
        context,
      ).showSnackBar(SnackBar(content: Text('Could not create pool: $error')));
    }
  }

  @override
  Widget build(BuildContext context) {
    return AlertDialog(
      title: const Text('Create Carbon Pool'),
      content: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          TextField(
            controller: _nameController,
            decoration: const InputDecoration(labelText: 'Pool Name *'),
          ),
          const SizedBox(height: 8),
          TextField(
            controller: _regionController,
            decoration: const InputDecoration(labelText: 'Region'),
          ),
          const SizedBox(height: 8),
          TextField(
            controller: _countryController,
            decoration: const InputDecoration(labelText: 'Country'),
          ),
        ],
      ),
      actions: [
        TextButton(
          onPressed: _isCreating ? null : () => Navigator.of(context).pop(),
          child: const Text('Cancel'),
        ),
        FilledButton(
          onPressed: _isCreating ? null : _submit,
          child: _isCreating
              ? const SizedBox(
                  width: 18,
                  height: 18,
                  child: CircularProgressIndicator(strokeWidth: 2),
                )
              : const Text('Create'),
        ),
      ],
    );
  }
}

class _EditPoolDialog extends StatefulWidget {
  const _EditPoolDialog({required this.pool, required this.onSave});

  final Pool pool;
  final Future<void> Function(String name, String region, String country)
  onSave;

  @override
  State<_EditPoolDialog> createState() => _EditPoolDialogState();
}

class _EditPoolDialogState extends State<_EditPoolDialog> {
  late final TextEditingController _nameController;
  late final TextEditingController _regionController;
  late final TextEditingController _countryController;
  bool _saving = false;

  @override
  void initState() {
    super.initState();
    _nameController = TextEditingController(text: widget.pool.name);
    _regionController = TextEditingController(text: widget.pool.region);
    _countryController = TextEditingController(text: widget.pool.country);
  }

  @override
  void dispose() {
    _nameController.dispose();
    _regionController.dispose();
    _countryController.dispose();
    super.dispose();
  }

  Future<void> _save() async {
    final name = _nameController.text.trim();
    final country = _countryController.text.trim();
    if (_saving) return;
    if (name.isEmpty || country.isEmpty) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text('Pool name and country are required.')),
      );
      return;
    }
    setState(() => _saving = true);
    try {
      await widget.onSave(name, _regionController.text.trim(), country);
      if (mounted) Navigator.of(context).pop();
    } catch (error) {
      if (!mounted) return;
      setState(() => _saving = false);
      ScaffoldMessenger.of(
        context,
      ).showSnackBar(SnackBar(content: Text('Could not update pool: $error')));
    }
  }

  @override
  Widget build(BuildContext context) {
    return AlertDialog(
      title: Text('Edit ${widget.pool.name}'),
      content: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          TextField(
            controller: _nameController,
            decoration: const InputDecoration(labelText: 'Pool Name *'),
          ),
          const SizedBox(height: 8),
          TextField(
            controller: _regionController,
            decoration: const InputDecoration(labelText: 'Region'),
          ),
          const SizedBox(height: 8),
          TextField(
            controller: _countryController,
            decoration: const InputDecoration(labelText: 'Country *'),
          ),
        ],
      ),
      actions: [
        TextButton(
          onPressed: _saving ? null : () => Navigator.of(context).pop(),
          child: const Text('Cancel'),
        ),
        FilledButton(
          onPressed: _saving ? null : _save,
          child: _saving
              ? const SizedBox(
                  width: 18,
                  height: 18,
                  child: CircularProgressIndicator(strokeWidth: 2),
                )
              : const Text('Save Changes'),
        ),
      ],
    );
  }
}
