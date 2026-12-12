import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../core/utils/formatters.dart';
import '../../data/local/app_database.dart';
import '../../data/repositories/carbon_repository_workflows.dart';
import '../../domain/models/domain_enums.dart';
import '../providers/app_providers.dart';

/// Society Emissions, Net Carbon Footprint & Carbon Credit Projects Workspace.
class EmissionsAndProjectsScreen extends ConsumerStatefulWidget {
  const EmissionsAndProjectsScreen({super.key, this.initialTab = 0});

  final int initialTab;

  @override
  ConsumerState<EmissionsAndProjectsScreen> createState() =>
      _EmissionsAndProjectsScreenState();
}

class _EmissionsAndProjectsScreenState
    extends ConsumerState<EmissionsAndProjectsScreen>
    with SingleTickerProviderStateMixin {
  late final TabController _tabController;

  @override
  void initState() {
    super.initState();
    _tabController = TabController(
      length: 3,
      vsync: this,
      initialIndex: widget.initialTab.clamp(0, 2),
    );
  }

  @override
  void dispose() {
    _tabController.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final session = ref.watch(sessionProvider).value;

    return Scaffold(
      appBar: AppBar(
        title: const Text('Emissions, Net Footprint & Projects'),
        bottom: TabBar(
          controller: _tabController,
          isScrollable: true,
          labelColor: Colors.white,
          unselectedLabelColor: Colors.white70,
          indicatorColor: Colors.white,
          tabs: const [
            Tab(icon: Icon(Icons.co2), text: 'Society Emissions'),
            Tab(icon: Icon(Icons.workspace_premium), text: 'Carbon Projects'),
            Tab(icon: Icon(Icons.folder_copy), text: 'Documents'),
          ],
        ),
      ),
      body: session?.society == null && session?.role != UserRole.superAdmin
          ? const Center(
              child: Text('Join or select a housing society first.'),
            )
          : TabBarView(
              controller: _tabController,
              children: const [
                _EmissionsTab(),
                _CarbonProjectsTab(),
                _DocumentsTab(),
              ],
            ),
    );
  }
}

class _EmissionsTab extends ConsumerWidget {
  const _EmissionsTab();

  Future<void> _addEmissionDialog(BuildContext context, WidgetRef ref) async {
    final session = ref.read(sessionProvider).value;
    final society = session?.society;
    final user = session?.user;
    if (society == null || user == null) return;
    var category = EmissionCategory.electricity;
    final amountCtrl = TextEditingController(text: '1000');
    final factorCtrl = TextEditingController(
      text: category.defaultFactorKgPerUnit.toString(),
    );
    final notesCtrl = TextEditingController();
    final now = DateTime.now();

    try {
      await showDialog<void>(
        context: context,
        builder: (ctx) => StatefulBuilder(
          builder: (ctx, setLocal) => AlertDialog(
            title: const Text('Record Society Emission'),
            content: SingleChildScrollView(
              child: Column(
                mainAxisSize: MainAxisSize.min,
                children: [
                  DropdownButtonFormField<EmissionCategory>(
                    initialValue: category,
                    decoration: const InputDecoration(labelText: 'Source Category'),
                    items: EmissionCategory.values
                        .map((c) =>
                            DropdownMenuItem(value: c, child: Text(c.label)))
                        .toList(),
                    onChanged: (v) {
                      if (v == null) return;
                      setLocal(() {
                        category = v;
                        factorCtrl.text = v.defaultFactorKgPerUnit.toString();
                      });
                    },
                  ),
                  const SizedBox(height: 10),
                  TextField(
                    controller: amountCtrl,
                    keyboardType:
                        const TextInputType.numberWithOptions(decimal: true),
                    decoration: InputDecoration(
                      labelText: 'Activity Quantity (${category.defaultUnit})',
                    ),
                  ),
                  const SizedBox(height: 10),
                  TextField(
                    controller: factorCtrl,
                    keyboardType:
                        const TextInputType.numberWithOptions(decimal: true),
                    decoration: InputDecoration(
                      labelText:
                          'Emission Factor (kg CO₂e / ${category.defaultUnit})',
                    ),
                  ),
                  const SizedBox(height: 10),
                  TextField(
                    controller: notesCtrl,
                    maxLines: 2,
                    decoration: const InputDecoration(labelText: 'Source Notes'),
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
                  final amt = double.tryParse(amountCtrl.text.trim()) ?? 0;
                  final factor = double.tryParse(factorCtrl.text.trim()) ?? 0;
                  if (amt < 0 || factor < 0) return;
                  await ref.read(repositoryProvider).addEmissionRecord(
                        societyId: society.id,
                        periodYear: now.year,
                        periodMonth: now.month,
                        category: category,
                        activityAmount: amt,
                        emissionFactor: factor,
                        notes: notesCtrl.text,
                        recordedBy: user.id,
                      );
                  ref.read(refreshCounterProvider.notifier).bump();
                  if (ctx.mounted) Navigator.pop(ctx);
                },
                child: const Text('Save Emission'),
              ),
            ],
          ),
        ),
      );
    } finally {
      amountCtrl.dispose();
      factorCtrl.dispose();
      notesCtrl.dispose();
    }
  }

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final session = ref.watch(sessionProvider).value;
    final emissionsAsync = ref.watch(emissionsProvider);
    final footprintAsync = ref.watch(netFootprintProvider);
    final canWrite = session?.role.canManageEmissions ?? false;

    return ListView(
      padding: const EdgeInsets.all(16),
      children: [
        footprintAsync.when(
          loading: () => const SizedBox.shrink(),
          error: (e, _) => Text('Error: $e'),
          data: (fp) {
            if (fp == null) return const SizedBox.shrink();
            return Card(
              child: Padding(
                padding: const EdgeInsets.all(16),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      'Net Carbon Footprint Balance',
                      style: Theme.of(context)
                          .textTheme
                          .titleMedium
                          ?.copyWith(fontWeight: FontWeight.bold),
                    ),
                    const SizedBox(height: 10),
                    Row(
                      children: [
                        Expanded(
                          child: _FootprintBox(
                            label: 'Society Emissions',
                            value: AppFormatters.tonnes(fp.annualEmissionsTonnes),
                            color: Colors.deepOrange,
                          ),
                        ),
                        const SizedBox(width: 8),
                        Expanded(
                          child: _FootprintBox(
                            label: 'Tree Sequestration/yr',
                            value: AppFormatters.tonnes(
                                fp.annualSequestrationTonnes),
                            color: Colors.green,
                          ),
                        ),
                        const SizedBox(width: 8),
                        Expanded(
                          child: _FootprintBox(
                            label: fp.isCarbonNegative
                                ? 'Net Carbon Sink'
                                : 'Net Footprint',
                            value:
                                '${fp.netEmissionsTonnes.toStringAsFixed(2)} t',
                            color: fp.isCarbonNegative
                                ? Colors.teal
                                : Colors.amber.shade900,
                          ),
                        ),
                      ],
                    ),
                  ],
                ),
              ),
            );
          },
        ),
        const SizedBox(height: 10),
        Row(
          children: [
            const Expanded(
              child: Text(
                'Scope 1/2/3 Operational Emissions (Electricity, Generators, Waste, Fleet)',
              ),
            ),
            if (canWrite)
              FilledButton.icon(
                onPressed: () => _addEmissionDialog(context, ref),
                icon: const Icon(Icons.add),
                label: const Text('Add Emission'),
              ),
          ],
        ),
        const SizedBox(height: 8),
        emissionsAsync.when(
          loading: () => const Center(child: CircularProgressIndicator()),
          error: (e, _) => Text('Error: $e'),
          data: (records) {
            if (records.isEmpty) {
              return const Card(
                child: Padding(
                  padding: EdgeInsets.all(16),
                  child: Text('No society emissions recorded yet.'),
                ),
              );
            }
            return Column(
              children: records.map((r) {
                final cat = EmissionCategory.fromDb(r.category);
                return Card(
                  child: ListTile(
                    leading: const Icon(Icons.factory_outlined,
                        color: Colors.deepOrange),
                    title: Text('${cat.label} (${r.periodYear}-${r.periodMonth.toString().padLeft(2, '0')})'),
                    subtitle: Text(
                      '${r.activityAmount.toStringAsFixed(1)} ${r.activityUnit} × ${r.emissionFactor} factor'
                      '${r.notes.isNotEmpty ? '\n${r.notes}' : ''}',
                    ),
                    trailing: Text(
                      AppFormatters.kg(r.co2eKg),
                      style: const TextStyle(fontWeight: FontWeight.bold),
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

class _FootprintBox extends StatelessWidget {
  const _FootprintBox({
    required this.label,
    required this.value,
    required this.color,
  });

  final String label;
  final String value;
  final Color color;

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.all(10),
      decoration: BoxDecoration(
        color: color.withValues(alpha: 0.10),
        borderRadius: BorderRadius.circular(10),
        border: Border.all(color: color.withValues(alpha: 0.35)),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(label, style: Theme.of(context).textTheme.bodySmall),
          const SizedBox(height: 4),
          Text(
            value,
            style: Theme.of(context)
                .textTheme
                .titleSmall
                ?.copyWith(fontWeight: FontWeight.bold, color: color),
          ),
        ],
      ),
    );
  }
}

class _CarbonProjectsTab extends ConsumerStatefulWidget {
  const _CarbonProjectsTab();

  @override
  ConsumerState<_CarbonProjectsTab> createState() =>
      _CarbonProjectsTabState();
}

class _CarbonProjectsTabState extends ConsumerState<_CarbonProjectsTab> {
  /// 'all' | 'verified' | 'under_verification' | 'listed' | 'in_progress' | 'rejected'
  String _statusFilter = 'all';
  String? _ownerFilter;
  String? _societyFilter;

  bool _matchesStatus(CarbonProject p, Set<String> listedProjectIds) {
    final status = CarbonProjectStatus.fromDb(p.status);
    final isListed = status == CarbonProjectStatus.listedForSale ||
        listedProjectIds.contains(p.id);
    switch (_statusFilter) {
      case 'verified':
        return !isListed &&
            (p.isOfficiallyVerified ||
                status == CarbonProjectStatus.verified ||
                status == CarbonProjectStatus.creditsIssued ||
                status == CarbonProjectStatus.completed);
      case 'under_verification':
        return status == CarbonProjectStatus.underVerification ||
            status == CarbonProjectStatus.submittedForValidation ||
            status == CarbonProjectStatus.validated;
      case 'listed':
        return isListed;
      case 'in_progress':
        return status == CarbonProjectStatus.draft ||
            status == CarbonProjectStatus.underReview ||
            status == CarbonProjectStatus.documentationRequired;
      case 'rejected':
        return status == CarbonProjectStatus.rejected;
      default:
        return true;
    }
  }

  static const _statusFilters = [
    ('all', 'All'),
    ('verified', 'Verified'),
    ('under_verification', 'Under Verification'),
    ('listed', 'Listed for Sale'),
    ('in_progress', 'In Preparation'),
    ('rejected', 'Rejected'),
  ];

  Future<void> _createProjectDialog(
      BuildContext context, WidgetRef ref) async {
    final session = ref.read(sessionProvider).value;
    final society = session?.society;
    final user = session?.user;
    if (society == null || user == null) return;
    final titleCtrl = TextEditingController();
    final boundaryCtrl = TextEditingController();
    final estCtrl = TextEditingController(text: '50');
    final priceCtrl = TextEditingController(text: '18');
    final baselineCtrl = TextEditingController();
    final monitorCtrl = TextEditingController();

    try {
      await showDialog<void>(
        context: context,
        builder: (ctx) => AlertDialog(
          title: const Text('Submit Carbon Credit Project Proposal'),
          content: SingleChildScrollView(
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                TextField(
                  controller: titleCtrl,
                  decoration: const InputDecoration(labelText: 'Project Title *'),
                ),
                const SizedBox(height: 8),
                TextField(
                  controller: boundaryCtrl,
                  decoration: const InputDecoration(
                      labelText: 'Geographic Boundary & Blocks'),
                ),
                const SizedBox(height: 8),
                Row(
                  children: [
                    Expanded(
                      child: TextField(
                        controller: estCtrl,
                        keyboardType: const TextInputType.numberWithOptions(
                            decimal: true),
                        decoration:
                            const InputDecoration(labelText: 'Est. tCO₂e'),
                      ),
                    ),
                    const SizedBox(width: 8),
                    Expanded(
                      child: TextField(
                        controller: priceCtrl,
                        keyboardType: const TextInputType.numberWithOptions(
                            decimal: true),
                        decoration:
                            const InputDecoration(labelText: 'Target \$/t'),
                      ),
                    ),
                  ],
                ),
                const SizedBox(height: 8),
                TextField(
                  controller: baselineCtrl,
                  maxLines: 2,
                  decoration: const InputDecoration(
                      labelText: 'Baseline & Additionality Notes'),
                ),
                const SizedBox(height: 8),
                TextField(
                  controller: monitorCtrl,
                  maxLines: 2,
                  decoration:
                      const InputDecoration(labelText: 'Monitoring Plan'),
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
                await ref.read(repositoryProvider).createCarbonProject(
                      societyId: society.id,
                      title: titleCtrl.text,
                      locationBoundary: boundaryCtrl.text,
                      baselineSummary: baselineCtrl.text,
                      monitoringPlan: monitorCtrl.text,
                      vintageYear: DateTime.now().year,
                      estimatedTonnes: double.tryParse(estCtrl.text) ?? 50,
                      pricePerCreditUsd: double.tryParse(priceCtrl.text) ?? 18,
                      createdBy: user.id,
                    );
                ref.read(refreshCounterProvider.notifier).bump();
                if (ctx.mounted) Navigator.pop(ctx);
              },
              child: const Text('Submit Proposal'),
            ),
          ],
        ),
      );
    } finally {
      titleCtrl.dispose();
      boundaryCtrl.dispose();
      estCtrl.dispose();
      priceCtrl.dispose();
      baselineCtrl.dispose();
      monitorCtrl.dispose();
    }
  }

  Future<void> _verifyAndListDialog(
    BuildContext context,
    WidgetRef ref,
    CarbonProject project,
  ) async {
    final user = ref.read(sessionProvider).value?.user;
    if (user == null) return;
    final verifierCtrl =
        TextEditingController(text: 'Independent Third-Party Auditor');
    final standardCtrl =
        TextEditingController(text: 'Independent Verification Standard');
    final tonnesCtrl =
        TextEditingController(text: project.estimatedTonnes.toStringAsFixed(1));
    final priceCtrl =
        TextEditingController(text: project.pricePerCreditUsd.toStringAsFixed(2));
    var listImmediately = true;

    try {
      await showDialog<void>(
        context: context,
        builder: (ctx) => StatefulBuilder(
          builder: (ctx, setLocal) => AlertDialog(
            title: Text('Verify & Issue Credits: ${project.title}'),
            content: SingleChildScrollView(
              child: Column(
                mainAxisSize: MainAxisSize.min,
                children: [
                  TextField(
                    controller: verifierCtrl,
                    decoration: const InputDecoration(labelText: 'Verifier Body'),
                  ),
                  const SizedBox(height: 8),
                  TextField(
                    controller: standardCtrl,
                    decoration: const InputDecoration(
                        labelText: 'Carbon Standard (e.g. Verra VCS, Gold Standard)'),
                  ),
                  const SizedBox(height: 8),
                  TextField(
                    controller: tonnesCtrl,
                    keyboardType:
                        const TextInputType.numberWithOptions(decimal: true),
                    decoration:
                        const InputDecoration(labelText: 'Verified Credits (tCO₂e)'),
                  ),
                  const SizedBox(height: 8),
                  TextField(
                    controller: priceCtrl,
                    keyboardType:
                        const TextInputType.numberWithOptions(decimal: true),
                    decoration:
                        const InputDecoration(labelText: 'Price per Credit (USD)'),
                  ),
                  CheckboxListTile(
                    value: listImmediately,
                    contentPadding: EdgeInsets.zero,
                    title: const Text('Publish to Marketplace immediately'),
                    onChanged: (v) =>
                        setLocal(() => listImmediately = v ?? true),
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
                  final verifiedTonnes =
                      double.tryParse(tonnesCtrl.text.trim()) ?? 0;
                  final price = double.tryParse(priceCtrl.text.trim()) ?? 15;
                  if (verifiedTonnes <= 0) return;

                  final repo = ref.read(repositoryProvider);
                  await repo.verifyAndIssueCredits(
                    projectId: project.id,
                    verifierName: verifierCtrl.text,
                    standardName: standardCtrl.text,
                    verifiedTonnes: verifiedTonnes,
                    actorId: user.id,
                  );
                  if (listImmediately) {
                    await repo.createMarketplaceListing(
                      projectId: project.id,
                      creditsToList: verifiedTonnes,
                      pricePerCreditUsd: price,
                      actorId: user.id,
                    );
                  }
                  ref.read(refreshCounterProvider.notifier).bump();
                  if (ctx.mounted) Navigator.pop(ctx);
                },
                child: const Text('Issue Credits'),
              ),
            ],
          ),
        ),
      );
    } finally {
      verifierCtrl.dispose();
      standardCtrl.dispose();
      tonnesCtrl.dispose();
      priceCtrl.dispose();
    }
  }

  @override
  Widget build(BuildContext context) {
    final session = ref.watch(sessionProvider).value;
    final projectsAsync = ref.watch(carbonProjectsProvider);
    final listingsAsync = ref.watch(marketplaceListingsProvider);
    final usersAsync = ref.watch(allUsersProvider);
    final societiesAsync = ref.watch(allSocietiesProvider);
    final canPropose = session?.role.canManageProjects ?? false;
    final canVerify = session?.role == UserRole.superAdmin ||
        session?.role == UserRole.societyAdmin;

    return ListView(
      padding: const EdgeInsets.all(16),
      children: [
        Card(
          color: Colors.amber.withValues(alpha: 0.12),
          child: const ListTile(
            leading: Icon(Icons.info_outline, color: Colors.amber),
            title: Text('Estimation vs. Verified Carbon Credits'),
            subtitle: Text(
              'Only projects with independent third-party verification and issued serials can be listed on the marketplace.',
            ),
          ),
        ),
        const SizedBox(height: 8),
        if (canPropose && session?.society != null)
          Align(
            alignment: Alignment.centerRight,
            child: FilledButton.icon(
              onPressed: () => _createProjectDialog(context, ref),
              icon: const Icon(Icons.add),
              label: const Text('New Project Proposal'),
            ),
          ),
        const SizedBox(height: 8),
        projectsAsync.when(
          loading: () => const Center(child: CircularProgressIndicator()),
          error: (e, _) => Text('Error: $e'),
          data: (allProjects) {
            final listedIds = <String>{
              for (final l in (listingsAsync.value ?? const []))
                if (l.status == 'active') l.projectId,
            };
            final userNames = {
              for (final u in (usersAsync.value ?? const [])) u.id: u.name,
            };
            final societyNames = {
              for (final s in (societiesAsync.value ?? const []))
                s.id: s.name,
            };

            var projects = allProjects
                .where((p) => _matchesStatus(p, listedIds))
                .toList();
            if (_ownerFilter != null) {
              projects =
                  projects.where((p) => p.createdBy == _ownerFilter).toList();
            }
            if (_societyFilter != null) {
              projects = projects
                  .where((p) => p.societyId == _societyFilter)
                  .toList();
            }

            // Owners/societies actually present in this list.
            final ownerIds = allProjects.map((p) => p.createdBy).toSet();
            final societyIds = allProjects.map((p) => p.societyId).toSet();

            return Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Card(
                  child: Padding(
                    padding: const EdgeInsets.fromLTRB(12, 8, 12, 12),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Wrap(
                          spacing: 6,
                          runSpacing: 4,
                          children: [
                            for (final (key, label) in _statusFilters)
                              ChoiceChip(
                                label: Text(label),
                                selected: _statusFilter == key,
                                visualDensity: VisualDensity.compact,
                                onSelected: (_) =>
                                    setState(() => _statusFilter = key),
                              ),
                          ],
                        ),
                        const SizedBox(height: 8),
                        Wrap(
                          spacing: 12,
                          runSpacing: 8,
                          crossAxisAlignment: WrapCrossAlignment.center,
                          children: [
                            if (ownerIds.length > 1)
                              DropdownButton<String?>(
                                value: _ownerFilter,
                                hint: const Text('All owners'),
                                underline: const SizedBox.shrink(),
                                items: [
                                  const DropdownMenuItem<String?>(
                                    value: null,
                                    child: Text('All owners'),
                                  ),
                                  for (final id in ownerIds)
                                    DropdownMenuItem<String?>(
                                      value: id,
                                      child: Text(
                                        userNames[id] ?? 'Unknown user',
                                        overflow: TextOverflow.ellipsis,
                                      ),
                                    ),
                                ],
                                onChanged: (v) =>
                                    setState(() => _ownerFilter = v),
                              ),
                            if (societyIds.length > 1)
                              DropdownButton<String?>(
                                value: _societyFilter,
                                hint: const Text('All societies'),
                                underline: const SizedBox.shrink(),
                                items: [
                                  const DropdownMenuItem<String?>(
                                    value: null,
                                    child: Text('All societies'),
                                  ),
                                  for (final id in societyIds)
                                    DropdownMenuItem<String?>(
                                      value: id,
                                      child: Text(
                                        societyNames[id] ?? 'Unknown society',
                                        overflow: TextOverflow.ellipsis,
                                      ),
                                    ),
                                ],
                                onChanged: (v) =>
                                    setState(() => _societyFilter = v),
                              ),
                            Text(
                              'Showing ${projects.length} of ${allProjects.length}',
                              style: Theme.of(context).textTheme.bodySmall,
                            ),
                          ],
                        ),
                      ],
                    ),
                  ),
                ),
                const SizedBox(height: 8),
                if (projects.isEmpty)
                  const Card(
                    child: Padding(
                      padding: EdgeInsets.all(16),
                      child: Text('No projects match the selected filters.'),
                    ),
                  )
                else
                  ...projects.map((p) {
                final status = CarbonProjectStatus.fromDb(p.status);
                return Card(
                  child: Padding(
                    padding: const EdgeInsets.all(16),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Row(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Icon(
                              p.isOfficiallyVerified
                                  ? Icons.verified
                                  : Icons.hourglass_top,
                              color: p.isOfficiallyVerified
                                  ? Colors.green
                                  : Colors.orange,
                            ),
                            const SizedBox(width: 8),
                            Expanded(
                              child: Text(
                                p.title,
                                style: Theme.of(context)
                                    .textTheme
                                    .titleMedium
                                    ?.copyWith(fontWeight: FontWeight.bold),
                              ),
                            ),
                          ],
                        ),
                        const SizedBox(height: 6),
                        Wrap(
                          spacing: 6,
                          runSpacing: 4,
                          children: [
                            if (p.isDemoData)
                              const Chip(
                                visualDensity: VisualDensity.compact,
                                label: Text('DEMO DATA'),
                              ),
                            Chip(
                              visualDensity: VisualDensity.compact,
                              label: Text(status.label),
                            ),
                          ],
                        ),
                        const SizedBox(height: 6),
                        Text(
                          'Vintage ${p.vintageYear} • Standard: ${p.registryName}\n'
                          'Estimated Potential: ${p.estimatedTonnes.toStringAsFixed(1)} tCO₂e • '
                          'Officially Issued Available: ${p.availableCredits.toStringAsFixed(1)} tCO₂e',
                        ),
                        Text(
                          'Owner: ${userNames[p.createdBy] ?? '—'} • Society: ${societyNames[p.societyId] ?? '—'}',
                          style: Theme.of(context).textTheme.bodySmall,
                        ),
                        if (canVerify) ...[
                          const SizedBox(height: 8),
                          Wrap(
                            spacing: 8,
                            runSpacing: 6,
                            alignment: WrapAlignment.end,
                            children: [
                              PopupMenuButton<CarbonProjectStatus>(
                                onSelected: (next) async {
                                  await ref
                                      .read(repositoryProvider)
                                      .updateCarbonProjectStatus(
                                        projectId: p.id,
                                        status: next,
                                        actorId: session!.user!.id,
                                      );
                                  ref
                                      .read(refreshCounterProvider.notifier)
                                      .bump();
                                },
                                itemBuilder: (_) => CarbonProjectStatus.values
                                    .map((st) => PopupMenuItem(
                                          value: st,
                                          child: Text('Stage: ${st.label}'),
                                        ))
                                    .toList(),
                                child: const Chip(
                                  avatar: Icon(Icons.swap_horiz, size: 16),
                                  label: Text('Advance Lifecycle'),
                                ),
                              ),
                              if (!p.isOfficiallyVerified)
                                FilledButton.icon(
                                  onPressed: () =>
                                      _verifyAndListDialog(context, ref, p),
                                  icon: const Icon(Icons.verified_user),
                                  label: const Text('Verify & Issue Credits'),
                                ),
                            ],
                          ),
                        ],
                      ],
                    ),
                  ),
                );
              }),
              ],
            );
          },
        ),
      ],
    );
  }
}

class _DocumentsTab extends ConsumerWidget {
  const _DocumentsTab();

  Future<void> _addDocDialog(BuildContext context, WidgetRef ref) async {
    final session = ref.read(sessionProvider).value;
    final user = session?.user;
    if (user == null) return;
    final titleCtrl = TextEditingController();
    final urlCtrl = TextEditingController();
    var docType = 'land_ownership';

    try {
      await showDialog<void>(
        context: context,
        builder: (ctx) => StatefulBuilder(
          builder: (ctx, setLocal) => AlertDialog(
            title: const Text('Attach Project / Society Document'),
            content: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                TextField(
                  controller: titleCtrl,
                  decoration: const InputDecoration(labelText: 'Document Title *'),
                ),
                const SizedBox(height: 8),
                DropdownButtonFormField<String>(
                  initialValue: docType,
                  decoration: const InputDecoration(labelText: 'Document Type'),
                  items: const [
                    DropdownMenuItem(
                        value: 'land_ownership',
                        child: Text('Society Land / Boundary Proof')),
                    DropdownMenuItem(
                        value: 'verification_report',
                        child: Text('Third-Party Verification Report')),
                    DropdownMenuItem(
                        value: 'monitoring_log',
                        child: Text('Annual Monitoring Evidence')),
                    DropdownMenuItem(
                        value: 'audit_certificate',
                        child: Text('Carbon Registry Certificate')),
                  ],
                  onChanged: (v) => setLocal(() => docType = v ?? docType),
                ),
                const SizedBox(height: 8),
                TextField(
                  controller: urlCtrl,
                  decoration: const InputDecoration(
                    labelText: 'Document Reference / File URL *',
                    hintText: 'https://... or doc://registry-ref',
                  ),
                ),
              ],
            ),
            actions: [
              TextButton(
                  onPressed: () => Navigator.pop(ctx),
                  child: const Text('Cancel')),
              FilledButton(
                onPressed: () async {
                  if (titleCtrl.text.trim().isEmpty ||
                      urlCtrl.text.trim().isEmpty) {
                    return;
                  }
                  await ref.read(repositoryProvider).addDocument(
                        societyId: session?.society?.id,
                        title: titleCtrl.text,
                        docType: docType,
                        fileUrl: urlCtrl.text,
                        uploadedBy: user.id,
                      );
                  ref.read(refreshCounterProvider.notifier).bump();
                  if (ctx.mounted) Navigator.pop(ctx);
                },
                child: const Text('Attach'),
              ),
            ],
          ),
        ),
      );
    } finally {
      titleCtrl.dispose();
      urlCtrl.dispose();
    }
  }

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final session = ref.watch(sessionProvider).value;
    final docsAsync = ref.watch(documentsProvider);
    final canUpload = session?.role.canManageProjects ?? false;

    return Column(
      children: [
        Padding(
          padding: const EdgeInsets.fromLTRB(16, 12, 16, 4),
          child: Row(
            children: [
              const Expanded(
                child: Text('Society land approvals, verification audits & project evidence'),
              ),
              if (canUpload)
                FilledButton.icon(
                  onPressed: () => _addDocDialog(context, ref),
                  icon: const Icon(Icons.upload_file),
                  label: const Text('Attach Doc'),
                ),
            ],
          ),
        ),
        Expanded(
          child: docsAsync.when(
            loading: () => const Center(child: CircularProgressIndicator()),
            error: (e, _) => Text('Error: $e'),
            data: (docs) {
              if (docs.isEmpty) {
                return const Center(child: Text('No documents attached yet.'));
              }
              return ListView.builder(
                padding: const EdgeInsets.all(16),
                itemCount: docs.length,
                itemBuilder: (context, index) {
                  final d = docs[index];
                  return Card(
                    child: ListTile(
                      leading: const Icon(Icons.description_outlined),
                      title: Text(d.title),
                      subtitle: Text('${d.docType} • ${d.fileUrl}'),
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
