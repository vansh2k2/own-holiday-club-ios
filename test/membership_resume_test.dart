import 'dart:convert';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:get/get.dart';
import 'package:get_storage/get_storage.dart';
import 'package:http/http.dart' as http;
import 'package:own_holiday_app/data/api/api_client.dart';
import 'package:own_holiday_app/data/repository/auth_repo.dart';
import 'package:own_holiday_app/data/repository/membership_repo.dart';
import 'package:own_holiday_app/modules/account/controller/account_controller.dart';
import 'package:own_holiday_app/modules/auth/login/model/user_model.dart';
import 'package:own_holiday_app/modules/membership/controller/membership_form_controller.dart';

final profile = <String, dynamic>{
  '_id': 'member-1',
  'membershipId': 'OHC-1',
  'name': 'Example Member',
  'email': 'member@example.test',
  'maritalStatus': 'Married',
  'anniversary': '2020-01-01',
  'residenceAddress': {'addressLine': 'Saved address'},
  'correspondenceAddress': {'addressLine': 'Mail address'},
  'officeAddress': {'addressLine': 'Office address'},
  'spouse': {
    'name': 'Spouse',
    'dob': '1990-01-01',
    'mobile': '9876543210',
    'email': 'spouse@example.test',
  },
  'familyMembers': [
    {'id': 'child-1', 'name': 'Child', 'relationship': 'Child', 'gender': 'Other'},
  ],
  'documents': {
    'profileImage': {'name': 'photo', 'url': 'https://example.test/photo'},
    'idProof': {'name': 'id', 'url': 'https://example.test/id'},
    'addressProof': {
      'name': 'address',
      'url': 'https://example.test/address',
      'proofType': 'Passport',
    },
    'spouseId': {'name': 'spouse-id', 'url': 'https://example.test/spouse'},
  },
  'membership': {'tierId': 'tier-1', 'name': 'Plan'},
};

class FakeStorage implements GetStorage {
  @override
  T? read<T>(String key) => null;

  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

class FakeAccount extends AccountController {
  @override
  void onInit() => super.onInit();

  @override
  Future<void> saveUser(UserModel user) async {
    userData.value = user;
    isLoggedIn.value = true;
  }
}

class FakeAuth extends AuthRepo {
  FakeAuth() : super(apiClient: ApiClient(baseUrl: ''));

  @override
  Future<http.Response> getProfile(String userId) async =>
      http.Response(jsonEncode({'user': profile}), 200);
}

class FakeMembership extends MembershipRepo {
  FakeMembership() : super(apiClient: ApiClient(baseUrl: ''));

  Map<String, dynamic>? saved;

  @override
  Future<http.Response> savePostPaymentDetails(String userId, dynamic details) async {
    saved = Map<String, dynamic>.from(details);
    return http.Response(jsonEncode({'user': profile}), 200);
  }
}

void main() {
  test('pending status and stored document availability match completion rules', () {
    final complete = UserModel.fromJson(profile);
    expect(complete.hasPendingMembershipDetails, isFalse);
    final pending = UserModel.fromJson({
      ...profile,
      'documents': {'idProof': {'url': 'https://example.test/id'}},
    });
    expect(pending.hasPendingMembershipDetails, isTrue);
    expect(UserModel.fromJson({...profile, 'spouse': <String, dynamic>{}}).hasPendingMembershipDetails, isTrue);
    expect(UserModel.fromJson({...profile, 'membershipId': ''}).hasPendingMembershipDetails, isFalse);

    final restored = UserModel.fromJson(complete.toJson());
    expect(restored.hasPendingMembershipDetails, isFalse);
    expect(restored.profileImage, 'https://example.test/photo');
  });

  testWidgets('resumed save retains existing profile and uploaded documents', (tester) async {
    Get.testMode = true;
    Get.put<GetStorage>(FakeStorage());
    Get.put<AuthRepo>(FakeAuth());
    final membership = Get.put<MembershipRepo>(FakeMembership()) as FakeMembership;
    final account = Get.put<AccountController>(FakeAccount());
    account.userData.value = UserModel.fromJson(profile);
    final controller = MembershipFormController();
    await tester.pumpWidget(GetMaterialApp(
      home: const Scaffold(body: Text('Home')),
      getPages: [GetPage(name: '/member-details', page: () => const Scaffold())],
    ));

    await controller.loadPaidProfile();
    expect(controller.currentStep.value, 2);
    expect(controller.documentLabel('idProof'), 'id');
    expect(controller.spouseNameController.text, 'Spouse');
    await controller.saveMembershipDetails();
    await tester.pump();

    expect(
      membership.saved,
      isNotNull,
      reason: tester.widgetList<Text>(find.byType(Text)).map((text) => text.data).join(' | '),
    );
    final saved = membership.saved!;
    expect(saved['name'], 'Example Member');
    expect(saved['residenceAddress']['addressLine'], 'Saved address');
    expect(saved['correspondenceAddress']['addressLine'], 'Mail address');
    expect(saved['officeAddress']['addressLine'], 'Office address');
    expect(saved['familyMembers'][0]['id'], 'child-1');
    expect(saved['documents']['profileImage']['url'], 'https://example.test/photo');
    expect(saved['documents']['idProof']['url'], 'https://example.test/id');
    expect(saved['documents']['spouseId']['url'], 'https://example.test/spouse');
    await tester.pump(const Duration(seconds: 5));
    await tester.pumpAndSettle();
    Get.reset();
  });
}
