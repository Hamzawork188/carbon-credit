import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../core/utils/formatters.dart';
import '../../data/local/app_database.dart';
import '../../data/repositories/carbon_repository_workflows.dart';
import '../../domain/models/domain_enums.dart';
import '../providers/app_providers.dart';

/// Plantation Campaigns & Tree Adoptions workspace for Residents, Officers, and Society Admins.
class CampaignsScreen extends ConsumerWidget {
  const CampaignsScreen({super.key});

  Future<void> _createCampaignDialog(BuildContext context, WidgetRef ref) async {
    final session = ref.read(sessionProvider).value;
    final society = session?.society;
    final user = session?.user;
    if (society == null || user == null) return;

    final titleCtrl = TextEditingController();
    final descCtrl = TextEditingController();
    final targetCtrl = TextEditingController(text: '200');
    final plantedCtrl = TextEditingController(text: '0');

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
                  decoration: const InputDecoration(labelText: 'Campaign Title *'),
                ),
                const SizedBox(height: 10),
                TextField(
                  controller: descCtrl,
                  maxLines: 2,
                  decoration: const InputDecoration(labelText: 'Description'),
                ),
                const SizedBox(height: 10),
                Row(
                  children: [
                    Expanded(
                      child: TextField(
                        controller: targetCtrl,
                        keyboardType: TextInputType.number,
                        decoration:
                            const InputDecoration(labelText: 'Target Trees'),
                      ),
                    ),
                    const SizedBox(width: 8),
                    Expanded(
                      child: TextField(
                        controller: plantedCtrl,
                        keyboardType: TextInputType.number,
                        decoration:
                            const InputDecoration(labelText: 'Planted So Far'),
                      ),
                    ),
                  ],
                ),
              ],
            ),
          ),
          actions: [
            TextButton(
                onPressed: () => Navigator.pop(ctx),
                child: const Text('Cancel')),
            FilledButton(
              onPressed: () async {
                if (titleCtrl.text.trim().isEmpty) return;
                await ref.read(repositoryProvider).createCampaign(
                      societyId: society.id,
                      title: titleCtrl.text,
                      description: descCtrl.text,
                      targetTrees: int.tryParse(targetCtrl.text.trim()) ?? 100,
                      plantedTrees: int.tryParse(plantedCtrl.text.trim()) ?? 0,
                      startDate: DateTime.now(),
                      endDate: DateTime.now().add(const Duration(days: 60)),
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
      targetCtrl.dispose();
      plantedCtrl.dispose();
    }
  }

  Future<void> _adoptTreeDialog(
    BuildContext context,
    WidgetRef ref,
    PlantationCampaign? campaign,
  ) async {
    final session = ref.read(sessionProvider).value;
    final society = session?.society;
    final user = session?.user;
    if (society == null || user == null) return;
    final trees = await ref.read(societyTreesProvider.future);
    if (!context.mounted) return;

    if (trees.isEmpty) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text('No registered trees available to adopt yet.')),
      );
      return;
    }

    var selectedTreeId = trees.first.id;
    final notesCtrl = TextEditingController();

    try {
      await showDialog<void>(
        context: context,
        builder: (ctx) => StatefulBuilder(
          builder: (ctx, setLocal) => AlertDialog(
            title: Text(
              campaign != null
                  ? 'Participate & Adopt Tree (${campaign.title})'
                  : 'Adopt a Society Tree',
            ),
            content: SingleChildScrollView(
              child: Column(
                mainAxisSize: MainAxisSize.min,
                children: [
                  DropdownButtonFormField<String>(
                    initialValue: selectedTreeId,
                    decoration: const InputDecoration(labelText: 'Choose Tree'),
                    items: trees
                        .map((t) => DropdownMenuItem(
                              value: t.id,
                              child: Text('${t.label} (${t.speciesId})'),
                            ))
                        .toList(),
                    onChanged: (v) =>
                        setLocal(() => selectedTreeId = v ?? selectedTreeId),
                  ),
                  const SizedBox(height: 10),
                  TextField(
                    controller: notesCtrl,
                    maxLines: 2,
                    decoration: const InputDecoration(
                        labelText: 'Stewardship Pledge / Notes'),
                  ),
                ],
              ),
            ),
            actions: [
              TextButton(
                  onPressed: () => Navigator.pop(ctx),
                  child: const Text('Cancel')),
              FilledButton(
                onPressed: () async {
                  await ref.read(repositoryProvider).adoptTree(
                        treeId: selectedTreeId,
                        societyId: society.id,
                        userId: user.id,
                        campaignId: campaign?.id,
                        notes: notesCtrl.text,
                      );
                  ref.read(refreshCounterProvider.notifier).bump();
                  if (ctx.mounted) Navigator.pop(ctx);
                  if (context.mounted) {
                    ScaffoldMessenger.of(context).showSnackBar(
                      const SnackBar(
                        content: Text('Tree adoption recorded! Thank you for stewarding this tree.'),
                      ),
                    );
                  }
                },
                child: const Text('Adopt Tree'),
              ),
            ],
          ),
        ),
      );
    } finally {
      notesCtrl.dispose();
    }
  }

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final session = ref.watch(sessionProvider).value;
    final campaignsAsync = ref.watch(campaignsProvider);
    final adoptionsAsync = ref.watch(adoptionsProvider);
    final canCreate = session?.role.canVerifyTrees ?? false;

    return Scaffold(
      appBar: AppBar(
        title: const Text('Plantation Campaigns & Adoptions'),
        actions: [
          if (canCreate && session?.society != null)
            IconButton(
              tooltip: 'New Campaign',
              onPressed: () => _createCampaignDialog(context, ref),
              icon: const Icon(Icons.add_circle_outline),
            ),
        ],
      ),
      body: session?.society == null
          ? const Center(child: Text('Join or select a housing society first.'))
          : ListView(
              padding: const EdgeInsets.all(16),
              children: [
                Row(
                  children: [
                    Expanded(
                      child: Text(
                        'Active Society Drives',
                        style: Theme.of(context)
                            .textTheme
                            .titleMedium
                            ?.copyWith(fontWeight: FontWeight.bold),
                      ),
                    ),
                    OutlinedButton.icon(
                      onPressed: () => _adoptTreeDialog(context, ref, null),
                      icon: const Icon(Icons.volunteer_activism),
                      label: const Text('Adopt a Tree'),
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
                          child: Text('No plantation campaigns launched yet.'),
                        ),
                      );
                    }
                    return Column(
                      children: campaigns.map((c) {
                        final ratio = c.targetTrees > 0
                            ? (c.plantedTrees / c.targetTrees).clamp(0.0, 1.0)
                            : 0.0;
                        return Card(
                          child: Padding(
                            padding: const EdgeInsets.all(16),
                            child: Column(
                              crossAxisAlignment: CrossAxisAlignment.start,
                              children: [
                                Row(
                                  children: [
                                    const Icon(Icons.forest,
                                        color: Colors.green),
                                    const SizedBox(width: 8),
                                    Expanded(
                                      child: Text(
                                        c.title,
                                        style: Theme.of(context)
                                            .textTheme
                                            .titleMedium
                                            ?.copyWith(
                                                fontWeight: FontWeight.bold),
                                      ),
                                    ),
                                    Chip(
                                      label: Text(
                                        CampaignStatus.fromDb(c.status).label,
                                      ),
                                    ),
                                  ],
                                ),
                                if (c.description.isNotEmpty) ...[
                                  const SizedBox(height: 6),
                                  Text(c.description),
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
                                      '${c.plantedTrees} / ${c.targetTrees} trees planted',
                                      style: Theme.of(context)
                                          .textTheme
                                          .bodySmall,
                                    ),
                                    Text(
                                      'Ends ${AppFormatters.date(c.endDate)}',
                                      style: Theme.of(context)
                                          .textTheme
                                          .bodySmall,
                                    ),
                                  ],
                                ),
                                const SizedBox(height: 8),
                                Align(
                                  alignment: Alignment.centerRight,
                                  child: TextButton.icon(
                                    onPressed: () =>
                                        _adoptTreeDialog(context, ref, c),
                                    icon: const Icon(Icons.favorite_border),
                                    label: const Text('Adopt Tree in Drive'),
                                  ),
                                ),
                              ],
                            ),
                          ),
                        );
                      }).toList(),
                    );
                  },
                ),
                const SizedBox(height: 16),
                Text(
                  'Tree Adoptions (${adoptionsAsync.value?.length ?? 0})',
                  style: Theme.of(context)
                      .textTheme
                      .titleMedium
                      ?.copyWith(fontWeight: FontWeight.bold),
                ),
                const SizedBox(height: 6),
                adoptionsAsync.when(
                  loading: () => const SizedBox.shrink(),
                  error: (e, _) => Text('Error: $e'),
                  data: (adoptions) {
                    if (adoptions.isEmpty) {
                      return const Card(
                        child: Padding(
                          padding: EdgeInsets.all(16),
                          child: Text('No trees adopted yet.'),
                        ),
                      );
                    }
                    return Column(
                      children: adoptions
                          .map(
                            (a) => Card(
                              child: ListTile(
                                leading: const Icon(Icons.spa, color: Colors.teal),
                                title: Text('Tree ID: ${a.treeId.substring(0, 8)}...'),
                                subtitle: Text(
                                  'Adopted ${AppFormatters.date(a.adoptedAt)}'
                                  '${a.notes.isNotEmpty ? ' • ${a.notes}' : ''}',
                                ),
                              ),
                            ),
                          )
                          .toList(),
                    );
                  },
                ),
              ],
            ),
    );
  }
}
