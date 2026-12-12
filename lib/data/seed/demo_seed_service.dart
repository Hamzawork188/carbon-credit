import 'dart:convert';
import 'dart:math' as math;

import 'package:drift/drift.dart';

import '../../core/constants/app_constants.dart';
import '../../core/utils/password_hasher.dart';
import '../../domain/models/carbon_calculation.dart';
import '../../domain/models/domain_enums.dart';
import '../../domain/services/carbon_calculator.dart';
import '../local/app_database.dart';

class DemoSeedSummary {
  const DemoSeedSummary({
    required this.societiesCount,
    required this.usersCount,
    required this.housesCount,
    required this.treesCount,
    required this.projectsCount,
  });

  final int societiesCount;
  final int usersCount;
  final int housesCount;
  final int treesCount;
  final int projectsCount;
}

/// Reproducible development/demo seeder covering:
/// - All 5 exact demo credentials (`superadmin`, `admin`, `officer`, `resident`, `buyer`)
///   plus multi-society residents & buyers with salted SHA-256 password hashes
/// - 3 Housing Societies, 31 Houses (Approved / Pending / Rejected), 6 Green Areas
/// - 105 diverse trees across 10 Pakistan species (Public linked to parks, Private to houses)
/// - Real CarbonCalculator values, emissions, clearly-labeled DEMO projects & simulated orders
class DemoSeedService {
  DemoSeedService(this.db);

  final AppDatabase db;

  /// Reset ONLY demo records (`seed-%` / `isDemoData = true`) without affecting
  /// real user-created data, then reseed deterministically.
  Future<DemoSeedSummary> resetAndReseed() async {
    if (!AppConstants.enableTestingSeed) {
      throw StateError('Demo reset/reseed is disabled in production.');
    }

    await db.transaction(() async {
      await (db.delete(db.creditRetirements)
            ..where((t) => t.id.like('seed-%')))
          .go();
      await (db.delete(db.creditTransactions)
            ..where((t) => t.id.like('seed-%')))
          .go();
      await (db.delete(db.purchases)
            ..where((t) => t.id.like('seed-%') | t.isDemoData.equals(true)))
          .go();
      await (db.delete(db.marketplaceListings)
            ..where((t) => t.id.like('seed-%')))
          .go();
      await (db.delete(db.carbonCredits)
            ..where((t) => t.id.like('seed-%')))
          .go();
      await (db.delete(db.verificationRecords)
            ..where((t) => t.id.like('seed-%')))
          .go();
      await (db.delete(db.carbonProjects)
            ..where((t) => t.id.like('seed-%') | t.isDemoData.equals(true)))
          .go();
      await (db.delete(db.plantationCampaigns)
            ..where((t) => t.id.like('seed-%')))
          .go();
      await (db.delete(db.emissionRecords)
            ..where((t) => t.id.like('seed-%')))
          .go();
      await (db.delete(db.carbonCalculations)
            ..where((t) => t.id.like('seed-%')))
          .go();
      await (db.delete(db.measurements)
            ..where((t) => t.id.like('seed-%')))
          .go();
      await (db.delete(db.treeInspections)
            ..where((t) => t.id.like('seed-%')))
          .go();
      await (db.delete(db.treeRequests)
            ..where((t) => t.id.like('seed-%')))
          .go();
      await (db.delete(db.trees)
            ..where((t) => t.id.like('seed-%') | t.isDemoData.equals(true)))
          .go();
      await (db.delete(db.houseMembers)
            ..where((t) => t.houseId.like('seed-%')))
          .go();
      await (db.delete(db.houses)
            ..where((t) => t.id.like('seed-%')))
          .go();
      await (db.delete(db.societyAreas)
            ..where((t) => t.id.like('seed-%')))
          .go();
      await (db.delete(db.notifications)
            ..where((t) => t.id.like('seed-%')))
          .go();
      await (db.delete(db.reports)
            ..where((t) => t.id.like('seed-%')))
          .go();
      await (db.delete(db.auditLogs)
            ..where((t) => t.id.like('seed-%')))
          .go();
      await (db.delete(db.users)
            ..where((t) => t.id.like('seed-%')))
          .go();
      await (db.delete(db.societies)
            ..where((t) => t.id.like('seed-%')))
          .go();
    });

    return seedAll(force: true);
  }

  Future<DemoSeedSummary> seedAll({
    bool force = false,
    bool allowWhenDisabled = false,
  }) async {
    if (!AppConstants.enableTestingSeed && !allowWhenDisabled) {
      throw StateError('Testing seed is disabled in production configuration.');
    }

    if (!force) {
      final existingSuper = await (db.select(db.users)
            ..where((u) => u.id.equals('seed-superadmin-primary')))
          .getSingleOrNull();
      if (existingSuper != null) {
        final socs = await db.select(db.societies).get();
        final users = await db.select(db.users).get();
        final houses = await db.select(db.houses).get();
        final trees = await db.select(db.trees).get();
        final projects = await db.select(db.carbonProjects).get();
        return DemoSeedSummary(
          societiesCount: socs.length,
          usersCount: users.length,
          housesCount: houses.length,
          treesCount: trees.length,
          projectsCount: projects.length,
        );
      }
    }

    final now = DateTime.now().toUtc();
    const calculator = CarbonCalculator(parameters: CarbonParameters());

    final extraSpecies = [
      (id: 'mango', common: 'Mango', local: 'آم', sci: 'Mangifera indica', rho: 0.59, growth: 0.9),
      (id: 'banyan', common: 'Banyan', local: 'برگد', sci: 'Ficus benghalensis', rho: 0.52, growth: 1.1),
      (id: 'amaltas', common: 'Amaltas (Golden Shower)', local: 'املتاس', sci: 'Cassia fistula', rho: 0.72, growth: 0.8),
      (id: 'gulmohar', common: 'Gulmohar', local: 'گل مہر', sci: 'Delonix regia', rho: 0.56, growth: 1.2),
      (id: 'kachnar', common: 'Kachnar', local: 'کچنار', sci: 'Bauhinia variegata', rho: 0.63, growth: 0.7),
    ];

    final societiesData = [
      (id: 'seed-soc-lahore', name: 'Model Green Society', city: 'Lahore', code: 'GREEN-LHR1'),
      (id: 'seed-soc-islamabad', name: 'Margalla Eco Heights', city: 'Islamabad', code: 'ECOS-ISB2'),
      (id: 'seed-soc-karachi', name: 'Clifton Canopy Enclave', city: 'Karachi', code: 'CANP-KHI3'),
    ];

    final usersCompanions = <UsersCompanion>[];
    final areasCompanions = <SocietyAreasCompanion>[];
    final housesCompanions = <HousesCompanion>[];
    final houseMembersCompanions = <HouseMembersCompanion>[];
    final treesCompanions = <TreesCompanion>[];
    final treeRequestsCompanions = <TreeRequestsCompanion>[];
    final treeInspectionsCompanions = <TreeInspectionsCompanion>[];
    final measurementsCompanions = <MeasurementsCompanion>[];
    final calculationsCompanions = <CarbonCalculationsCompanion>[];
    final emissionsCompanions = <EmissionRecordsCompanion>[];
    final campaignsCompanions = <PlantationCampaignsCompanion>[];
    final projectsCompanions = <CarbonProjectsCompanion>[];
    final listingsCompanions = <MarketplaceListingsCompanion>[];
    final purchasesCompanions = <PurchasesCompanion>[];
    final notificationsCompanions = <NotificationsCompanion>[];
    final reportsCompanions = <ReportsCompanion>[];
    final auditCompanions = <AuditLogsCompanion>[];

    // =========================================================================
    // 1. FIVE PRIMARY DEMO ACCOUNTS (exact usernames & salted hashed passwords)
    // =========================================================================
    const primarySuperId = 'seed-superadmin-primary';
    const primaryAdminId = 'seed-admin-primary';
    const primaryOfficerId = 'seed-officer-primary';
    const primaryResidentId = 'seed-resident-primary';
    const primaryBuyerId = 'seed-buyer-primary';
    const primaryHouseId = 'seed-house-primary-14b';

    usersCompanions.addAll([
      UsersCompanion.insert(
        id: primarySuperId,
        name: 'Tariq Mahmood (Super Admin)',
        username: const Value('superadmin'),
        emailOrPhone: 'superadmin@carbonplatform.test',
        phone: const Value('+923000000001'),
        role: Value(UserRole.superAdmin.dbValue),
        status: Value(UserAccountStatus.active.dbValue),
        emailVerified: const Value(true),
        buyerVerified: const Value(true),
        passwordHash: Value(PasswordHasher.hash('superadmin@123')),
        createdAt: now,
        updatedAt: now,
        synced: const Value(true),
      ),
      UsersCompanion.insert(
        id: primaryAdminId,
        name: 'Ayesha Siddiqui (Society Admin)',
        username: const Value('admin'),
        emailOrPhone: 'admin@carbonplatform.test',
        phone: const Value('+923001110001'),
        role: Value(UserRole.societyAdmin.dbValue),
        societyId: const Value('seed-soc-lahore'),
        status: Value(UserAccountStatus.active.dbValue),
        emailVerified: const Value(true),
        passwordHash: Value(PasswordHasher.hash('admin@123')),
        createdAt: now,
        updatedAt: now,
        synced: const Value(true),
      ),
      UsersCompanion.insert(
        id: primaryOfficerId,
        name: 'Dr. Kamran Iqbal (Environmental Officer)',
        username: const Value('officer'),
        emailOrPhone: 'officer@carbonplatform.test',
        phone: const Value('+923002220001'),
        role: Value(UserRole.environmentalOfficer.dbValue),
        societyId: const Value('seed-soc-lahore'),
        status: Value(UserAccountStatus.active.dbValue),
        emailVerified: const Value(true),
        passwordHash: Value(PasswordHasher.hash('officer@123')),
        createdAt: now,
        updatedAt: now,
        synced: const Value(true),
      ),
      UsersCompanion.insert(
        id: primaryResidentId,
        name: 'Zainab Raza (Resident)',
        username: const Value('resident'),
        emailOrPhone: 'resident@carbonplatform.test',
        phone: const Value('+923003330001'),
        role: Value(UserRole.resident.dbValue),
        societyId: const Value('seed-soc-lahore'),
        status: Value(UserAccountStatus.active.dbValue),
        emailVerified: const Value(true),
        testingIdentityUnverified: const Value(true),
        passwordHash: Value(PasswordHasher.hash('resident@123')),
        createdAt: now,
        updatedAt: now,
        synced: const Value(true),
      ),
      UsersCompanion.insert(
        id: primaryBuyerId,
        name: 'Sara Mansoor (Corporate ESG Buyer)',
        username: const Value('buyer'),
        emailOrPhone: 'buyer@carbonplatform.test',
        phone: const Value('+923004440001'),
        role: Value(UserRole.carbonCreditBuyer.dbValue),
        status: Value(UserAccountStatus.active.dbValue),
        emailVerified: const Value(true),
        buyerType: Value(BuyerType.company.dbValue),
        organizationName: const Value('Green Horizon Sustainability Corp (DEMO)'),
        country: const Value('Pakistan'),
        address: const Value('Suite 402, Gulberg Business Center, Lahore'),
        contactPerson: const Value('Sara Mansoor'),
        buyerVerified: const Value(true),
        passwordHash: Value(PasswordHasher.hash('buyer@123')),
        createdAt: now,
        updatedAt: now,
        synced: const Value(true),
      ),
    ]);

    // Primary Resident's Verified House (House 14-B, Sector G)
    housesCompanions.add(
      HousesCompanion.insert(
        id: primaryHouseId,
        societyId: 'seed-soc-lahore',
        houseNo: '14-B',
        block: const Value('Sector G'),
        streetNo: const Value('Street 2'),
        propertyAddress: const Value('House 14-B, Street 2, Sector G, Model Green Society'),
        ownerName: 'Zainab Raza',
        ownershipStatus: Value(PropertyOwnershipStatus.owner.dbValue),
        verificationStatus: Value(HouseVerificationStatus.approved.dbValue),
        testingIdentitySkipped: const Value(true),
        createdBy: const Value(primaryResidentId),
        createdAt: now,
        updatedAt: now,
        synced: const Value(true),
      ),
    );
    houseMembersCompanions.add(
      HouseMembersCompanion.insert(
        houseId: primaryHouseId,
        userId: primaryResidentId,
        createdAt: now,
        updatedAt: now,
        synced: const Value(true),
      ),
    );

    final densityMap = <String, double>{
      'neem': 0.69,
      'mango': 0.59,
      'banyan': 0.52,
      'peepal': 0.50,
      'shisham': 0.75,
      'eucalyptus': 0.65,
      'amaltas': 0.72,
      'jamun': 0.65,
      'gulmohar': 0.56,
      'kachnar': 0.63,
    };
    final speciesCycle = densityMap.keys.toList();
    final rng = math.Random(2026);
    var residentCounter = 1;
    var treeCounter = 1;
    final staffPassHash = PasswordHasher.hash('Test@1234!');

    for (var sIdx = 0; sIdx < societiesData.length; sIdx++) {
      final soc = societiesData[sIdx];
      final citySlug = soc.city.toLowerCase();

      // Secondary Society Admins (Islamabad, Karachi) & Officers
      final socAdminId = sIdx == 0 ? primaryAdminId : 'seed-soc-admin-${sIdx + 1}';
      if (sIdx > 0) {
        usersCompanions.add(
          UsersCompanion.insert(
            id: socAdminId,
            name: '${soc.city} Society Admin',
            username: Value('admin_$citySlug'),
            emailOrPhone: 'admin.$citySlug@carbonplatform.test',
            phone: Value('+9230011000${sIdx + 1}'),
            role: Value(UserRole.societyAdmin.dbValue),
            societyId: Value(soc.id),
            status: Value(UserAccountStatus.active.dbValue),
            emailVerified: const Value(true),
            passwordHash: Value(staffPassHash),
            createdAt: now,
            updatedAt: now,
            synced: const Value(true),
          ),
        );
      }

      final officerIds = <String>[if (sIdx == 0) primaryOfficerId];
      final startOfficer = sIdx == 0 ? 2 : 1;
      for (var o = startOfficer; o <= 2; o++) {
        final officerId = 'seed-officer-${sIdx + 1}-$o';
        officerIds.add(officerId);
        usersCompanions.add(
          UsersCompanion.insert(
            id: officerId,
            name: 'Officer $o (${soc.city})',
            username: Value('officer_${citySlug}_$o'),
            emailOrPhone: 'officer$o.$citySlug@carbonplatform.test',
            phone: Value('+9230022${sIdx + 1}00$o'),
            role: Value(UserRole.environmentalOfficer.dbValue),
            societyId: Value(soc.id),
            status: Value(UserAccountStatus.active.dbValue),
            emailVerified: const Value(true),
            passwordHash: Value(staffPassHash),
            createdAt: now,
            updatedAt: now,
            synced: const Value(true),
          ),
        );
      }

      // 2 Green Areas / Parks per society
      final parkId = 'seed-area-${sIdx + 1}-park';
      final beltId = 'seed-area-${sIdx + 1}-belt';
      areasCompanions.addAll([
        SocietyAreasCompanion.insert(
          id: parkId,
          societyId: soc.id,
          name: '${soc.city} Central Botanical Park',
          areaType: Value(AreaType.park.dbValue),
          areaHectares: const Value(4.2),
          description: const Value('[DEMO DATA] Primary public park & native tree canopy.'),
          assignedOfficerId: Value(officerIds.first),
          createdAt: now,
          updatedAt: now,
          synced: const Value(true),
        ),
        SocietyAreasCompanion.insert(
          id: beltId,
          societyId: soc.id,
          name: '${soc.city} Avenue Green Belt',
          areaType: Value(AreaType.greenBelt.dbValue),
          areaHectares: const Value(2.5),
          description: const Value('[DEMO DATA] Public roadside plantation corridor.'),
          assignedOfficerId: Value(officerIds.last),
          createdAt: now,
          updatedAt: now,
          synced: const Value(true),
        ),
      ]);

      // 10 Resident Profiles & 10 Houses per society (31 total houses incl. 14-B)
      final societyHouseIds = <String>[if (sIdx == 0) primaryHouseId];
      for (var h = 1; h <= 10; h++) {
        final resNum = residentCounter++;
        final resId = 'seed-resident-$resNum';
        final houseId = 'seed-house-${sIdx + 1}-$h';
        societyHouseIds.add(houseId);

        final HouseVerificationStatus houseStatus;
        String? rejectReason;
        if (h <= 7) {
          houseStatus = HouseVerificationStatus.approved;
        } else if (h <= 9) {
          houseStatus = HouseVerificationStatus.pending;
        } else {
          houseStatus = HouseVerificationStatus.rejected;
          rejectReason =
              'DEMO Rejection: Property street number did not match society plot register.';
        }

        final residentName = 'Resident $resNum (${soc.city})';
        usersCompanions.add(
          UsersCompanion.insert(
            id: resId,
            name: residentName,
            username: Value('resident$resNum'),
            emailOrPhone: 'resident$resNum@carbonplatform.test',
            phone: Value('+92301${resNum.toString().padLeft(7, '0')}'),
            role: Value(UserRole.resident.dbValue),
            societyId: Value(soc.id),
            status: Value(UserAccountStatus.active.dbValue),
            emailVerified: const Value(true),
            testingIdentityUnverified: Value(h > 6),
            passwordHash: Value(staffPassHash),
            createdAt: now,
            updatedAt: now,
            synced: const Value(true),
          ),
        );

        housesCompanions.add(
          HousesCompanion.insert(
            id: houseId,
            societyId: soc.id,
            houseNo: '${10 + h}-${String.fromCharCode(65 + (h % 4))}',
            block: Value('Sector ${String.fromCharCode(65 + sIdx)}'),
            streetNo: Value('Street ${(h % 5) + 1}'),
            propertyAddress: Value('Plot ${10 + h}, Sector ${String.fromCharCode(65 + sIdx)}, ${soc.name}'),
            ownerName: residentName,
            ownershipStatus: Value(
              h % 4 == 0
                  ? PropertyOwnershipStatus.tenant.dbValue
                  : PropertyOwnershipStatus.owner.dbValue,
            ),
            verificationStatus: Value(houseStatus.dbValue),
            rejectionReason: Value(rejectReason),
            testingIdentitySkipped: Value(h > 6),
            createdBy: Value(resId),
            createdAt: now,
            updatedAt: now,
            synced: const Value(true),
          ),
        );

        houseMembersCompanions.add(
          HouseMembersCompanion.insert(
            houseId: houseId,
            userId: resId,
            createdAt: now,
            updatedAt: now,
            synced: const Value(true),
          ),
        );
      }

      // 35 Diverse Trees per society = 105 trees across 10 Pakistan species
      // STRICTLY SEPARATE:
      // - Public trees (t < 10): houseId = null, areaId = parkId/beltId
      // - Private trees (t >= 10): houseId != null, areaId = null
      for (var t = 0; t < 35; t++) {
        final tNum = treeCounter++;
        final treeId = 'seed-tree-$tNum';
        final speciesId = speciesCycle[t % speciesCycle.length];
        final rho = densityMap[speciesId] ?? 0.60;
        final isPublic = t < 10;
        final linkedHouseId = isPublic ? null : societyHouseIds[t % 7];
        final linkedAreaId = isPublic ? (t % 2 == 0 ? parkId : beltId) : null;

        final TreeStatus treeStatus;
        final TreeHealthStatus healthStatus;
        if (t == 30 || t == 31) {
          treeStatus = TreeStatus.dead;
          healthStatus = TreeHealthStatus.dead;
        } else if (t == 32) {
          treeStatus = TreeStatus.removed;
          healthStatus = TreeHealthStatus.dead;
        } else if (t == 28 || t == 29) {
          treeStatus = TreeStatus.alive;
          healthStatus = TreeHealthStatus.damaged;
        } else if (t == 27) {
          treeStatus = TreeStatus.alive;
          healthStatus = TreeHealthStatus.stressed;
        } else {
          treeStatus = TreeStatus.alive;
          healthStatus = TreeHealthStatus.healthy;
        }

        final verification = t >= 24 && t <= 26
            ? TreeVerificationStatus.pending
            : TreeVerificationStatus.verified;

        final ageYears = 3 + (t % 12);
        treesCompanions.add(
          TreesCompanion.insert(
            id: treeId,
            societyId: Value(soc.id),
            houseId: Value(linkedHouseId),
            areaId: Value(linkedAreaId),
            speciesId: speciesId,
            label: isPublic
                ? '[DEMO] ${soc.city} Park ${speciesId.toUpperCase()} #${t + 1}'
                : '[DEMO] Lawn ${speciesId.toUpperCase()} #${t + 1}',
            ownershipType: Value(
              isPublic
                  ? TreeOwnershipType.publicSociety.dbValue
                  : TreeOwnershipType.privateResident.dbValue,
            ),
            plantedYear: Value(now.year - ageYears),
            estimatedAgeYears: Value(ageYears),
            lat: Value(31.45 + sIdx * 1.1 + rng.nextDouble() * 0.02),
            lng: Value(74.25 + sIdx * 0.8 + rng.nextDouble() * 0.02),
            notes: Value(
              t >= 33
                  ? 'DEMO DATA: Young sapling — insufficient measurement data yet'
                  : 'DEMO DATA (${soc.name})',
            ),
            status: Value(treeStatus.dbValue),
            healthStatus: Value(healthStatus.dbValue),
            verificationStatus: Value(verification.dbValue),
            verifiedBy: Value(
              verification == TreeVerificationStatus.verified
                  ? officerIds[t % 2]
                  : null,
            ),
            isDemoData: const Value(true),
            createdBy: officerIds.first,
            createdAt: now.subtract(const Duration(days: 420)),
            updatedAt: now,
            synced: const Value(true),
          ),
        );

        // Leave t >= 33 without measurements to test "Insufficient Data" state.
        // Leave t == 22, 23 measured > 365 days ago to exercise "Needs Re-inspection".
        if (t < 33) {
          final circ1 = 42.0 + (t % 15) * 4.5;
          final height1 = 5.0 + (t % 10) * 1.1;
          final calc1 = calculator.calculateFromCircumference(
            circumferenceCm: circ1,
            heightM: height1,
            woodDensityGPerCm3: rho,
          );
          final m1Date = now.subtract(const Duration(days: 400));
          final m1Id = 'seed-meas-$tNum-1';
          measurementsCompanions.add(
            MeasurementsCompanion.insert(
              id: m1Id,
              treeId: treeId,
              measuredAt: m1Date,
              circumferenceCm: circ1,
              dbhCm: calc1.dbhCm,
              heightM: height1,
              method: Value(MeasurementMethod.tape.dbValue),
              agbKg: calc1.agbKg,
              bgbKg: calc1.bgbKg,
              biomassKg: calc1.totalBiomassKg,
              carbonKg: calc1.carbonKg,
              co2eKg: calc1.co2eKg,
              formulaVersion: calc1.formulaVersion,
              paramsJson: Value(jsonEncode(const CarbonParameters().toJson())),
              verifiedBy: Value(
                verification == TreeVerificationStatus.verified
                    ? officerIds[t % 2]
                    : null,
              ),
              createdBy: officerIds[t % 2],
              createdAt: m1Date,
              updatedAt: m1Date,
              synced: const Value(true),
            ),
          );

          var latestCo2e = calc1.co2eKg;
          var latestFlux = 14.0;
          var latestMeasId = m1Id;
          if (t < 20) {
            final circ2 = circ1 + 2.5 + (t % 3);
            final height2 = height1 + 0.4;
            final calc2 = calculator.calculateFromCircumference(
              circumferenceCm: circ2,
              heightM: height2,
              woodDensityGPerCm3: rho,
            );
            latestCo2e = calc2.co2eKg;
            latestFlux = math.max(0.0, calc2.co2eKg - calc1.co2eKg);
            latestMeasId = 'seed-meas-$tNum-2';
            measurementsCompanions.add(
              MeasurementsCompanion.insert(
                id: latestMeasId,
                treeId: treeId,
                measuredAt: now.subtract(const Duration(days: 5)),
                circumferenceCm: circ2,
                dbhCm: calc2.dbhCm,
                heightM: height2,
                method: Value(MeasurementMethod.tape.dbValue),
                agbKg: calc2.agbKg,
                bgbKg: calc2.bgbKg,
                biomassKg: calc2.totalBiomassKg,
                carbonKg: calc2.carbonKg,
                co2eKg: calc2.co2eKg,
                formulaVersion: calc2.formulaVersion,
                paramsJson:
                    Value(jsonEncode(const CarbonParameters().toJson())),
                verifiedBy: Value(officerIds[t % 2]),
                createdBy: officerIds[t % 2],
                createdAt: now.subtract(const Duration(days: 5)),
                updatedAt: now.subtract(const Duration(days: 5)),
                synced: const Value(true),
              ),
            );
          }

          calculationsCompanions.add(
            CarbonCalculationsCompanion.insert(
              id: 'seed-calc-$tNum',
              societyId: soc.id,
              treeId: treeId,
              measurementId: latestMeasId,
              stockCo2eKg: latestCo2e,
              annualFluxKg: latestFlux,
              methodologyVersion: AppConstants.formulaVersion,
              isVerifiedRemoval:
                  Value(verification == TreeVerificationStatus.verified),
              calculatedAt: now,
              synced: const Value(true),
            ),
          );
        }

        if (t < 3) {
          treeInspectionsCompanions.add(
            TreeInspectionsCompanion.insert(
              id: 'seed-insp-${sIdx + 1}-$t',
              treeId: treeId,
              societyId: soc.id,
              inspectorId: officerIds.first,
              inspectedAt: now.subtract(Duration(days: 10 + t * 5)),
              healthStatus: Value(healthStatus.dbValue),
              observedCircumferenceCm: Value(48.0 + t * 3),
              observedHeightM: Value(6.2 + t * 0.5),
              notes: const Value('DEMO DATA: Field inspection log by officer.'),
              followUpRequired: Value(t == 2),
              createdAt: now.subtract(Duration(days: 10 + t * 5)),
              synced: const Value(true),
            ),
          );
        }
      }

      // Diverse Tree Registration Requests: Pending, Needs Info, Inspection Scheduled, Rejected
      final reqStatuses = [
        TreeRequestStatus.pending,
        TreeRequestStatus.needsInfo,
        TreeRequestStatus.inspectionScheduled,
        TreeRequestStatus.rejected,
      ];
      for (var r = 0; r < reqStatuses.length; r++) {
        final reqResId = sIdx == 0 && r == 0
            ? primaryResidentId
            : 'seed-resident-${sIdx * 10 + r + 1}';
        final st = reqStatuses[r];
        treeRequestsCompanions.add(
          TreeRequestsCompanion.insert(
            id: 'seed-treq-${sIdx + 1}-${r + 1}',
            societyId: soc.id,
            houseId: Value(societyHouseIds[r]),
            requestedBy: reqResId,
            speciesId: speciesCycle[r],
            label: '[DEMO] Lawn ${speciesCycle[r].toUpperCase()} Request #${r + 1}',
            plantedYear: Value(now.year - 2),
            estimatedCircumferenceCm: 28.0 + r * 4,
            estimatedHeightM: 3.4 + r * 0.5,
            status: Value(st.dbValue),
            officerNotes: Value(
              st == TreeRequestStatus.needsInfo
                  ? 'Please upload a clearer photo showing trunk tape position.'
                  : (st == TreeRequestStatus.rejected
                      ? 'Sapling below minimum girth threshold.'
                      : 'Awaiting field verification by officer.'),
            ),
            createdAt: now.subtract(Duration(days: r + 1)),
            updatedAt: now,
            synced: const Value(true),
          ),
        );
      }

      // Operational Emissions (4 categories per society = 12 records)
      final categories = [
        (cat: EmissionCategory.electricity, amt: 3200.0 + sIdx * 400),
        (cat: EmissionCategory.dieselGenerator, amt: 450.0 + sIdx * 90),
        (cat: EmissionCategory.waste, amt: 1800.0),
        (cat: EmissionCategory.vehicles, amt: 620.0),
      ];
      for (var eIdx = 0; eIdx < categories.length; eIdx++) {
        final item = categories[eIdx];
        emissionsCompanions.add(
          EmissionRecordsCompanion.insert(
            id: 'seed-em-${sIdx + 1}-${eIdx + 1}',
            societyId: soc.id,
            periodYear: now.year,
            periodMonth: now.month,
            category: item.cat.dbValue,
            activityAmount: item.amt,
            activityUnit: item.cat.defaultUnit,
            emissionFactor: item.cat.defaultFactorKgPerUnit,
            co2eKg: item.amt * item.cat.defaultFactorKgPerUnit,
            notes: Value('[DEMO DATA] Monthly operational emissions - ${soc.city}'),
            recordedBy: officerIds.first,
            createdAt: now,
            updatedAt: now,
            synced: const Value(true),
          ),
        );
      }

      // Plantation Campaign
      campaignsCompanions.add(
        PlantationCampaignsCompanion.insert(
          id: 'seed-camp-${sIdx + 1}',
          societyId: soc.id,
          areaId: Value(parkId),
          title: '[DEMO] ${soc.city} Spring Native Canopy Drive',
          description: const Value('Plant & steward native shade trees in society sectors.'),
          targetTrees: const Value(300),
          plantedTrees: Value(120 + sIdx * 35),
          startDate: now.subtract(const Duration(days: 20)),
          endDate: now.add(const Duration(days: 40)),
          status: Value(CampaignStatus.active.dbValue),
          createdBy: socAdminId,
          createdAt: now,
          updatedAt: now,
          synced: const Value(true),
        ),
      );

      // Carbon Projects (Honest DEMO labels — NO fake Verra/Gold Standard IDs!)
      final projectTitle = switch (sIdx) {
        0 => '[DEMO DATA] Model Green Society Urban Canopy & Tree Plantation Project',
        1 => '[DEMO DATA] Community Green Space Restoration (Margalla)',
        _ => '[DEMO DATA] Housing Society Urban Forestry Initiative (Clifton)',
      };
      final demoProjId = 'seed-proj-${sIdx + 1}-demo';
      final draftProjId = 'seed-proj-${sIdx + 1}-draft';
      final estTonnes = 120.0 + sIdx * 40.0;

      projectsCompanions.addAll([
        CarbonProjectsCompanion.insert(
          id: demoProjId,
          societyId: soc.id,
          title: projectTitle,
          description: const Value(
            'DEMO / SIMULATED PROJECT: Estimated urban canopy sequestration pilot. '
            'Credits shown are simulated estimates for demonstration only and are NOT registry-issued.',
          ),
          locationBoundary: Value('${soc.city} Sectors A-C Parks & Green Belts'),
          baselineSummary: const Value('Baseline: low-canopy urban plots prior to plantation initiative.'),
          additionalityNotes: const Value('Funded beyond baseline municipal landscaping budgets.'),
          monitoringPlan: const Value('Annual DBH + height field re-measurements by Environmental Officers.'),
          permanenceLeakageNotes: const Value('Illustrative 20% non-permanence buffer applied.'),
          registryName: const Value('DEMO Internal Methodology (Not Certified)'),
          registryProjectId: const Value(''),
          vintageYear: now.year,
          estimatedTonnes: Value(estTonnes),
          verifiedTonnes: Value(estTonnes),
          issuedCredits: Value(estTonnes),
          availableCredits: Value(estTonnes),
          pricePerCreditUsd: Value(16.0 + sIdx * 2.5),
          status: Value(CarbonProjectStatus.verified.dbValue),
          // The purchase guard only accepts officially verified projects.
          // Demo mode still labels the listing as a simulation, never as a
          // registry issuance.
          isOfficiallyVerified: const Value(true),
          isDemoData: const Value(true),
          createdBy: socAdminId,
          createdAt: now.subtract(const Duration(days: 45)),
          updatedAt: now,
          synced: const Value(true),
        ),
        CarbonProjectsCompanion.insert(
          id: draftProjId,
          societyId: soc.id,
          title: '[DEMO DATA] ${soc.name} Phase II Expansion Proposal',
          description: const Value('Early-stage draft proposal for future resident avenue planting.'),
          locationBoundary: Value('${soc.city} Outer Green Ring'),
          vintageYear: now.year,
          estimatedTonnes: const Value(75.0),
          pricePerCreditUsd: const Value(19.0),
          status: Value(CarbonProjectStatus.draft.dbValue),
          isOfficiallyVerified: const Value(false),
          isDemoData: const Value(true),
          createdBy: socAdminId,
          createdAt: now.subtract(const Duration(days: 10)),
          updatedAt: now,
          synced: const Value(true),
        ),
      ]);

      // Demo Marketplace Listing (marked DEMO Internal Methodology — NOT certified!)
      listingsCompanions.add(
        MarketplaceListingsCompanion.insert(
          id: 'seed-list-${sIdx + 1}',
          projectId: demoProjId,
          societyId: soc.id,
          vintageYear: now.year,
          standardName: 'DEMO Internal Methodology (Not Certified)',
          availableCredits: estTonnes,
          pricePerCreditUsd: 16.0 + sIdx * 2.5,
          status: const Value('active'),
          createdAt: now.subtract(const Duration(days: 10)),
          updatedAt: now,
          synced: const Value(true),
        ),
      );

      reportsCompanions.add(
        ReportsCompanion.insert(
          id: 'seed-rep-${sIdx + 1}',
          scope: 'society',
          scopeId: soc.id,
          generatedAt: now.subtract(const Duration(days: 2)),
          fileUrl: 'demo://reports/${citySlug}_annual_carbon_summary.pdf',
          createdBy: socAdminId,
          createdAt: now.subtract(const Duration(days: 2)),
          updatedAt: now.subtract(const Duration(days: 2)),
          synced: const Value(true),
        ),
      );

      notificationsCompanions.addAll([
        NotificationsCompanion.insert(
          id: 'seed-notif-adm-${sIdx + 1}',
          userId: Value(socAdminId),
          societyId: Value(soc.id),
          title: '[DEMO] House Verifications Awaiting Review',
          body: 'Review newly submitted resident houses in ${soc.name}.',
          category: const Value('house_verification'),
          createdAt: now,
          synced: const Value(true),
        ),
        NotificationsCompanion.insert(
          id: 'seed-notif-off-${sIdx + 1}',
          userId: Value(officerIds.first),
          societyId: Value(soc.id),
          title: '[DEMO] Tree Verification Requests Pending',
          body: 'Inspect submitted resident trees and record verified DBH/height.',
          category: const Value('tree_request'),
          createdAt: now,
          synced: const Value(true),
        ),
      ]);
    }

    // Extra Buyers (total 10+ buyers including primary 'buyer')
    for (var b = 1; b <= 9; b++) {
      final buyerId = 'seed-buyer-$b';
      final buyerType = b <= 3
          ? BuyerType.individual
          : (b <= 6 ? BuyerType.company : BuyerType.organization);
      usersCompanions.add(
        UsersCompanion.insert(
          id: buyerId,
          name: b <= 3 ? 'Individual Buyer $b' : 'EcoPartners Org $b',
          username: Value('buyer$b'),
          emailOrPhone: 'buyer$b@carbonplatform.test',
          phone: Value('+92333${b.toString().padLeft(7, '0')}'),
          role: Value(UserRole.carbonCreditBuyer.dbValue),
          status: Value(UserAccountStatus.active.dbValue),
          emailVerified: const Value(true),
          buyerType: Value(buyerType.dbValue),
          organizationName: Value(
            buyerType == BuyerType.individual ? '' : 'GreenFuture Holdings $b',
          ),
          country: const Value('Pakistan'),
          address: Value('Corporate Tower $b, Commercial Zone'),
          contactPerson: Value('ESG Lead $b'),
          buyerVerified: Value(b <= 7),
          passwordHash: Value(staffPassHash),
          createdAt: now,
          updatedAt: now,
          synced: const Value(true),
        ),
      );
    }

    // Simulated Pending Buyer Order (NOT marked settled/paid — honest simulated request!)
    purchasesCompanions.add(
      PurchasesCompanion.insert(
        id: 'seed-purch-1',
        listingId: 'seed-list-1',
        projectId: 'seed-proj-1-demo',
        societyId: 'seed-soc-lahore',
        buyerId: primaryBuyerId,
        quantity: 10.0,
        unitPriceUsd: 16.0,
        totalAmountUsd: 160.0,
        status: Value(PurchaseStatus.requested.dbValue),
        invoiceNumber: 'DEMO-SIM-2026-001',
        paymentReference: const Value('SIMULATED-REQUEST-001'),
        beneficiaryName: const Value('Green Horizon Sustainability Corp (DEMO)'),
        retirementReason: const Value('DEMO SIMULATED PURCHASE REQUEST (NOT PAID)'),
        isDemoData: const Value(true),
        createdAt: now.subtract(const Duration(days: 1)),
        updatedAt: now,
        synced: const Value(true),
      ),
    );

    notificationsCompanions.addAll([
      NotificationsCompanion.insert(
        id: 'seed-notif-super-1',
        userId: const Value(primarySuperId),
        title: '[DEMO] Multi-Tenant Environment Ready',
        body: '3 societies, 105 trees, and 5 primary demo roles loaded.',
        category: const Value('governance'),
        createdAt: now,
        synced: const Value(true),
      ),
      NotificationsCompanion.insert(
        id: 'seed-notif-res-primary',
        userId: const Value(primaryResidentId),
        societyId: const Value('seed-soc-lahore'),
        title: 'House 14-B Approved by Society Admin',
        body: 'Your house 14-B, Sector G in Model Green Society is verified.',
        category: const Value('house_verification'),
        createdAt: now,
        synced: const Value(true),
      ),
      NotificationsCompanion.insert(
        id: 'seed-notif-buy-primary',
        userId: const Value(primaryBuyerId),
        title: '[DEMO] Simulated Marketplace Request Created',
        body: 'Order DEMO-SIM-2026-001 (10.0 units) recorded as simulated request.',
        category: const Value('marketplace'),
        createdAt: now,
        synced: const Value(true),
      ),
    ]);

    auditCompanions.addAll([
      AuditLogsCompanion.insert(
        id: 'seed-audit-1',
        userId: primaryAdminId,
        action: 'approve_house_verification',
        entity: 'house',
        entityId: primaryHouseId,
        details: const Value('{"note":"DEMO DATA initial house approval"}'),
        timestamp: now.subtract(const Duration(days: 3)),
        synced: const Value(true),
      ),
      AuditLogsCompanion.insert(
        id: 'seed-audit-2',
        userId: primaryOfficerId,
        action: 'verify_tree_measurements',
        entity: 'society',
        entityId: 'seed-soc-lahore',
        details: const Value('{"note":"DEMO DATA baseline park & lawn audit"}'),
        timestamp: now.subtract(const Duration(days: 2)),
        synced: const Value(true),
      ),
    ]);

    await db.transaction(() async {
      await db.batch((b) {
        b.insertAll(
          db.speciesTable,
          extraSpecies
              .map(
                (s) => SpeciesTableCompanion.insert(
                  id: s.id,
                  commonName: s.common,
                  localName: Value(s.local),
                  scientificName: s.sci,
                  woodDensity: s.rho,
                  source: 'Demo Urban Forestry GWDD reference',
                  createdAt: now,
                  updatedAt: now,
                  synced: const Value(true),
                ),
              )
              .toList(),
          mode: InsertMode.insertOrIgnore,
        );
        b.insertAll(
          db.growthRates,
          extraSpecies
              .map(
                (s) => GrowthRatesCompanion.insert(
                  speciesId: s.id,
                  dbhIncrementCmPerYear: s.growth,
                  source: 'Development assumption',
                  createdAt: now,
                  updatedAt: now,
                  synced: const Value(true),
                ),
              )
              .toList(),
          mode: InsertMode.insertOrIgnore,
        );
        b.insertAll(
          db.societies,
          societiesData
              .map(
                (s) => SocietiesCompanion.insert(
                  id: s.id,
                  name: s.name,
                  city: s.city,
                  inviteCode: s.code,
                  status: Value(SocietyStatus.approved.dbValue),
                  createdAt: now,
                  updatedAt: now,
                  synced: const Value(true),
                ),
              )
              .toList(),
          mode: InsertMode.insertOrIgnore,
        );
        b.insertAll(db.users, usersCompanions, mode: InsertMode.insertOrIgnore);
        b.insertAll(db.societyAreas, areasCompanions, mode: InsertMode.insertOrIgnore);
        b.insertAll(db.houses, housesCompanions, mode: InsertMode.insertOrIgnore);
        b.insertAll(db.houseMembers, houseMembersCompanions, mode: InsertMode.insertOrIgnore);
        b.insertAll(db.trees, treesCompanions, mode: InsertMode.insertOrIgnore);
        b.insertAll(db.treeRequests, treeRequestsCompanions, mode: InsertMode.insertOrIgnore);
        b.insertAll(db.treeInspections, treeInspectionsCompanions, mode: InsertMode.insertOrIgnore);
        b.insertAll(db.measurements, measurementsCompanions, mode: InsertMode.insertOrIgnore);
        b.insertAll(db.carbonCalculations, calculationsCompanions, mode: InsertMode.insertOrIgnore);
        b.insertAll(db.emissionRecords, emissionsCompanions, mode: InsertMode.insertOrIgnore);
        b.insertAll(db.plantationCampaigns, campaignsCompanions, mode: InsertMode.insertOrIgnore);
        b.insertAll(db.carbonProjects, projectsCompanions, mode: InsertMode.insertOrIgnore);
        b.insertAll(db.marketplaceListings, listingsCompanions, mode: InsertMode.insertOrIgnore);
        b.insertAll(db.purchases, purchasesCompanions, mode: InsertMode.insertOrIgnore);
        b.insertAll(db.reports, reportsCompanions, mode: InsertMode.insertOrIgnore);
        b.insertAll(db.notifications, notificationsCompanions, mode: InsertMode.insertOrIgnore);
        b.insertAll(db.auditLogs, auditCompanions, mode: InsertMode.insertOrIgnore);
      });
    });

    return DemoSeedSummary(
      societiesCount: societiesData.length,
      usersCount: usersCompanions.length,
      housesCount: housesCompanions.length,
      treesCount: treesCompanions.length,
      projectsCount: projectsCompanions.length,
    );
  }
}
