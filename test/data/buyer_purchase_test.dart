import 'package:carbon_credit/data/local/app_database.dart';
import 'package:carbon_credit/data/repositories/carbon_repository.dart';
import 'package:carbon_credit/data/repositories/carbon_repository_workflows.dart';
import 'package:carbon_credit/data/seed/demo_seed_service.dart';
import 'package:carbon_credit/domain/models/domain_enums.dart';
import 'package:drift/native.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  late AppDatabase db;
  late CarbonRepository repo;

  setUp(() {
    db = AppDatabase(NativeDatabase.memory());
    repo = CarbonRepository(db);
  });

  tearDown(() async {
    await db.close();
  });

  test('verified buyer can purchase from an active demo listing', () async {
    await DemoSeedService(db).seedAll(allowWhenDisabled: true);
    final buyer = await repo.getUserByEmailOrPhone('buyer@carbonplatform.test');
    expect(buyer, isNotNull);
    expect(buyer!.buyerVerified, isTrue);
    expect(UserRole.fromDb(buyer.role), UserRole.carbonCreditBuyer);

    final listings = await repo.getMarketplaceListings();
    final active = listings.where((l) => l.status == 'active').toList();
    expect(active, isNotEmpty);
    final listing = active.first;

    final purchase = await repo.purchaseCredits(
      listingId: listing.id,
      buyerId: buyer.id,
      quantity: 1,
      beneficiaryName: 'Buyer Test',
      retirementReason: 'Unit test',
    );

    expect(purchase.invoiceNumber, startsWith('INV-'));
    expect(purchase.status, PurchaseStatus.paid.dbValue);

    final after = await repo.getMarketplaceListings();
    final updated = after.firstWhere((l) => l.id == listing.id);
    expect(
      updated.availableCredits,
      closeTo(listing.availableCredits - 1, 1e-9),
    );
  });
}
