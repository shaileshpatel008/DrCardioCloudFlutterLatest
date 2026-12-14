import 'dart:typed_data';

import 'package:flutter/material.dart';
import 'package:get/get.dart';
import 'package:image_picker/image_picker.dart';

import '../../../core/services/app_logger.dart';
import '../../../core/services/patient_media_service.dart';
import '../../../core/services/storage_service.dart';
import '../../../core/widgets/app_toast.dart';

class MyProfileController extends GetxController {
  final storage = StorageService.instance;

  late final nameController = TextEditingController(text: storage.doctorName.isEmpty ? storage.userName : storage.doctorName);
  late final clinicController = TextEditingController(text: storage.clinicName);
  late final addressController = TextEditingController(text: storage.doctorAddress);
  late final contactController = TextEditingController(text: storage.doctorContactNo);
  late final emailController = TextEditingController(text: storage.doctorEmail.isEmpty ? storage.userEmail : storage.doctorEmail);

  /// Printed on every report: the logo replaces the Dr.Cardio logo, the
  /// signature fills the "Doctor's Signature" box. Kept as files in the
  /// app's own storage and saved to settings the moment they change — they
  /// used to wait for "Save Changes", so leaving with Back after adding a
  /// signature silently dropped it and reports came out without one.
  late final RxString hospitalLogoPath = storage.hospitalLogoPath.obs;
  late final RxString doctorSignaturePath = storage.doctorSignaturePath.obs;

  @override
  void onInit() {
    super.onInit();
    ever(hospitalLogoPath, (String v) => storage.hospitalLogoPath = v);
    ever(doctorSignaturePath, (String v) => storage.doctorSignaturePath = v);
  }

  final RxBool isSaving = false.obs;

  Future<void> pickHospitalLogo(ImageSource source) async {
    try {
      final path = await PatientMediaService.pickHospitalLogo(source);
      if (path != null) hospitalLogoPath.value = path;
    } catch (e, st) {
      AppLogger.e('Hospital logo pick failed', e, st);
      AppToast.error('Could not add the logo. Please try again.');
    }
  }

  void removeHospitalLogo() => hospitalLogoPath.value = '';

  Future<void> saveDrawnSignature(Uint8List pngBytes) async {
    try {
      doctorSignaturePath.value = await PatientMediaService.saveDrawnSignature(pngBytes, prefix: 'doctor_signature');
    } catch (e, st) {
      AppLogger.e('Doctor signature save failed', e, st);
      AppToast.error('Could not save the signature. Please try again.');
    }
  }

  Future<void> pickSignatureFromGallery() async {
    try {
      final path = await PatientMediaService.pickSignatureFromGallery(prefix: 'doctor_signature');
      if (path != null) doctorSignaturePath.value = path;
    } catch (e, st) {
      AppLogger.e('Doctor signature pick failed', e, st);
      AppToast.error('Could not add the signature. Please try again.');
    }
  }

  void clearSignature() => doctorSignaturePath.value = '';

  Future<void> save() async {
    isSaving.value = true;
    storage.doctorName = nameController.text.trim();
    storage.clinicName = clinicController.text.trim();
    storage.doctorAddress = addressController.text.trim();
    storage.doctorContactNo = contactController.text.trim();
    storage.doctorEmail = emailController.text.trim();
    storage.hospitalLogoPath = hospitalLogoPath.value;
    storage.doctorSignaturePath = doctorSignaturePath.value;
    await Future.delayed(const Duration(milliseconds: 300));
    isSaving.value = false;
    Get.back();
    AppToast.success('Profile updated.');
  }

  @override
  void onClose() {
    nameController.dispose();
    clinicController.dispose();
    addressController.dispose();
    contactController.dispose();
    emailController.dispose();
    super.onClose();
  }
}
