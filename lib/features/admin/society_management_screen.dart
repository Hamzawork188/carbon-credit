import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../core/theme/app_theme.dart';
import '../../data/local/app_database.dart';
import '../../data/repositories/carbon_repository_workflows.dart';
import '../../domain/models/domain_enums.dart';
import '../providers/app_providers.dart';
import '../widgets/tree_measurement_countdown.dart';

class _SocietyStats {
  const _SocietyStats({
    required this.userCount,
    required this.houseCount,
    required this.treeCount,
  });
  final int userCount;
  final int houseCount;
  final int treeCount;
}

final _societyStatsProvider = FutureProvider.family<_SocietyStats, String>((
  ref,
  societyId,
) async {
  ref.watch(refreshCounterProvider);
  final repo = ref.watch(repositoryProvider);
  final users = await repo.getAllUsers(societyId: societyId);
  final houses = await repo.getHousesInSociety(societyId);
  final trees = await repo.getSocietyTrees(societyId);
  return _SocietyStats(
    userCount: users.length,
    houseCount: houses.length,
    treeCount: trees.length,
  );
});

final _societyUsersProvider = FutureProvider.family<List<User>, String>((
  ref,
  societyId,
) async {
  ref.watch(refreshCounterProvider);
  return ref.watch(repositoryProvider).getAllUsers(societyId: societyId);
});

final _societyHousesProvider = FutureProvider.family<List<House>, String>((
  ref,
  societyId,
) async {
  ref.watch(refreshCounterProvider);
  return ref.watch(repositoryProvider).getHousesInSociety(societyId);
});

final _societyTreesProvider = FutureProvider.family<List<Tree>, String>((
  ref,
  societyId,
) async {
  ref.watch(refreshCounterProvider);
  return ref.watch(repositoryProvider).getSocietyTrees(societyId);
});

/// Super Admin society management: browse every society with live counts,
/// open a society to inspect members/houses/trees, block or delete it.
/// All destructive actions go through server-side RPCs only.
class SocietyManagementScreen extends ConsumerStatefulWidget {
  const SocietyManagementScreen({super.key});

  @override
  ConsumerState<SocietyManagementScreen> createState() =>
      _SocietyManagementScreenState();
}

class _SocietyManagementScreenState
    extends ConsumerState<SocietyManagementScreen> {
  final _searchCtrl = TextEditingController();
  Society? _selected;

  @override
  void dispose() {
    _searchCtrl.dispose();
    super.dispose();
  }

  void _refresh() => ref.read(refreshCounterProvider.notifier).bump();

  Future<void> _runGuarded(
    BuildContext context,
    Future<void> Function() action,
    String successMessage,
  ) async {
    try {
      await action();
      _refresh();
      if (context.mounted) {
        ScaffoldMessenger.of(
          context,
        ).showSnackBar(SnackBar(content: Text(successMessage)));
      }
    } catch (e) {
      if (context.mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(content: Text('$e'), backgroundColor: Colors.red.shade700),
        );
      }
    }
  }

  Future<void> _confirmDeleteUser(User user) async {
    final ok = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: const Text('Delete user?'),
        content: Text(
          'Delete ${user.name} (${user.emailOrPhone})?\n\n'
          'If the user has purchase or transaction history, their identity '
          'is anonymized and login is banned so financial records are preserved.',
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(ctx, false),
            child: const Text('Cancel'),
          ),
          FilledButton(
            style: FilledButton.styleFrom(backgroundColor: Colors.red),
            onPressed: () => Navigator.pop(ctx, true),
            child: const Text('Delete'),
          ),
        ],
      ),
    );
    if (ok != true || !mounted) return;
    final actor = ref.read(sessionProvider).value?.user;
    if (actor == null) return;
    await _runGuarded(
      context,
      () => ref
          .read(repositoryProvider)
          .deleteUserAccountByAdmin(
            targetUserId: user.id,
            actorId: actor.id,
            syncService: ref.read(syncServiceProvider),
          ),
      '${user.name} deleted.',
    );
  }

  Future<void> _confirmDeleteHouse(House house) async {
    final ok = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: const Text('Delete house?'),
        content: Text(
          'Delete unit ${house.houseNo}'
          '${house.block.isNotEmpty ? ' (${house.block})' : ''}?\n\n'
          'The house and its trees will be hidden everywhere. Measurement '
          'and carbon history is preserved.',
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(ctx, false),
            child: const Text('Cancel'),
          ),
          FilledButton(
            style: FilledButton.styleFrom(backgroundColor: Colors.red),
            onPressed: () => Navigator.pop(ctx, true),
            child: const Text('Delete'),
          ),
        ],
      ),
    );
    if (ok != true || !mounted) return;
    await _runGuarded(
      context,
      () => ref.read(syncServiceProvider).adminDeleteHouseRemote(house.id),
      'House deleted.',
    );
  }

  Future<void> _confirmDeleteTree(Tree tree) async {
    final ok = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: const Text('Delete tree?'),
        content: Text(
          'Delete tree "${tree.label}"?\n\n'
          'It will be hidden everywhere. Measurements and carbon history '
          'are preserved.',
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(ctx, false),
            child: const Text('Cancel'),
          ),
          FilledButton(
            style: FilledButton.styleFrom(backgroundColor: Colors.red),
            onPressed: () => Navigator.pop(ctx, true),
            child: const Text('Delete'),
          ),
        ],
      ),
    );
    if (ok != true || !mounted) return;
    await _runGuarded(
      context,
      () => ref.read(syncServiceProvider).adminDeleteTreeRemote(tree.id),
      'Tree deleted.',
    );
  }

  Future<void> _confirmDeleteSociety(Society society) async {
    final nameCtrl = TextEditingController();
    final ok = await showDialog<bool>(
      context: context,
      builder: (ctx) => StatefulBuilder(
        builder: (ctx, setLocal) => AlertDialog(
          title: const Text('Delete society?'),
          content: SingleChildScrollView(
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                const Text(
                  'This hides the society and detaches all members. '
                  'Carbon and transaction history is preserved.\n\n'
                  'Societies with purchase history cannot be deleted — '
                  'suspend them instead.\n\n'
                  'Type the society name to confirm:',
                ),
                const SizedBox(height: 8),
                TextField(
                  controller: nameCtrl,
                  decoration: InputDecoration(
                    labelText: society.name,
                    border: const OutlineInputBorder(),
                  ),
                  onChanged: (_) => setLocal(() {}),
                ),
              ],
            ),
          ),
          actions: [
            TextButton(
              onPressed: () => Navigator.pop(ctx, false),
              child: const Text('Cancel'),
            ),
            FilledButton(
              style: FilledButton.styleFrom(backgroundColor: Colors.red),
              onPressed:
                  nameCtrl.text.trim().toLowerCase() ==
                      society.name.trim().toLowerCase()
                  ? () => Navigator.pop(ctx, true)
                  : null,
              child: const Text('Delete Society'),
            ),
          ],
        ),
      ),
    );
    nameCtrl.dispose();
    if (ok != true || !mounted) return;
    await _runGuarded(
      context,
      () => ref
          .read(syncServiceProvider)
          .adminDeleteSocietyRemote(society.id, confirmName: society.name),
      'Society deleted.',
    );
    if (mounted) setState(() => _selected = null);
  }

  Future<void> _toggleSocietyStatus(Society society) async {
    final actor = ref.read(sessionProvider).value?.user;
    if (actor == null) return;
    final target = society.status == SocietyStatus.suspended.dbValue
        ? SocietyStatus.approved
        : SocietyStatus.suspended;
    await _runGuarded(
      context,
      () async {
        await ref
            .read(repositoryProvider)
            .updateSocietyStatus(
              societyId: society.id,
              status: target,
              actorId: actor.id,
            );
        // Push the status change immediately instead of waiting for the
        // next background sync so block/unblock is authoritative.
        await ref.read(syncServiceProvider).syncAll();
      },
      target == SocietyStatus.suspended
          ? 'Society blocked.'
          : 'Society unblocked.',
    );
  }

  void _showPersonDetails(User user, Society society) {
    showModalBottomSheet<void>(
      context: context,
      isScrollControlled: true,
      builder: (ctx) => DraggableScrollableSheet(
        expand: false,
        initialChildSize: 0.7,
        builder: (_, scrollCtrl) => _PersonDetailsSheet(
          user: user,
          society: society,
          scrollCtrl: scrollCtrl,
          onDelete: () {
            Navigator.pop(ctx);
            _confirmDeleteUser(user);
          },
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    if (_selected != null) {
      return _SocietyDetailView(
        society: _selected!,
        onBack: () => setState(() => _selected = null),
        onToggleStatus: () => _toggleSocietyStatus(_selected!),
        onDeleteSociety: () => _confirmDeleteSociety(_selected!),
        onShowPerson: (u) => _showPersonDetails(u, _selected!),
        onDeleteHouse: _confirmDeleteHouse,
        onDeleteTree: _confirmDeleteTree,
      );
    }
    return _SocietyListView(
      searchCtrl: _searchCtrl,
      onSelect: (s) async {
        // Houses/trees are pulled per society; make sure this society's data
        // is fresh before opening the detail tabs.
        try {
          await ref.read(syncServiceProvider).syncAll(societyId: s.id);
        } catch (_) {}
        _refresh();
        if (mounted) setState(() => _selected = s);
      },
    );
  }
}

class _SocietyListView extends ConsumerStatefulWidget {
  const _SocietyListView({required this.searchCtrl, required this.onSelect});

  final TextEditingController searchCtrl;
  final void Function(Society) onSelect;

  @override
  ConsumerState<_SocietyListView> createState() => _SocietyListViewState();
}

class _SocietyListViewState extends ConsumerState<_SocietyListView> {
  @override
  Widget build(BuildContext context) {
    final societiesAsync = ref.watch(allSocietiesProvider);
    final query = widget.searchCtrl.text.trim().toLowerCase();
    return Scaffold(
      appBar: AppBar(title: const Text('Societies')),
      body: Column(
        children: [
          Padding(
            padding: const EdgeInsets.all(12),
            child: TextField(
              controller: widget.searchCtrl,
              decoration: const InputDecoration(
                hintText: 'Search societies...',
                prefixIcon: Icon(Icons.search),
                border: OutlineInputBorder(),
              ),
              onChanged: (_) => setState(() {}),
            ),
          ),
          Expanded(
            child: societiesAsync.when(
              loading: () => const Center(child: CircularProgressIndicator()),
              error: (e, _) => Center(child: Text('Error: $e')),
              data: (societies) {
                final filtered = societies
                    .where(
                      (s) =>
                          query.isEmpty ||
                          s.name.toLowerCase().contains(query) ||
                          s.city.toLowerCase().contains(query) ||
                          s.district.toLowerCase().contains(query) ||
                          s.region.toLowerCase().contains(query),
                    )
                    .toList();
                if (filtered.isEmpty) {
                  return const Center(child: Text('No societies found.'));
                }
                return ListView.builder(
                  itemCount: filtered.length,
                  itemBuilder: (ctx, i) {
                    final s = filtered[i];
                    final stats = ref.watch(_societyStatsProvider(s.id));
                    return Card(
                      margin: const EdgeInsets.symmetric(
                        horizontal: 12,
                        vertical: 4,
                      ),
                      child: ListTile(
                        leading: CircleAvatar(
                          backgroundColor: AppTheme.forestPrimary,
                          child: const Icon(
                            Icons.location_city,
                            color: Colors.white,
                          ),
                        ),
                        title: Text(
                          s.name,
                          style: const TextStyle(fontWeight: FontWeight.w600),
                        ),
                        subtitle: Text(
                          [s.city, s.district, s.region, s.country]
                                  .where((part) => part.trim().isNotEmpty)
                                  .toSet()
                                  .join(', ') +
                              ' • ${s.inviteCode}',
                        ),
                        trailing: Column(
                          mainAxisAlignment: MainAxisAlignment.center,
                          crossAxisAlignment: CrossAxisAlignment.end,
                          children: [
                            _StatusChip(status: s.status),
                            stats.when(
                              data: (st) => Text(
                                '${st.userCount} users • ${st.houseCount} units • ${st.treeCount} trees',
                                style: Theme.of(ctx).textTheme.bodySmall,
                              ),
                              loading: () => const SizedBox.shrink(),
                              error: (_, _) => const SizedBox.shrink(),
                            ),
                          ],
                        ),
                        onTap: () => widget.onSelect(s),
                      ),
                    );
                  },
                );
              },
            ),
          ),
        ],
      ),
    );
  }
}

class _StatusChip extends StatelessWidget {
  const _StatusChip({required this.status});
  final String status;

  @override
  Widget build(BuildContext context) {
    final (label, color) = switch (status) {
      'approved' => ('Approved', Colors.green),
      'suspended' => ('Blocked', Colors.red),
      'pending' => ('Pending', Colors.orange),
      _ => (status, Colors.grey),
    };
    return Chip(
      label: Text(
        label,
        style: const TextStyle(fontSize: 11, color: Colors.white),
      ),
      backgroundColor: color,
      visualDensity: VisualDensity.compact,
      padding: EdgeInsets.zero,
    );
  }
}

class _SocietyDetailView extends ConsumerWidget {
  const _SocietyDetailView({
    required this.society,
    required this.onBack,
    required this.onToggleStatus,
    required this.onDeleteSociety,
    required this.onShowPerson,
    required this.onDeleteHouse,
    required this.onDeleteTree,
  });

  final Society society;
  final VoidCallback onBack;
  final VoidCallback onToggleStatus;
  final VoidCallback onDeleteSociety;
  final void Function(User) onShowPerson;
  final void Function(House) onDeleteHouse;
  final void Function(Tree) onDeleteTree;

  static const _roles = [
    ('society_admin', 'Admins'),
    ('environmental_officer', 'Officers'),
    ('resident', 'Residents'),
    ('commercial', 'Commercial'),
  ];

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final isBlocked = society.status == SocietyStatus.suspended.dbValue;
    return DefaultTabController(
      length: 6,
      child: Scaffold(
        appBar: AppBar(
          leading: BackButton(onPressed: onBack),
          title: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(society.name, style: const TextStyle(fontSize: 16)),
              Text(
                '${society.city} • ${society.inviteCode}',
                style: const TextStyle(fontSize: 11, color: Colors.white70),
              ),
            ],
          ),
          actions: [
            TextButton.icon(
              onPressed: onToggleStatus,
              icon: Icon(isBlocked ? Icons.lock_open : Icons.block),
              label: Text(isBlocked ? 'Unblock' : 'Block'),
              style: TextButton.styleFrom(foregroundColor: Colors.white),
            ),
            IconButton(
              tooltip: 'Delete society',
              icon: const Icon(Icons.delete_forever),
              onPressed: onDeleteSociety,
            ),
          ],
          bottom: const TabBar(
            isScrollable: true,
            tabs: [
              Tab(text: 'Admins'),
              Tab(text: 'Officers'),
              Tab(text: 'Residents'),
              Tab(text: 'Commercial'),
              Tab(text: 'Houses'),
              Tab(text: 'Trees'),
            ],
          ),
        ),
        body: TabBarView(
          children: [
            for (final (role, _) in _roles)
              _PeopleTab(
                societyId: society.id,
                role: role,
                onShowPerson: onShowPerson,
              ),
            _HousesTab(societyId: society.id, onDeleteHouse: onDeleteHouse),
            _TreesTab(societyId: society.id, onDeleteTree: onDeleteTree),
          ],
        ),
      ),
    );
  }
}

class _PeopleTab extends ConsumerWidget {
  const _PeopleTab({
    required this.societyId,
    required this.role,
    required this.onShowPerson,
  });

  final String societyId;
  final String role;
  final void Function(User) onShowPerson;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final usersAsync = ref.watch(_societyUsersProvider(societyId));
    return usersAsync.when(
      loading: () => const Center(child: CircularProgressIndicator()),
      error: (e, _) => Center(child: Text('Error: $e')),
      data: (users) {
        final filtered = users.where((u) => u.role == role).toList();
        if (filtered.isEmpty) {
          return const Center(child: Text('No members in this role.'));
        }
        return ListView.builder(
          itemCount: filtered.length,
          itemBuilder: (ctx, i) {
            final u = filtered[i];
            return ListTile(
              leading: CircleAvatar(
                child: Text(u.name.isEmpty ? '?' : u.name[0]),
              ),
              title: Text(u.name),
              subtitle: Text(
                '${u.emailOrPhone} • ${u.status}'
                '${u.buyerVerified ? ' • buyer verified' : ''}',
              ),
              trailing: IconButton(
                tooltip: 'Details',
                icon: const Icon(Icons.info_outline),
                onPressed: () => onShowPerson(u),
              ),
              onTap: () => onShowPerson(u),
            );
          },
        );
      },
    );
  }
}

class _HousesTab extends ConsumerWidget {
  const _HousesTab({required this.societyId, required this.onDeleteHouse});

  final String societyId;
  final void Function(House) onDeleteHouse;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final housesAsync = ref.watch(_societyHousesProvider(societyId));
    return housesAsync.when(
      loading: () => const Center(child: CircularProgressIndicator()),
      error: (e, _) => Center(child: Text('Error: $e')),
      data: (houses) {
        if (houses.isEmpty) {
          return const Center(child: Text('No houses/units.'));
        }
        return ListView.builder(
          itemCount: houses.length,
          itemBuilder: (ctx, i) {
            final h = houses[i];
            return ListTile(
              leading: const Icon(Icons.home_outlined),
              title: Text(
                '${h.houseNo}${h.block.isNotEmpty ? ' • ${h.block}' : ''}',
              ),
              subtitle: Text(
                '${h.ownerName} • ${h.type} • ${HouseVerificationStatus.fromDb(h.verificationStatus).label}',
              ),
              trailing: Wrap(
                spacing: 2,
                children: [
                  IconButton(
                    tooltip: 'Transfer house to customer email',
                    icon: const Icon(Icons.swap_horiz),
                    onPressed: () async {
                      final email = TextEditingController();
                      final confirmed = await showDialog<bool>(
                        context: ctx,
                        builder: (dialogContext) => AlertDialog(
                          title: Text('Transfer ${h.houseNo}?'),
                          content: TextField(
                            controller: email,
                            keyboardType: TextInputType.emailAddress,
                            decoration: const InputDecoration(
                              labelText: 'New owner Gmail / email',
                            ),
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
                              child: const Text('Transfer'),
                            ),
                          ],
                        ),
                      );
                      if (confirmed == true &&
                          email.text.trim().contains('@')) {
                        try {
                          await ref
                              .read(syncServiceProvider)
                              .transferHouseRemote(
                                houseId: h.id,
                                targetEmail: email.text,
                              );
                          ref.read(refreshCounterProvider.notifier).bump();
                          if (ctx.mounted) {
                            ScaffoldMessenger.of(ctx).showSnackBar(
                              const SnackBar(
                                content: Text(
                                  'House and its trees transferred.',
                                ),
                              ),
                            );
                          }
                        } catch (e) {
                          if (ctx.mounted) {
                            ScaffoldMessenger.of(ctx).showSnackBar(
                              SnackBar(content: Text('Transfer failed: $e')),
                            );
                          }
                        }
                      }
                      email.dispose();
                    },
                  ),
                  IconButton(
                    tooltip: 'Delete house',
                    icon: const Icon(Icons.delete_outline, color: Colors.red),
                    onPressed: () => onDeleteHouse(h),
                  ),
                ],
              ),
            );
          },
        );
      },
    );
  }
}

class _TreesTab extends ConsumerWidget {
  const _TreesTab({required this.societyId, required this.onDeleteTree});

  final String societyId;
  final void Function(Tree) onDeleteTree;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final treesAsync = ref.watch(_societyTreesProvider(societyId));
    return treesAsync.when(
      loading: () => const Center(child: CircularProgressIndicator()),
      error: (e, _) => Center(child: Text('Error: $e')),
      data: (trees) {
        if (trees.isEmpty) {
          return const Center(child: Text('No trees.'));
        }
        return ListView.builder(
          itemCount: trees.length,
          itemBuilder: (ctx, i) {
            final t = trees[i];
            return ListTile(
              leading: const Icon(Icons.park_outlined),
              title: Row(
                children: [
                  Expanded(child: Text(t.label)),
                  TreeMeasurementCountdown(
                    nextDueAt: t.nextDueAt,
                    compact: true,
                  ),
                ],
              ),
              subtitle: Text(
                '${t.ownershipType == 'public_society' ? 'Public' : 'Private'} • '
                '${TreeVerificationStatus.fromDb(t.verificationStatus).label}',
              ),
              trailing: IconButton(
                tooltip: 'Delete tree',
                icon: const Icon(Icons.delete_outline, color: Colors.red),
                onPressed: () => onDeleteTree(t),
              ),
            );
          },
        );
      },
    );
  }
}

class _PersonDetailsSheet extends ConsumerWidget {
  const _PersonDetailsSheet({
    required this.user,
    required this.society,
    required this.scrollCtrl,
    required this.onDelete,
  });

  final User user;
  final Society society;
  final ScrollController scrollCtrl;
  final VoidCallback onDelete;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final repo = ref.watch(repositoryProvider);
    return FutureBuilder(
      future: () async {
        final houses = await repo.getHousesForUser(user.id, society.id);
        final allTrees = await repo.getSocietyTrees(society.id);
        final houseIds = houses.map((h) => h.id).toSet();
        final trees = allTrees
            .where(
              (t) =>
                  t.createdBy == user.id ||
                  (t.houseId != null && houseIds.contains(t.houseId)),
            )
            .toList();
        return (houses: houses, trees: trees);
      }(),
      builder: (ctx, snap) {
        final data = snap.data;
        return ListView(
          controller: scrollCtrl,
          padding: const EdgeInsets.all(16),
          children: [
            Text(user.name, style: Theme.of(ctx).textTheme.titleLarge),
            const SizedBox(height: 4),
            Text('${user.emailOrPhone} • ${UserRole.fromDb(user.role).label}'),
            Text('Status: ${user.status} • Society: ${society.name}'),
            if (user.organizationName.isNotEmpty)
              Text('Organization: ${user.organizationName}'),
            const Divider(height: 24),
            Text(
              'Houses (${data?.houses.length ?? '…'})',
              style: Theme.of(ctx).textTheme.titleMedium,
            ),
            if (data != null)
              for (final h in data.houses)
                ListTile(
                  dense: true,
                  leading: const Icon(Icons.home_outlined, size: 20),
                  title: Text(
                    '${h.houseNo}${h.block.isNotEmpty ? ' (${h.block})' : ''}',
                  ),
                  subtitle: Text(
                    HouseVerificationStatus.fromDb(h.verificationStatus).label,
                  ),
                )
            else
              const Padding(
                padding: EdgeInsets.all(8),
                child: Center(child: CircularProgressIndicator()),
              ),
            const Divider(height: 24),
            Text(
              'Trees (${data?.trees.length ?? '…'})',
              style: Theme.of(ctx).textTheme.titleMedium,
            ),
            if (data != null)
              for (final t in data.trees)
                ListTile(
                  dense: true,
                  leading: const Icon(Icons.park_outlined, size: 20),
                  title: Text(t.label),
                )
            else
              const Padding(
                padding: EdgeInsets.all(8),
                child: Center(child: CircularProgressIndicator()),
              ),
            const SizedBox(height: 16),
            if (user.role != 'super_admin')
              FilledButton.icon(
                style: FilledButton.styleFrom(backgroundColor: Colors.red),
                onPressed: onDelete,
                icon: const Icon(Icons.delete),
                label: const Text('Delete this user'),
              ),
          ],
        );
      },
    );
  }
}
