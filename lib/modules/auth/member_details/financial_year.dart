import '../login/model/user_model.dart';

DateTime indiaCalendarDate(DateTime instant) {
  final date = instant.toUtc().add(const Duration(hours: 5, minutes: 30));
  return DateTime(date.year, date.month, date.day);
}

DateTime? membershipFinancialYearStart(UserModel user) {
  final membership = user.membership;
  final payments = user.payments ?? [];
  final tierId = membership?.tierId?.trim().toLowerCase();
  final name = membership?.name?.trim().toLowerCase();

  PaymentModel? matchingPayment;
  for (final payment in payments) {
    if ((tierId != null &&
            tierId.isNotEmpty &&
            payment.membershipTierId?.trim().toLowerCase() == tierId) ||
        (name != null &&
            name.isNotEmpty &&
            payment.membershipTierName?.trim().toLowerCase() == name)) {
      matchingPayment = payment;
      break;
    }
  }

  DateTime? parseDate(String? value) =>
      value == null ? null : DateTime.tryParse(value);

  final start =
      parseDate(membership?.purchasedAt) ??
      parseDate(matchingPayment?.paidAt) ??
      (payments.isEmpty ? null : parseDate(payments.first.paidAt));
  if (start == null) return null;

  final indiaDate = indiaCalendarDate(start);
  return DateTime(indiaDate.year + (indiaDate.month < 4 ? 0 : 1), 4, 1);
}

DateTime holidaySlotStart(DateTime financialYearStart, int slotIndex) =>
    DateTime(financialYearStart.year + slotIndex, 4, 1);

DateTime holidaySlotEnd(DateTime financialYearStart, int slotIndex) =>
    DateTime(financialYearStart.year + slotIndex + 1, 3, 31);
