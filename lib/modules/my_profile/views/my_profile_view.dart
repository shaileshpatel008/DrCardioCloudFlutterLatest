import 'dart:io';

import 'package:flutter/material.dart';
import 'package:get/get.dart';
import 'package:image_picker/image_picker.dart';

import '../../../core/widgets/signature_pad_sheet.dart';
import '../../../theme/app_colors.dart';
import '../controllers/my_profile_controller.dart';

class MyProfileView extends GetView<MyProfileController> {
  const MyProfileView({super.key});

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(title: const Text('My Profile')),
      body: ListView(
        padding: const EdgeInsets.fromLTRB(20, 8, 20, 24),
        children: [
          Center(
            child: CircleAvatar(
              radius: 44,
              backgroundColor: AppColors.brandRed,
              child: Text(
                controller.nameController.text.isEmpty ? '?' : controller.nameController.text.substring(0, 1).toUpperCase(),
                style: const TextStyle(color: Colors.white, fontWeight: FontWeight.w800, fontSize: 28),
              ),
            ),
          ),
          const SizedBox(height: 24),
          TextField(controller: controller.nameController, decoration: const InputDecoration(labelText: 'Doctor name')),
          const SizedBox(height: 14),
          TextField(controller: controller.clinicController, decoration: const InputDecoration(labelText: 'Clinic / hospital')),
          const SizedBox(height: 14),
          TextField(controller: controller.addressController, decoration: const InputDecoration(labelText: 'Clinic address')),
          const SizedBox(height: 14),
          Row(
            children: [
              Expanded(child: TextField(controller: controller.contactController, decoration: const InputDecoration(labelText: 'Contact number'))),
              const SizedBox(width: 12),
              Expanded(child: TextField(controller: controller.emailController, decoration: const InputDecoration(labelText: 'Email'))),
            ],
          ),
          const SizedBox(height: 24),
          const Text('REPORT BRANDING', style: TextStyle(fontSize: 11, fontWeight: FontWeight.w800, letterSpacing: 1.1, color: AppColors.muted2)),
          const SizedBox(height: 4),
          const Text(
            'Your hospital logo and signature are printed on every ECG report.',
            style: TextStyle(fontSize: 12, fontWeight: FontWeight.w600, color: AppColors.muted),
          ),
          const SizedBox(height: 12),
          Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              _HospitalLogoPicker(controller: controller),
              const SizedBox(width: 14),
              Expanded(child: _DoctorSignaturePicker(controller: controller)),
            ],
          ),
          const SizedBox(height: 24),
          Obx(() => FilledButton(
                onPressed: controller.isSaving.value ? null : controller.save,
                child: controller.isSaving.value
                    ? const SizedBox(width: 20, height: 20, child: CircularProgressIndicator(strokeWidth: 2, color: Colors.white))
                    : const Text('Save Changes'),
              )),
        ],
      ),
    );
  }
}

class _PickerLabel extends StatelessWidget {
  const _PickerLabel(this.text);
  final String text;

  @override
  Widget build(BuildContext context) => Text(text, style: const TextStyle(fontSize: 12, fontWeight: FontWeight.w700, color: AppColors.muted));
}

class _ClearChip extends StatelessWidget {
  const _ClearChip({required this.onTap});
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    return GestureDetector(
      onTap: onTap,
      child: Container(
        padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 3),
        decoration: BoxDecoration(color: AppColors.brandRedTint, borderRadius: BorderRadius.circular(6)),
        child: const Text('CLEAR', style: TextStyle(fontSize: 8, fontWeight: FontWeight.w800, color: AppColors.brandRed)),
      ),
    );
  }
}

BoxDecoration _pickerBox(bool empty) => BoxDecoration(
      color: AppColors.surface,
      borderRadius: BorderRadius.circular(10),
      border: Border.all(color: empty ? AppColors.placeholder : AppColors.border, width: 1.2),
    );

class _HospitalLogoPicker extends StatelessWidget {
  const _HospitalLogoPicker({required this.controller});
  final MyProfileController controller;

  @override
  Widget build(BuildContext context) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        const _PickerLabel('Hospital logo'),
        const SizedBox(height: 5),
        Obx(() {
          final path = controller.hospitalLogoPath.value;
          return GestureDetector(
            onTap: () => _showLogoSheet(context, controller),
            child: Container(
              width: 110,
              height: 72,
              padding: const EdgeInsets.all(6),
              decoration: _pickerBox(path.isEmpty),
              child: path.isEmpty
                  ? const Column(
                      mainAxisAlignment: MainAxisAlignment.center,
                      children: [
                        Icon(Icons.add_photo_alternate_outlined, size: 20, color: AppColors.placeholder),
                        SizedBox(height: 4),
                        Text('Add logo', style: TextStyle(fontSize: 11, fontWeight: FontWeight.w700, color: AppColors.muted2)),
                      ],
                    )
                  : Image.file(File(path), fit: BoxFit.contain),
            ),
          );
        }),
      ],
    );
  }
}

class _DoctorSignaturePicker extends StatelessWidget {
  const _DoctorSignaturePicker({required this.controller});
  final MyProfileController controller;

  @override
  Widget build(BuildContext context) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        const _PickerLabel('Doctor signature'),
        const SizedBox(height: 5),
        Obx(() {
          final path = controller.doctorSignaturePath.value;
          return GestureDetector(
            onTap: () => SignaturePadSheet.show(
              context,
              title: 'Doctor Signature',
              onSave: controller.saveDrawnSignature,
              onUpload: controller.pickSignatureFromGallery,
            ),
            child: Container(
              height: 72,
              width: double.infinity,
              padding: const EdgeInsets.symmetric(horizontal: 8),
              decoration: _pickerBox(path.isEmpty),
              child: path.isEmpty
                  ? const Row(
                      mainAxisAlignment: MainAxisAlignment.center,
                      children: [
                        Icon(Icons.draw_outlined, size: 16, color: AppColors.placeholder),
                        SizedBox(width: 6),
                        Flexible(
                          child: Text('Tap to add signature', maxLines: 2, style: TextStyle(fontSize: 11.5, fontWeight: FontWeight.w700, color: AppColors.muted2)),
                        ),
                      ],
                    )
                  : Stack(
                      alignment: Alignment.center,
                      children: [
                        Image.file(File(path), fit: BoxFit.contain, height: 56),
                        Positioned(top: 4, right: 0, child: _ClearChip(onTap: controller.clearSignature)),
                      ],
                    ),
            ),
          );
        }),
      ],
    );
  }
}

void _showLogoSheet(BuildContext context, MyProfileController controller) {
  Widget action(BuildContext sheetContext, IconData icon, String label, VoidCallback onTap, {bool danger = false}) => InkWell(
        onTap: () {
          Navigator.pop(sheetContext);
          onTap();
        },
        child: Padding(
          padding: const EdgeInsets.symmetric(vertical: 10),
          child: Row(
            children: [
              Container(
                width: 34,
                height: 34,
                decoration: BoxDecoration(color: danger ? const Color(0xFFFDECEA) : AppColors.brandRedTint, borderRadius: BorderRadius.circular(10)),
                child: Icon(icon, size: 16, color: AppColors.brandRed),
              ),
              const SizedBox(width: 11),
              Text(label, style: TextStyle(fontSize: 12.5, fontWeight: FontWeight.w700, color: danger ? AppColors.brandRed : AppColors.ink)),
            ],
          ),
        ),
      );

  showModalBottomSheet<void>(
    context: context,
    backgroundColor: Colors.white,
    shape: const RoundedRectangleBorder(borderRadius: BorderRadius.vertical(top: Radius.circular(24))),
    builder: (sheetContext) => SafeArea(
      top: false,
      child: Padding(
        padding: const EdgeInsets.fromLTRB(20, 12, 20, 20),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Center(
              child: Container(
                width: 36,
                height: 4,
                margin: const EdgeInsets.only(bottom: 16),
                decoration: BoxDecoration(color: AppColors.border, borderRadius: BorderRadius.circular(2)),
              ),
            ),
            const Text('Hospital Logo', style: TextStyle(fontWeight: FontWeight.w800, fontSize: 16)),
            const SizedBox(height: 4),
            const Text('Printed at the top of every report', style: TextStyle(color: AppColors.muted, fontSize: 12, fontWeight: FontWeight.w600)),
            const SizedBox(height: 8),
            action(sheetContext, Icons.photo_library_outlined, 'Choose from Gallery', () => controller.pickHospitalLogo(ImageSource.gallery)),
            action(sheetContext, Icons.photo_camera_outlined, 'Take Photo', () => controller.pickHospitalLogo(ImageSource.camera)),
            if (controller.hospitalLogoPath.value.isNotEmpty)
              action(sheetContext, Icons.delete_outline, 'Remove Logo', controller.removeHospitalLogo, danger: true),
          ],
        ),
      ),
    ),
  );
}
