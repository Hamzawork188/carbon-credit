/// Global application constants matching Section 8, 9, and 14 of the spec.
class AppConstants {
  AppConstants._();

  static const String appName = 'Tree Carbon Capture';
  static const String formulaVersion = 'chave_2014_v1';

  // Default calculation parameters (Section 8 & 9.3)
  static const double defaultWoodDensityGPerCm3 = 0.60;
  // root:shoot = 0.26 => total biomass = AGB * 1.26 (per tree-tracking spec).
  static const double defaultRootShootRatio = 0.26;
  static const double defaultCarbonFraction = 0.47;
  static const double co2ToCarbonFactor = 44.0 / 12.0; // ~3.6667
  static const double defaultUncertaintyPercent = 20.0;
  static const double defaultBufferPercent = 20.0;

  // Validation bounds (Section 7.4 FR-14)
  static const double minCircumferenceCm = 5.0;
  static const double maxCircumferenceCm = 800.0;
  static const double minHeightM = 0.5;
  static const double maxHeightM = 60.0;
  // Slenderness ratio threshold: height in cm / DBH in cm.
  static const double maxHeightToDbhRatio = 150.0;
  static const double maxPlausibleAnnualDbhGrowthCm = 5.0;
  static const double maxPlausibleAnnualHeightGrowthM = 3.0;

  // Testing Mode toggles (disabled: cloud-only authentication)
  static const bool enableTestingSeed = false;
  static const bool defaultTestingNoCnicMode = true;
  // Manual role switching is permanently disabled to prevent privilege escalation.
  static const bool enableDemoRoleSwitcher = false;

  // Mandatory legal/honesty label (FR-23)
  static const String estimatedCreditLabel =
      'Estimated (not certified, not tradeable)';
  static const String estimatedCreditLabelUr =
      'تخمینی (غیر تصدیق شدہ، ناقابلِ تجارت)';
}
