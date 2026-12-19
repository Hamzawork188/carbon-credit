import 'dart:async';
import 'dart:math' as math;

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:geolocator/geolocator.dart';
import 'package:go_router/go_router.dart';
import 'package:image_picker/image_picker.dart';
import 'package:sensors_plus/sensors_plus.dart';

import '../../core/constants/app_constants.dart';
import '../../core/theme/app_theme.dart';
import '../../core/utils/formatters.dart';
import '../../domain/models/carbon_calculation.dart';
import '../../domain/models/domain_enums.dart';
import '../../domain/services/carbon_calculator.dart';
import '../../domain/services/measurement_validator.dart';
import '../providers/app_providers.dart';

/// Measure Tree screen (FR-11, FR-12, FR-13, FR-14, FR-15, FR-16).
/// Includes V2 sensor-based Height Angle Tool: H = d * tan(theta) + eye_height.
class MeasureTreeScreen extends ConsumerStatefulWidget {
  const MeasureTreeScreen({super.key, required this.treeId});

  final String treeId;

  @override
  ConsumerState<MeasureTreeScreen> createState() => _MeasureTreeScreenState();
}

class _MeasureTreeScreenState extends ConsumerState<MeasureTreeScreen> {
  final _circCtrl = TextEditingController();
  final _heightCtrl = TextEditingController();
  MeasurementMethod _method = MeasurementMethod.tape;
  DateTime _measuredAt = DateTime.now();
  String? _photoPath;
  XFile? _photoFile;
  double? _lat;
  double? _lng;
  bool _saving = false;

  @override
  void dispose() {
    _circCtrl.dispose();
    _heightCtrl.dispose();
    super.dispose();
  }

  Future<void> _openHeightAngleTool() async {
    final computedHeight = await showDialog<double>(
      context: context,
      builder: (_) => const _HeightAngleDialog(),
    );
    if (computedHeight != null && mounted) {
      setState(() {
        _heightCtrl.text = computedHeight.toStringAsFixed(2);
        _method = MeasurementMethod.angle;
      });
    }
  }

  Future<void> _captureGps() async {
    try {
      var perm = await Geolocator.checkPermission();
      if (perm == LocationPermission.denied) {
        perm = await Geolocator.requestPermission();
      }
      if (perm == LocationPermission.denied ||
          perm == LocationPermission.deniedForever) {
        return;
      }
      final pos = await Geolocator.getCurrentPosition();
      setState(() {
        _lat = pos.latitude;
        _lng = pos.longitude;
      });
    } catch (e) {
      if (mounted) {
        ScaffoldMessenger.of(
          context,
        ).showSnackBar(SnackBar(content: Text('GPS unavailable: $e')));
      }
    }
  }

  Future<void> _pickPhoto() async {
    try {
      final file = await ImagePicker().pickImage(
        source: ImageSource.camera,
        imageQuality: 80,
      );
      if (file != null) {
        setState(() {
          _photoPath = file.path;
          _photoFile = file;
          _measuredAt = DateTime.now();
        });
        if (_lat == null || _lng == null) {
          await _captureGps();
        }
      }
    } catch (e) {
      if (mounted) {
        ScaffoldMessenger.of(
          context,
        ).showSnackBar(SnackBar(content: Text('Camera unavailable: $e')));
      }
    }
  }

  Future<void> _pickDate() async {
    final picked = await showDatePicker(
      context: context,
      initialDate: _measuredAt,
      firstDate: DateTime(2000),
      lastDate: DateTime.now(),
    );
    if (picked != null) {
      setState(() => _measuredAt = picked);
    }
  }

  Future<void> _save({
    required double circumferenceCm,
    required double heightM,
  }) async {
    final userId = ref.read(sessionProvider).value?.user?.id ?? 'local_user';
    setState(() => _saving = true);
    try {
      // Upload the mandatory photo first; if the upload fails we still keep the
      // local path so the reading can be saved offline.
      var photoUrl = _photoPath;
      final session = ref.read(sessionProvider).value;
      final societyId = session?.society?.id;
      if (societyId != null && _photoFile != null) {
        try {
          final bytes = await _photoFile!.readAsBytes();
          final uploaded = await ref
              .read(syncServiceProvider)
              .uploadMeasurementPhoto(
                societyId: societyId,
                treeId: widget.treeId,
                bytes: bytes,
                fileName: _photoFile!.name,
              );
          if (uploaded != null) photoUrl = uploaded;
        } catch (e) {
          debugPrint('[measure] photo upload failed: $e');
        }
      }

      await ref
          .read(repositoryProvider)
          .addMeasurement(
            treeId: widget.treeId,
            measuredAt: _measuredAt,
            circumferenceCm: circumferenceCm,
            heightM: heightM,
            method: _method,
            photoUrl: photoUrl,
            lat: _lat,
            lng: _lng,
            createdBy: userId,
            requirePhoto: true,
          );
      if (societyId != null) {
        try {
          await ref.read(syncServiceProvider).syncAll(societyId: societyId);
        } catch (e) {
          // Keep the pending row in the local cache for the next sync.
          debugPrint('[measure] cloud sync deferred: $e');
        }
      }
      ref.read(refreshCounterProvider.notifier).bump();
      if (mounted) context.pop();
    } catch (e) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(content: Text('Could not save measurement: $e')),
        );
      }
    } finally {
      if (mounted) setState(() => _saving = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final treeAsync = ref.watch(treeSummaryProvider(widget.treeId));
    final speciesAsync = ref.watch(speciesListProvider);
    final paramsAsync = ref.watch(carbonParametersProvider);
    final session = ref.watch(sessionProvider).value;
    final isStaff = session?.role.canVerifyTrees ?? false;

    return Scaffold(
      appBar: AppBar(title: const Text('Measure Tree')),
      body: treeAsync.when(
        data: (tree) {
          final species = speciesAsync.value
              ?.where((s) => s.id == tree.speciesId)
              .firstOrNull;
          final params = paramsAsync.value ?? const CarbonParameters();

          final circ = double.tryParse(_circCtrl.text.trim());
          final height = double.tryParse(_heightCtrl.text.trim());

          final prevItem = tree.latestValidMeasurement;
          final previousSnapshot = prevItem == null
              ? null
              : PreviousMeasurementSnapshot(
                  measuredAt: prevItem.measuredAt,
                  circumferenceCm: prevItem.circumferenceCm,
                  dbhCm: prevItem.dbhCm,
                  heightM: prevItem.heightM,
                );

          final validation = const MeasurementValidator().validate(
            circumferenceCm: circ,
            heightM: height,
            measuredAt: _measuredAt,
            previous: previousSnapshot,
            isUnsupportedPlantForm: tree.isUnsupportedForm,
          );

          CarbonCalculationResult? preview;
          if (validation.canSave && circ != null && height != null) {
            preview = CarbonCalculator(parameters: params)
                .calculateFromCircumference(
                  circumferenceCm: circ,
                  heightM: height,
                  woodDensityGPerCm3: species?.woodDensity,
                );
          }

          return ListView(
            padding: const EdgeInsets.all(16),
            children: [
              Card(
                child: ListTile(
                  leading: Icon(Icons.park, color: AppTheme.accentOf(context)),
                  title: Text('${tree.label} • ${tree.speciesName}'),
                  subtitle: Text(
                    prevItem == null
                        ? 'First measurement'
                        : 'Last: ${prevItem.circumferenceCm.toStringAsFixed(1)} cm circ, ${prevItem.heightM.toStringAsFixed(1)} m (${AppFormatters.date(prevItem.measuredAt)})',
                  ),
                ),
              ),
              const SizedBox(height: 8),
              Card(
                child: Padding(
                  padding: const EdgeInsets.all(16),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    children: [
                      TextField(
                        controller: _circCtrl,
                        keyboardType: const TextInputType.numberWithOptions(
                          decimal: true,
                        ),
                        decoration: const InputDecoration(
                          labelText: 'Girth / circumference at 1.3 m (cm) *',
                          hintText: 'e.g. 94.25',
                          prefixIcon: Icon(Icons.straighten),
                        ),
                        onChanged: (_) => setState(() {}),
                      ),
                      const SizedBox(height: 12),
                      Row(
                        children: [
                          Expanded(
                            child: TextField(
                              controller: _heightCtrl,
                              keyboardType:
                                  const TextInputType.numberWithOptions(
                                    decimal: true,
                                  ),
                              decoration: const InputDecoration(
                                labelText: 'Tree Height (m) *',
                                hintText: 'e.g. 12.0',
                                prefixIcon: Icon(Icons.height),
                              ),
                              onChanged: (_) => setState(() {}),
                            ),
                          ),
                          const SizedBox(width: 8),
                          OutlinedButton.icon(
                            onPressed: _openHeightAngleTool,
                            icon: const Icon(Icons.architecture),
                            label: const Text('Angle Tool'),
                          ),
                        ],
                      ),
                      const SizedBox(height: 12),
                      DropdownButtonFormField<MeasurementMethod>(
                        initialValue: _method,
                        decoration: const InputDecoration(
                          labelText: 'Measurement Method',
                          prefixIcon: Icon(Icons.build_outlined),
                        ),
                        items:
                            const [
                                  MeasurementMethod.tape,
                                  MeasurementMethod.manual,
                                  MeasurementMethod.angle,
                                ]
                                .map(
                                  (m) => DropdownMenuItem(
                                    value: m,
                                    child: Text(m.label),
                                  ),
                                )
                                .toList(),
                        onChanged: (v) {
                          if (v != null) setState(() => _method = v);
                        },
                      ),
                      const SizedBox(height: 12),
                      Wrap(
                        spacing: 8,
                        runSpacing: 8,
                        children: [
                          OutlinedButton.icon(
                            onPressed: _pickDate,
                            icon: const Icon(Icons.event),
                            label: Text(
                              'Date: ${AppFormatters.date(_measuredAt)}',
                            ),
                          ),
                          OutlinedButton.icon(
                            onPressed: _pickPhoto,
                            icon: const Icon(Icons.camera_alt_outlined),
                            label: Text(
                              _photoPath == null
                                  ? 'Add Photo (required)'
                                  : 'Photo Added',
                            ),
                          ),
                          OutlinedButton.icon(
                            onPressed: _captureGps,
                            icon: const Icon(Icons.my_location),
                            label: Text(
                              _lat == null ? 'Tag GPS' : 'GPS Tagged',
                            ),
                          ),
                        ],
                      ),
                      if (_photoPath == null) ...[
                        const SizedBox(height: 8),
                        Text(
                          'A photo is mandatory for every measurement.',
                          style: TextStyle(color: Colors.red.shade700),
                        ),
                      ],
                      const SizedBox(height: 8),
                      Text(
                        isStaff
                            ? 'Officer measurement: approved immediately unless a value dropped versus the last approved reading.'
                            : 'Your reading is submitted for Environmental Officer approval. Pending readings do not affect totals.',
                        style: Theme.of(context).textTheme.bodySmall,
                      ),
                    ],
                  ),
                ),
              ),
              if (validation.issues.isNotEmpty) ...[
                const SizedBox(height: 8),
                ...validation.issues.map(
                  (issue) => Card(
                    color: issue.severity == ValidationSeverity.error
                        ? AppTheme.softTint(context, Colors.red.shade50)
                        : AppTheme.softTint(context, Colors.amber.shade50),
                    child: ListTile(
                      leading: Icon(
                        issue.severity == ValidationSeverity.error
                            ? Icons.error_outline
                            : Icons.warning_amber_rounded,
                        color: issue.severity == ValidationSeverity.error
                            ? Colors.red.shade800
                            : AppTheme.warningAmber,
                      ),
                      title: Text(issue.message),
                    ),
                  ),
                ),
              ],
              if (preview != null) ...[
                const SizedBox(height: 8),
                Card(
                  color: AppTheme.softTint(context, Colors.green.shade50),
                  child: Padding(
                    padding: const EdgeInsets.all(16),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          'Live Result Preview',
                          style: Theme.of(context).textTheme.titleMedium
                              ?.copyWith(
                                fontWeight: FontWeight.bold,
                                color: AppTheme.accentOf(context),
                              ),
                        ),
                        const SizedBox(height: 8),
                        Text('DBH: ${AppFormatters.cm(preview.dbhCm)}'),
                        Text(
                          'AGB: ${AppFormatters.kg(preview.agbKg)} • Roots: ${AppFormatters.kg(preview.bgbKg)}',
                        ),
                        Text(
                          'Total Biomass: ${AppFormatters.kg(preview.totalBiomassKg)}',
                        ),
                        Text('Carbon: ${AppFormatters.kg(preview.carbonKg)}'),
                        const SizedBox(height: 4),
                        Text(
                          'Estimated CO₂e Stock: ${AppFormatters.kg(preview.co2eKg)} (${AppFormatters.tonnes(preview.co2eTonnes)})',
                          style: const TextStyle(fontWeight: FontWeight.bold),
                        ),
                        Text(
                          'Range (±${preview.co2eKgRange.uncertaintyPercent.toStringAsFixed(0)}%): '
                          '${AppFormatters.co2eRangeKg(preview.co2eKgRange.min, preview.co2eKgRange.max)}',
                          style: Theme.of(context).textTheme.bodySmall,
                        ),
                        const SizedBox(height: 4),
                        Text(
                          AppConstants.estimatedCreditLabel,
                          style: Theme.of(context).textTheme.labelSmall,
                        ),
                      ],
                    ),
                  ),
                ),
              ],
              const SizedBox(height: 16),
              ElevatedButton.icon(
                onPressed:
                    (!_saving &&
                        validation.canSave &&
                        _photoPath != null &&
                        circ != null &&
                        height != null)
                    ? () => _save(circumferenceCm: circ, heightM: height)
                    : null,
                icon: const Icon(Icons.save),
                label: Text(_saving ? 'Saving...' : 'Save Measurement'),
              ),
            ],
          );
        },
        loading: () => const Center(child: CircularProgressIndicator()),
        error: (err, _) => Center(child: Text('Error: $err')),
      ),
    );
  }
}

/// V2 Height Angle Tool (Section 16): H = d * tan(theta) + eye_height.
class _HeightAngleDialog extends StatefulWidget {
  const _HeightAngleDialog();

  @override
  State<_HeightAngleDialog> createState() => _HeightAngleDialogState();
}

class _HeightAngleDialogState extends State<_HeightAngleDialog> {
  final _distanceCtrl = TextEditingController(text: '10.0');
  final _eyeHeightCtrl = TextEditingController(text: '1.6');
  final _angleCtrl = TextEditingController(text: '45.0');
  StreamSubscription<AccelerometerEvent>? _accelSub;
  double _liveAngleDeg = 45.0;
  bool _lockAngle = false;

  @override
  void initState() {
    super.initState();
    try {
      _accelSub = accelerometerEventStream().listen((event) {
        if (_lockAngle || !mounted) return;
        // Estimate pitch angle from gravity vector when aiming phone top at treetop
        final pitchRad = math.atan2(
          event.z.abs(),
          math.sqrt(event.x * event.x + event.y * event.y),
        );
        final deg = (pitchRad * 180.0 / math.pi).clamp(1.0, 85.0);
        setState(() {
          _liveAngleDeg = deg;
          _angleCtrl.text = deg.toStringAsFixed(1);
        });
      });
    } catch (_) {
      // Desktop / test environment without accelerometer sensors: allow manual angle entry.
    }
  }

  @override
  void dispose() {
    _accelSub?.cancel();
    _distanceCtrl.dispose();
    _eyeHeightCtrl.dispose();
    _angleCtrl.dispose();
    super.dispose();
  }

  double get _computedHeight {
    final d = double.tryParse(_distanceCtrl.text.trim()) ?? 10.0;
    final eye = double.tryParse(_eyeHeightCtrl.text.trim()) ?? 1.6;
    final deg = double.tryParse(_angleCtrl.text.trim()) ?? _liveAngleDeg;
    return CarbonCalculator.estimateHeightFromAngle(
      distanceM: d,
      angleDeg: deg,
      eyeHeightM: eye,
    );
  }

  @override
  Widget build(BuildContext context) {
    return AlertDialog(
      title: const Text('Height Angle Tool'),
      content: SingleChildScrollView(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            const Text(
              'Stand at a known distance from the trunk, point your phone toward the treetop, and lock the angle (or enter angle manually).',
              style: TextStyle(fontSize: 12),
            ),
            const SizedBox(height: 12),
            TextField(
              controller: _distanceCtrl,
              keyboardType: const TextInputType.numberWithOptions(
                decimal: true,
              ),
              decoration: const InputDecoration(
                labelText: 'Distance to tree (m)',
              ),
              onChanged: (_) => setState(() {}),
            ),
            const SizedBox(height: 10),
            TextField(
              controller: _eyeHeightCtrl,
              keyboardType: const TextInputType.numberWithOptions(
                decimal: true,
              ),
              decoration: const InputDecoration(labelText: 'Eye height (m)'),
              onChanged: (_) => setState(() {}),
            ),
            const SizedBox(height: 10),
            TextField(
              controller: _angleCtrl,
              keyboardType: const TextInputType.numberWithOptions(
                decimal: true,
              ),
              decoration: const InputDecoration(
                labelText: 'Elevation angle θ (degrees)',
              ),
              onChanged: (_) => setState(() {
                _lockAngle = true;
              }),
            ),
            const SizedBox(height: 8),
            SwitchListTile(
              contentPadding: EdgeInsets.zero,
              title: const Text('Lock angle'),
              value: _lockAngle,
              onChanged: (v) => setState(() => _lockAngle = v),
            ),
            const SizedBox(height: 6),
            Text(
              'Estimated Height: ${_computedHeight.toStringAsFixed(2)} m',
              style: Theme.of(context).textTheme.titleMedium?.copyWith(
                fontWeight: FontWeight.bold,
                color: AppTheme.accentOf(context),
              ),
            ),
          ],
        ),
      ),
      actions: [
        TextButton(
          onPressed: () => Navigator.pop(context),
          child: const Text('Cancel'),
        ),
        ElevatedButton(
          onPressed: () => Navigator.pop(context, _computedHeight),
          child: const Text('Use Height'),
        ),
      ],
    );
  }
}
