import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:image_picker/image_picker.dart';

import '../../core/utils/formatters.dart';
import '../../data/local/app_database.dart';
import '../../data/repositories/carbon_repository_workflows.dart';
import '../../domain/models/carbon_calculation.dart';
import '../../domain/models/domain_enums.dart';
import '../../domain/services/carbon_calculator.dart';
import '../providers/app_providers.dart';
import '../widgets/platform_image.dart';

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

class _AreasAndRequestsScreenState
    extends ConsumerState<AreasAndRequestsScreen> {
  @override
  Widget build(BuildContext context) {
    final session = ref.watch(sessionProvider).value;
    final society = session?.society;
    final isStaff = session?.role.isSocietyStaff ?? false;
    final canVerifyTrees = session?.role.canVerifyTrees ?? false;

    final staffTabs = <Widget>[
      const Tab(icon: Icon(Icons.assignment_turned_in), text: 'Tree Requests'),
      const Tab(icon: Icon(Icons.nature_people), text: 'Parks & Areas'),
      const Tab(
        icon: Icon(Icons.medical_services_outlined),
        text: 'Inspections',
      ),
      if (canVerifyTrees)
        const Tab(icon: Icon(Icons.restart_alt), text: 'Re-verification'),
      const Tab(icon: Icon(Icons.report_problem_outlined), text: 'Complaints'),
    ];
    final staffViews = <Widget>[
      const _TreeRequestsTab(),
      const _SocietyAreasTab(),
      const _InspectionsTab(),
      if (canVerifyTrees) const _ReverificationTab(),
      const _ComplaintsTab(),
    ];
    final tabs = isStaff
        ? staffTabs
        : const [
            Tab(icon: Icon(Icons.assignment_turned_in), text: 'My Requests'),
            Tab(
              icon: Icon(Icons.report_problem_outlined),
              text: 'My Complaints',
            ),
          ];

    final views = isStaff
        ? staffViews
        : const <Widget>[_TreeRequestsTab(), _ComplaintsTab()];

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
    var selectedSpecies = speciesList.isNotEmpty
        ? speciesList.first.id
        : 'neem';
    var ownership = TreeOwnershipType.privateResident;
    String? selectedHouseId = houses.isNotEmpty ? houses.first.houseId : null;
    String? selectedAreaId = areas.isNotEmpty ? areas.first.id : null;
    final photoRequired = session?.role.isResidentLike ?? false;
    XFile? photoFile;
    String? photoPath;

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
                        .map(
                          (s) => DropdownMenuItem(
                            value: s.id,
                            child: Text('${s.commonName} (${s.localName})'),
                          ),
                        )
                        .toList(),
                    onChanged: (v) =>
                        setLocal(() => selectedSpecies = v ?? selectedSpecies),
                  ),
                  const SizedBox(height: 10),
                  DropdownButtonFormField<TreeOwnershipType>(
                    initialValue: ownership,
                    decoration: const InputDecoration(labelText: 'Ownership'),
                    items: TreeOwnershipType.values
                        .map(
                          (o) =>
                              DropdownMenuItem(value: o, child: Text(o.label)),
                        )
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
                          .map(
                            (h) => DropdownMenuItem(
                              value: h.houseId,
                              child: Text('${h.displayName} (${h.ownerName})'),
                            ),
                          )
                          .toList(),
                      onChanged: (v) => setLocal(() => selectedHouseId = v),
                    ),
                  if (ownership == TreeOwnershipType.publicSociety &&
                      areas.isNotEmpty)
                    DropdownButtonFormField<String>(
                      initialValue: selectedAreaId,
                      decoration: const InputDecoration(
                        labelText: 'Park / Area',
                      ),
                      items: areas
                          .map(
                            (a) => DropdownMenuItem(
                              value: a.id,
                              child: Text(a.name),
                            ),
                          )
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
                            decimal: true,
                          ),
                          decoration: const InputDecoration(
                            labelText: 'Est. Girth (cm)',
                          ),
                        ),
                      ),
                      const SizedBox(width: 8),
                      Expanded(
                        child: TextField(
                          controller: heightCtrl,
                          keyboardType: const TextInputType.numberWithOptions(
                            decimal: true,
                          ),
                          decoration: const InputDecoration(
                            labelText: 'Est. Height (m)',
                          ),
                        ),
                      ),
                    ],
                  ),
                  const SizedBox(height: 10),
                  Row(
                    children: [
                      OutlinedButton.icon(
                        onPressed: () async {
                          try {
                            final f = await ImagePicker().pickImage(
                              source: ImageSource.camera,
                              imageQuality: 80,
                            );
                            if (f != null) {
                              setLocal(() {
                                photoFile = f;
                                photoPath = f.path;
                              });
                            }
                          } catch (_) {}
                        },
                        icon: const Icon(Icons.camera_alt_outlined),
                        label: Text(
                          photoRequired ? 'Photo *' : 'Photo (optional)',
                        ),
                      ),
                      const SizedBox(width: 8),
                      OutlinedButton.icon(
                        onPressed: () async {
                          try {
                            final f = await ImagePicker().pickImage(
                              source: ImageSource.gallery,
                              imageQuality: 80,
                            );
                            if (f != null) {
                              setLocal(() {
                                photoFile = f;
                                photoPath = f.path;
                              });
                            }
                          } catch (_) {}
                        },
                        icon: const Icon(Icons.photo_library_outlined),
                        label: const Text('Gallery'),
                      ),
                    ],
                  ),
                  if (photoPath != null && photoPath!.isNotEmpty)
                    Padding(
                      padding: const EdgeInsets.only(top: 8),
                      child: Text(
                        'Photo selected ✓',
                        style: TextStyle(
                          color: Colors.green.shade700,
                          fontWeight: FontWeight.w600,
                        ),
                      ),
                    )
                  else if (photoRequired)
                    Padding(
                      padding: const EdgeInsets.only(top: 8),
                      child: Text(
                        'A tree photo is required for your request.',
                        style: TextStyle(
                          color: Colors.red.shade700,
                          fontWeight: FontWeight.w600,
                        ),
                      ),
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
                  if (photoRequired &&
                      (photoFile == null || photoPath == null)) {
                    ScaffoldMessenger.of(ctx).showSnackBar(
                      const SnackBar(
                        content: Text(
                          'Please attach a photo of the tree first.',
                        ),
                      ),
                    );
                    return;
                  }
                  var photoUrl = photoPath;
                  if (photoFile != null) {
                    try {
                      final bytes = await photoFile!.readAsBytes();
                      final uploaded = await ref
                          .read(syncServiceProvider)
                          .uploadTreeRequestPhoto(
                            societyId: society.id,
                            bytes: bytes,
                            fileName: photoFile!.name,
                          );
                      if (uploaded != null) photoUrl = uploaded;
                    } catch (_) {}
                  }
                  try {
                    final request = await ref
                        .read(repositoryProvider)
                        .submitTreeRequest(
                          societyId: society.id,
                          houseId:
                              ownership == TreeOwnershipType.privateResident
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
                          photoUrl: photoUrl,
                          notes: notesCtrl.text.trim(),
                        );
                    final sync = ref.read(syncServiceProvider);
                    final report = await sync.syncAll(societyId: society.id);
                    if (!report.isOnline) {
                      throw StateError(
                        'Could not reach the server. Your request is saved locally and will retry when online.',
                      );
                    }
                    await sync.requireTreeRequestStatus(
                      requestId: request.id,
                      status: TreeRequestStatus.pending.dbValue,
                    );
                    ref.read(refreshCounterProvider.notifier).bump();
                    if (ctx.mounted) Navigator.pop(ctx);
                    if (context.mounted) {
                      ScaffoldMessenger.of(context).showSnackBar(
                        const SnackBar(
                          content: Text(
                            'Tree request submitted — pending officer verification.',
                          ),
                        ),
                      );
                    }
                  } catch (e) {
                    if (ctx.mounted) {
                      ScaffoldMessenger.of(
                        ctx,
                      ).showSnackBar(SnackBar(content: Text('$e')));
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
    final session = ref.read(sessionProvider).value;
    final user = session?.user;
    if (user == null) return;
    final repo = ref.read(repositoryProvider);
    final societyName = session?.society?.name ?? req.societyId;

    // Pre-load review context defensively. A missing house row, a corrupt
    // measurement or an empty species table must never stop the review dialog
    // from opening - fall back to the raw request data instead.
    House? house;
    if (req.houseId != null) {
      try {
        house = await repo.getHouseById(req.houseId!);
      } catch (e) {
        debugPrint('[tree-request] house lookup failed: $e');
      }
    }
    User? requester;
    try {
      requester = await repo.getUserById(req.requestedBy);
    } catch (e) {
      debugPrint('[tree-request] requester lookup failed: $e');
    }
    List<AuditLog> history = const [];
    try {
      history = await repo.getEntityAuditHistory('tree_request', req.id);
    } catch (e) {
      debugPrint('[tree-request] audit history lookup failed: $e');
    }
    final houseLabel = house != null
        ? '${house.houseNo}${house.block.isNotEmpty ? ', ${house.block}' : ''}'
        : (req.houseId != null
              ? 'House record unavailable'
              : 'Public / Society');
    final houseTypeLabel = house != null
        ? UnitType.fromDb(house.type).label
        : TreeOwnershipType.fromDb(req.ownershipType).label;
    final notesCtrl = TextEditingController(text: req.officerNotes);
    final circCtrl = TextEditingController(
      text: req.estimatedCircumferenceCm.toStringAsFixed(1),
    );
    final heightCtrl = TextEditingController(
      text: req.estimatedHeightM.toStringAsFixed(1),
    );
    var nextStatus = TreeRequestStatus.approved;
    var saving = false;
    String? errorText;

    List<SpeciesRecord> speciesList = const [];
    try {
      speciesList = await ref.read(speciesListProvider.future);
    } catch (e) {
      debugPrint('[tree-request] species list unavailable: $e');
    }
    final speciesObj = speciesList
        .where((s) => s.id == req.speciesId)
        .firstOrNull;
    final speciesName = speciesObj?.commonName ?? req.speciesId;
    var params = const CarbonParameters();
    try {
      params = await ref.read(carbonParametersProvider.future);
    } catch (e) {
      debugPrint('[tree-request] carbon parameters unavailable: $e');
    }
    final woodDensity = speciesObj?.woodDensity;
    var estimateText = '';
    void refreshEstimate() {
      final c = double.tryParse(circCtrl.text.trim());
      final h = double.tryParse(heightCtrl.text.trim());
      estimateText = '';
      if (c != null && c > 0 && h != null && h > 0) {
        try {
          final r = CarbonCalculator(parameters: params)
              .calculateFromCircumference(
                circumferenceCm: c,
                heightM: h,
                woodDensityGPerCm3: woodDensity,
              );
          estimateText =
              'Estimated carbon: ~${r.co2eKg.toStringAsFixed(1)} kg CO₂e '
              '(~${r.co2eTonnes.toStringAsFixed(3)} t)';
        } catch (_) {}
      }
    }

    refreshEstimate();

    if (!context.mounted) return;
    try {
      await showDialog<void>(
        context: context,
        builder: (ctx) => StatefulBuilder(
          builder: (ctx, setLocal) => AlertDialog(
            title: Text('Officer Review: ${req.label}'),
            content: SingleChildScrollView(
              child: Column(
                mainAxisSize: MainAxisSize.min,
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Container(
                    width: double.infinity,
                    padding: const EdgeInsets.all(10),
                    decoration: BoxDecoration(
                      color: Colors.green.withValues(alpha: 0.06),
                      borderRadius: BorderRadius.circular(8),
                    ),
                    child: Text(
                      'Society: $societyName\n'
                      'House: $houseLabel\n'
                      'Owner: ${house?.ownerName ?? requester?.name ?? req.requestedBy}'
                      ' ($houseTypeLabel)\n'
                      'Label: ${req.label} • Species: $speciesName\n'
                      'Submitted Measurements: Girth ${req.estimatedCircumferenceCm} cm, H ${req.estimatedHeightM} m',
                      style: Theme.of(ctx).textTheme.bodySmall,
                    ),
                  ),
                  const SizedBox(height: 10),
                  if (req.photoUrl != null && req.photoUrl!.isNotEmpty) ...[
                    GestureDetector(
                      onTap: () => showDialog<void>(
                        context: ctx,
                        builder: (zCtx) => Dialog(
                          insetPadding: const EdgeInsets.all(12),
                          child: Stack(
                            children: [
                              InteractiveViewer(
                                minScale: 0.5,
                                maxScale: 5.0,
                                child: buildPlatformImage(
                                  req.photoUrl!,
                                  width: 720,
                                  fit: BoxFit.contain,
                                  fallback: const Center(
                                    child: Text('Tree photo unavailable'),
                                  ),
                                ),
                              ),
                              Positioned(
                                top: 8,
                                right: 8,
                                child: IconButton.filled(
                                  onPressed: () => Navigator.pop(zCtx),
                                  icon: const Icon(Icons.close),
                                ),
                              ),
                            ],
                          ),
                        ),
                      ),
                      child: Stack(
                        alignment: Alignment.bottomRight,
                        children: [
                          ClipRRect(
                            borderRadius: BorderRadius.circular(10),
                            child: buildPlatformImage(
                              req.photoUrl!,
                              width: 480,
                              height: 180,
                              fit: BoxFit.cover,
                              fallback: const Text('Tree photo unavailable'),
                            ),
                          ),
                          Container(
                            margin: const EdgeInsets.all(6),
                            padding: const EdgeInsets.symmetric(
                              horizontal: 8,
                              vertical: 4,
                            ),
                            decoration: BoxDecoration(
                              color: Colors.black54,
                              borderRadius: BorderRadius.circular(12),
                            ),
                            child: const Row(
                              mainAxisSize: MainAxisSize.min,
                              children: [
                                Icon(
                                  Icons.zoom_in,
                                  size: 14,
                                  color: Colors.white,
                                ),
                                SizedBox(width: 4),
                                Text(
                                  'Tap to zoom',
                                  style: TextStyle(
                                    color: Colors.white,
                                    fontSize: 11,
                                  ),
                                ),
                              ],
                            ),
                          ),
                        ],
                      ),
                    ),
                    const SizedBox(height: 10),
                  ],
                  DropdownButtonFormField<TreeRequestStatus>(
                    initialValue: nextStatus,
                    decoration: const InputDecoration(labelText: 'Decision'),
                    items: TreeRequestStatus.values
                        .where((s) => s != TreeRequestStatus.pending)
                        .map(
                          (s) =>
                              DropdownMenuItem(value: s, child: Text(s.label)),
                        )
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
                              decimal: true,
                            ),
                            onChanged: (_) => setLocal(() => refreshEstimate()),
                            decoration: const InputDecoration(
                              labelText: 'Verified Girth (cm)',
                            ),
                          ),
                        ),
                        const SizedBox(width: 8),
                        Expanded(
                          child: TextField(
                            controller: heightCtrl,
                            keyboardType: const TextInputType.numberWithOptions(
                              decimal: true,
                            ),
                            onChanged: (_) => setLocal(() => refreshEstimate()),
                            decoration: const InputDecoration(
                              labelText: 'Verified Height (m)',
                            ),
                          ),
                        ),
                      ],
                    ),
                  ],
                  if (estimateText.isNotEmpty)
                    Padding(
                      padding: const EdgeInsets.only(top: 8),
                      child: Row(
                        children: [
                          Icon(
                            Icons.eco_outlined,
                            size: 18,
                            color: Colors.green.shade700,
                          ),
                          const SizedBox(width: 6),
                          Expanded(
                            child: Text(
                              estimateText,
                              style: TextStyle(
                                color: Colors.green.shade800,
                                fontWeight: FontWeight.w600,
                                fontSize: 13,
                              ),
                            ),
                          ),
                        ],
                      ),
                    ),
                  const SizedBox(height: 10),
                  TextField(
                    controller: notesCtrl,
                    maxLines: 3,
                    decoration: InputDecoration(
                      labelText:
                          nextStatus == TreeRequestStatus.rejected ||
                              nextStatus == TreeRequestStatus.needsInfo
                          ? 'Rejection / Remarks Reason * (Mandatory)'
                          : 'Officer Remarks / Inspection Notes',
                    ),
                  ),
                  if (history.isNotEmpty) ...[
                    const SizedBox(height: 10),
                    Text(
                      'History (${history.length})',
                      style: Theme.of(ctx).textTheme.labelMedium?.copyWith(
                        fontWeight: FontWeight.bold,
                      ),
                    ),
                    const SizedBox(height: 4),
                    ...history
                        .take(5)
                        .map(
                          (h) => Text(
                            '• ${AppFormatters.date(h.timestamp)}: ${h.action} ${h.details}',
                            style: Theme.of(ctx).textTheme.bodySmall,
                          ),
                        ),
                  ],
                  if (errorText != null) ...[
                    const SizedBox(height: 6),
                    Text(
                      errorText!,
                      style: TextStyle(
                        color: Colors.red.shade700,
                        fontSize: 12,
                      ),
                    ),
                  ],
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
                        if ((nextStatus == TreeRequestStatus.rejected ||
                                nextStatus == TreeRequestStatus.needsInfo) &&
                            notesCtrl.text.trim().isEmpty) {
                          setLocal(
                            () =>
                                errorText = 'A rejection reason is mandatory.',
                          );
                          return;
                        }
                        setLocal(() {
                          saving = true;
                          errorText = null;
                        });
                        try {
                          final sync = ref.read(syncServiceProvider);
                          // The server locks this request and creates the
                          // verified tree + first measurement atomically.
                          // Repeated taps or stale sessions return the same
                          // approved tree instead of creating duplicates.
                          final reviewed = await sync
                              .reviewTreeRegistrationRequest(
                                requestId: req.id,
                                status: nextStatus.dbValue,
                                officerNotes: notesCtrl.text,
                                inspectionDate:
                                    nextStatus ==
                                        TreeRequestStatus.inspectionScheduled
                                    ? DateTime.now().add(
                                        const Duration(days: 2),
                                      )
                                    : null,
                                circumferenceCm: double.tryParse(
                                  circCtrl.text.trim(),
                                ),
                                heightM: double.tryParse(
                                  heightCtrl.text.trim(),
                                ),
                              );
                          await sync.requireTreeRequestStatus(
                            requestId: req.id,
                            status:
                                (reviewed['status'] as String?) ??
                                nextStatus.dbValue,
                            approvedTreeId:
                                reviewed['approved_tree_id'] as String?,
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
                    : const Text('Save Decision'),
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
              if (!canReview && (session?.role.isResidentLike ?? false)) ...[
                const SizedBox(width: 12),
                FilledButton.icon(
                  onPressed: () => _submitRequestDialog(context, ref),
                  icon: const Icon(Icons.add),
                  label: const Text('New Request'),
                ),
              ],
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
                  child: Text('No tree requests waiting for review.'),
                );
              }
              return ListView.builder(
                padding: const EdgeInsets.all(16),
                itemCount: requests.length,
                itemBuilder: (context, index) {
                  final req = requests[index];
                  final status = TreeRequestStatus.fromDb(req.status);
                  final statusColor = status == TreeRequestStatus.approved
                      ? Colors.green.shade700
                      : (status == TreeRequestStatus.rejected
                            ? Colors.red.shade700
                            : Colors.orange.shade800);
                  final isPending =
                      status == TreeRequestStatus.pending ||
                      status == TreeRequestStatus.needsInfo ||
                      status == TreeRequestStatus.inspectionScheduled;
                  return Card(
                    clipBehavior: Clip.antiAlias,
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.stretch,
                      children: [
                        Container(
                          color: statusColor.withValues(alpha: 0.12),
                          padding: const EdgeInsets.symmetric(
                            horizontal: 12,
                            vertical: 8,
                          ),
                          child: Row(
                            children: [
                              Icon(
                                status == TreeRequestStatus.approved
                                    ? Icons.verified
                                    : (status == TreeRequestStatus.rejected
                                          ? Icons.cancel_outlined
                                          : Icons.hourglass_top),
                                size: 18,
                                color: statusColor,
                              ),
                              const SizedBox(width: 8),
                              Expanded(
                                child: Text(
                                  status == TreeRequestStatus.approved
                                      ? 'Approved & Verified'
                                      : (status == TreeRequestStatus.rejected
                                            ? 'Rejected'
                                            : 'Pending Verification'),
                                  style: TextStyle(
                                    color: statusColor,
                                    fontWeight: FontWeight.w700,
                                    fontSize: 13,
                                  ),
                                ),
                              ),
                              Text(
                                status.label,
                                style: TextStyle(
                                  color: statusColor,
                                  fontWeight: FontWeight.w600,
                                  fontSize: 12,
                                ),
                              ),
                            ],
                          ),
                        ),
                        ListTile(
                          leading:
                              (req.photoUrl != null && req.photoUrl!.isNotEmpty)
                              ? ClipRRect(
                                  borderRadius: BorderRadius.circular(8),
                                  child: SizedBox(
                                    width: 44,
                                    height: 44,
                                    child: buildPlatformImage(
                                      req.photoUrl!,
                                      height: 44,
                                      fit: BoxFit.cover,
                                      fallback: const Icon(Icons.park),
                                    ),
                                  ),
                                )
                              : const Icon(Icons.park),
                          title: Text('${req.label} (${req.speciesId})'),
                          subtitle: Text(
                            'Est. Girth ${req.estimatedCircumferenceCm} cm, H ${req.estimatedHeightM} m\n'
                            'Submitted: ${AppFormatters.date(req.createdAt)}'
                            '${req.officerNotes.isNotEmpty ? '\nOfficer: ${req.officerNotes}' : ''}'
                            '${isPending ? '\nNot counted in carbon totals until approved.' : ''}',
                          ),
                          isThreeLine: true,
                          trailing:
                              canReview && status != TreeRequestStatus.approved
                              ? OutlinedButton(
                                  onPressed: () async {
                                    try {
                                      await _reviewDialog(context, ref, req);
                                    } catch (e) {
                                      debugPrint(
                                        '[tree-request] review dialog failed: $e',
                                      );
                                      if (context.mounted) {
                                        ScaffoldMessenger.of(
                                          context,
                                        ).showSnackBar(
                                          SnackBar(
                                            content: Text(
                                              'Could not open review: $e',
                                            ),
                                          ),
                                        );
                                      }
                                    }
                                  },
                                  child: const Text('Review'),
                                )
                              : null,
                        ),
                      ],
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

class _ReverificationTab extends ConsumerWidget {
  const _ReverificationTab();

  Future<void> _reviewReverification(
    BuildContext context,
    WidgetRef ref,
    TreeReverification row,
    Tree? tree,
  ) async {
    final photoCtrl = TextEditingController();
    final circCtrl = TextEditingController(
      text: row.circumferenceCm?.toStringAsFixed(1) ?? '',
    );
    final heightCtrl = TextEditingController(
      text: row.heightM?.toStringAsFixed(1) ?? '',
    );
    final notesCtrl = TextEditingController(text: row.officerNotes);
    var decision = 'approved';

    try {
      await showDialog<void>(
        context: context,
        builder: (ctx) => StatefulBuilder(
          builder: (ctx, setLocal) => AlertDialog(
            title: Text('Re-verify ${tree?.label ?? 'tree'}'),
            content: SingleChildScrollView(
              child: Column(
                mainAxisSize: MainAxisSize.min,
                children: [
                  if (row.reason.trim().isNotEmpty)
                    Align(
                      alignment: AlignmentDirectional.centerStart,
                      child: Text(
                        'Admin request: ${row.reason}',
                        style: const TextStyle(color: Colors.deepOrange),
                      ),
                    ),
                  const SizedBox(height: 8),
                  DropdownButtonFormField<String>(
                    initialValue: decision,
                    decoration: const InputDecoration(labelText: 'Decision'),
                    items: const [
                      DropdownMenuItem(
                        value: 'approved',
                        child: Text('Approve'),
                      ),
                      DropdownMenuItem(
                        value: 'rejected',
                        child: Text('Reject'),
                      ),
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
                    decoration: const InputDecoration(
                      labelText: 'Height (m) *',
                    ),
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
                          treeId: row.treeId,
                          decision: decision,
                          photoUrl: photoCtrl.text,
                          circumferenceCm: double.tryParse(
                            circCtrl.text.trim(),
                          ),
                          heightM: double.tryParse(heightCtrl.text.trim()),
                          officerNotes: notesCtrl.text,
                          requestId: row.id,
                          reviewerId: ref.read(sessionProvider).value!.user!.id,
                        );
                    ref.read(refreshCounterProvider.notifier).bump();
                    if (ctx.mounted) Navigator.pop(ctx);
                    if (context.mounted) {
                      ScaffoldMessenger.of(context).showSnackBar(
                        SnackBar(
                          content: Text(
                            decision == 'approved'
                                ? 'Tree re-verified and measurement added.'
                                : 'Tree re-verification rejected.',
                          ),
                        ),
                      );
                    }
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

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final rowsAsync = ref.watch(treeReverificationsProvider);
    final treesAsync = ref.watch(societyTreesProvider);
    final trees = <String, Tree>{
      for (final t in treesAsync.value ?? const <Tree>[]) t.id: t,
    };

    return rowsAsync.when(
      loading: () => const Center(child: CircularProgressIndicator()),
      error: (e, _) =>
          Center(child: Text('Could not load re-verifications: $e')),
      data: (rows) {
        final pending = rows
            .where((r) => r.status == 'requested' || r.status == 'pending')
            .toList();
        return RefreshIndicator(
          onRefresh: () async =>
              ref.read(refreshCounterProvider.notifier).bump(),
          child: ListView(
            padding: const EdgeInsets.all(16),
            children: [
              Text(
                'Pending Re-verification (${pending.length})',
                style: Theme.of(
                  context,
                ).textTheme.titleMedium?.copyWith(fontWeight: FontWeight.bold),
              ),
              const SizedBox(height: 8),
              if (pending.isEmpty)
                const Card(
                  child: Padding(
                    padding: EdgeInsets.all(16),
                    child: Text('No trees waiting for re-verification.'),
                  ),
                )
              else
                ...pending.map((row) {
                  final tree = trees[row.treeId];
                  final requested = (row.requestedBy ?? '').isNotEmpty;
                  return Card(
                    child: ListTile(
                      leading: const Icon(
                        Icons.restart_alt,
                        color: Colors.teal,
                      ),
                      title: Text(
                        tree?.label ?? 'Tree ${row.treeId.substring(0, 6)}',
                      ),
                      subtitle: Text(
                        '${requested ? 'Admin request' : 'Officer initiated'}'
                        '${row.reason.trim().isNotEmpty ? ' • ${row.reason}' : ''}'
                        '\n${AppFormatters.date(row.createdAt)}',
                      ),
                      isThreeLine: true,
                      trailing: FilledButton.tonal(
                        onPressed: () =>
                            _reviewReverification(context, ref, row, tree),
                        child: const Text('Review'),
                      ),
                    ),
                  );
                }),
              const SizedBox(height: 20),
              Text(
                'Recent Decisions',
                style: Theme.of(
                  context,
                ).textTheme.titleMedium?.copyWith(fontWeight: FontWeight.bold),
              ),
              const SizedBox(height: 8),
              ...rows
                  .where(
                    (r) => r.status == 'approved' || r.status == 'rejected',
                  )
                  .take(20)
                  .map((row) {
                    final tree = trees[row.treeId];
                    final approved = row.status == 'approved';
                    return Card(
                      child: ListTile(
                        leading: Icon(
                          approved ? Icons.verified : Icons.cancel,
                          color: approved ? Colors.green : Colors.red,
                        ),
                        title: Text(tree?.label ?? 'Tree'),
                        subtitle: Text(
                          '${approved ? 'Approved' : 'Rejected'} • '
                          '${AppFormatters.date(row.updatedAt)}'
                          '${row.officerNotes.trim().isNotEmpty ? '\n${row.officerNotes}' : ''}',
                        ),
                        isThreeLine: row.officerNotes.trim().isNotEmpty,
                      ),
                    );
                  }),
            ],
          ),
        );
      },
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
                        .map(
                          (t) =>
                              DropdownMenuItem(value: t, child: Text(t.label)),
                        )
                        .toList(),
                    onChanged: (v) => setLocal(() => type = v ?? type),
                  ),
                  const SizedBox(height: 10),
                  TextField(
                    controller: haCtrl,
                    keyboardType: const TextInputType.numberWithOptions(
                      decimal: true,
                    ),
                    decoration: const InputDecoration(
                      labelText: 'Area (Hectares)',
                    ),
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
                child: const Text('Cancel'),
              ),
              FilledButton(
                onPressed: () async {
                  if (nameCtrl.text.trim().isEmpty) return;
                  await ref
                      .read(repositoryProvider)
                      .createSocietyArea(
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
    final canManage = session?.role.canManageSociety ?? false;

    return Column(
      children: [
        Padding(
          padding: const EdgeInsets.fromLTRB(16, 12, 16, 4),
          child: Row(
            children: [
              const Expanded(
                child: Text(
                  'Parks, road medians, green belts & community zones',
                ),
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
                return const Center(
                  child: Text('No parks or green areas added.'),
                );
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
        const SnackBar(
          content: Text('No trees in this society to inspect yet.'),
        ),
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
                        .map(
                          (t) => DropdownMenuItem(
                            value: t.id,
                            child: Text('${t.label} (${t.speciesId})'),
                          ),
                        )
                        .toList(),
                    onChanged: (v) =>
                        setLocal(() => selectedTreeId = v ?? selectedTreeId),
                  ),
                  const SizedBox(height: 10),
                  DropdownButtonFormField<TreeHealthStatus>(
                    initialValue: health,
                    decoration: const InputDecoration(
                      labelText: 'Health Status',
                    ),
                    items: TreeHealthStatus.values
                        .map(
                          (h) =>
                              DropdownMenuItem(value: h, child: Text(h.label)),
                        )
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
                            decimal: true,
                          ),
                          decoration: const InputDecoration(
                            labelText: 'Obs. Girth cm (opt)',
                          ),
                        ),
                      ),
                      const SizedBox(width: 8),
                      Expanded(
                        child: TextField(
                          controller: heightCtrl,
                          keyboardType: const TextInputType.numberWithOptions(
                            decimal: true,
                          ),
                          decoration: const InputDecoration(
                            labelText: 'Obs. Height m (opt)',
                          ),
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
                    decoration: const InputDecoration(
                      labelText: 'Inspection Notes',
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
                  await ref
                      .read(repositoryProvider)
                      .recordTreeInspection(
                        treeId: selectedTreeId,
                        societyId: society.id,
                        inspectorId: user.id,
                        healthStatus: health,
                        observedCircumferenceCm: double.tryParse(
                          circCtrl.text.trim(),
                        ),
                        observedHeightM: double.tryParse(
                          heightCtrl.text.trim(),
                        ),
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
                child: Text(
                  'Field inspections, mortality checks & verified updates',
                ),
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
    BuildContext context,
    WidgetRef ref,
  ) async {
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
                        value: 'tree_damage',
                        child: Text('Tree Damage'),
                      ),
                      DropdownMenuItem(
                        value: 'dead_tree',
                        child: Text('Dead / Fallen Tree'),
                      ),
                      DropdownMenuItem(
                        value: 'illegal_cutting',
                        child: Text('Unauthorized Removal'),
                      ),
                      DropdownMenuItem(
                        value: 'park_maintenance',
                        child: Text('Park Maintenance'),
                      ),
                    ],
                    onChanged: (v) => setLocal(() => category = v ?? category),
                  ),
                  const SizedBox(height: 10),
                  TextField(
                    controller: descCtrl,
                    maxLines: 3,
                    decoration: const InputDecoration(
                      labelText: 'Details & Location *',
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
                  if (titleCtrl.text.trim().isEmpty ||
                      descCtrl.text.trim().isEmpty) {
                    return;
                  }
                  await ref
                      .read(repositoryProvider)
                      .submitComplaint(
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
    final notesCtrl = TextEditingController(
      text: complaint.resolutionNotes ?? '',
    );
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
                      .map(
                        (s) => DropdownMenuItem(value: s, child: Text(s.label)),
                      )
                      .toList(),
                  onChanged: (v) => setLocal(() => status = v ?? status),
                ),
                const SizedBox(height: 10),
                TextField(
                  controller: notesCtrl,
                  maxLines: 3,
                  decoration: const InputDecoration(
                    labelText: 'Resolution Notes',
                  ),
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
                  await ref
                      .read(repositoryProvider)
                      .resolveComplaint(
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
    final canResolve = session?.role.isSocietyStaff ?? false;

    return Column(
      children: [
        Padding(
          padding: const EdgeInsets.fromLTRB(16, 12, 16, 4),
          child: Row(
            children: [
              const Expanded(
                child: Text(
                  'Report damaged, dead, or removed trees & track resolution',
                ),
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
                return const Center(
                  child: Text('No environmental complaints recorded.'),
                );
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
