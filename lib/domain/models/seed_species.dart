class SeedSpeciesData {
  const SeedSpeciesData({
    required this.id,
    required this.commonName,
    required this.localName,
    required this.scientificName,
    required this.woodDensity,
    required this.source,
    required this.dbhIncrementCmPerYear,
    required this.growthSource,
  });

  final String id;
  final String commonName;
  final String localName;
  final String scientificName;
  final double woodDensity;
  final String source;
  final double dbhIncrementCmPerYear;
  final String growthSource;
}

/// Development seed species and growth-rate fallback table (Section 9.1 & 9.2).
const List<SeedSpeciesData> kSeedSpecies = [
  SeedSpeciesData(
    id: 'shisham',
    commonName: 'Shisham',
    localName: 'شیشم',
    scientificName: 'Dalbergia sissoo',
    woodDensity: 0.75,
    source: 'Placeholder (Section 9.1) — replace with GWDD',
    dbhIncrementCmPerYear: 0.8,
    growthSource: 'Development assumption (0.3–1.5 cm/yr)',
  ),
  SeedSpeciesData(
    id: 'neem',
    commonName: 'Neem',
    localName: 'نیم',
    scientificName: 'Azadirachta indica',
    woodDensity: 0.69,
    source: 'Placeholder (Section 9.1) — replace with GWDD',
    dbhIncrementCmPerYear: 0.9,
    growthSource: 'Development assumption (0.3–1.5 cm/yr)',
  ),
  SeedSpeciesData(
    id: 'kikar',
    commonName: 'Kikar / Babul',
    localName: 'کیکر / ببول',
    scientificName: 'Vachellia nilotica',
    woodDensity: 0.75,
    source: 'Placeholder (Section 9.1) — replace with GWDD',
    dbhIncrementCmPerYear: 0.7,
    growthSource: 'Development assumption (0.3–1.5 cm/yr)',
  ),
  SeedSpeciesData(
    id: 'eucalyptus',
    commonName: 'Eucalyptus (Sufaida)',
    localName: 'سفیدہ',
    scientificName: 'Eucalyptus camaldulensis',
    woodDensity: 0.65,
    source: 'Placeholder (Section 9.1) — replace with GWDD',
    dbhIncrementCmPerYear: 1.4,
    growthSource: 'Development assumption (0.3–1.5 cm/yr)',
  ),
  SeedSpeciesData(
    id: 'peepal',
    commonName: 'Peepal',
    localName: 'پیپل',
    scientificName: 'Ficus religiosa',
    woodDensity: 0.50,
    source: 'Placeholder (Section 9.1) — replace with GWDD',
    dbhIncrementCmPerYear: 1.0,
    growthSource: 'Development assumption (0.3–1.5 cm/yr)',
  ),
  SeedSpeciesData(
    id: 'mulberry',
    commonName: 'Mulberry (Toot)',
    localName: 'شہتوت',
    scientificName: 'Morus alba',
    woodDensity: 0.60,
    source: 'Placeholder (Section 9.1) — replace with GWDD',
    dbhIncrementCmPerYear: 0.9,
    growthSource: 'Development assumption (0.3–1.5 cm/yr)',
  ),
  SeedSpeciesData(
    id: 'sirin',
    commonName: 'Sirin',
    localName: 'سرس / سرین',
    scientificName: 'Albizia lebbeck',
    woodDensity: 0.60,
    source: 'Placeholder (Section 9.1) — replace with GWDD',
    dbhIncrementCmPerYear: 0.8,
    growthSource: 'Development assumption (0.3–1.5 cm/yr)',
  ),
  SeedSpeciesData(
    id: 'jamun',
    commonName: 'Jamun',
    localName: 'جامن',
    scientificName: 'Syzygium cumini',
    woodDensity: 0.65,
    source: 'Placeholder (Section 9.1) — replace with GWDD',
    dbhIncrementCmPerYear: 0.7,
    growthSource: 'Development assumption (0.3–1.5 cm/yr)',
  ),
  SeedSpeciesData(
    id: 'poplar',
    commonName: 'Poplar',
    localName: 'پاپلر',
    scientificName: 'Populus spp.',
    woodDensity: 0.40,
    source: 'Placeholder (Section 9.1) — replace with GWDD',
    dbhIncrementCmPerYear: 1.5,
    growthSource: 'Development assumption (0.3–1.5 cm/yr)',
  ),
  SeedSpeciesData(
    id: 'other',
    commonName: 'Other / Unknown',
    localName: 'دیگر / نامعلوم',
    scientificName: 'N/A',
    woodDensity: 0.60,
    source: 'Default fallback (Section 9.1)',
    dbhIncrementCmPerYear: 0.6,
    growthSource: 'Development assumption (0.3–1.5 cm/yr)',
  ),
];
