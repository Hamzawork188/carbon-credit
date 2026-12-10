import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:geolocator/geolocator.dart';
import 'package:go_router/go_router.dart';
import 'package:image_picker/image_picker.dart';

import '../../core/theme/app_theme.dart';
import '../../data/repositories/carbon_repository_workflows.dart';
import '../../domain/models/domain_enums.dart';
import '../../domain/services/authorization_service.dart';
import '../providers/app_providers.dart';
import '../widgets/platform_image.dart';

/// Add or Edit Tree screen (FR-8, FR-9, FR-10).
class AddEditTreeScreen extends ConsumerStatefulWidget {
  const AddEditTreeScreen({
    super.key,
    required this.houseId,
    this.treeId,
  });

  final String houseId;
  final String? treeId;

  bool get isEditing => treeId != null;

  @override
  ConsumerState<AddEditTreeScreen> createState() => _AddEditTreeScreenState();
}

class _AddEditTreeScreenState extends ConsumerState<AddEditTreeScreen> {
  final _formKey = GlobalKey<FormState>();
  final _labelCtrl = TextEditingController();
  final _yearCtrl = TextEditingController();
  final _latCtrl = TextEditingController();
  final _lngCtrl = TextEditingController();
  final _notesCtrl = TextEditingController();

  String _speciesId = 'neem';
  TreeStatus _status = TreeStatus.alive;
  bool _isUnsupportedForm = false;
  String? _photoPath;
  bool _saving = false;
  bool _initialized = false;

  @override
  void initState() {
    super.initState();
    if (widget.isEditing) {
      _loadExisting();
    } else {
      _initialized = true;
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
              content: Text('Location permission denied. You can enter coordinates manually.'),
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
        setState(() => _photoPath = file.path);
      }
    } catch (e) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(content: Text('Could not pick photo: $e')),
        );
      }
    }
  }

  Future<void> _save() async {
    if (!_formKey.currentState!.validate()) return;
    final session = ref.read(sessionProvider).value;
    final userId = session?.user?.id ?? 'local_user';
    final role = session?.role ?? UserRole.resident;
    setState(() => _saving = true);

    try {
      final year = int.tryParse(_yearCtrl.text.trim());
      final lat = double.tryParse(_latCtrl.text.trim());
      final lng = double.tryParse(_lngCtrl.text.trim());
      final repo = ref.read(repositoryProvider);

      if (widget.isEditing) {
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
        await repo.submitTreeRequest(
          societyId: societyId,
          houseId: widget.houseId,
          requestedBy: userId,
          speciesId: _speciesId,
          label: _labelCtrl.text,
          ownershipType: TreeOwnershipType.privateResident,
          plantedYear: year,
          lat: lat,
          lng: lng,
          photoUrl: _photoPath,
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
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(content: Text('Could not save: $e')),
        );
      }
    } finally {
      if (mounted) setState(() => _saving = false);
    }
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
            style: ElevatedButton.styleFrom(backgroundColor: Colors.red.shade700),
            onPressed: () => Navigator.pop(ctx, true),
            child: const Text('Delete'),
          ),
        ],
      ),
    );
    if (confirm != true) return;
    final userId = ref.read(sessionProvider).value?.user?.id ?? 'local_user';
    await ref.read(repositoryProvider).softDeleteTree(
          treeId: widget.treeId!,
          actorId: userId,
        );
    ref.read(refreshCounterProvider.notifier).bump();
    if (mounted) {
      context.go('/house/${widget.houseId}');
    }
  }

  @override
  Widget build(BuildContext context) {
    final speciesAsync = ref.watch(speciesListProvider);

    return Scaffold(
      appBar: AppBar(
        title: Text(widget.isEditing ? 'Edit Tree' : 'Add Tree'),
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
                        style: Theme.of(context)
                            .textTheme
                            .titleSmall
                            ?.copyWith(fontWeight: FontWeight.bold),
                      ),
                      const SizedBox(height: 4),
                      Text(
                        'GPS coordinates and photos are stored with your society record for measurement verification and can be deleted anytime in Settings.',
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
                            label: const Text('Camera'),
                          ),
                          const SizedBox(width: 8),
                          OutlinedButton.icon(
                            onPressed: () => _pickPhoto(ImageSource.gallery),
                            icon: const Icon(Icons.photo_library_outlined),
                            label: const Text('Gallery'),
                          ),
                        ],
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
                              : 'Save & Add First Measurement',
                        ),
                      ),
                      if (!widget.isEditing)
                        const Padding(
                          padding: EdgeInsets.only(top: 8),
                          child: Text(
                            'Tip: Next step lets you enter circumference & height.',
                            textAlign: TextAlign.center,
                            style: TextStyle(color: AppTheme.forestPrimary),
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
