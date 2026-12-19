import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:geolocator/geolocator.dart';
import 'package:go_router/go_router.dart';
import 'package:image_picker/image_picker.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../../core/theme/app_theme.dart';
import '../../data/repositories/carbon_repository_workflows.dart';
import '../../domain/models/domain_enums.dart';
import '../../domain/services/authorization_service.dart';
import '../../domain/models/carbon_calculation.dart';
import '../../domain/services/carbon_calculator.dart';
import '../providers/app_providers.dart';
import '../widgets/platform_image.dart';

/// Add or Edit Tree screen (FR-8, FR-9, FR-10).
class AddEditTreeScreen extends ConsumerStatefulWidget {
  const AddEditTreeScreen({
    super.key,
    required this.houseId,
    this.treeId,
    this.requestId,
  });

  final String houseId;
  final String? treeId;
  final String? requestId;

  bool get isEditing => treeId != null;
  bool get isEditingRequest => requestId != null;

  @override
  ConsumerState<AddEditTreeScreen> createState() => _AddEditTreeScreenState();
}

class _AddEditTreeScreenState extends ConsumerState<AddEditTreeScreen> {
  final _formKey = GlobalKey<FormState>();
  final _labelCtrl = TextEditingController();
  final _yearCtrl = TextEditingController();
  final _latCtrl = TextEditingController();
  final _lngCtrl = TextEditingController();
  final _circCtrl = TextEditingController();
  final _heightCtrl = TextEditingController();
  final _notesCtrl = TextEditingController();

  String _speciesId = 'neem';
  TreeStatus _status = TreeStatus.alive;
  bool _isUnsupportedForm = false;
  String? _photoPath;
  XFile? _photoFile;
  DateTime? _photoCapturedAt;
  bool _saving = false;
  bool _initialized = false;
  String _officerNotes = '';

  @override
  void initState() {
    super.initState();
    if (widget.isEditing) {
      _loadExisting();
    } else if (widget.isEditingRequest) {
      _loadExistingRequest();
    } else {
      _initialized = true;
      WidgetsBinding.instance.addPostFrameCallback(
        (_) => _showFirstTreeGuide(),
      );
    }
  }

  Future<void> _showFirstTreeGuide() async {
    if (!mounted || widget.isEditingRequest || widget.isEditing) return;
    final prefs = await SharedPreferences.getInstance();
    const key = 'tree_add_guide_seen_v1';
    if (prefs.getBool(key) == true || !mounted) return;
    var urdu = false;
    await showDialog<void>(
      context: context,
      barrierDismissible: false,
      builder: (dialogContext) => StatefulBuilder(
        builder: (dialogContext, setLocal) => AlertDialog(
          title: Text(urdu ? 'درخت شامل کرنے کا طریقہ' : 'How to add a tree'),
          content: SizedBox(
            width: 440,
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                SegmentedButton<bool>(
                  segments: const [
                    ButtonSegment(value: false, label: Text('English')),
                    ButtonSegment(value: true, label: Text('اردو')),
                  ],
                  selected: {urdu},
                  onSelectionChanged: (v) => setLocal(() => urdu = v.first),
                ),
                const SizedBox(height: 16),
                Text(
                  urdu
                      ? '1. درخت کی قسم اور نام منتخب کریں۔\n2. سینے کی اونچائی پر گِردائی اور درخت کی اونچائی ناپیں۔\n3. صاف نئی تصویر لیں اور درست GPS مقام شامل کریں۔\n4. درخواست افسر کو منظوری کے لیے بھیجیں۔\n5. منظوری کے بعد ہر 90 دن میں دوبارہ پیمائش ضروری ہے۔'
                      : '1. Choose the tree species and a clear name.\n2. Measure trunk circumference at chest height and tree height.\n3. Take a clear current photo and add the correct GPS location.\n4. Submit for officer verification; the tree counts after approval.\n5. Measure again every 90 days to keep the tree active.',
                ),
              ],
            ),
          ),
          actions: [
            FilledButton(
              onPressed: () => Navigator.pop(dialogContext),
              child: Text(urdu ? 'سمجھ گیا' : 'Got it'),
            ),
          ],
        ),
      ),
    );
    await prefs.setBool(key, true);
  }

  Future<void> _loadExistingRequest() async {
    final req = await ref
        .read(repositoryProvider)
        .getTreeRequestById(widget.requestId!);
    if (req != null && mounted) {
      setState(() {
        _labelCtrl.text = req.label;
        _speciesId = req.speciesId;
        _yearCtrl.text = req.plantedYear?.toString() ?? '';
        _latCtrl.text = req.lat?.toStringAsFixed(6) ?? '';
        _lngCtrl.text = req.lng?.toStringAsFixed(6) ?? '';
        _circCtrl.text = req.estimatedCircumferenceCm > 0
            ? req.estimatedCircumferenceCm.toString()
            : '';
        _heightCtrl.text = req.estimatedHeightM > 0
            ? req.estimatedHeightM.toString()
            : '';
        _notesCtrl.text = req.notes;
        _photoPath = req.photoUrl;
        _officerNotes = req.officerNotes;
        _initialized = true;
      });
    } else if (mounted) {
      setState(() => _initialized = true);
    }
  }

  Future<void> _loadExisting() async {
    final tree = await ref.read(repositoryProvider).getTree(widget.treeId!);
    if (tree != null && mounted) {
      setState(() {
        _labelCtrl.text = tree.label;
        _speciesId = tree.speciesId;
        _yearCtrl.text = tree.plantedYear?.toString() ?? '';
        _latCtrl.text = tree.lat?.toStringAsFixed(6) ?? '';
        _lngCtrl.text = tree.lng?.toStringAsFixed(6) ?? '';
        _notesCtrl.text = tree.notes;
        _status = TreeStatus.fromDb(tree.status);
        _isUnsupportedForm = tree.isUnsupportedForm;
        _photoPath = tree.photoUrl;
        _initialized = true;
      });
    }
  }

  @override
  void dispose() {
    _labelCtrl.dispose();
    _yearCtrl.dispose();
    _latCtrl.dispose();
    _lngCtrl.dispose();
    _circCtrl.dispose();
    _heightCtrl.dispose();
    _notesCtrl.dispose();
    super.dispose();
  }

  Future<void> _captureGps() async {
    try {
      final serviceEnabled = await Geolocator.isLocationServiceEnabled();
      if (!serviceEnabled) {
        if (mounted) {
          ScaffoldMessenger.of(context).showSnackBar(
            const SnackBar(content: Text('Location services are disabled.')),
          );
        }
        return;
      }
      var permission = await Geolocator.checkPermission();
      if (permission == LocationPermission.denied) {
        permission = await Geolocator.requestPermission();
      }
      if (permission == LocationPermission.denied ||
          permission == LocationPermission.deniedForever) {
        if (mounted) {
          ScaffoldMessenger.of(context).showSnackBar(
            const SnackBar(
              content: Text(
                'Location permission denied. You can enter coordinates manually.',
              ),
            ),
          );
        }
        return;
      }
      final pos = await Geolocator.getCurrentPosition();
      setState(() {
        _latCtrl.text = pos.latitude.toStringAsFixed(6);
        _lngCtrl.text = pos.longitude.toStringAsFixed(6);
      });
    } catch (e) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(content: Text('GPS unavailable on this device: $e')),
        );
      }
    }
  }

  Future<void> _pickPhoto(ImageSource source) async {
    try {
      final picker = ImagePicker();
      final file = await picker.pickImage(source: source, imageQuality: 80);
      if (file != null) {
        setState(() {
          _photoPath = file.path;
          _photoFile = file;
          _photoCapturedAt = DateTime.now().toUtc();
        });
        if (source == ImageSource.camera &&
            (_latCtrl.text.trim().isEmpty || _lngCtrl.text.trim().isEmpty)) {
          await _captureGps();
        }
      }
    } catch (e) {
      if (mounted) {
        ScaffoldMessenger.of(
          context,
        ).showSnackBar(SnackBar(content: Text('Could not pick photo: $e')));
      }
    }
  }

  Future<void> _save() async {
    if (_saving) return;
    if (!_formKey.currentState!.validate()) return;
    final session = ref.read(sessionProvider).value;
    final userId = session?.user?.id ?? 'local_user';
    final role = session?.role ?? UserRole.resident;
    if (_photoPath == null || _photoPath!.trim().isEmpty) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text('A photo of the tree is mandatory.')),
      );
      return;
    }
    setState(() => _saving = true);

    try {
      final year = int.tryParse(_yearCtrl.text.trim());
      final lat = double.tryParse(_latCtrl.text.trim());
      final lng = double.tryParse(_lngCtrl.text.trim());
      final repo = ref.read(repositoryProvider);

      if (widget.isEditingRequest) {
        final societyId = session?.society?.id;
        var photoUrl = _photoPath ?? '';
        if (_photoFile != null && societyId != null) {
          try {
            final bytes = await _photoFile!.readAsBytes();
            final uploaded = await ref
                .read(syncServiceProvider)
                .uploadTreeRequestPhoto(
                  societyId: societyId,
                  bytes: bytes,
                  fileName: _photoFile!.name,
                );
            if (uploaded != null) photoUrl = uploaded;
          } catch (e) {
            debugPrint('[tree request] photo upload failed: $e');
          }
        }
        await repo.resubmitTreeRequest(
          requestId: widget.requestId!,
          residentId: userId,
          speciesId: _speciesId,
          label: _labelCtrl.text,
          plantedYear: year,
          estimatedCircumferenceCm: double.tryParse(_circCtrl.text.trim()),
          estimatedHeightM: double.tryParse(_heightCtrl.text.trim()),
          lat: lat,
          lng: lng,
          photoUrl: photoUrl,
          notes: _notesCtrl.text,
        );
        if (societyId != null) {
          try {
            await ref.read(syncServiceProvider).syncAll(societyId: societyId);
          } catch (_) {}
        }
        ref.read(refreshCounterProvider.notifier).bump();
        if (mounted) {
          ScaffoldMessenger.of(context).showSnackBar(
            const SnackBar(
              content: Text('Tree updated and resubmitted for officer review.'),
            ),
          );
          context.pop();
        }
      } else if (widget.isEditing) {
        await repo.updateTree(
          treeId: widget.treeId!,
          speciesId: _speciesId,
          label: _labelCtrl.text,
          plantedYear: year,
          clearPlantedYear: _yearCtrl.text.trim().isEmpty,
          lat: lat,
          lng: lng,
          photoUrl: _photoPath,
          notes: _notesCtrl.text,
          status: _status,
          isUnsupportedForm: _isUnsupportedForm,
          actorId: userId,
        );
        ref.read(refreshCounterProvider.notifier).bump();
        if (mounted) context.pop();
      } else if (AuthorizationService.canAddInventoryTreeDirectly(role)) {
        final created = await repo.addTree(
          houseId: widget.houseId,
          speciesId: _speciesId,
          label: _labelCtrl.text,
          plantedYear: year,
          lat: lat,
          lng: lng,
          photoUrl: _photoPath,
          notes: _notesCtrl.text,
          status: _status,
          isUnsupportedForm: _isUnsupportedForm,
          createdBy: userId,
        );
        ref.read(refreshCounterProvider.notifier).bump();
        if (mounted) {
          context.pushReplacement('/tree/${created.id}/measure');
        }
      } else {
        final societyId = session?.society?.id;
        if (societyId == null) {
          throw StateError('Join a society before submitting a tree request.');
        }
        var photoUrl = _photoPath;
        if (_photoFile != null) {
          try {
            final bytes = await _photoFile!.readAsBytes();
            final uploaded = await ref
                .read(syncServiceProvider)
                .uploadTreeRequestPhoto(
                  societyId: societyId,
                  bytes: bytes,
                  fileName: _photoFile!.name,
                );
            if (uploaded != null) photoUrl = uploaded;
          } catch (e) {
            debugPrint('[tree request] photo upload failed: $e');
          }
        }
        await repo.submitTreeRequest(
          societyId: societyId,
          houseId: widget.houseId,
          requestedBy: userId,
          speciesId: _speciesId,
          label: _labelCtrl.text,
          ownershipType: TreeOwnershipType.privateResident,
          plantedYear: year,
          estimatedCircumferenceCm: double.tryParse(_circCtrl.text.trim()) ?? 0,
          estimatedHeightM: double.tryParse(_heightCtrl.text.trim()) ?? 0,
          lat: lat,
          lng: lng,
          photoUrl: photoUrl,
          notes: _notesCtrl.text,
        );
        try {
          await ref.read(syncServiceProvider).syncAll(societyId: societyId);
        } catch (_) {}
        ref.read(refreshCounterProvider.notifier).bump();
        if (mounted) {
          ScaffoldMessenger.of(context).showSnackBar(
            const SnackBar(
              content: Text(
                'Tree request submitted for Environmental Officer verification.',
              ),
            ),
          );
          context.pop();
        }
      }
    } catch (e) {
      if (mounted) {
        ScaffoldMessenger.of(
          context,
        ).showSnackBar(SnackBar(content: Text('Could not save: $e')));
      }
    } finally {
      if (mounted) setState(() => _saving = false);
    }
  }

  Widget _buildEstimateCard(
    double? woodDensity,
    BuildContext context,
    WidgetRef ref,
  ) {
    final circ = double.tryParse(_circCtrl.text.trim());
    final height = double.tryParse(_heightCtrl.text.trim());
    CarbonCalculationResult? result;
    if (circ != null && circ > 0 && height != null && height > 0) {
      try {
        final params =
            ref.watch(carbonParametersProvider).value ??
            const CarbonParameters();
        result = CarbonCalculator(parameters: params)
            .calculateFromCircumference(
              circumferenceCm: circ,
              heightM: height,
              woodDensityGPerCm3: woodDensity,
            );
      } catch (_) {}
    }
    if (result == null) return const SizedBox.shrink();
    return Card(
      color: AppTheme.softTint(context, Colors.green.shade50),
      child: ListTile(
        dense: true,
        leading: Icon(Icons.eco_outlined, color: AppTheme.accentOf(context)),
        title: Text(
          'Estimated carbon: ~${result.co2eKg.toStringAsFixed(1)} kg CO₂e',
          style: const TextStyle(fontWeight: FontWeight.w600),
        ),
        subtitle: const Text(
          'Approximate — the officer\'s verified measurement replaces this.',
        ),
      ),
    );
  }

  Future<void> _softDelete() async {
    final confirm = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: const Text('Remove Tree from Totals?'),
        content: const Text(
          'Deleted trees remain in history for auditability but are excluded from house and society totals.',
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(ctx, false),
            child: const Text('Cancel'),
          ),
          ElevatedButton(
            style: ElevatedButton.styleFrom(
              backgroundColor: Colors.red.shade700,
            ),
            onPressed: () => Navigator.pop(ctx, true),
            child: const Text('Delete'),
          ),
        ],
      ),
    );
    if (confirm != true) return;
    final userId = ref.read(sessionProvider).value?.user?.id ?? 'local_user';
    await ref
        .read(repositoryProvider)
        .softDeleteTree(treeId: widget.treeId!, actorId: userId);
    ref.read(refreshCounterProvider.notifier).bump();
    if (mounted) {
      context.go('/house/${widget.houseId}');
    }
  }

  @override
  Widget build(BuildContext context) {
    final speciesAsync = ref.watch(speciesListProvider);
    final role = ref.watch(sessionProvider).value?.role ?? UserRole.resident;
    final canAddDirectly = AuthorizationService.canAddInventoryTreeDirectly(
      role,
    );

    return Scaffold(
      appBar: AppBar(
        title: Text(
          widget.isEditingRequest
              ? 'Edit & Resubmit Tree'
              : (widget.isEditing ? 'Edit Tree' : 'Add Tree'),
        ),
        actions: [
          if (widget.isEditing)
            IconButton(
              tooltip: 'Delete tree',
              icon: const Icon(Icons.delete_outline),
              onPressed: _softDelete,
            ),
        ],
      ),
      body: !_initialized
          ? const Center(child: CircularProgressIndicator())
          : speciesAsync.when(
              data: (speciesList) {
                if (speciesList.isNotEmpty &&
                    !speciesList.any((s) => s.id == _speciesId)) {
                  _speciesId = speciesList.first.id;
                }
                return Form(
                  key: _formKey,
                  child: ListView(
                    padding: const EdgeInsets.all(16),
                    children: [
                      if (_officerNotes.isNotEmpty) ...[
                        Container(
                          padding: const EdgeInsets.all(12),
                          decoration: BoxDecoration(
                            color: Colors.red.withValues(alpha: 0.08),
                            borderRadius: BorderRadius.circular(8),
                            border: Border.all(
                              color: Colors.red.withValues(alpha: 0.3),
                            ),
                          ),
                          child: Text(
                            'Officer Remarks: $_officerNotes',
                            style: TextStyle(color: Colors.red.shade800),
                          ),
                        ),
                        const SizedBox(height: 12),
                      ],
                      TextFormField(
                        controller: _labelCtrl,
                        decoration: const InputDecoration(
                          labelText: 'Tree Label / Number *',
                          hintText: 'e.g. Tree #1 - Front Gate',
                          prefixIcon: Icon(Icons.label_outline),
                        ),
                        validator: (v) => (v == null || v.trim().isEmpty)
                            ? 'Enter a tree label'
                            : null,
                      ),
                      const SizedBox(height: 12),
                      DropdownButtonFormField<String>(
                        initialValue: _speciesId,
                        isExpanded: true,
                        decoration: const InputDecoration(
                          labelText: 'Species *',
                          prefixIcon: Icon(Icons.park_outlined),
                        ),
                        items: speciesList
                            .map(
                              (s) => DropdownMenuItem(
                                value: s.id,
                                child: Text(
                                  '${s.commonName} (${s.scientificName})',
                                  overflow: TextOverflow.ellipsis,
                                ),
                              ),
                            )
                            .toList(),
                        onChanged: (v) {
                          if (v != null) setState(() => _speciesId = v);
                        },
                      ),
                      const SizedBox(height: 12),
                      DropdownButtonFormField<TreeStatus>(
                        initialValue: _status,
                        decoration: const InputDecoration(
                          labelText: 'Status',
                          prefixIcon: Icon(Icons.favorite_border),
                        ),
                        items: TreeStatus.values
                            .map(
                              (st) => DropdownMenuItem(
                                value: st,
                                child: Text(st.label),
                              ),
                            )
                            .toList(),
                        onChanged: (v) {
                          if (v != null) setState(() => _status = v);
                        },
                      ),
                      const SizedBox(height: 12),
                      TextFormField(
                        controller: _yearCtrl,
                        keyboardType: TextInputType.number,
                        decoration: const InputDecoration(
                          labelText: 'Planting Year (optional)',
                          hintText: 'e.g. 2019',
                          prefixIcon: Icon(Icons.calendar_today_outlined),
                        ),
                        validator: (v) {
                          final raw = v?.trim() ?? '';
                          if (raw.isEmpty) return null;
                          final year = int.tryParse(raw);
                          final maxYear = DateTime.now().year;
                          if (year == null || year < 1900 || year > maxYear) {
                            return 'Enter a year between 1900 and $maxYear';
                          }
                          return null;
                        },
                      ),
                      const SizedBox(height: 12),
                      SwitchListTile(
                        contentPadding: EdgeInsets.zero,
                        title: const Text('Palm, bamboo, or multi-stem shrub'),
                        subtitle: const Text(
                          'Flags allometric warning (out of scope for V1)',
                        ),
                        value: _isUnsupportedForm,
                        onChanged: (v) =>
                            setState(() => _isUnsupportedForm = v),
                      ),
                      const Divider(),
                      Text(
                        'Location & Photo (Privacy Consent)',
                        style: Theme.of(context).textTheme.titleSmall?.copyWith(
                          fontWeight: FontWeight.bold,
                        ),
                      ),
                      const SizedBox(height: 4),
                      Text(
                        'A clear photo of the tree is mandatory for registration. The officer reviews this photo before approving the tree.',
                        style: Theme.of(context).textTheme.bodySmall,
                      ),
                      const SizedBox(height: 8),
                      Row(
                        children: [
                          Expanded(
                            child: TextFormField(
                              controller: _latCtrl,
                              keyboardType:
                                  const TextInputType.numberWithOptions(
                                    decimal: true,
                                    signed: true,
                                  ),
                              decoration: const InputDecoration(
                                labelText: 'Latitude',
                              ),
                              validator: (v) {
                                final raw = v?.trim() ?? '';
                                if (raw.isEmpty) return null;
                                final lat = double.tryParse(raw);
                                if (lat == null || lat < -90 || lat > 90) {
                                  return 'Lat -90..90';
                                }
                                return null;
                              },
                            ),
                          ),
                          const SizedBox(width: 8),
                          Expanded(
                            child: TextFormField(
                              controller: _lngCtrl,
                              keyboardType:
                                  const TextInputType.numberWithOptions(
                                    decimal: true,
                                    signed: true,
                                  ),
                              decoration: const InputDecoration(
                                labelText: 'Longitude',
                              ),
                              validator: (v) {
                                final raw = v?.trim() ?? '';
                                if (raw.isEmpty) return null;
                                final lng = double.tryParse(raw);
                                if (lng == null || lng < -180 || lng > 180) {
                                  return 'Lng -180..180';
                                }
                                return null;
                              },
                            ),
                          ),
                          const SizedBox(width: 8),
                          IconButton.filledTonal(
                            tooltip: 'Use current GPS',
                            onPressed: _captureGps,
                            icon: const Icon(Icons.my_location),
                          ),
                        ],
                      ),
                      const SizedBox(height: 12),
                      Row(
                        children: [
                          OutlinedButton.icon(
                            onPressed: () => _pickPhoto(ImageSource.camera),
                            icon: const Icon(Icons.camera_alt_outlined),
                            label: const Text('Camera (required)'),
                          ),
                          const SizedBox(width: 8),
                          OutlinedButton.icon(
                            onPressed: () => _pickPhoto(ImageSource.gallery),
                            icon: const Icon(Icons.photo_library_outlined),
                            label: const Text('Gallery (required)'),
                          ),
                        ],
                      ),
                      if (_photoPath == null || _photoPath!.trim().isEmpty)
                        Padding(
                          padding: const EdgeInsets.only(top: 8),
                          child: Text(
                            'A tree photo is required before submitting.',
                            style: TextStyle(
                              color: Colors.red.shade700,
                              fontWeight: FontWeight.w600,
                            ),
                          ),
                        ),
                      if (_photoPath != null && _photoPath!.isNotEmpty) ...[
                        const SizedBox(height: 8),
                        ClipRRect(
                          borderRadius: BorderRadius.circular(10),
                          child: buildPlatformImage(
                            _photoPath!,
                            height: 140,
                            fallback: Text('Photo: $_photoPath'),
                          ),
                        ),
                        if (_photoCapturedAt != null)
                          Padding(
                            padding: const EdgeInsets.only(top: 4),
                            child: Text(
                              'Captured: ${_photoCapturedAt!.toLocal().toString().substring(0, 19)}'
                              '${_latCtrl.text.isNotEmpty && _lngCtrl.text.isNotEmpty ? ' • GPS: ${_latCtrl.text}, ${_lngCtrl.text}' : ''}',
                              style: Theme.of(context).textTheme.bodySmall,
                            ),
                          ),
                      ],
                      if (!widget.isEditing && !canAddDirectly) ...[
                        const Divider(),
                        Text(
                          'Measurements (Required)',
                          style: Theme.of(context).textTheme.titleSmall
                              ?.copyWith(fontWeight: FontWeight.bold),
                        ),
                        const SizedBox(height: 4),
                        Text(
                          'Measure the trunk circumference at about 1.3 m (4.3 ft) above ground '
                          'and the total tree height. These estimates let us show approximate '
                          'carbon value now — the officer verifies them during inspection.',
                          style: Theme.of(context).textTheme.bodySmall,
                        ),
                        const SizedBox(height: 12),
                        Row(
                          children: [
                            Expanded(
                              child: TextFormField(
                                controller: _circCtrl,
                                keyboardType:
                                    const TextInputType.numberWithOptions(
                                      decimal: true,
                                    ),
                                decoration: const InputDecoration(
                                  labelText: 'Trunk Circumference (cm) *',
                                  hintText: 'e.g. 75',
                                  prefixIcon: Icon(Icons.straighten),
                                ),
                                onChanged: (_) => setState(() {}),
                                validator: (v) {
                                  final raw = v?.trim() ?? '';
                                  final c = double.tryParse(raw);
                                  if (c == null || c <= 0 || c > 1000) {
                                    return 'Enter cm (e.g. 75)';
                                  }
                                  return null;
                                },
                              ),
                            ),
                            const SizedBox(width: 8),
                            Expanded(
                              child: TextFormField(
                                controller: _heightCtrl,
                                keyboardType:
                                    const TextInputType.numberWithOptions(
                                      decimal: true,
                                    ),
                                decoration: const InputDecoration(
                                  labelText: 'Height (m) *',
                                  hintText: 'e.g. 6.5',
                                  prefixIcon: Icon(Icons.height),
                                ),
                                onChanged: (_) => setState(() {}),
                                validator: (v) {
                                  final raw = v?.trim() ?? '';
                                  final h = double.tryParse(raw);
                                  if (h == null || h <= 0 || h > 120) {
                                    return 'Enter meters (e.g. 6.5)';
                                  }
                                  return null;
                                },
                              ),
                            ),
                          ],
                        ),
                        _buildEstimateCard(
                          speciesList
                              .where((s) => s.id == _speciesId)
                              .map((s) => s.woodDensity)
                              .firstOrNull,
                          context,
                          ref,
                        ),
                      ],
                      const SizedBox(height: 12),
                      TextFormField(
                        controller: _notesCtrl,
                        maxLines: 3,
                        decoration: const InputDecoration(
                          labelText: 'Notes',
                          hintText: 'Condition, shade, pruning notes...',
                        ),
                      ),
                      const SizedBox(height: 20),
                      ElevatedButton.icon(
                        onPressed: _saving ? null : _save,
                        icon: const Icon(Icons.save_outlined),
                        label: Text(
                          widget.isEditing
                              ? 'Save Changes'
                              : (canAddDirectly
                                    ? 'Save & Add First Measurement'
                                    : 'Submit Tree Request'),
                        ),
                      ),
                      if (!widget.isEditing && canAddDirectly)
                        Padding(
                          padding: const EdgeInsets.only(top: 8),
                          child: Text(
                            'Tip: Next step lets you enter circumference & height.',
                            textAlign: TextAlign.center,
                            style: TextStyle(color: AppTheme.accentOf(context)),
                          ),
                        ),
                      if (!widget.isEditing && !canAddDirectly)
                        const Padding(
                          padding: EdgeInsets.only(top: 8),
                          child: Text(
                            'Your tree photo and details go to the Environmental Officer for approval.',
                            textAlign: TextAlign.center,
                          ),
                        ),
                    ],
                  ),
                );
              },
              loading: () => const Center(child: CircularProgressIndicator()),
              error: (err, _) => Center(child: Text('Error: $err')),
            ),
    );
  }
}
