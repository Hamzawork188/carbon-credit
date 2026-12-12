import 'dart:async';
import 'dart:math' as math;

import 'package:camera/camera.dart';
import 'package:flutter/material.dart';
import 'package:geolocator/geolocator.dart';
import 'package:sensors_plus/sensors_plus.dart';

import '../../core/theme/app_theme.dart';

/// Result returned by [GuidedMeasureScreen].
class GuidedMeasureResult {
  const GuidedMeasureResult({
    required this.circumferenceCm,
    required this.dbhCm,
    required this.heightM,
    required this.distanceM,
    this.basePhotoPath,
    this.topPhotoPath,
    this.lat,
    this.lng,
    this.meta = const {},
  });

  /// Circumference at 1.3 m derived from guided DBH (pi * DBH).
  final double circumferenceCm;
  final double dbhCm;
  final double heightM;
  final double distanceM;
  final String? basePhotoPath;
  final String? topPhotoPath;
  final double? lat;
  final double? lng;
  final Map<String, dynamic> meta;
}

/// Guided camera measurement: live camera + tilt sensor.
///
/// IMPORTANT — physics note: the tilt sensor only gives ANGLES. An absolute
/// scale reference is required, so the user enters the phone height once
/// (metres or feet). All outputs are ESTIMATES until verified with a tape.
class GuidedMeasureScreen extends StatefulWidget {
  const GuidedMeasureScreen({super.key});

  @override
  State<GuidedMeasureScreen> createState() => _GuidedMeasureScreenState();
}

class _GuidedMeasureScreenState extends State<GuidedMeasureScreen> {
  // ---------- camera / sensors ----------
  CameraController? _cam;
  String? _camError;
  StreamSubscription<AccelerometerEvent>? _accelSub;
  double _gx = 0, _gy = 0, _gz = 0;
  bool _hasGravity = false;

  // ---------- calibration ----------
  double _calibDeg = 0; // tilt zero, set when phone lies flat
  bool _groundAutoSet = false;
  DateTime? _flatSince;

  // ---------- measurement state ----------
  static const double _minDist = 1.5, _maxDist = 40;
  static const double _minTilt = 4;
  static const double _stableTol = 0.6; // degrees spread
  static const Duration _stableWindow = Duration(milliseconds: 900);
  static const double _hfovDeg = 60; // assumed — ESTIMATE
  static const double _feetToM = 0.3048;

  int _phase = 0; // 0 base, 1 top, 2 dbh
  final List<({DateTime t, double v})> _samples = [];
  final _heightCtrl = TextEditingController(text: '1.55');
  double _phoneHeightM = 1.55;
  bool _heightInFeet = false;
  Timer? _timer;
  String? _basePhoto, _topPhoto;
  double? _baseTilt, _topTilt, _lastDist;
  double _edgeL = 0.42, _edgeR = 0.58; // fractions of screen width
  bool _busy = false;
  String _guidance = 'Starting…';
  bool _canCapture = false;

  @override
  void initState() {
    super.initState();
    _initCamera();
    _initSensors();
    _timer = Timer.periodic(
        const Duration(milliseconds: 100), (_) => _tick());
  }

  Future<void> _initCamera() async {
    try {
      final cams = await availableCameras();
      final back = cams.firstWhere(
        (c) => c.lensDirection == CameraLensDirection.back,
        orElse: () => cams.first,
      );
      final ctrl = CameraController(
        back,
        ResolutionPreset.medium,
        enableAudio: false,
      );
      await ctrl.initialize();
      if (!mounted) {
        await ctrl.dispose();
        return;
      }
      setState(() => _cam = ctrl);
    } catch (e) {
      setState(() => _camError = e.toString());
    }
  }

  void _initSensors() {
    try {
      _accelSub = accelerometerEventStream().listen((e) {
        _gx = e.x;
        _gy = e.y;
        _gz = e.z;
        _hasGravity = true;
      });
    } catch (_) {
      // No accelerometer (desktop/test) — guided mode needs tilt, warn below.
    }
  }

  @override
  void dispose() {
    _timer?.cancel();
    _accelSub?.cancel();
    _cam?.dispose();
    _heightCtrl.dispose();
    super.dispose();
  }

  // ---------- geometry (same model as web prototype) ----------
  double? get _tiltDeg {
    if (!_hasGravity) return null;
    final mag = math.sqrt(_gx * _gx + _gy * _gy + _gz * _gz);
    if (mag < 1) return null;
    final s = (_gz / mag).clamp(-1.0, 1.0);
    return math.asin(s) * 180 / math.pi - _calibDeg;
  }

  bool get _isFlat {
    final mag = math.sqrt(_gx * _gx + _gy * _gy + _gz * _gz);
    return _hasGravity && mag > 1 && _gz.abs() / mag > 0.93;
  }

  void _tick() {
    if (!mounted) return;
    // auto ground zero
    if (!_groundAutoSet && _isFlat) {
      _flatSince ??= DateTime.now();
      if (DateTime.now().difference(_flatSince!) >
          const Duration(milliseconds: 600)) {
        final mag =
            math.sqrt(_gx * _gx + _gy * _gy + _gz * _gz);
        _calibDeg =
            math.asin((_gz / mag).clamp(-1.0, 1.0)) * 180 / math.pi;
        _groundAutoSet = true;
        _samples.clear();
      }
    } else {
      _flatSince = null;
    }

    final tilt = _tiltDeg;
    if (tilt == null) {
      setState(() {
        _guidance = 'Waiting for tilt sensor';
        _canCapture = false;
      });
      return;
    }
    final down = tilt.abs();
    double? dist;
    if (down > _minTilt && _phoneHeightM > 0) {
      dist = _phoneHeightM / math.tan(down * math.pi / 180);
      _lastDist = dist;
    }

    final now = DateTime.now();
    _samples.add((t: now, v: tilt));
    while (_samples.isNotEmpty &&
        now.difference(_samples.first.t) > _stableWindow) {
      _samples.removeAt(0);
    }
    var stable = false;
    if (_samples.length > 8) {
      final vs = _samples.map((s) => s.v).toList();
      stable = vs.reduce(math.max) - vs.reduce(math.min) < _stableTol;
    }

    setState(() {
      if (_phase == 2) {
        _guidance = 'Drag the blue lines onto the trunk edges (~1.3 m height), then tap DONE.';
        _canCapture = _edgeSet &&
            dist != null &&
            dist >= _minDist &&
            dist <= _maxDist;
        return;
      }
      if (dist == null) {
        _guidance = down < _minTilt
            ? 'Tilt the phone down more (aim below horizon)'
            : 'Set phone height above';
        _canCapture = false;
        return;
      }
      if (dist > _maxDist) {
        _guidance = 'Step closer';
      } else if (dist < _minDist) {
        _guidance = 'Step back';
      } else if (!stable) {
        _guidance = 'Hold steady…';
      } else {
        _guidance = _phase == 0
            ? 'Aim crosshair at trunk BASE — ready'
            : 'Aim crosshair at tree TOP — ready';
      }
      _canCapture = dist >= _minDist &&
          dist <= _maxDist &&
          stable &&
          down >= _minTilt;
    });
  }

  bool get _edgeSet => _edgeL != _edgeR;

  // ---------- actions ----------
  Future<void> _capturePhase() async {
    if (_busy || _cam == null || !_canCapture) return;
    setState(() => _busy = true);
    try {
      final tilt = _tiltDeg!;
      final file = await _cam!.takePicture();
      if (_phase == 0) {
        _basePhoto = file.path;
        _baseTilt = tilt;
      } else {
        _topPhoto = file.path;
        _topTilt = tilt;
      }
      if (mounted) setState(() => _phase++);
    } catch (e) {
      if (mounted) {
        ScaffoldMessenger.of(context)
            .showSnackBar(SnackBar(content: Text('Capture failed: $e')));
      }
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  Future<void> _finish() async {
    final dist = _lastDist;
    if (dist == null || _baseTilt == null || _topTilt == null) return;
    // circumference from DBH; height from two tilt angles at base distance
    final angFrac =
        (_edgeR - _edgeL).abs() * _hfovDeg * math.pi / 180;
    final dbhM = 2 * dist * math.tan(angFrac / 2);
    final heightM = dist *
        (math.tan(_baseTilt!.abs() * math.pi / 180) +
            math.tan(_topTilt!.abs() * math.pi / 180));
    double? lat, lng;
    try {
      var perm = await Geolocator.checkPermission();
      if (perm == LocationPermission.denied) {
        perm = await Geolocator.requestPermission();
      }
      if (perm != LocationPermission.denied &&
          perm != LocationPermission.deniedForever) {
        final pos = await Geolocator.getCurrentPosition();
        lat = pos.latitude;
        lng = pos.longitude;
      }
    } catch (_) {}
    if (!mounted) return;
    Navigator.of(context).pop(GuidedMeasureResult(
      circumferenceCm: dbhM * 100 * math.pi,
      dbhCm: dbhM * 100,
      heightM: heightM,
      distanceM: dist,
      basePhotoPath: _basePhoto,
      topPhotoPath: _topPhoto,
      lat: lat,
      lng: lng,
      meta: {
        'method': 'guided_camera_tilt',
        'phone_height_m': _phoneHeightM,
        'hfov_assumed_deg': _hfovDeg,
        'base_tilt_deg': _baseTilt,
        'top_tilt_deg': _topTilt,
        'estimated': true,
      },
    ));
  }

  // ---------- UI ----------
  @override
  Widget build(BuildContext context) {
    return Scaffold(
      backgroundColor: Colors.black,
      appBar: AppBar(
        backgroundColor: Colors.black87,
        foregroundColor: Colors.white,
        title: const Text('Guided Camera Measure'),
      ),
      body: SafeArea(
        child: Column(
          children: [
            Expanded(child: _buildCamera()),
            _buildControls(),
          ],
        ),
      ),
    );
  }

  Widget _buildCamera() {
    if (_camError != null) {
      return Center(
        child: Padding(
          padding: const EdgeInsets.all(24),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              const Icon(Icons.videocam_off, color: Colors.white70, size: 48),
              const SizedBox(height: 12),
              Text('Camera unavailable:\n$_camError',
                  textAlign: TextAlign.center,
                  style: const TextStyle(color: Colors.white70)),
              const SizedBox(height: 12),
              const Text(
                'Guided mode needs camera + tilt sensor. Use manual/tape entry instead.',
                textAlign: TextAlign.center,
                style: TextStyle(color: Colors.white54, fontSize: 12),
              ),
            ],
          ),
        ),
      );
    }
    final cam = _cam;
    if (cam == null || !cam.value.isInitialized) {
      return const Center(child: CircularProgressIndicator());
    }
    return Stack(
      fit: StackFit.expand,
      children: [
        Center(
          child: AspectRatio(
            aspectRatio: 1 / cam.value.aspectRatio,
            child: CameraPreview(cam),
          ),
        ),
        // crosshair
        IgnorePointer(
          child: Center(
            child: Container(
              width: 64,
              height: 64,
              decoration: BoxDecoration(
                shape: BoxShape.circle,
                border: Border.all(
                  color: _canCapture ? Colors.green : Colors.red,
                  width: 3,
                ),
                boxShadow: _canCapture
                    ? [BoxShadow(color: Colors.green.withValues(alpha: .6), blurRadius: 18)]
                    : null,
              ),
              child: CustomPaint(painter: _CrossPainter()),
            ),
          ),
        ),
        // DBH edge handles
        if (_phase == 2) ...[
          for (final (key, frac) in [('l', _edgeL), ('r', _edgeR)])
            Positioned(
              left: frac * MediaQuery.of(context).size.width - 8,
              top: 0,
              bottom: 0,
              width: 16,
              child: GestureDetector(
                onPanUpdate: (d) {
                  final w = MediaQuery.of(context).size.width;
                  setState(() {
                    if (key == 'l') {
                      _edgeL = ((_edgeL * w + d.delta.dx) / w).clamp(0.05, 0.95);
                    } else {
                      _edgeR = ((_edgeR * w + d.delta.dx) / w).clamp(0.05, 0.95);
                    }
                  });
                },
                child: Container(color: Colors.lightBlue.withValues(alpha: .35)),
              ),
            ),
        ],
        // top info
        Positioned(
          top: 8,
          left: 8,
          right: 8,
          child: Column(
            children: [
              _chip('Step ${_phase + 1}/3 — ${_phase == 0 ? 'Base' : _phase == 1 ? 'Top' : 'DBH'}'),
              const SizedBox(height: 6),
              _chip(_guidance, bold: true),
              if (_groundAutoSet)
                Padding(
                  padding: const EdgeInsets.only(top: 4),
                  child: _chip('Ground level auto-set ✓', small: true),
                ),
            ],
          ),
        ),
      ],
    );
  }

  Widget _chip(String text, {bool bold = false, bool small = false}) {
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 6),
      decoration: BoxDecoration(
        color: Colors.black54,
        borderRadius: BorderRadius.circular(20),
      ),
      child: Text(
        text,
        textAlign: TextAlign.center,
        style: TextStyle(
          color: Colors.white,
          fontSize: small ? 11 : (bold ? 15 : 13),
          fontWeight: bold ? FontWeight.w600 : FontWeight.normal,
        ),
      ),
    );
  }

  Widget _buildControls() {
    final showHeightInput = _phase == 0 && !_groundAutoSet;
    return Container(
      color: Colors.black87,
      padding: const EdgeInsets.fromLTRB(16, 8, 16, 16),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          if (showHeightInput)
            Padding(
              padding: const EdgeInsets.only(bottom: 8),
              child: Row(
                mainAxisAlignment: MainAxisAlignment.center,
                children: [
                  const Text('Phone height: ',
                      style: TextStyle(color: Colors.white70)),
                  SizedBox(
                    width: 90,
                    child: TextField(
                      controller: _heightCtrl,
                      keyboardType: const TextInputType.numberWithOptions(
                          decimal: true),
                      style: const TextStyle(color: Colors.white),
                      decoration: const InputDecoration(
                        isDense: true,
                        contentPadding:
                            EdgeInsets.symmetric(horizontal: 8, vertical: 8),
                      ),
                      onChanged: (v) {
                        final n = double.tryParse(v.trim());
                        if (n != null && n > 0) {
                          setState(() => _phoneHeightM =
                              _heightInFeet ? n * _feetToM : n);
                        }
                      },
                    ),
                  ),
                  const SizedBox(width: 8),
                  SegmentedButton<bool>(
                    segments: const [
                      ButtonSegment(value: false, label: Text('m')),
                      ButtonSegment(value: true, label: Text('ft')),
                    ],
                    selected: {_heightInFeet},
                    onSelectionChanged: (s) {
                      setState(() {
                        _heightInFeet = s.first;
                        _heightCtrl.text = _heightInFeet
                            ? (_phoneHeightM / _feetToM)
                                .toStringAsFixed(2)
                            : _phoneHeightM.toStringAsFixed(2);
                      });
                    },
                    style: const ButtonStyle(
                      visualDensity: VisualDensity.compact,
                    ),
                  ),
                ],
              ),
            ),
          Row(
            mainAxisAlignment: MainAxisAlignment.spaceEvenly,
            children: [
              if (_phase > 0)
                TextButton.icon(
                  onPressed: _busy ? null : () => setState(() => _phase--),
                  icon: const Icon(Icons.arrow_back, color: Colors.white70),
                  label: const Text('Back', style: TextStyle(color: Colors.white70)),
                ),
              ElevatedButton.icon(
                style: ElevatedButton.styleFrom(
                  backgroundColor: _canCapture ? AppTheme.forestPrimary : Colors.grey,
                  padding: const EdgeInsets.symmetric(
                      horizontal: 28, vertical: 14),
                ),
                onPressed: _canCapture && !_busy
                    ? (_phase == 2 ? _finish : _capturePhase)
                    : null,
                icon: Icon(_phase == 2 ? Icons.check : Icons.camera_alt,
                    color: Colors.white),
                label: Text(
                  _busy
                      ? 'Working…'
                      : _phase == 2
                          ? 'DONE'
                          : 'CAPTURE',
                  style: const TextStyle(color: Colors.white),
                ),
              ),
              TextButton(
                onPressed: () => Navigator.of(context).pop(),
                child: const Text('Cancel', style: TextStyle(color: Colors.white70)),
              ),
            ],
          ),
          const Padding(
            padding: EdgeInsets.only(top: 6),
            child: Text(
              'Level ground assumed. All values are Estimated — verify with a tape measure.',
              textAlign: TextAlign.center,
              style: TextStyle(color: Colors.white38, fontSize: 11),
            ),
          ),
        ],
      ),
    );
  }
}

class _CrossPainter extends CustomPainter {
  @override
  void paint(Canvas canvas, Size size) {
    final p = Paint()
      ..color = Colors.white
      ..strokeWidth = 1.5;
    final c = size.center(Offset.zero);
    canvas.drawLine(
        Offset(c.dx, 0), Offset(c.dx, size.height), p);
    canvas.drawLine(
        Offset(0, c.dy), Offset(size.width, c.dy), p);
  }

  @override
  bool shouldRepaint(covariant CustomPainter oldDelegate) => false;
}
