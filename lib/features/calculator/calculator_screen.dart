import 'package:flutter/material.dart';

import '../../core/constants/app_constants.dart';
import '../../core/localization/app_localizations.dart';
import '../../core/theme/app_theme.dart';
import '../../core/utils/formatters.dart';
import '../../domain/models/carbon_calculation.dart';
import '../../domain/models/seed_species.dart';
import '../../domain/services/carbon_calculator.dart';
import '../../domain/services/measurement_validator.dart';

/// Standalone Phase 1 Carbon Calculator screen.
///
/// Accepts trunk circumference (cm) at 1.3 m, height (m), and species
/// (or custom wood density), validates inputs per FR-14, and displays live
/// AGB, root biomass, total biomass, carbon, CO2e with ±range, and modelled
/// annual capture.
class CalculatorScreen extends StatefulWidget {
  const CalculatorScreen({
    super.key,
    this.speciesOptions,
    this.parameters = const CarbonParameters(),
  });

  final List<SeedSpeciesData>? speciesOptions;
  final CarbonParameters parameters;

  @override
  State<CalculatorScreen> createState() => _CalculatorScreenState();
}

class _CalculatorScreenState extends State<CalculatorScreen> {
  final _circumferenceController = TextEditingController(text: '94.25');
  final _heightController = TextEditingController(text: '12.0');
  late String _selectedSpeciesId;
  bool _isUnsupportedForm = false;

  List<SeedSpeciesData> get _species =>
      widget.speciesOptions != null && widget.speciesOptions!.isNotEmpty
          ? widget.speciesOptions!
          : kSeedSpecies;

  @override
  void initState() {
    super.initState();
    _selectedSpeciesId =
        _species.any((s) => s.id == 'other') ? 'other' : _species.first.id;
  }

  @override
  void dispose() {
    _circumferenceController.dispose();
    _heightController.dispose();
    super.dispose();
  }

  SeedSpeciesData get _currentSpecies => _species.firstWhere(
        (s) => s.id == _selectedSpeciesId,
        orElse: () => _species.first,
      );

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context);
    final circumference = double.tryParse(_circumferenceController.text.trim());
    final height = double.tryParse(_heightController.text.trim());

    const validator = MeasurementValidator();
    final validation = validator.validate(
      circumferenceCm: circumference,
      heightM: height,
      measuredAt: DateTime.now(),
      isUnsupportedPlantForm: _isUnsupportedForm,
    );

    final calculator = CarbonCalculator(parameters: widget.parameters);
    CarbonCalculationResult? result;
    FluxCalculationResult? modelledFlux;
    if (validation.canSave && circumference != null && height != null) {
      result = calculator.calculateFromCircumference(
        circumferenceCm: circumference,
        heightM: height,
        woodDensityGPerCm3: _currentSpecies.woodDensity,
      );
      modelledFlux = calculator.calculateAnnualFlux(
        measurements: [
          FluxMeasurementPoint(
            measuredAt: DateTime.now(),
            dbhCm: result.dbhCm,
            heightM: height,
            co2eKg: result.co2eKg,
          ),
        ],
        woodDensityGPerCm3: _currentSpecies.woodDensity,
        fallbackDbhIncrementCmPerYear: _currentSpecies.dbhIncrementCmPerYear,
      );
    }

    return ListView(
      padding: const EdgeInsets.all(16),
      children: [
        Card(
          child: Padding(
            padding: const EdgeInsets.all(16),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  'Tree Carbon Estimator (Chave 2014)',
                  style: Theme.of(context).textTheme.titleMedium?.copyWith(
                        fontWeight: FontWeight.bold,
                      ),
                ),
                const SizedBox(height: 4),
                Text(
                  'Measure trunk circumference at 1.3 m above ground. DBH = circumference / π.',
                  style: Theme.of(context).textTheme.bodySmall,
                ),
                const SizedBox(height: 16),
                DropdownButtonFormField<String>(
                  initialValue: _selectedSpeciesId,
                  isExpanded: true,
                  decoration: InputDecoration(
                    labelText: l10n.t('species'),
                    prefixIcon: const Icon(Icons.park_outlined),
                  ),
                  items: _species
                      .map(
                        (s) => DropdownMenuItem(
                          value: s.id,
                          child: Text(
                            '${s.commonName} (${s.scientificName}) • ρ=${s.woodDensity.toStringAsFixed(2)}',
                            overflow: TextOverflow.ellipsis,
                          ),
                        ),
                      )
                      .toList(),
                  onChanged: (value) {
                    if (value != null) {
                      setState(() => _selectedSpeciesId = value);
                    }
                  },
                ),
                const SizedBox(height: 12),
                TextFormField(
                  controller: _circumferenceController,
                  keyboardType:
                      const TextInputType.numberWithOptions(decimal: true),
                  decoration: InputDecoration(
                    labelText: l10n.t('circumference'),
                    hintText: 'e.g. 94.25',
                    prefixIcon: const Icon(Icons.straighten),
                  ),
                  onChanged: (_) => setState(() {}),
                ),
                const SizedBox(height: 12),
                TextFormField(
                  controller: _heightController,
                  keyboardType:
                      const TextInputType.numberWithOptions(decimal: true),
                  decoration: InputDecoration(
                    labelText: l10n.t('height'),
                    hintText: 'e.g. 12.0',
                    prefixIcon: const Icon(Icons.height),
                  ),
                  onChanged: (_) => setState(() {}),
                ),
                const SizedBox(height: 8),
                SwitchListTile(
                  contentPadding: EdgeInsets.zero,
                  title: const Text('Palm, bamboo, or multi-stem shrub'),
                  subtitle: const Text(
                    'Out of scope for single-stem equation (shows warning)',
                  ),
                  value: _isUnsupportedForm,
                  onChanged: (v) => setState(() => _isUnsupportedForm = v),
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
        if (result != null) ...[
          const SizedBox(height: 8),
          Card(
            color: AppTheme.softTint(context, Colors.green.shade50),
            child: Padding(
              padding: const EdgeInsets.all(16),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Row(
                    children: [
                      Icon(Icons.eco, color: AppTheme.accentOf(context)),
                      const SizedBox(width: 8),
                      Text(
                        'Estimated Stock Result',
                        style:
                            Theme.of(context).textTheme.titleMedium?.copyWith(
                                  fontWeight: FontWeight.bold,
                                  color: AppTheme.accentOf(context),
                                ),
                      ),
                    ],
                  ),
                  const SizedBox(height: 12),
                  _MetricRow(
                    label: l10n.t('dbh'),
                    value: AppFormatters.cm(result.dbhCm),
                  ),
                  _MetricRow(
                    label: 'Wood density (ρ)',
                    value:
                        '${result.woodDensityUsed.toStringAsFixed(2)} g/cm³',
                  ),
                  const Divider(),
                  _MetricRow(
                    label: l10n.t('agb'),
                    value: AppFormatters.kg(result.agbKg),
                  ),
                  _MetricRow(
                    label: l10n.t('bgb'),
                    value: AppFormatters.kg(result.bgbKg),
                  ),
                  _MetricRow(
                    label: l10n.t('totalBiomass'),
                    value: AppFormatters.kg(result.totalBiomassKg),
                  ),
                  _MetricRow(
                    label: l10n.t('carbon'),
                    value: AppFormatters.kg(result.carbonKg),
                  ),
                  const Divider(),
                  _MetricRow(
                    label: '${l10n.t('co2e')} (Stock)',
                    value:
                        '${AppFormatters.kg(result.co2eKg)} (${AppFormatters.tonnes(result.co2eTonnes)})',
                    isBold: true,
                  ),
                  _MetricRow(
                    label:
                        'Range (±${result.co2eKgRange.uncertaintyPercent.toStringAsFixed(0)}%)',
                    value: AppFormatters.co2eRangeKg(
                      result.co2eKgRange.min,
                      result.co2eKgRange.max,
                    ),
                  ),
                  if (modelledFlux != null)
                    _MetricRow(
                      label: 'Annual Capture (${l10n.t('modelled')})',
                      value:
                          '${AppFormatters.kg(modelledFlux.annualCo2eKg)}/yr',
                    ),
                  const SizedBox(height: 8),
                  Text(
                    'Formula: ${result.formulaVersion} • ${AppConstants.estimatedCreditLabel}',
                    style: Theme.of(context).textTheme.bodySmall,
                  ),
                ],
              ),
            ),
          ),
        ],
      ],
    );
  }
}

class _MetricRow extends StatelessWidget {
  const _MetricRow({
    required this.label,
    required this.value,
    this.isBold = false,
  });

  final String label;
  final String value;
  final bool isBold;

  @override
  Widget build(BuildContext context) {
    final style = Theme.of(context).textTheme.bodyMedium?.copyWith(
          fontWeight: isBold ? FontWeight.bold : FontWeight.normal,
        );
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 4),
      child: Row(
        mainAxisAlignment: MainAxisAlignment.spaceBetween,
        children: [
          Flexible(child: Text(label, style: style)),
          const SizedBox(width: 8),
          Text(value, style: style),
        ],
      ),
    );
  }
}
