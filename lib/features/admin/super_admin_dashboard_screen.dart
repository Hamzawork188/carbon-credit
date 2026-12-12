import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../../core/utils/formatters.dart';
import '../../data/local/app_database.dart';
import '../../data/repositories/carbon_repository_workflows.dart';
import '../../domain/models/domain_enums.dart';
import '../providers/app_providers.dart';
import '../widgets/password_field.dart';
import 'society_management_screen.dart';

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
    try {
      await showDialog<void>(
        context: context,
        builder: (ctx) => AlertDialog(
          title: const Text('Create Housing Society'),
          content: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              TextField(
                controller: nameCtrl,
                decoration: const InputDecoration(labelText: 'Society Name *'),
              ),
              const SizedBox(height: 8),
              TextField(
                controller: cityCtrl,
                decoration: const InputDecoration(labelText: 'City *'),
              ),
              const SizedBox(height: 8),
              TextField(
                controller: countryCtrl,
                decoration: const InputDecoration(labelText: 'Country'),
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
                if (nameCtrl.text.trim().isEmpty ||
                    cityCtrl.text.trim().isEmpty) {
                  return;
                }
                await ref
                    .read(repositoryProvider)
                    .createSociety(
                      name: nameCtrl.text,
                      city: cityCtrl.text,
                      country: countryCtrl.text.trim().isEmpty
                          ? 'Pakistan'
                          : countryCtrl.text,
                      actorId: actorId,
                    );
                ref.read(refreshCounterProvider.notifier).bump();
                if (ctx.mounted) Navigator.pop(ctx);
              },
              child: const Text('Create'),
            ),
          ],
        ),
      );
    } finally {
      nameCtrl.dispose();
      cityCtrl.dispose();
      countryCtrl.dispose();
    }
  }

  Future<void> _createPoolDialog(
    BuildContext context,
    WidgetRef ref,
    String actorId,
  ) async {
    final nameCtrl = TextEditingController();
    final regionCtrl = TextEditingController();
    final countryCtrl = TextEditingController(text: 'Pakistan');
    try {
      await showDialog<void>(
        context: context,
        builder: (ctx) => AlertDialog(
          title: const Text('Create Carbon Pool'),
          content: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              TextField(
                controller: nameCtrl,
                decoration: const InputDecoration(labelText: 'Pool Name *'),
              ),
              const SizedBox(height: 8),
              TextField(
                controller: regionCtrl,
                decoration: const InputDecoration(labelText: 'Region'),
              ),
              const SizedBox(height: 8),
              TextField(
                controller: countryCtrl,
                decoration: const InputDecoration(labelText: 'Country'),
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
                if (nameCtrl.text.trim().isEmpty) return;
                final created = await ref
                    .read(repositoryProvider)
                    .createPool(
                      name: nameCtrl.text,
                      region: regionCtrl.text,
                      country: countryCtrl.text.trim().isEmpty
                          ? 'Pakistan'
                          : countryCtrl.text,
                      actorId: actorId,
                    );
                try {
                  await ref.read(syncServiceProvider).syncAll();
                } catch (_) {}
                ref.read(refreshCounterProvider.notifier).bump();
                if (ctx.mounted) Navigator.pop(ctx);
                if (context.mounted) {
                  context.push('/pool/${created.id}');
                }
              },
              child: const Text('Create'),
            ),
          ],
        ),
      );
    } finally {
      nameCtrl.dispose();
      regionCtrl.dispose();
      countryCtrl.dispose();
    }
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
    final statsAsync = ref.watch(platformOverviewProvider);
    final societiesAsync = ref.watch(allSocietiesProvider);
    final poolsAsync = ref.watch(allPoolsProvider);
    final session = ref.watch(sessionProvider).value;
    final actorId = session?.user?.id ?? 'super_admin';

    return ListView(
      padding: const EdgeInsets.all(16),
      children: [
        statsAsync.when(
          loading: () => const Center(child: CircularProgressIndicator()),
          error: (e, _) => Text('Error: $e'),
          data: (s) => GridView.count(
            crossAxisCount: MediaQuery.of(context).size.width > 800 ? 4 : 2,
            shrinkWrap: true,
            physics: const NeverScrollableScrollPhysics(),
            childAspectRatio: 1.7,
            crossAxisSpacing: 8,
            mainAxisSpacing: 8,
            children: [
              _StatCard(
                label: 'Societies (Approved)',
                value: '${s.totalSocieties} (${s.approvedSocieties})',
                icon: Icons.apartment,
              ),
              _StatCard(
                label: 'Platform Users',
                value: '${s.totalUsers}',
                icon: Icons.people,
              ),
              _StatCard(
                label: 'Verified / Total Trees',
                value: '${s.totalTrees}',
                icon: Icons.park,
              ),
              _StatCard(
                label: 'Marketplace Revenue',
                value: '\$${s.totalRevenueUsd.toStringAsFixed(0)}',
                icon: Icons.payments,
              ),
            ],
          ),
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
        poolsAsync.when(
          loading: () => const Center(child: CircularProgressIndicator()),
          error: (e, _) => Text('Error: $e'),
          data: (pools) {
            if (pools.isEmpty) {
              return const Card(
                child: Padding(
                  padding: EdgeInsets.all(16),
                  child: Text('No pools created yet.'),
                ),
              );
            }
            return Column(
              children: pools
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
                        trailing: const Icon(Icons.chevron_right),
                        onTap: () => context.push('/pool/${pool.id}'),
                      ),
                    ),
                  )
                  .toList(),
            );
          },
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
        societiesAsync.when(
          loading: () => const Center(child: CircularProgressIndicator()),
          error: (e, _) => Text('Error: $e'),
          data: (societies) {
            if (societies.isEmpty) {
              return const Card(
                child: Padding(
                  padding: EdgeInsets.all(16),
                  child: Text('No societies registered yet.'),
                ),
              );
            }
            return Column(
              children: societies.map((soc) {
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
                            poolsAsync.value ?? const [],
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
                                  child: Text('Set ${v.label}'),
                                ),
                              )
                              .toList(),
                        ),
                      ],
                    ),
                  ),
                );
              }).toList(),
            );
          },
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

class _UsersGovernanceTab extends ConsumerWidget {
  const _UsersGovernanceTab();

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
  Widget build(BuildContext context, WidgetRef ref) {
    final usersAsync = ref.watch(allUsersProvider);
    final societiesAsync = ref.watch(allSocietiesProvider);
    final session = ref.watch(sessionProvider).value;
    final actorId = session?.user?.id ?? 'super_admin';
    final societyNames = <String, String>{
      for (final s in societiesAsync.value ?? const <Society>[]) s.id: s.name,
    };

    return Column(
      children: [
        Padding(
          padding: const EdgeInsets.all(16),
          child: Row(
            children: [
              const Expanded(
                child: Text(
                  'Platform Governance: Staff Provisioning & User Roles',
                ),
              ),
              FilledButton.icon(
                onPressed: () => _createStaffDialog(context, ref),
                icon: const Icon(Icons.person_add),
                label: const Text('Add Staff'),
              ),
            ],
          ),
        ),
        Expanded(
          child: usersAsync.when(
            loading: () => const Center(child: CircularProgressIndicator()),
            error: (e, _) => Center(child: Text('Error: $e')),
            data: (users) {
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
