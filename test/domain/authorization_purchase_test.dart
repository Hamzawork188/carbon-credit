import 'package:carbon_credit/domain/models/domain_enums.dart';
import 'package:carbon_credit/domain/services/authorization_service.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  group('purchase authorization', () {
    test('verified buyer may purchase credits', () {
      expect(
        AuthorizationService.canPurchaseCredits(
          UserRole.carbonCreditBuyer,
          buyerVerified: true,
        ),
        isTrue,
      );
    });

    test('unverified buyer cannot purchase credits', () {
      expect(
        AuthorizationService.canPurchaseCredits(
          UserRole.carbonCreditBuyer,
          buyerVerified: false,
        ),
        isFalse,
      );
    });

    test('super admin cannot purchase credits (separation of duties)', () {
      expect(
        AuthorizationService.canPurchaseCredits(
          UserRole.superAdmin,
          buyerVerified: true,
        ),
        isFalse,
      );
    });

    test('resident and commercial accounts cannot purchase credits', () {
      for (final role in [UserRole.resident, UserRole.commercial]) {
        expect(
          AuthorizationService.canPurchaseCredits(
            role,
            buyerVerified: true,
          ),
          isFalse,
        );
      }
    });
  });
}
