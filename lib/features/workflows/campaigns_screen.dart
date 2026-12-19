import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../core/utils/formatters.dart';
import '../../data/local/app_database.dart';
import '../../data/repositories/carbon_repository_workflows.dart';
import '../../domain/models/domain_enums.dart';
import '../providers/app_providers.dart';
import '../widgets/platform_image.dart';

/// Plantation Campaigns & Tree Adoptions workspace.
///
/// Residents / commercial members:
///   * browse society campaigns (community info);
///   * request adoption of a *public society tree* or one of their own trees;
///   * log care activities once approved and release the adoption if needed.
///
/// Society Admin / Environmental Officer / Super Admin:
///   * create campaigns;
///   * approve or reject adoption requests;
///   * verify or reject logged care activities.
///
/// Adoption is a stewardship record only — carbon and credits stay with the
/// tree owner / society.
class CampaignsScreen extends ConsumerWidget {
  const CampaignsScreen({super.key});

  static const _careTypes = <String, String>{
    'watering': 'Watering',
    'fertilizing': 'Fertilising',
    'pruning': 'Pruning',
    'pest_control': 'Pest control',
    'mulching': 'Mulching',
    'health_check': 'Health check',
    'photo_update': 'Photo update',
    'other': 'Other',
  };

  // ---------------------------------------------------------------------------
  // Campaign creation (staff)
  // ---------------------------------------------------------------------------
  Future<void> _createCampaignDialog(
    BuildContext context,
    WidgetRef ref,
  ) async {
    final session = ref.read(sessionProvider).value;
    final society = session?.society;
    final user = session?.user;
    if (society == null || user == null) return;

    final titleCtrl = TextEditingController();
    final descCtrl = TextEditingController();
    final photoCtrl = TextEditingController();
    final locationCtrl = TextEditingController();
    final targetCtrl = TextEditingController(text: '200');
    final startCtrl = TextEditingController(
      text: DateTime.now().toIso8601String().substring(0, 10),
    );
    final endCtrl = TextEditingController(
      text: DateTime.now()
          .add(const Duration(days: 60))
          .toIso8601String()
          .substring(0, 10),
    );

    try {
      await showDialog<void>(
        context: context,
        builder: (ctx) => AlertDialog(
          title: const Text('Launch Plantation Campaign'),
          content: SingleChildScrollView(
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                TextField(
                  controller: titleCtrl,
                  decoration: const InputDecoration(
                    labelText: 'Campaign Title *',
                  ),
                ),
                const SizedBox(height: 10),
                TextField(
                  controller: descCtrl,
                  maxLines: 2,
                  decoration: const InputDecoration(labelText: 'Description'),
                ),
                const SizedBox(height: 10),
                TextField(
                  controller: photoCtrl,
                  decoration: const InputDecoration(
                    labelText: 'Campaign photo URL',
                  ),
                ),
                const SizedBox(height: 10),
                TextField(
                  controller: locationCtrl,
                  decoration: const InputDecoration(
                    labelText: 'Location',
                  ),
                ),
                const SizedBox(height: 10),
                TextField(
                  controller: targetCtrl,
                  keyboardType: TextInputType.number,
                  decoration: const InputDecoration(labelText: 'Target Trees'),
                ),
                const SizedBox(height: 10),
                TextField(
                  controller: startCtrl,
                  decoration: const InputDecoration(
                    labelText: 'Start date (YYYY-MM-DD)',
                  ),
                ),
                const SizedBox(height: 10),
                TextField(
                  controller: endCtrl,
                  decoration: const InputDecoration(
                    labelText: 'End date (YYYY-MM-DD)',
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
                if (titleCtrl.text.trim().isEmpty) return;
                await ref
                    .read(repositoryProvider)
                    .createCampaign(
                      societyId: society.id,
                      title: titleCtrl.text,
                      description: descCtrl.text,
                      photoUrl: photoCtrl.text,
                      locationText: locationCtrl.text,
                      targetTrees: int.tryParse(targetCtrl.text.trim()) ?? 100,
                      startDate:
                          DateTime.tryParse(startCtrl.text.trim()) ??
                          DateTime.now(),
                      endDate:
                          DateTime.tryParse(endCtrl.text.trim()) ??
                          DateTime.now().add(const Duration(days: 60)),
                      createdBy: user.id,
                    );
                ref.read(refreshCounterProvider.notifier).bump();
                if (ctx.mounted) Navigator.pop(ctx);
              },
              child: const Text('Launch'),
            ),
          ],
        ),
      );
    } finally {
      titleCtrl.dispose();
      descCtrl.dispose();
      photoCtrl.dispose();
      locationCtrl.dispose();
      targetCtrl.dispose();
      startCtrl.dispose();
      endCtrl.dispose();
    }
  }

  // ---------------------------------------------------------------------------
  // Adoption request (resident / commercial)
  // ---------------------------------------------------------------------------
  Future<void> _requestAdoptionDialog(
    BuildContext context,
    WidgetRef ref,
    PlantationCampaign? campaign,
  ) async {
    final trees = await ref.read(eligibleAdoptionTreesProvider.future);
    if (!context.mounted) return;

    if (trees.isEmpty) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(
          content: Text(
            'No adoptable trees yet. Adoptable trees are public society trees or your own trees.',
          ),
        ),
      );
      return;
    }

    final notesCtrl = TextEditingController();
    var selectedTreeId = trees.first.id;

    try {
      await showDialog<void>(
        context: context,
        builder: (ctx) => StatefulBuilder(
          builder: (ctx, setLocal) => AlertDialog(
            title: Text(
              campaign != null
                  ? 'Request Adoption (${campaign.title})'
                  : 'Request a Tree Adoption',
            ),
            content: SingleChildScrollView(
              child: Column(
                mainAxisSize: MainAxisSize.min,
                children: [
                  DropdownButtonFormField<String>(
                    initialValue: selectedTreeId,
                    isExpanded: true,
                    decoration: const InputDecoration(labelText: 'Choose Tree'),
                    items: trees
                        .map(
                          (t) => DropdownMenuItem(
                            value: t.id,
                            child: Text(
                              '${t.label} • ${t.speciesId} • '
                              '${t.ownershipType == TreeOwnershipType.publicSociety.dbValue ? 'Public' : 'My tree'}',
                              overflow: TextOverflow.ellipsis,
                            ),
                          ),
                        )
                        .toList(),
                    onChanged: (v) =>
                        setLocal(() => selectedTreeId = v ?? selectedTreeId),
                  ),
                  const SizedBox(height: 10),
                  TextField(
                    controller: notesCtrl,
                    maxLines: 2,
                    decoration: const InputDecoration(
                      labelText: 'Care pledge / notes',
                    ),
                  ),
                  const SizedBox(height: 8),
                  const Text(
                    'A Society Admin or Environmental Officer reviews the request. '
                    'Carbon stays with the tree owner / society.',
                    style: TextStyle(fontSize: 12, color: Colors.grey),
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
                        .read(syncServiceProvider)
                        .requestTreeAdoptionRemote(
                          treeId: selectedTreeId,
                          campaignId: campaign?.id,
                          notes: notesCtrl.text,
                        );
                    ref.read(refreshCounterProvider.notifier).bump();
                    if (ctx.mounted) Navigator.pop(ctx);
                    if (context.mounted) {
                      ScaffoldMessenger.of(context).showSnackBar(
                        const SnackBar(
                          content: Text(
                            'Adoption request sent! It will appear once staff approves it.',
                          ),
                        ),
                      );
                    }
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
        ),
      );
    } finally {
      notesCtrl.dispose();
    }
  }

  // ---------------------------------------------------------------------------
  // Review adoption (staff)
  // ---------------------------------------------------------------------------
  Future<void> _reviewAdoption(
    BuildContext context,
    WidgetRef ref,
    TreeAdoption adoption, {
    required bool approve,
  }) async {
    String? reason;
    if (!approve) {
      final ctrl = TextEditingController();
      reason = await showDialog<String>(
        context: context,
        builder: (ctx) => AlertDialog(
          title: const Text('Decline adoption'),
          content: TextField(
            controller: ctrl,
            maxLines: 2,
            decoration: const InputDecoration(labelText: 'Reason'),
          ),
          actions: [
            TextButton(
              onPressed: () => Navigator.pop(ctx),
              child: const Text('Cancel'),
            ),
            FilledButton(
              onPressed: () => Navigator.pop(ctx, ctrl.text.trim()),
              child: const Text('Decline'),
            ),
          ],
        ),
      );
      ctrl.dispose();
      if (reason == null) return;
    }

    try {
      await ref
          .read(syncServiceProvider)
          .reviewTreeAdoptionRemote(
            adoptionId: adoption.id,
            approve: approve,
            reason: reason,
          );
      ref.read(refreshCounterProvider.notifier).bump();
      if (context.mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(
            content: Text(
              approve ? 'Adoption approved.' : 'Adoption declined.',
            ),
          ),
        );
      }
    } catch (e) {
      if (context.mounted) {
        ScaffoldMessenger.of(
          context,
        ).showSnackBar(SnackBar(content: Text('Could not update: $e')));
      }
    }
  }

  // ---------------------------------------------------------------------------
  // Log care (adopter)
  // ---------------------------------------------------------------------------
  Future<void> _logCareDialog(
    BuildContext context,
    WidgetRef ref,
    TreeAdoption adoption,
  ) async {
    final notesCtrl = TextEditingController();
    final photoCtrl = TextEditingController();
    var careType = 'watering';

    try {
      await showDialog<void>(
        context: context,
        builder: (ctx) => StatefulBuilder(
          builder: (ctx, setLocal) => AlertDialog(
            title: const Text('Log Tree Care'),
            content: SingleChildScrollView(
              child: Column(
                mainAxisSize: MainAxisSize.min,
                children: [
                  DropdownButtonFormField<String>(
                    initialValue: careType,
                    decoration: const InputDecoration(labelText: 'Care type'),
                    items: _careTypes.entries
                        .map(
                          (e) => DropdownMenuItem(
                            value: e.key,
                            child: Text(e.value),
                          ),
                        )
                        .toList(),
                    onChanged: (v) => setLocal(() => careType = v ?? careType),
                  ),
                  const SizedBox(height: 10),
                  TextField(
                    controller: notesCtrl,
                    maxLines: 2,
                    decoration: const InputDecoration(labelText: 'Notes'),
                  ),
                  const SizedBox(height: 10),
                  TextField(
                    controller: photoCtrl,
                    decoration: const InputDecoration(
                      labelText: 'Photo URL (optional)',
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
                        .read(syncServiceProvider)
                        .logTreeCareRemote(
                          adoptionId: adoption.id,
                          careType: careType,
                          notes: notesCtrl.text,
                          photoUrl: photoCtrl.text.trim().isEmpty
                              ? null
                              : photoCtrl.text.trim(),
                        );
                    ref.read(refreshCounterProvider.notifier).bump();
                    if (ctx.mounted) Navigator.pop(ctx);
                    if (context.mounted) {
                      ScaffoldMessenger.of(context).showSnackBar(
                        const SnackBar(content: Text('Care activity logged.')),
                      );
                    }
                  } catch (e) {
                    if (ctx.mounted) {
                      ScaffoldMessenger.of(ctx).showSnackBar(
                        SnackBar(content: Text('Could not log care: $e')),
                      );
                    }
                  }
                },
                child: const Text('Save'),
              ),
            ],
          ),
        ),
      );
    } finally {
      notesCtrl.dispose();
      photoCtrl.dispose();
    }
  }

  Future<void> _releaseAdoption(
    BuildContext context,
    WidgetRef ref,
    TreeAdoption adoption,
  ) async {
    final ok = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: const Text('Release adoption?'),
        content: const Text(
          'You will stop being the steward of this tree. Carbon ownership is unchanged.',
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(ctx, false),
            child: const Text('Cancel'),
          ),
          FilledButton(
            onPressed: () => Navigator.pop(ctx, true),
            child: const Text('Release'),
          ),
        ],
      ),
    );
    if (ok != true) return;

    try {
      await ref
          .read(syncServiceProvider)
          .releaseTreeAdoptionRemote(adoption.id);
      ref.read(refreshCounterProvider.notifier).bump();
      if (context.mounted) {
        ScaffoldMessenger.of(
          context,
        ).showSnackBar(const SnackBar(content: Text('Adoption released.')));
      }
    } catch (e) {
      if (context.mounted) {
        ScaffoldMessenger.of(
          context,
        ).showSnackBar(SnackBar(content: Text('Could not release: $e')));
      }
    }
  }

  // ---------------------------------------------------------------------------
  // Verify care (staff)
  // ---------------------------------------------------------------------------
  Future<void> _verifyCare(
    BuildContext context,
    WidgetRef ref,
    TreeCareLog log, {
    required bool approve,
  }) async {
    try {
      await ref
          .read(syncServiceProvider)
          .verifyTreeCareRemote(logId: log.id, approve: approve);
      ref.read(refreshCounterProvider.notifier).bump();
      if (context.mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(
            content: Text(approve ? 'Care verified.' : 'Care rejected.'),
          ),
        );
      }
    } catch (e) {
      if (context.mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(content: Text('Could not update care log: $e')),
        );
      }
    }
  }

  // ---------------------------------------------------------------------------
  // Build
  Future<void> _adminRemoveCampaignDialog(
    BuildContext context,
    WidgetRef ref,
    PlantationCampaign campaign,
  ) async {
    final ctrl = TextEditingController();
    try {
      final confirmed = await showDialog<bool>(
        context: context,
        builder: (ctx) => AlertDialog(
          title: Text('Remove "${campaign.title}"?'),
          content: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              const Text(
                'The campaign is cancelled (soft delete), the creator is '
                'notified and the action is logged.',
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
      await ref.read(repositoryProvider).adminRemoveCampaign(
            campaignId: campaign.id,
            reason: ctrl.text,
            actorId: actorId,
          );
      ref.read(refreshCounterProvider.notifier).bump();
      if (context.mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(content: Text('Campaign removed.')),
        );
      }
    } catch (e) {
      if (context.mounted) {
        ScaffoldMessenger.of(
          context,
        ).showSnackBar(SnackBar(content: Text('Could not remove campaign: $e')));
      }
    } finally {
      ctrl.dispose();
    }
  }

  // ---------------------------------------------------------------------------
  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final session = ref.watch(sessionProvider).value;
    final role = session?.role ?? UserRole.resident;
    final campaignsAsync = ref.watch(campaignsProvider);
    final approvedCountsAsync = ref.watch(campaignApprovedCountsProvider);
    final approvedCounts =
        approvedCountsAsync.value ?? const <String, int>{};
    final myAdoptionsAsync = ref.watch(myAdoptionsProvider);
    final pendingAsync = ref.watch(pendingAdoptionsProvider);
    final careToVerifyAsync = ref.watch(careLogsToVerifyProvider);
    final treesAsync = ref.watch(societyTreesProvider);
    final usersAsync = ref.watch(allUsersProvider);

    final canManage = role.canManageSociety;
    final canReview = role.canVerifyTrees;
    final isMember = role.isResidentLike;

    final treeLabels = <String, String>{
      for (final t in treesAsync.value ?? const <Tree>[]) t.id: t.label,
    };
    final userNames = <String, String>{
      for (final u in usersAsync.value ?? const <User>[]) u.id: u.name,
    };

    String treeLabel(String id) {
      final label = treeLabels[id];
      if (label != null && label.isNotEmpty) return label;
      return 'Tree ${id.length >= 8 ? id.substring(0, 8) : id}…';
    }

    String campaignTitle(String? id) {
      if (id == null) return 'No campaign';
      final match = (campaignsAsync.value ?? const <PlantationCampaign>[])
          .where((c) => c.id == id)
          .toList();
      return match.isEmpty ? 'Campaign' : match.first.title;
    }

    return Scaffold(
      appBar: AppBar(
        title: const Text('Plantation Campaigns & Adoptions'),
        actions: [
          if (canManage && session?.society != null)
            IconButton(
              tooltip: 'New Campaign',
              onPressed: () => _createCampaignDialog(context, ref),
              icon: const Icon(Icons.add_circle_outline),
            ),
        ],
      ),
      body: session?.society == null
          ? const Center(child: Text('Join or select a housing society first.'))
          : RefreshIndicator(
              onRefresh: () async =>
                  ref.read(refreshCounterProvider.notifier).bump(),
              child: ListView(
                padding: const EdgeInsets.all(16),
                children: [
                  Row(
                    children: [
                      Expanded(
                        child: Text(
                          'Active Society Drives',
                          style: Theme.of(context).textTheme.titleMedium
                              ?.copyWith(fontWeight: FontWeight.bold),
                        ),
                      ),
                      if (isMember)
                        OutlinedButton.icon(
                          onPressed: () =>
                              _requestAdoptionDialog(context, ref, null),
                          icon: const Icon(Icons.volunteer_activism),
                          label: const Text('Request Adoption'),
                        ),
                    ],
                  ),
                  const SizedBox(height: 8),
                  campaignsAsync.when(
                    loading: () =>
                        const Center(child: CircularProgressIndicator()),
                    error: (e, _) => Text('Error: $e'),
                    data: (campaigns) {
                      if (campaigns.isEmpty) {
                        return const Card(
                          child: Padding(
                            padding: EdgeInsets.all(16),
                            child: Text(
                              'No plantation campaigns launched yet.',
                            ),
                          ),
                        );
                      }
                      return Column(
                        children: campaigns.map((c) {
                          final approvedCount = approvedCounts[c.id] ?? 0;
                          final ratio = c.targetTrees > 0
                              ? (approvedCount / c.targetTrees).clamp(0.0, 1.0)
                              : 0.0;
                          return Card(
                            child: Padding(
                              padding: const EdgeInsets.all(16),
                              child: Column(
                                crossAxisAlignment: CrossAxisAlignment.start,
                                children: [
                                  if ((c.photoUrl ?? '').trim().isNotEmpty) ...[
                                    ClipRRect(
                                      borderRadius: BorderRadius.circular(8),
                                      child: buildPlatformImage(
                                        c.photoUrl!,
                                        width: double.infinity,
                                        height: 150,
                                        fit: BoxFit.cover,
                                      ),
                                    ),
                                    const SizedBox(height: 10),
                                  ],
                                  Row(
                                    children: [
                                      const Icon(
                                        Icons.forest,
                                        color: Colors.green,
                                      ),
                                      const SizedBox(width: 8),
                                      Expanded(
                                        child: Text(
                                          c.title,
                                          style: Theme.of(context)
                                              .textTheme
                                              .titleMedium
                                              ?.copyWith(
                                                fontWeight: FontWeight.bold,
                                              ),
                                        ),
                                      ),
                                      Chip(
                                        label: Text(
                                          CampaignStatus.fromDb(c.status).label,
                                        ),
                                      ),
                                      if (canManage &&
                                          c.status !=
                                              CampaignStatus.cancelled.dbValue)
                                        IconButton(
                                          tooltip: 'Remove campaign',
                                          icon: const Icon(
                                            Icons.delete_outline,
                                          ),
                                          onPressed: () =>
                                              _adminRemoveCampaignDialog(
                                                context,
                                                ref,
                                                c,
                                              ),
                                        ),
                                    ],
                                  ),
                                  if (c.description.isNotEmpty) ...[
                                    const SizedBox(height: 6),
                                    Text(c.description),
                                  ],
                                  if (c.locationText.trim().isNotEmpty) ...[
                                    const SizedBox(height: 6),
                                    Row(
                                      children: [
                                        const Icon(
                                          Icons.place_outlined,
                                          size: 16,
                                        ),
                                        const SizedBox(width: 4),
                                        Expanded(child: Text(c.locationText)),
                                      ],
                                    ),
                                  ],
                                  const SizedBox(height: 10),
                                  LinearProgressIndicator(
                                    value: ratio,
                                    minHeight: 8,
                                    borderRadius: BorderRadius.circular(4),
                                  ),
                                  const SizedBox(height: 6),
                                  Row(
                                    mainAxisAlignment:
                                        MainAxisAlignment.spaceBetween,
                                    children: [
                                      Text(
                                        '$approvedCount / ${c.targetTrees} trees adopted & approved',
                                        style: Theme.of(
                                          context,
                                        ).textTheme.bodySmall,
                                      ),
                                      Text(
                                        'Ends ${AppFormatters.date(c.endDate)}',
                                        style: Theme.of(
                                          context,
                                        ).textTheme.bodySmall,
                                      ),
                                    ],
                                  ),
                                  if (isMember) ...[
                                    const SizedBox(height: 8),
                                    Align(
                                      alignment: Alignment.centerRight,
                                      child: TextButton.icon(
                                        onPressed: () => _requestAdoptionDialog(
                                          context,
                                          ref,
                                          c,
                                        ),
                                        icon: const Icon(Icons.favorite_border),
                                        label: const Text(
                                          'Request Adoption in Drive',
                                        ),
                                      ),
                                    ),
                                  ],
                                ],
                              ),
                            ),
                          );
                        }).toList(),
                      );
                    },
                  ),

                  // ----- Staff: pending adoption requests ------------------
                  if (canReview) ...[
                    const SizedBox(height: 20),
                    Text(
                      'Adoption Requests (${pendingAsync.value?.length ?? 0})',
                      style: Theme.of(context).textTheme.titleMedium?.copyWith(
                        fontWeight: FontWeight.bold,
                      ),
                    ),
                    const SizedBox(height: 6),
                    pendingAsync.when(
                      loading: () => const SizedBox.shrink(),
                      error: (e, _) => Text('Error: $e'),
                      data: (items) {
                        if (items.isEmpty) {
                          return const Card(
                            child: Padding(
                              padding: EdgeInsets.all(16),
                              child: Text('No pending adoption requests.'),
                            ),
                          );
                        }
                        return Column(
                          children: items
                              .map(
                                (a) => Card(
                                  child: ListTile(
                                    leading: const Icon(
                                      Icons.volunteer_activism,
                                      color: Colors.teal,
                                    ),
                                    title: Text(
                                      '${treeLabel(a.treeId)} • ${userNames[a.userId] ?? 'Member'}',
                                    ),
                                    subtitle: Text(
                                      '${campaignTitle(a.campaignId)}'
                                      '${a.notes.isNotEmpty ? ' • ${a.notes}' : ''}',
                                    ),
                                    trailing: Wrap(
                                      spacing: 4,
                                      children: [
                                        IconButton(
                                          tooltip: 'Approve',
                                          icon: const Icon(
                                            Icons.check_circle,
                                            color: Colors.green,
                                          ),
                                          onPressed: () => _reviewAdoption(
                                            context,
                                            ref,
                                            a,
                                            approve: true,
                                          ),
                                        ),
                                        IconButton(
                                          tooltip: 'Decline',
                                          icon: const Icon(
                                            Icons.cancel,
                                            color: Colors.red,
                                          ),
                                          onPressed: () => _reviewAdoption(
                                            context,
                                            ref,
                                            a,
                                            approve: false,
                                          ),
                                        ),
                                      ],
                                    ),
                                  ),
                                ),
                              )
                              .toList(),
                        );
                      },
                    ),

                    // ----- Staff: care logs to verify ----------------------
                    const SizedBox(height: 20),
                    Text(
                      'Care Logs to Verify (${careToVerifyAsync.value?.length ?? 0})',
                      style: Theme.of(context).textTheme.titleMedium?.copyWith(
                        fontWeight: FontWeight.bold,
                      ),
                    ),
                    const SizedBox(height: 6),
                    careToVerifyAsync.when(
                      loading: () => const SizedBox.shrink(),
                      error: (e, _) => Text('Error: $e'),
                      data: (logs) {
                        if (logs.isEmpty) {
                          return const Card(
                            child: Padding(
                              padding: EdgeInsets.all(16),
                              child: Text('No care logs waiting for review.'),
                            ),
                          );
                        }
                        return Column(
                          children: logs
                              .map(
                                (l) => Card(
                                  child: ListTile(
                                    leading: const Icon(
                                      Icons.water_drop,
                                      color: Colors.blue,
                                    ),
                                    title: Text(
                                      '${_careTypes[l.careType] ?? l.careType} • ${treeLabel(l.treeId)}',
                                    ),
                                    subtitle: Text(
                                      '${userNames[l.performedBy] ?? 'Member'} • ${AppFormatters.date(l.performedAt)}'
                                      '${l.notes.isNotEmpty ? '\n${l.notes}' : ''}',
                                    ),
                                    isThreeLine: l.notes.isNotEmpty,
                                    trailing: Wrap(
                                      spacing: 4,
                                      children: [
                                        IconButton(
                                          tooltip: 'Verify',
                                          icon: const Icon(
                                            Icons.verified,
                                            color: Colors.green,
                                          ),
                                          onPressed: () => _verifyCare(
                                            context,
                                            ref,
                                            l,
                                            approve: true,
                                          ),
                                        ),
                                        IconButton(
                                          tooltip: 'Reject',
                                          icon: const Icon(
                                            Icons.close,
                                            color: Colors.red,
                                          ),
                                          onPressed: () => _verifyCare(
                                            context,
                                            ref,
                                            l,
                                            approve: false,
                                          ),
                                        ),
                                      ],
                                    ),
                                  ),
                                ),
                              )
                              .toList(),
                        );
                      },
                    ),
                  ],

                  // ----- Member: my adoptions -----------------------------
                  if (isMember) ...[
                    const SizedBox(height: 20),
                    Text(
                      'My Adoptions (${myAdoptionsAsync.value?.length ?? 0})',
                      style: Theme.of(context).textTheme.titleMedium?.copyWith(
                        fontWeight: FontWeight.bold,
                      ),
                    ),
                    const SizedBox(height: 6),
                    myAdoptionsAsync.when(
                      loading: () => const SizedBox.shrink(),
                      error: (e, _) => Text('Error: $e'),
                      data: (adoptions) {
                        if (adoptions.isEmpty) {
                          return const Card(
                            child: Padding(
                              padding: EdgeInsets.all(16),
                              child: Text(
                                'You have not adopted a tree yet. Request adoption of a public or your own tree.',
                              ),
                            ),
                          );
                        }
                        return Column(
                          children: adoptions
                              .map(
                                (a) => _MyAdoptionCard(
                                  adoption: a,
                                  treeLabel: treeLabel(a.treeId),
                                  campaignTitle: campaignTitle(a.campaignId),
                                  careTypes: _careTypes,
                                  onLogCare: () =>
                                      _logCareDialog(context, ref, a),
                                  onRelease: () =>
                                      _releaseAdoption(context, ref, a),
                                ),
                              )
                              .toList(),
                        );
                      },
                    ),
                  ],

                  const SizedBox(height: 40),
                ],
              ),
            ),
    );
  }
}

class _MyAdoptionCard extends ConsumerWidget {
  const _MyAdoptionCard({
    required this.adoption,
    required this.treeLabel,
    required this.campaignTitle,
    required this.careTypes,
    required this.onLogCare,
    required this.onRelease,
  });

  final TreeAdoption adoption;
  final String treeLabel;
  final String campaignTitle;
  final Map<String, String> careTypes;
  final VoidCallback onLogCare;
  final VoidCallback onRelease;

  Color _statusColor() {
    switch (adoption.status) {
      case 'approved':
      case 'active':
        return Colors.green;
      case 'rejected':
        return Colors.red;
      case 'cancelled':
        return Colors.grey;
      case 'completed':
        return Colors.blue;
      default:
        return Colors.orange;
    }
  }

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final careAsync = ref.watch(careLogsForAdoptionProvider(adoption.id));
    final canLogCare =
        adoption.status == 'approved' || adoption.status == 'active';

    return Card(
      child: Padding(
        padding: const EdgeInsets.all(12),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              children: [
                const Icon(Icons.spa, color: Colors.teal),
                const SizedBox(width: 8),
                Expanded(
                  child: Text(
                    treeLabel,
                    style: const TextStyle(fontWeight: FontWeight.w600),
                  ),
                ),
                Chip(
                  visualDensity: VisualDensity.compact,
                  label: Text(adoption.status.toUpperCase()),
                  labelStyle: TextStyle(
                    color: _statusColor(),
                    fontSize: 11,
                    fontWeight: FontWeight.bold,
                  ),
                ),
              ],
            ),
            const SizedBox(height: 4),
            Text(
              '$campaignTitle • Adopted ${AppFormatters.date(adoption.adoptedAt)}',
              style: Theme.of(context).textTheme.bodySmall,
            ),
            if (adoption.nextCareDue != null)
              Text(
                'Next care due: ${AppFormatters.date(adoption.nextCareDue!)}',
                style: Theme.of(context).textTheme.bodySmall,
              ),
            if ((adoption.rejectionReason ?? '').isNotEmpty)
              Text(
                'Reason: ${adoption.rejectionReason}',
                style: const TextStyle(color: Colors.red, fontSize: 12),
              ),
            const SizedBox(height: 6),
            careAsync.when(
              loading: () => const SizedBox.shrink(),
              error: (_, _) => const SizedBox.shrink(),
              data: (logs) {
                if (logs.isEmpty) return const SizedBox.shrink();
                return Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    const Divider(),
                    Text(
                      'Care history (${logs.length})',
                      style: Theme.of(context).textTheme.labelMedium,
                    ),
                    const SizedBox(height: 4),
                    ...logs
                        .take(4)
                        .map(
                          (l) => Row(
                            children: [
                              Icon(
                                l.status == 'verified'
                                    ? Icons.verified
                                    : l.status == 'rejected'
                                    ? Icons.close
                                    : Icons.schedule,
                                size: 14,
                                color: l.status == 'verified'
                                    ? Colors.green
                                    : l.status == 'rejected'
                                    ? Colors.red
                                    : Colors.orange,
                              ),
                              const SizedBox(width: 4),
                              Expanded(
                                child: Text(
                                  '${careTypes[l.careType] ?? l.careType} • '
                                  '${AppFormatters.date(l.performedAt)}'
                                  '${l.notes.isNotEmpty ? ' • ${l.notes}' : ''}',
                                  style: Theme.of(context).textTheme.bodySmall,
                                  maxLines: 2,
                                  overflow: TextOverflow.ellipsis,
                                ),
                              ),
                            ],
                          ),
                        ),
                  ],
                );
              },
            ),
            const SizedBox(height: 6),
            Row(
              mainAxisAlignment: MainAxisAlignment.end,
              children: [
                if (canLogCare)
                  FilledButton.tonalIcon(
                    onPressed: onLogCare,
                    icon: const Icon(Icons.water_drop, size: 16),
                    label: const Text('Log Care'),
                  ),
                if (canLogCare ||
                    adoption.status == 'pending' ||
                    adoption.status == 'rejected')
                  TextButton(
                    onPressed: onRelease,
                    child: const Text('Release'),
                  ),
              ],
            ),
          ],
        ),
      ),
    );
  }
}
