import 'package:flutter_test/flutter_test.dart';
import 'package:own_holiday_app/modules/auth/login/model/user_model.dart';
import 'package:own_holiday_app/modules/auth/member_details/financial_year.dart';

void main() {
  test('holiday slots start from the financial year after purchase', () {
    final user = UserModel(
      membership: UserMembershipModel(purchasedAt: '2026-11-17T00:00:00+05:30'),
    );
    final start = membershipFinancialYearStart(user)!;

    expect(holidaySlotStart(start, 0), DateTime(2027, 4, 1));
    expect(holidaySlotEnd(start, 0), DateTime(2028, 3, 31));
    expect(holidaySlotStart(start, 1), DateTime(2028, 4, 1));
    expect(holidaySlotEnd(start, 1), DateTime(2029, 3, 31));
  });

  test('uses the Indian financial year at the April boundary', () {
    final before = UserModel(
      membership: UserMembershipModel(purchasedAt: '2027-03-31T18:29:00Z'),
    );
    final after = UserModel(
      membership: UserMembershipModel(purchasedAt: '2027-03-31T18:30:00Z'),
    );

    expect(membershipFinancialYearStart(before), DateTime(2027, 4, 1));
    expect(membershipFinancialYearStart(after), DateTime(2028, 4, 1));
    expect(
      indiaCalendarDate(DateTime.parse('2027-03-31T18:29:00Z')),
      DateTime(2027, 3, 31),
    );
    expect(
      indiaCalendarDate(DateTime.parse('2027-03-31T18:30:00Z')),
      DateTime(2027, 4, 1),
    );
  });

  test('uses matching payment when purchase date is unavailable', () {
    final user = UserModel(
      membership: UserMembershipModel(tierId: 'tier-a'),
      payments: [
        PaymentModel(membershipTierId: 'other', paidAt: '2024-05-01T00:00:00Z'),
        PaymentModel(
          membershipTierId: 'tier-a',
          paidAt: '2027-02-01T00:00:00Z',
        ),
      ],
    );

    expect(membershipFinancialYearStart(user), DateTime(2027, 4, 1));
    expect(membershipFinancialYearStart(UserModel()), isNull);
  });
}
