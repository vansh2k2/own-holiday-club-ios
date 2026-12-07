import 'package:flutter/material.dart';
import 'package:get/get.dart';
import 'package:razorpay_flutter/razorpay_flutter.dart';
import 'package:own_holiday_app/data/repository/membership_repo.dart';
import 'package:own_holiday_app/data/repository/auth_repo.dart';
import 'package:own_holiday_app/modules/auth/login/model/user_model.dart';
import 'package:own_holiday_app/modules/account/controller/account_controller.dart';
import 'package:own_holiday_app/utils/app_colors.dart';
import 'package:own_holiday_app/modules/membership/model/membership_tier.dart';
import 'package:own_holiday_app/routes/app_pages.dart';
import 'dart:convert';
import 'package:file_picker/file_picker.dart';
import 'dart:io' as io;
import 'dart:ui' as ui;
import 'dart:typed_data';
import 'package:http/http.dart' as http;
import 'package:flutter/foundation.dart';
import 'package:own_holiday_app/utils/razorpay_web_platform.dart';

class ResumeMembershipDetails {
  const ResumeMembershipDetails();
}

class MembershipFormController extends GetxController {
  final MembershipRepo membershipRepo = Get.find();
  final AuthRepo authRepo = Get.find();
  late Razorpay _razorpay;

  var currentStep = 1.obs;
  var isLoading = false.obs;
  final resumeError = ''.obs;
  final paymentNeedsReview = false.obs;
  Map<String, dynamic>? savedRazorpayOptions;
  Map<String, dynamic>? _savedProfile;

  late MembershipTier selectedTier;

  // Controllers for Step 1
  final nameController = TextEditingController();
  final lastNameController = TextEditingController();
  final dobController = TextEditingController();
  final mobileController = TextEditingController();
  final mobileOtpController = TextEditingController();
  final emailController = TextEditingController();
  final emailOtpController = TextEditingController();
  final anniversaryController = TextEditingController();
  final referralCodeController = TextEditingController();
  var isReferralCodeValid = false.obs;
  var isReferralCodeChecking = false.obs;

  // Permanent (Residence) Address Controllers
  final houseNoController = TextEditingController();
  final residenceAddressController = TextEditingController();
  final residenceCityController = TextEditingController();
  final pinController = TextEditingController();

  // Correspondence Address Controllers
  final corrHouseNoController = TextEditingController();
  final corrAddressController = TextEditingController();
  final corrCityController = TextEditingController();
  final corrPinController = TextEditingController();
  var selectedStateCorrAddress = RxnString();
  var selectedCountryCorrAddress = RxnString('India');

  // "Same as Permanent" toggle for Correspondence Address
  var sameAsPermanent = false.obs;

  void syncCorrespondenceFromPermanent() {
    corrHouseNoController.text = houseNoController.text;
    corrAddressController.text = residenceAddressController.text;
    corrCityController.text = residenceCityController.text;
    corrPinController.text = pinController.text;
    selectedStateCorrAddress.value = selectedStateRes.value;
    selectedCountryCorrAddress.value = selectedCountryRes.value;
  }

  // Family Details
  final spouseNameController = TextEditingController();
  final spouseDobController = TextEditingController();
  final spouseMobileController = TextEditingController();
  final spouseEmailController = TextEditingController();

  var numberOfChildren = 0.obs;
  var childrenNameControllers = <TextEditingController>[].obs;
  var childrenGenderOptions = <RxnString>[].obs;
  var childrenDobControllers = <TextEditingController>[].obs;

  void updateChildrenCount(int count) {
    numberOfChildren.value = count;

    // Adjust lengths
    while (childrenNameControllers.length < count) {
      childrenNameControllers.add(TextEditingController());
      childrenGenderOptions.add(RxnString());
      childrenDobControllers.add(TextEditingController());
    }
    while (childrenNameControllers.length > count) {
      childrenNameControllers.removeLast().dispose();
      childrenGenderOptions.removeLast();
      childrenDobControllers.removeLast().dispose();
    }
  }

  // Office Controllers
  final officeAddressController = TextEditingController();
  final officeCityController = TextEditingController();
  final officePhoneController = TextEditingController();
  final officePinController = TextEditingController();

  // OTP Logic
  var isMobileOtpSent = false.obs;
  var isMobileVerified = false.obs;
  var isEmailOtpSent = false.obs;
  var isEmailVerified = false.obs;
  var isEmailSkipped = false.obs;
  String? _tempMobile;
  String? _tempEmail;

  // Selected dropdowns
  var selectedTitle = RxnString();
  var selectedOccupation = RxnString();
  var selectedGender = RxnString();
  var selectedMarried = RxnString();
  var selectedStateRes = RxnString();
  var selectedStateOff = RxnString();
  var selectedCountryRes = RxnString('India');
  var selectedCountryOff = RxnString('India');
  var selectedAddressProof = RxnString();

  // Countries list fetched from API
  var countriesList = <String>[].obs;

  // Toggle office address block visibility
  var showOfficeAddress = false.obs;

  // Document upload files and base64 URLs
  var profileImageFile = Rxn<PlatformFile>();
  var idProofFile = Rxn<PlatformFile>();
  var addressProofFile = Rxn<PlatformFile>();
  var profileImageBase64 = ''.obs;
  var idProofBase64 = ''.obs;
  var addressProofBase64 = ''.obs;

  // Consent
  var isConsentChecked = false.obs;

  // Save & Continue / Pay Now state
  var isSaved = false.obs;

  @override
  void onInit() {
    super.onInit();
    final arguments = Get.arguments;
    final account = Get.find<AccountController>();
    final user = account.userData.value;
    final resume = arguments is ResumeMembershipDetails;
    selectedTier = arguments is MembershipTier
        ? arguments
        : MembershipTier(
            id: user?.membership?.tierId ?? '',
            name: user?.membership?.name ?? 'Your Membership',
            price: user?.membership?.price ?? '',
            duration: user?.membership?.duration,
            features: const [],
          );
    if (resume ||
        (user?.hasPendingMembershipDetails == true &&
            user?.membership?.tierId == selectedTier.id)) {
      currentStep.value = 2;
      loadPaidProfile(requirePending: !resume);
    }
    if (!kIsWeb) {
      _razorpay = Razorpay();
      _razorpay.on(Razorpay.EVENT_PAYMENT_SUCCESS, _handlePaymentSuccess);
      _razorpay.on(Razorpay.EVENT_PAYMENT_ERROR, _handlePaymentError);
      _razorpay.on(Razorpay.EVENT_EXTERNAL_WALLET, _handleExternalWallet);
    }
    _fetchCountries();
  }

  Future<void> loadPaidProfile({bool requirePending = false}) async {
    final account = Get.find<AccountController>();
    final userId = account.userData.value?.id ?? '';
    isLoading.value = true;
    resumeError.value = '';
    try {
      if (userId.isEmpty) throw Exception('Please sign in to your member account.');
      final response = await authRepo.getProfile(userId);
      final data = _decodeApiResponse(response);
      final profile = data['user'];
      if (response.statusCode != 200 || profile is! Map<String, dynamic>) {
        throw Exception(data['message'] ?? 'Unable to load your membership.');
      }
      final user = UserModel.fromJson(profile);
      if ((user.membershipId ?? '').trim().isEmpty) {
        throw Exception('Paid membership not found. Please contact support.');
      }
      await account.saveUser(user);
      if (requirePending &&
          (user.membership?.tierId != selectedTier.id ||
              !user.hasPendingMembershipDetails)) {
        currentStep.value = 1;
        return;
      }
      _savedProfile = profile;
      _restoreFamilyDetails(profile);
      currentStep.value = 2;
    } catch (error) {
      resumeError.value = error.toString().replaceFirst('Exception: ', '');
    } finally {
      isLoading.value = false;
    }
  }

  void _restoreFamilyDetails(Map<String, dynamic> profile) {
    selectedMarried.value = profile['maritalStatus']?.toString();
    anniversaryController.text = profile['anniversary']?.toString() ?? '';
    final spouse = profile['spouse'] is Map
        ? Map<String, dynamic>.from(profile['spouse'])
        : <String, dynamic>{};
    spouseNameController.text = spouse['name']?.toString() ?? '';
    spouseDobController.text = spouse['dob']?.toString() ?? '';
    spouseMobileController.text = spouse['mobile']?.toString() ?? '';
    spouseEmailController.text = spouse['email']?.toString() ?? '';
    final children = profile['familyMembers'] is List
        ? profile['familyMembers'] as List
        : [];
    updateChildrenCount(children.length);
    for (var index = 0; index < children.length; index++) {
      final child = children[index] is Map ? children[index] as Map : {};
      childrenNameControllers[index].text = child['name']?.toString() ?? '';
      childrenDobControllers[index].text = child['dob']?.toString() ?? '';
      final gender = child['gender']?.toString() ?? '';
      childrenGenderOptions[index].value = gender.isEmpty ? null : gender;
    }
    final proofType = _savedDocument('addressProof')['proofType']?.toString() ?? '';
    selectedAddressProof.value = proofType.isEmpty ? null : proofType;
  }

  Map<String, dynamic> _savedDocument(String key) {
    final documents = _savedProfile?['documents'];
    final document = documents is Map ? documents[key] : null;
    return document is Map ? Map<String, dynamic>.from(document) : {};
  }

  bool _hasSavedDocument(String key) {
    final document = _savedDocument(key);
    return (document['url']?.toString().isNotEmpty ?? false) ||
        (document['dataUrl']?.toString().isNotEmpty ?? false);
  }

  String documentLabel(String key) {
    final document = _savedDocument(key);
    if (!_hasSavedDocument(key)) return 'No file chosen';
    final name = document['name']?.toString() ?? '';
    return name.isEmpty ? 'Previously uploaded' : name;
  }

  @override
  void onClose() {
    if (!kIsWeb) _razorpay.clear();
    // Dispose all controllers
    nameController.dispose();
    lastNameController.dispose();
    dobController.dispose();
    mobileController.dispose();
    mobileOtpController.dispose();
    emailController.dispose();
    emailOtpController.dispose();
    anniversaryController.dispose();
    referralCodeController.dispose();
    houseNoController.dispose();
    residenceAddressController.dispose();
    residenceCityController.dispose();
    pinController.dispose();
    corrHouseNoController.dispose();
    corrAddressController.dispose();
    corrCityController.dispose();
    corrPinController.dispose();
    officeAddressController.dispose();
    officeCityController.dispose();
    officePhoneController.dispose();
    officePinController.dispose();
    spouseNameController.dispose();
    spouseDobController.dispose();
    spouseMobileController.dispose();
    spouseEmailController.dispose();
    for (var c in childrenNameControllers) {
      c.dispose();
    }
    for (var c in childrenDobControllers) {
      c.dispose();
    }
    super.onClose();
  }

  Map<String, dynamic> _decodeApiResponse(http.Response response) {
    final body = response.body.trim();
    if (body.isEmpty) {
      return {
        'message':
            'The server returned an empty response (${response.statusCode}).',
      };
    }

    try {
      final decoded = jsonDecode(body);
      if (decoded is Map<String, dynamic>) {
        return decoded;
      }
      return {
        'message':
            'The server returned an invalid response (${response.statusCode}).',
      };
    } on FormatException {
      return {
        'message': response.statusCode == 404
            ? 'Membership save service is not available on the server yet. Please try again after the backend is deployed.'
            : 'The server returned an invalid response (${response.statusCode}).',
      };
    }
  }

  // --- Countries API ---

  Future<void> _fetchCountries() async {
    try {
      final response = await http.get(
        Uri.parse('https://restcountries.com/v3.1/all?fields=name'),
      );
      if (response.statusCode == 200) {
        final List data = jsonDecode(response.body);
        final sorted = data.map((c) => c['name']['common'] as String).toList()
          ..sort((a, b) => a.compareTo(b));
        countriesList.value = sorted;
      }
    } catch (e) {
      print('Error fetching countries: $e');
    }
  }

  // --- API Methods ---

  Future<void> sendMobileOtp() async {
    if (mobileController.text.length != 10) {
      Get.snackbar('Error', 'Invalid mobile number');
      return;
    }
    try {
      isLoading.value = true;
      final mobile = mobileController.text;
      final response = await authRepo.sendMobileOtp(mobile);
      if (response.statusCode == 200) {
        _tempMobile = mobile;
        isMobileOtpSent.value = true;
        mobileController.clear();
        Get.snackbar('Success', 'OTP sent to mobile');
      } else {
        final data = jsonDecode(response.body);
        Get.snackbar('Error', data['message'] ?? 'Failed to send OTP');
      }
    } catch (e) {
      Get.snackbar('Error', 'Connection failed');
    } finally {
      isLoading.value = false;
    }
  }

  Future<void> verifyMobileOtp() async {
    if (mobileController.text.isEmpty) return;
    if (_tempMobile == null) return;
    try {
      isLoading.value = true;
      final response = await authRepo.verifyMobileOtp(
        _tempMobile!,
        mobileController.text,
      );
      if (response.statusCode == 200) {
        isMobileVerified.value = true;
        isMobileOtpSent.value = false;
        mobileController.text =
            _tempMobile!; // Restore mobile number after verification
        Get.snackbar('Success', 'Mobile verified');
      } else {
        Get.snackbar('Error', 'Invalid OTP');
      }
    } catch (e) {
      Get.snackbar('Error', 'Verification failed');
    } finally {
      isLoading.value = false;
    }
  }

  Future<void> sendEmailOtp() async {
    if (!GetUtils.isEmail(emailController.text)) {
      Get.snackbar('Error', 'Invalid email address');
      return;
    }
    try {
      isLoading.value = true;
      final email = emailController.text;
      final response = await authRepo.sendEmailOtp(email);
      if (response.statusCode == 200) {
        _tempEmail = email;
        isEmailOtpSent.value = true;
        emailController.clear();
        Get.snackbar('Success', 'OTP sent to email');
      } else {
        final data = jsonDecode(response.body);
        Get.snackbar('Error', data['message'] ?? 'Failed to send OTP');
      }
    } catch (e) {
      Get.snackbar('Error', 'Connection failed');
    } finally {
      isLoading.value = false;
    }
  }

  Future<void> verifyEmailOtp() async {
    if (emailController.text.isEmpty) return;
    if (_tempEmail == null) return;
    try {
      isLoading.value = true;
      final response = await authRepo.verifyEmailOtp(
        _tempEmail!,
        emailController.text,
      );
      if (response.statusCode == 200) {
        isEmailVerified.value = true;
        isEmailOtpSent.value = false;
        emailController.text = _tempEmail!; // Restore email after verification
        Get.snackbar('Success', 'Email verified');
      } else {
        Get.snackbar('Error', 'Invalid OTP');
      }
    } catch (e) {
      Get.snackbar('Error', 'Verification failed');
    } finally {
      isLoading.value = false;
    }
  }

  // --- Payment Flow ---

  Future<void> validateReferralCode() async {
    final code = referralCodeController.text.trim().toUpperCase();
    referralCodeController.text = code;

    if (code.isEmpty) {
      isReferralCodeValid.value = false;
      Get.snackbar('Referral Code', 'Please enter a referral code.');
      return;
    }

    try {
      isReferralCodeChecking.value = true;
      final response = await membershipRepo.validateReferralCode(code);
      final data = jsonDecode(response.body);

      if (response.statusCode == 200 && data['valid'] == true) {
        isReferralCodeValid.value = true;
        Get.snackbar(
          'Referral Code',
          'Referral code applied successfully.',
          backgroundColor: AppColors.primaryYellow,
          colorText: Colors.white,
        );
      } else {
        isReferralCodeValid.value = false;
        Get.snackbar(
          'Invalid Referral Code',
          data['message'] ?? 'Please check the code and try again.',
        );
      }
    } catch (e) {
      isReferralCodeValid.value = false;
      Get.snackbar(
        'Referral Code Error',
        'Could not validate the referral code. Please try again.',
      );
    } finally {
      isReferralCodeChecking.value = false;
    }
  }

  Future<void> pickFile(String docType) async {
    if (docType == 'addressProof') {
      if (selectedAddressProof.value == null ||
          selectedAddressProof.value!.isEmpty) {
        Get.snackbar(
          'Validation Error',
          'You have to select proof type first',
          backgroundColor: AppColors.primaryYellow,
          colorText: Colors.white,
        );
        return;
      }
    }

    try {
      FilePickerResult? result = await FilePicker.pickFiles(
        type: FileType.custom,
        allowedExtensions: ['jpg', 'jpeg', 'png', 'pdf'],
        withData: true,
      );

      if (result != null && result.files.isNotEmpty) {
        PlatformFile file = result.files.first;
        String? base64String;

        Uint8List fileBytes;
        if (file.bytes != null) {
          fileBytes = file.bytes!;
        } else if (file.path != null) {
          fileBytes = await io.File(file.path!).readAsBytes();
        } else {
          return;
        }

        final extension = file.extension?.toLowerCase() ?? 'jpeg';
        if (extension != 'pdf') {
          try {
            final codec = await ui.instantiateImageCodec(
              fileBytes,
              targetWidth: 300,
            );
            final frame = await codec.getNextFrame();
            final byteData = await frame.image.toByteData(
              format: ui.ImageByteFormat.png,
            );
            if (byteData != null) {
              fileBytes = byteData.buffer.asUint8List();
            }
          } catch (e) {
            print("Image compression failed, using original bytes: $e");
          }
        }

        base64String = base64Encode(fileBytes);
        final mimeType = extension == 'pdf' ? 'application/pdf' : 'image/png';
        final dataUrl = 'data:$mimeType;base64,$base64String';

        if (docType == 'profileImage') {
          profileImageFile.value = file;
          profileImageBase64.value = dataUrl;
        } else if (docType == 'idProof') {
          idProofFile.value = file;
          idProofBase64.value = dataUrl;
        } else if (docType == 'addressProof') {
          addressProofFile.value = file;
          addressProofBase64.value = dataUrl;
        }
      }
    } catch (e) {
      Get.snackbar('Error', 'Failed to pick file: $e');
    }
  }

  Map<String, dynamic> _buildMemberDetails() {
    return {
      'personalDetails': {
        'firstName': nameController.text,
        'fullName': '${nameController.text} ${lastNameController.text}'.trim(),
        'email': emailController.text,
        'mobile': mobileController.text,
        'dob': dobController.text,
        'occupation': selectedOccupation.value,
        'gender': selectedGender.value,
        'maritalStatus': selectedMarried.value,
        'anniversary': selectedMarried.value == 'Married'
            ? anniversaryController.text
            : '',
        'residenceAddress': {
          'houseNo': houseNoController.text,
          'addressLine': residenceAddressController.text,
          'city': residenceCityController.text,
          'state': selectedStateRes.value,
          'country': selectedCountryRes.value,
          'pin': pinController.text,
        },
        'correspondenceAddress': sameAsPermanent.value
            ? {
                'houseNo': houseNoController.text,
                'addressLine': residenceAddressController.text,
                'city': residenceCityController.text,
                'state': selectedStateRes.value,
                'country': selectedCountryRes.value,
                'pin': pinController.text,
                'sameAsPermanent': true,
              }
            : {
                'houseNo': corrHouseNoController.text,
                'addressLine': corrAddressController.text,
                'city': corrCityController.text,
                'state': selectedStateCorrAddress.value,
                'country': selectedCountryCorrAddress.value,
                'pin': corrPinController.text,
                'sameAsPermanent': false,
              },
        'officeAddress': showOfficeAddress.value
            ? {
                'addressLine': officeAddressController.text,
                'city': officeCityController.text,
                'state': selectedStateOff.value,
                'country': selectedCountryOff.value,
                'phone': officePhoneController.text,
                'pin': officePinController.text,
              }
            : {
                'addressLine': '',
                'city': '',
                'state': '',
                'country': '',
                'phone': '',
                'pin': '',
              },
      },
      'familyDetails': <String, dynamic>{
        'spouse': {
          'name': spouseNameController.text,
          'dob': spouseDobController.text,
          'mobile': spouseMobileController.text,
          'email': spouseEmailController.text,
        },
        'children': List.generate(
          numberOfChildren.value,
          (index) => <String, dynamic>{
            'name': childrenNameControllers[index].text,
            'gender': childrenGenderOptions[index].value ?? '',
            'dob': childrenDobControllers[index].text,
          },
        ),
      },
      'documents': <String, dynamic>{
        'profileImage': {
          'name': profileImageFile.value?.name ?? '',
          'type': profileImageFile.value?.extension == 'pdf'
              ? 'application/pdf'
              : 'image/${profileImageFile.value?.extension ?? "jpeg"}',
          'size': profileImageFile.value?.size ?? 0,
          'dataUrl': profileImageBase64.value,
        },
        'idProof': {
          'name': idProofFile.value?.name ?? '',
          'type': idProofFile.value?.extension == 'pdf'
              ? 'application/pdf'
              : 'image/${idProofFile.value?.extension ?? "jpeg"}',
          'size': idProofFile.value?.size ?? 0,
          'dataUrl': idProofBase64.value,
          'proofType': 'Aadhaar',
        },
        'addressProof': {
          'name': addressProofFile.value?.name ?? '',
          'type': addressProofFile.value?.extension == 'pdf'
              ? 'application/pdf'
              : 'image/${addressProofFile.value?.extension ?? "jpeg"}',
          'size': addressProofFile.value?.size ?? 0,
          'dataUrl': addressProofBase64.value,
          'proofType': selectedAddressProof.value ?? 'PAN',
        },
      },
      'acceptedTerms': isConsentChecked.value,
    };
  }

  Future<void> proceedToPayment() async {
    if (paymentNeedsReview.value) return;
    if (!isConsentChecked.value) {
      Get.snackbar(
        'Validation Error',
        'Please agree to the Terms & Conditions',
        backgroundColor: AppColors.brownAccent,
        colorText: Colors.white,
      );
      return;
    }
    if (referralCodeController.text.trim().isNotEmpty) {
      await validateReferralCode();
      if (!isReferralCodeValid.value) return;
    }

    try {
      isLoading.value = true;
      final memberDetails = _buildMemberDetails();
      final saveResponse = await membershipRepo.saveMembership(
        selectedTier.id,
        memberDetails,
        referralCode: referralCodeController.text,
      );
      final saveData = _decodeApiResponse(saveResponse);
      if (saveResponse.statusCode != 200 && saveResponse.statusCode != 201) {
        throw Exception(saveData['message'] ?? 'Unable to save your details.');
      }
      isSaved.value = true;

      final response = await membershipRepo.createRazorpayOrder(
        selectedTier.id,
        memberDetails,
      );
      print("========== CREATE ORDER RESPONSE ==========");
      print("Status Code: ${response.statusCode}");
      print("Body: ${response.body}");
      print("===========================================");

      if (response.statusCode == 200 || response.statusCode == 201) {
        final data = jsonDecode(response.body);
        var options = {
          'key': data['key'],
          'amount': data['order']['amount'],
          'name': 'Own Holiday Club',
          'description': data['tier']['name'],
          'order_id': data['order']['id'],
          'prefill': {
            'contact': mobileController.text,
            'email': emailController.text,
          },
          'notes': data['order']['notes'],
        };
        if (kIsWeb) {
          openRazorpayWeb(
            options,
            _handleWebPaymentSuccess,
            _handleWebPaymentError,
          );
        } else {
          _razorpay.open(options);
        }
      } else {
        final data = jsonDecode(response.body);
        Get.snackbar('Error', data['message'] ?? 'Failed to create order');
      }
    } catch (e) {
      Get.snackbar(
        'Payment initialization failed',
        e.toString().replaceFirst('Exception: ', ''),
        backgroundColor: AppColors.brownAccent,
        colorText: Colors.white,
      );
    } finally {
      isLoading.value = false;
    }
  }

  Future<void> saveMembershipDetails() async {
    if (idProofBase64.value.isEmpty && !_hasSavedDocument('idProof')) {
      Get.snackbar(
        'Validation Error',
        'Please upload your Aadhaar Card',
        backgroundColor: AppColors.brownAccent,
        colorText: Colors.white,
      );
      return;
    }
    if (selectedAddressProof.value == null ||
        selectedAddressProof.value!.isEmpty ||
        (addressProofBase64.value.isEmpty && !_hasSavedDocument('addressProof'))) {
      Get.snackbar(
        'Validation Error',
        'Please select and upload your address proof.',
        backgroundColor: AppColors.brownAccent,
        colorText: Colors.white,
      );
      return;
    }
    if (selectedMarried.value == 'Married') {
      if (spouseNameController.text.trim().isEmpty ||
          spouseDobController.text.trim().isEmpty ||
          spouseMobileController.text.replaceAll(RegExp(r'\D'), '').length !=
              10 ||
          !GetUtils.isEmail(spouseEmailController.text.trim())) {
        Get.snackbar(
          'Validation Error',
          'Please complete all required spouse details.',
          backgroundColor: AppColors.brownAccent,
          colorText: Colors.white,
        );
        return;
      }
    }

    final userId = Get.find<AccountController>().userData.value?.id ?? '';
    if (userId.isEmpty) {
      Get.snackbar(
        'Error',
        'Your paid membership could not be found. Please contact support.',
        backgroundColor: AppColors.brownAccent,
        colorText: Colors.white,
      );
      return;
    }

    try {
      isLoading.value = true;
      final details = _buildMemberDetails();
      final personal = details['personalDetails'] as Map<String, dynamic>;
      final family = details['familyDetails'] as Map<String, dynamic>;
      final documents = details['documents'] as Map<String, dynamic>;
      for (final entry in {
        'profileImage': profileImageBase64.value,
        'idProof': idProofBase64.value,
        'addressProof': addressProofBase64.value,
      }.entries) {
        if (entry.value.isEmpty && _hasSavedDocument(entry.key)) {
          documents[entry.key] = _savedDocument(entry.key);
        }
      }
      if (_savedProfile != null) {
        final addressProof = Map<String, dynamic>.from(documents['addressProof']);
        addressProof['proofType'] = selectedAddressProof.value;
        documents['addressProof'] = addressProof;
        documents['spouseId'] = _savedDocument('spouseId');
        final familyVisible = selectedMarried.value == 'Married' ||
            selectedMarried.value == 'Separated';
        final savedChildren = _savedProfile!['familyMembers'];
        if (!familyVisible) {
          family['spouse'] = _savedProfile!['spouse'];
          family['children'] = savedChildren;
        } else if (savedChildren is List) {
          final children = family['children'] as List;
          for (var index = 0; index < children.length && index < savedChildren.length; index++) {
            if (savedChildren[index] is Map) {
              children[index] = {
                ...Map<String, dynamic>.from(savedChildren[index]),
                ...Map<String, dynamic>.from(children[index]),
              };
            }
          }
        }
      }
      final response = await membershipRepo.savePostPaymentDetails(userId, {
        'name': _savedProfile?['name'] ?? personal['fullName'],
        'email': _savedProfile?['email'] ?? personal['email'],
        'dob': _savedProfile?['dob'] ?? personal['dob'],
        'gender': _savedProfile?['gender'] ?? personal['gender'],
        'maritalStatus': _savedProfile?['maritalStatus'] ?? personal['maritalStatus'],
        'anniversary': selectedMarried.value == 'Married'
            ? personal['anniversary']
            : (_savedProfile?['anniversary'] ?? personal['anniversary']),
        'occupation': _savedProfile?['occupation'] ?? personal['occupation'],
        'residenceAddress': _savedProfile?['residenceAddress'] ?? personal['residenceAddress'],
        'correspondenceAddress': _savedProfile?['correspondenceAddress'] ?? personal['correspondenceAddress'],
        'officeAddress': _savedProfile?['officeAddress'] ?? personal['officeAddress'],
        'spouse': family['spouse'],
        'familyMembers': family['children'],
        'documents': documents,
      });
      final responseData = _decodeApiResponse(response);

      if (response.statusCode != 200) {
        throw Exception(
          responseData['message'] ?? 'Unable to save your details.',
        );
      }

      final updatedUser = responseData['user'];
      if (updatedUser is Map<String, dynamic>) {
        await Get.find<AccountController>().saveUser(UserModel.fromJson(updatedUser));
      }

      Get.offAllNamed(Routes.MEMBER_DETAILS);
      Get.snackbar(
        'Success',
        'Your family details and documents have been saved.',
        backgroundColor: AppColors.primaryYellow,
        colorText: Colors.white,
      );
    } catch (e) {
      Get.snackbar(
        'Save Failed',
        e.toString().replaceFirst('Exception: ', ''),
        backgroundColor: AppColors.brownAccent,
        colorText: Colors.white,
      );
    } finally {
      isLoading.value = false;
    }
  }

  void _handlePaymentSuccess(PaymentSuccessResponse response) async {
    await _verifyPayment({
      'razorpay_payment_id': response.paymentId,
      'razorpay_order_id': response.orderId,
      'razorpay_signature': response.signature,
    });
  }

  Future<void> _handleWebPaymentSuccess(Map<String, dynamic> response) async {
    await _verifyPayment(response);
  }

  void _handleWebPaymentError(String message) {
    Get.snackbar(
      'Payment Failed',
      message,
      backgroundColor: AppColors.brownAccent,
      colorText: Colors.white,
    );
  }

  Future<void> _verifyPayment(Map<String, dynamic> paymentResponse) async {
    try {
      isLoading.value = true;
      final data = {
        'tierId': selectedTier.id,
        'memberDetails': _buildMemberDetails(),
        if (referralCodeController.text.trim().isNotEmpty)
          'referralCode': referralCodeController.text.trim().toUpperCase(),
        ...paymentResponse,
      };
      print("========== VERIFY PAYMENT REQUEST PAYLOAD ==========");
      print(const JsonEncoder.withIndent('  ').convert(data));
      print("====================================================");

      final verifyRes = await membershipRepo.verifyPayment(data);
      print("========== VERIFY PAYMENT RESPONSE ==========");
      print("Status Code: ${verifyRes.statusCode}");
      print("Body: ${verifyRes.body}");
      print("=============================================");

      if (verifyRes.statusCode == 200) {
        final verifyData = jsonDecode(verifyRes.body);
        final userModel = UserModel.fromJson(verifyData['user']);

        if ((userModel.id ?? '').isEmpty ||
            (userModel.membershipId ?? '').isEmpty) {
          throw Exception('The paid member account could not be loaded.');
        }
        await Get.find<AccountController>().saveUser(userModel);
        _savedProfile = Map<String, dynamic>.from(verifyData['user']);

        isSaved.value = true;
        currentStep.value = 2;
        Get.snackbar(
          'Payment Successful',
          'Please complete your family details and documents.',
          backgroundColor: AppColors.primaryYellow,
          colorText: Colors.white,
        );
      } else {
        paymentNeedsReview.value = true;
        Get.snackbar(
          'Error',
          'Payment could not be confirmed. Do not pay again; contact support.',
        );
      }
    } catch (e) {
      paymentNeedsReview.value = true;
      Get.snackbar('Error', 'Payment could not be confirmed. Do not pay again; contact support.');
    } finally {
      isLoading.value = false;
    }
  }

  void _handlePaymentError(PaymentFailureResponse response) {
    Get.snackbar(
      'Payment Failed',
      response.message ?? 'Unknown error',
      backgroundColor: AppColors.brownAccent,
      colorText: Colors.white,
    );
  }

  void _handleExternalWallet(ExternalWalletResponse response) {
    Get.snackbar('External Wallet', response.walletName ?? '');
  }
}
