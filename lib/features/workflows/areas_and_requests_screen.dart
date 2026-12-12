import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../core/utils/formatters.dart';
import '../../data/local/app_database.dart';
import '../../data/repositories/carbon_repository_workflows.dart';
import '../../domain/models/domain_enums.dart';
import '../providers/app_providers.dart';

/// Unified workspace for:
/// 1. Society Parks & Green Areas (Public Spaces)
/// 2. Tree Registration Requests & Officer Verification Workflow
/// 3. Tree Health & Field Inspections
/// 4. Resident Environmental Complaints & Issue Resolution
class AreasAndRequestsScreen extends ConsumerStatefulWidget {
  const AreasAndRequestsScreen({super.key, this.initialTab = 0});

  final int initialTab;

  @override
  ConsumerState<AreasAndRequestsScreen> createState() =>
      _AreasAndRequestsScreenState();
}

class _AreasAndRequestsScreenState extends ConsumerState<AreasAndRequestsScreen> {
  @override
  Widget build(BuildContext context) {
    final session = ref.watch(sessionProvider).value;
    final society = session?.society;
    final isStaff = session?.role.canVerifyTrees ?? false;

    // Residents / commercial members only see their own requests and their own
    // complaints. Society-wide area and inspection lists stay staff-only.
    final tabs = isStaff
        ? const [
            Tab(icon: Icon(Icons.assignment_turned_in), text: 'Tree Requests'),
            Tab(icon: Icon(Icons.nature_people), text: 'Parks & Areas'),
            Tab(
              icon: Icon(Icons.medical_services_outlined),
              text: 'Inspections',
            ),
            Tab(icon: Icon(Icons.report_problem_outlined), text: 'Complaints'),
          ]
        : const [
            Tab(icon: Icon(Icons.assignment_turned_in), text: 'My Requests'),
            Tab(icon: Icon(Icons.report_problem_outlined), text: 'My Complaints'),
          ];

    final views = isStaff
        ? const <Widget>[
            _TreeRequestsTab(),
            _SocietyAreasTab(),
            _InspectionsTab(),
            _ComplaintsTab(),
          ]
        : const <Widget>[
            _TreeRequestsTab(),
            _ComplaintsTab(),
          ];

    final initial = widget.initialTab.clamp(0, tabs.length - 1);

    return DefaultTabController(
      length: tabs.length,
      initialIndex: initial,
      child: Scaffold(
        appBar: AppBar(
          title: const Text('Green Areas & Field Workflows'),
          bottom: TabBar(
            isScrollable: true,
            labelColor: Colors.white,
            unselectedLabelColor: Colors.white70,
            indicatorColor: Colors.white,
            tabs: tabs,
          ),
        ),
        body: society == null
            ? const Center(
                child: Padding(
                  padding: EdgeInsets.all(24),
                  child: Text('Join or select a housing society first.'),
                ),
              )
            : TabBarView(children: views),
      ),
    );
  }
}

class _TreeRequestsTab extends ConsumerWidget {
  const _TreeRequestsTab();

  Future<void> _submitRequestDialog(BuildContext context, WidgetRef ref) async {
    final session = ref.read(sessionProvider).value;
    final society = session?.society;
    final user = session?.user;
    if (society == null || user == null) return;
    final speciesList = await ref.read(speciesListProvider.future);
    final allHouses = await ref.read(myHousesProvider.future);
    final houses = allHouses
        .where((h) => h.verificationStatus == HouseVerificationStatus.approved)
        .toList();
    final areas = await ref.read(societyAreasProvider.future);
    if (!context.mounted) return;
    if ((session?.role.isResidentLike ?? false) && houses.isEmpty) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(
          content: Text(
            'Your unit must be approved by Group / Estate Admin before you can submit a tree request.',
          ),
        ),
      );
      return;
    }

    final labelCtrl = TextEditingController();
    final circCtrl = TextEditingController(text: '45');
    final heightCtrl = TextEditingController(text: '5.5');
    final notesCtrl = TextEditingController();
    var selectedSpecies = speciesList.isNotEmpty ? speciesList.first.id : 'neem';
    var ownership = TreeOwnershipType.privateResident;
    String? selectedHouseId = houses.isNotEmpty ? houses.first.houseId : null;
    String? selectedAreaId = areas.isNotEmpty ? areas.first.id : null;

    try {
      await showDialog<void>(
        context: context,
        builder: (ctx) => StatefulBuilder(
          builder: (ctx, setLocal) => AlertDialog(
            title: const Text('Submit Tree Registration Request'),
            content: SingleChildScrollView(
              child: Column(
                mainAxisSize: MainAxisSize.min,
                children: [
                  TextField(
                    controller: labelCtrl,
                    decoration: const InputDecoration(
                      labelText: 'Tree Name / Location Label *',
                      hintText: 'e.g. Gate Left Neem',
                    ),
                  ),
                  const SizedBox(height: 10),
                  DropdownButtonFormField<String>(
                    initialValue: selectedSpecies,
                    decoration: const InputDecoration(labelText: 'Species'),
                    items: speciesList
                        .map((s) => DropdownMenuItem(
                              value: s.id,
                              child: Text('${s.commonName} (${s.localName})'),
                            ))
                        .toList(),
                    onChanged: (v) =>
                        setLocal(() => selectedSpecies = v ?? selectedSpecies),
                  ),
                  const SizedBox(height: 10),
                  DropdownButtonFormField<TreeOwnershipType>(
                    initialValue: ownership,
                    decoration: const InputDecoration(labelText: 'Ownership'),
                    items: TreeOwnershipType.values
                        .map((o) =>
                            DropdownMenuItem(value: o, child: Text(o.label)))
                        .toList(),
                    onChanged: (v) =>
                        setLocal(() => ownership = v ?? ownership),
                  ),
                  const SizedBox(height: 10),
                  if (ownership == TreeOwnershipType.privateResident &&
                      houses.isNotEmpty)
                    DropdownButtonFormField<String>(
                      initialValue: selectedHouseId,
                      decoration: const InputDecoration(labelText: 'House'),
                      items: houses
                          .map((h) => DropdownMenuItem(
                                value: h.houseId,
                                child: Text(
                                    '${h.displayName} (${h.ownerName})'),
                              ))
                          .toList(),
                      onChanged: (v) => setLocal(() => selectedHouseId = v),
                    ),
                  if (ownership == TreeOwnershipType.publicSociety &&
                      areas.isNotEmpty)
                    DropdownButtonFormField<String>(
                      initialValue: selectedAreaId,
                      decoration: const InputDecoration(labelText: 'Park / Area'),
                      items: areas
                          .map((a) => DropdownMenuItem(
                                value: a.id,
                                child: Text(a.name),
                              ))
                          .toList(),
                      onChanged: (v) => setLocal(() => selectedAreaId = v),
                    ),
                  const SizedBox(height: 10),
                  Row(
                    children: [
                      Expanded(
                        child: TextField(
                          controller: circCtrl,
                          keyboardType: const TextInputType.numberWithOptions(
                              decimal: true),
                          decoration: const InputDecoration(
                              labelText: 'Est. Girth (cm)'),
                        ),
                      ),
                      const SizedBox(width: 8),
                      Expanded(
                        child: TextField(
                          controller: heightCtrl,
                          keyboardType: const TextInputType.numberWithOptions(
                              decimal: true),
                          decoration: const InputDecoration(
                              labelText: 'Est. Height (m)'),
                        ),
                      ),
                    ],
                  ),
                  const SizedBox(height: 10),
                  TextField(
                    controller: notesCtrl,
                    maxLines: 2,
                    decoration: const InputDecoration(labelText: 'Notes'),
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
                  final circ = double.tryParse(circCtrl.text.trim()) ?? 0;
                  final h = double.tryParse(heightCtrl.text.trim()) ?? 0;
                  if (labelCtrl.text.trim().isEmpty || circ <= 0 || h <= 0) {
                    return;
                  }
                    try {
                      await ref.read(repositoryProvider).submitTreeRequest(
                            societyId: society.id,
                            houseId: ownership == TreeOwnershipType.privateResident
                                ? selectedHouseId
                                : null,
                            areaId: ownership == TreeOwnershipType.publicSociety
                                ? selectedAreaId
                                : null,
                            requestedBy: user.id,
                            speciesId: selectedSpecies,
                            label: labelCtrl.text.trim(),
                            ownershipType: ownership,
                            estimatedCircumferenceCm: circ,
                            estimatedHeightM: h,
                            notes: notesCtrl.text.trim(),
                          );
                      try {
                        await ref
                            .read(syncServiceProvider)
                            .syncAll(societyId: society.id);
                      } catch (_) {}
                      ref.read(refreshCounterProvider.notifier).bump();
                      if (ctx.mounted) Navigator.pop(ctx);
                    } catch (e) {
                      if (ctx.mounted) {
                        ScaffoldMessenger.of(ctx).showSnackBar(
                          SnackBar(content: Text('$e')),
                        );
                      }
                    }
                },
                child: const Text('Submit Request'),
              ),
            ],
          ),
        ),
      );
    } finally {
      labelCtrl.dispose();
      circCtrl.dispose();
      heightCtrl.dispose();
      notesCtrl.dispose();
    }
  }

  Future<void> _reviewDialog(
    BuildContext context,
    WidgetRef ref,
    TreeRequest req,
  ) async {
    final user = ref.read(sessionProvider).value?.user;
    if (user == null) return;
    final notesCtrl = TextEditingController(text: req.officerNotes);
    final circCtrl = TextEditingController(
      text: req.estimatedCircumferenceCm.toStringAsFixed(1),
    );
    final heightCtrl = TextEditingController(
      text: req.estimatedHeightM.toStringAsFixed(1),
    );
    var nextStatus = TreeRequestStatus.approved;

    try {
      await showDialog<void>(
        context: context,
        builder: (ctx) => StatefulBuilder(
          builder: (ctx, setLocal) => AlertDialog(
            title: Text('Officer Review: ${req.label}'),
            content: SingleChildScrollView(
              child: Column(
                mainAxisSize: MainAxisSize.min,
                children: [
                  DropdownButtonFormField<TreeRequestStatus>(
                    initialValue: nextStatus,
                    decoration: const InputDecoration(labelText: 'Decision'),
                    items: TreeRequestStatus.values
                        .where((s) => s != TreeRequestStatus.pending)
                        .map((s) =>
                            DropdownMenuItem(value: s, child: Text(s.label)))
                        .toList(),
                    onChanged: (v) =>
                        setLocal(() => nextStatus = v ?? nextStatus),
                  ),
                  if (nextStatus == TreeRequestStatus.approved) ...[
                    const SizedBox(height: 10),
                    Row(
                      children: [
                        Expanded(
                          child: TextField(
                            controller: circCtrl,
                            keyboardType: const TextInputType.numberWithOptions(
                                decimal: true),
                            decoration: const InputDecoration(
                                labelText: 'Verified Girth (cm)'),
                          ),
                        ),
                        const SizedBox(width: 8),
                        Expanded(
                          child: TextField(
                            controller: heightCtrl,
                            keyboardType: const TextInputType.numberWithOptions(
                                decimal: true),
                            decoration: const InputDecoration(
                                labelText: 'Verified Height (m)'),
                          ),
                        ),
                      ],
                    ),
                  ],
                  const SizedBox(height: 10),
                  TextField(
                    controller: notesCtrl,
                    maxLines: 3,
                    decoration: const InputDecoration(
                        labelText: 'Officer Remarks / Inspection Notes'),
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
                  await ref.read(repositoryProvider).reviewTreeRequest(
                        requestId: req.id,
                        status: nextStatus,
                        officerNotes: notesCtrl.text,
                        inspectionDate:
                            nextStatus == TreeRequestStatus.inspectionScheduled
                                ? DateTime.now().add(const Duration(days: 2))
                                : null,
                        verifiedCircumferenceCm:
                            double.tryParse(circCtrl.text.trim()),
                        verifiedHeightM:
                            double.tryParse(heightCtrl.text.trim()),
                        reviewerId: user.id,
                      );
                  ref.read(refreshCounterProvider.notifier).bump();
                  if (ctx.mounted) Navigator.pop(ctx);
                },
                child: const Text('Save Decision'),
              ),
            ],
          ),
        ),
      );
    } finally {
      notesCtrl.dispose();
      circCtrl.dispose();
      heightCtrl.dispose();
    }
  }

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final session = ref.watch(sessionProvider).value;
    final requestsAsync = ref.watch(treeRequestsProvider);
    final canReview = session?.role.canVerifyTrees ?? false;

    return Column(
      children: [
        Padding(
          padding: const EdgeInsets.fromLTRB(16, 12, 16, 4),
          child: Row(
            children: [
              Expanded(
                child: Text(
                  canReview
                      ? 'Verify resident requests before trees count toward society carbon credits.'
                      : 'Submit new tree registrations for Environmental Officer field verification.',
                  style: Theme.of(context).textTheme.bodySmall,
                ),
              ),
              const SizedBox(width: 12),
              FilledButton.icon(
                onPressed: () => _submitRequestDialog(context, ref),
                icon: const Icon(Icons.add),
                label: const Text('New Request'),
              ),
            ],
          ),
        ),
        Expanded(
          child: requestsAsync.when(
            loading: () => const Center(child: CircularProgressIndicator()),
            error: (e, _) => Center(child: Text('Error: $e')),
            data: (requests) {
              if (requests.isEmpty) {
                return const Center(
                  child: Text('No tree registration requests yet.'),
                );
              }
              return ListView.builder(
                padding: const EdgeInsets.all(16),
                itemCount: requests.length,
                itemBuilder: (context, index) {
                  final req = requests[index];
                  final status = TreeRequestStatus.fromDb(req.status);
                  return Card(
                    child: ListTile(
                      leading: Icon(
                        Icons.park,
                        color: status == TreeRequestStatus.approved
                            ? Colors.green
                            : (status == TreeRequestStatus.rejected
                                ? Colors.red
                                : Colors.orange),
                      ),
                      title: Text('${req.label} (${req.speciesId})'),
                      subtitle: Text(
                        'Status: ${status.label} • Est. Girth ${req.estimatedCircumferenceCm} cm, H ${req.estimatedHeightM} m\n'
                        'Updated: ${AppFormatters.date(req.updatedAt)}'
                        '${req.officerNotes.isNotEmpty ? '\nOfficer: ${req.officerNotes}' : ''}',
                      ),
                      isThreeLine: true,
                      trailing: canReview && status != TreeRequestStatus.approved
                          ? OutlinedButton(
                              onPressed: () => _reviewDialog(context, ref, req),
                              child: const Text('Review'),
                            )
                          : Chip(label: Text(status.label)),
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

class _SocietyAreasTab extends ConsumerWidget {
  const _SocietyAreasTab();

  Future<void> _addAreaDialog(BuildContext context, WidgetRef ref) async {
    final session = ref.read(sessionProvider).value;
    final society = session?.society;
    final user = session?.user;
    if (society == null || user == null) return;
    final nameCtrl = TextEditingController();
    final haCtrl = TextEditingController(text: '1.5');
    final descCtrl = TextEditingController();
    var type = AreaType.park;

    try {
      await showDialog<void>(
        context: context,
        builder: (ctx) => StatefulBuilder(
          builder: (ctx, setLocal) => AlertDialog(
            title: const Text('Add Park / Green Area'),
            content: SingleChildScrollView(
              child: Column(
                mainAxisSize: MainAxisSize.min,
                children: [
                  TextField(
                    controller: nameCtrl,
                    decoration: const InputDecoration(labelText: 'Area Name *'),
                  ),
                  const SizedBox(height: 10),
                  DropdownButtonFormField<AreaType>(
                    initialValue: type,
                    decoration: const InputDecoration(labelText: 'Area Type'),
                    items: AreaType.values
                        .map((t) =>
                            DropdownMenuItem(value: t, child: Text(t.label)))
                        .toList(),
                    onChanged: (v) => setLocal(() => type = v ?? type),
                  ),
                  const SizedBox(height: 10),
                  TextField(
                    controller: haCtrl,
                    keyboardType:
                        const TextInputType.numberWithOptions(decimal: true),
                    decoration:
                        const InputDecoration(labelText: 'Area (Hectares)'),
                  ),
                  const SizedBox(height: 10),
                  TextField(
                    controller: descCtrl,
                    decoration: const InputDecoration(labelText: 'Description'),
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
                  if (nameCtrl.text.trim().isEmpty) return;
                  await ref.read(repositoryProvider).createSocietyArea(
                        societyId: society.id,
                        name: nameCtrl.text,
                        areaType: type,
                        areaHectares: double.tryParse(haCtrl.text) ?? 0.5,
                        description: descCtrl.text,
                        assignedOfficerId: user.id,
                        actorId: user.id,
                      );
                  ref.read(refreshCounterProvider.notifier).bump();
                  if (ctx.mounted) Navigator.pop(ctx);
                },
                child: const Text('Save Area'),
              ),
            ],
          ),
        ),
      );
    } finally {
      nameCtrl.dispose();
      haCtrl.dispose();
      descCtrl.dispose();
    }
  }

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final session = ref.watch(sessionProvider).value;
    final areasAsync = ref.watch(societyAreasProvider);
    final canManage = session?.role.canVerifyTrees ?? false;

    return Column(
      children: [
        Padding(
          padding: const EdgeInsets.fromLTRB(16, 12, 16, 4),
          child: Row(
            children: [
              const Expanded(
                child: Text('Parks, road medians, green belts & community zones'),
              ),
              if (canManage)
                FilledButton.icon(
                  onPressed: () => _addAreaDialog(context, ref),
                  icon: const Icon(Icons.add),
                  label: const Text('Add Area'),
                ),
            ],
          ),
        ),
        Expanded(
          child: areasAsync.when(
            loading: () => const Center(child: CircularProgressIndicator()),
            error: (e, _) => Center(child: Text('Error: $e')),
            data: (areas) {
              if (areas.isEmpty) {
                return const Center(child: Text('No parks or green areas added.'));
              }
              return ListView.builder(
                padding: const EdgeInsets.all(16),
                itemCount: areas.length,
                itemBuilder: (context, index) {
                  final area = areas[index];
                  return Card(
                    child: ListTile(
                      leading: const Icon(Icons.landscape, color: Colors.green),
                      title: Text(area.name),
                      subtitle: Text(
                        '${AreaType.fromDb(area.areaType).label} • ${area.areaHectares.toStringAsFixed(2)} ha\n${area.description}',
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

class _InspectionsTab extends ConsumerWidget {
  const _InspectionsTab();

  Future<void> _logInspectionDialog(BuildContext context, WidgetRef ref) async {
    final session = ref.read(sessionProvider).value;
    final society = session?.society;
    final user = session?.user;
    if (society == null || user == null) return;
    final trees = await ref.read(societyTreesProvider.future);
    if (!context.mounted) return;
    if (trees.isEmpty) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text('No trees in this society to inspect yet.')),
      );
      return;
    }

    var selectedTreeId = trees.first.id;
    var health = TreeHealthStatus.healthy;
    var followUp = false;
    final circCtrl = TextEditingController();
    final heightCtrl = TextEditingController();
    final notesCtrl = TextEditingController();

    try {
      await showDialog<void>(
        context: context,
        builder: (ctx) => StatefulBuilder(
          builder: (ctx, setLocal) => AlertDialog(
            title: const Text('Record Tree Health Inspection'),
            content: SingleChildScrollView(
              child: Column(
                mainAxisSize: MainAxisSize.min,
                children: [
                  DropdownButtonFormField<String>(
                    initialValue: selectedTreeId,
                    decoration: const InputDecoration(labelText: 'Select Tree'),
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
                  DropdownButtonFormField<TreeHealthStatus>(
                    initialValue: health,
                    decoration: const InputDecoration(labelText: 'Health Status'),
                    items: TreeHealthStatus.values
                        .map((h) =>
                            DropdownMenuItem(value: h, child: Text(h.label)))
                        .toList(),
                    onChanged: (v) => setLocal(() => health = v ?? health),
                  ),
                  const SizedBox(height: 10),
                  Row(
                    children: [
                      Expanded(
                        child: TextField(
                          controller: circCtrl,
                          keyboardType: const TextInputType.numberWithOptions(
                              decimal: true),
                          decoration: const InputDecoration(
                              labelText: 'Obs. Girth cm (opt)'),
                        ),
                      ),
                      const SizedBox(width: 8),
                      Expanded(
                        child: TextField(
                          controller: heightCtrl,
                          keyboardType: const TextInputType.numberWithOptions(
                              decimal: true),
                          decoration: const InputDecoration(
                              labelText: 'Obs. Height m (opt)'),
                        ),
                      ),
                    ],
                  ),
                  CheckboxListTile(
                    value: followUp,
                    contentPadding: EdgeInsets.zero,
                    title: const Text('Follow-up maintenance required'),
                    onChanged: (v) => setLocal(() => followUp = v ?? false),
                  ),
                  TextField(
                    controller: notesCtrl,
                    maxLines: 2,
                    decoration:
                        const InputDecoration(labelText: 'Inspection Notes'),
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
                  await ref.read(repositoryProvider).recordTreeInspection(
                        treeId: selectedTreeId,
                        societyId: society.id,
                        inspectorId: user.id,
                        healthStatus: health,
                        observedCircumferenceCm:
                            double.tryParse(circCtrl.text.trim()),
                        observedHeightM:
                            double.tryParse(heightCtrl.text.trim()),
                        notes: notesCtrl.text,
                        followUpRequired: followUp,
                      );
                  ref.read(refreshCounterProvider.notifier).bump();
                  if (ctx.mounted) Navigator.pop(ctx);
                },
                child: const Text('Save Inspection'),
              ),
            ],
          ),
        ),
      );
    } finally {
      circCtrl.dispose();
      heightCtrl.dispose();
      notesCtrl.dispose();
    }
  }

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final session = ref.watch(sessionProvider).value;
    final inspectionsAsync = ref.watch(inspectionsProvider);
    final canInspect = session?.role.canVerifyTrees ?? false;

    return Column(
      children: [
        Padding(
          padding: const EdgeInsets.fromLTRB(16, 12, 16, 4),
          child: Row(
            children: [
              const Expanded(
                child: Text('Field inspections, mortality checks & verified updates'),
              ),
              if (canInspect)
                FilledButton.icon(
                  onPressed: () => _logInspectionDialog(context, ref),
                  icon: const Icon(Icons.fact_check),
                  label: const Text('Log Inspection'),
                ),
            ],
          ),
        ),
        Expanded(
          child: inspectionsAsync.when(
            loading: () => const Center(child: CircularProgressIndicator()),
            error: (e, _) => Center(child: Text('Error: $e')),
            data: (items) {
              if (items.isEmpty) {
                return const Center(child: Text('No inspections logged yet.'));
              }
              return ListView.builder(
                padding: const EdgeInsets.all(16),
                itemCount: items.length,
                itemBuilder: (context, index) {
                  final insp = items[index];
                  final health = TreeHealthStatus.fromDb(insp.healthStatus);
                  return Card(
                    child: ListTile(
                      leading: Icon(
                        insp.followUpRequired
                            ? Icons.warning_amber
                            : Icons.health_and_safety,
                        color: insp.followUpRequired
                            ? Colors.orange
                            : Colors.green,
                      ),
                      title: Text('Health: ${health.label}'),
                      subtitle: Text(
                        '${AppFormatters.dateTime(insp.inspectedAt)}\n${insp.notes}',
                      ),
                      trailing: insp.followUpRequired
                          ? const Chip(label: Text('Follow-up'))
                          : null,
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

class _ComplaintsTab extends ConsumerWidget {
  const _ComplaintsTab();

  Future<void> _submitComplaintDialog(
      BuildContext context, WidgetRef ref) async {
    final session = ref.read(sessionProvider).value;
    final society = session?.society;
    final user = session?.user;
    if (society == null || user == null) return;
    final titleCtrl = TextEditingController();
    final descCtrl = TextEditingController();
    var category = 'tree_damage';

    try {
      await showDialog<void>(
        context: context,
        builder: (ctx) => StatefulBuilder(
          builder: (ctx, setLocal) => AlertDialog(
            title: const Text('Report Environmental Issue / Tree Damage'),
            content: SingleChildScrollView(
              child: Column(
                mainAxisSize: MainAxisSize.min,
                children: [
                  TextField(
                    controller: titleCtrl,
                    decoration: const InputDecoration(labelText: 'Title *'),
                  ),
                  const SizedBox(height: 10),
                  DropdownButtonFormField<String>(
                    initialValue: category,
                    decoration: const InputDecoration(labelText: 'Category'),
                    items: const [
                      DropdownMenuItem(
                          value: 'tree_damage', child: Text('Tree Damage')),
                      DropdownMenuItem(
                          value: 'dead_tree', child: Text('Dead / Fallen Tree')),
                      DropdownMenuItem(
                          value: 'illegal_cutting',
                          child: Text('Unauthorized Removal')),
                      DropdownMenuItem(
                          value: 'park_maintenance',
                          child: Text('Park Maintenance')),
                    ],
                    onChanged: (v) =>
                        setLocal(() => category = v ?? category),
                  ),
                  const SizedBox(height: 10),
                  TextField(
                    controller: descCtrl,
                    maxLines: 3,
                    decoration:
                        const InputDecoration(labelText: 'Details & Location *'),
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
                  if (titleCtrl.text.trim().isEmpty ||
                      descCtrl.text.trim().isEmpty) {
                    return;
                  }
                  await ref.read(repositoryProvider).submitComplaint(
                        societyId: society.id,
                        submittedBy: user.id,
                        title: titleCtrl.text,
                        description: descCtrl.text,
                        category: category,
                      );
                  ref.read(refreshCounterProvider.notifier).bump();
                  if (ctx.mounted) Navigator.pop(ctx);
                },
                child: const Text('Submit'),
              ),
            ],
          ),
        ),
      );
    } finally {
      titleCtrl.dispose();
      descCtrl.dispose();
    }
  }

  Future<void> _resolveDialog(
    BuildContext context,
    WidgetRef ref,
    Complaint complaint,
  ) async {
    final user = ref.read(sessionProvider).value?.user;
    if (user == null) return;
    final notesCtrl = TextEditingController(text: complaint.resolutionNotes ?? '');
    var status = ComplaintStatus.resolved;

    try {
      await showDialog<void>(
        context: context,
        builder: (ctx) => StatefulBuilder(
          builder: (ctx, setLocal) => AlertDialog(
            title: Text('Update: ${complaint.title}'),
            content: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                DropdownButtonFormField<ComplaintStatus>(
                  initialValue: status,
                  decoration: const InputDecoration(labelText: 'Status'),
                  items: ComplaintStatus.values
                      .map((s) =>
                          DropdownMenuItem(value: s, child: Text(s.label)))
                      .toList(),
                  onChanged: (v) => setLocal(() => status = v ?? status),
                ),
                const SizedBox(height: 10),
                TextField(
                  controller: notesCtrl,
                  maxLines: 3,
                  decoration:
                      const InputDecoration(labelText: 'Resolution Notes'),
                ),
              ],
            ),
            actions: [
              TextButton(
                  onPressed: () => Navigator.pop(ctx),
                  child: const Text('Cancel')),
              FilledButton(
                onPressed: () async {
                  await ref.read(repositoryProvider).resolveComplaint(
                        complaintId: complaint.id,
                        status: status,
                        resolutionNotes: notesCtrl.text,
                        resolvedBy: user.id,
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
    } finally {
      notesCtrl.dispose();
    }
  }

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final session = ref.watch(sessionProvider).value;
    final complaintsAsync = ref.watch(complaintsProvider);
    final canResolve = session?.role.canVerifyTrees ?? false;

    return Column(
      children: [
        Padding(
          padding: const EdgeInsets.fromLTRB(16, 12, 16, 4),
          child: Row(
            children: [
              const Expanded(
                child: Text('Report damaged, dead, or removed trees & track resolution'),
              ),
              FilledButton.icon(
                onPressed: () => _submitComplaintDialog(context, ref),
                icon: const Icon(Icons.add_alert),
                label: const Text('Report Issue'),
              ),
            ],
          ),
        ),
        Expanded(
          child: complaintsAsync.when(
            loading: () => const Center(child: CircularProgressIndicator()),
            error: (e, _) => Center(child: Text('Error: $e')),
            data: (items) {
              if (items.isEmpty) {
                return const Center(child: Text('No environmental complaints recorded.'));
              }
              return ListView.builder(
                padding: const EdgeInsets.all(16),
                itemCount: items.length,
                itemBuilder: (context, index) {
                  final c = items[index];
                  final st = ComplaintStatus.fromDb(c.status);
                  return Card(
                    child: ListTile(
                      leading: Icon(
                        Icons.report_problem_outlined,
                        color: st == ComplaintStatus.resolved
                            ? Colors.green
                            : Colors.redAccent,
                      ),
                      title: Text(c.title),
                      subtitle: Text(
                        '${st.label} • ${c.description}'
                        '${c.resolutionNotes != null && c.resolutionNotes!.isNotEmpty ? '\nResolution: ${c.resolutionNotes}' : ''}',
                      ),
                      isThreeLine: true,
                      trailing: canResolve
                          ? OutlinedButton(
                              onPressed: () => _resolveDialog(context, ref, c),
                              child: const Text('Resolve'),
                            )
                          : Chip(label: Text(st.label)),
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
