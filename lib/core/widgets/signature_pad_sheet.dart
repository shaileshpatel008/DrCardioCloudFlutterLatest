import 'dart:typed_data';

import 'package:flutter/material.dart';
import 'package:signature/signature.dart';

import '../../theme/app_colors.dart';

/// Bottom sheet with a finger-drawn signature pad (port of the original's
/// `SilkySignaturePad`) and an "Upload instead" alternative. Shared by the
/// patient signature and the doctor signature in My Profile.
class SignaturePadSheet extends StatefulWidget {
  const SignaturePadSheet({super.key, required this.title, required this.onSave, required this.onUpload});

  final String title;
  final Future<void> Function(Uint8List pngBytes) onSave;
  final VoidCallback onUpload;

  static Future<void> show(
    BuildContext context, {
    required String title,
    required Future<void> Function(Uint8List pngBytes) onSave,
    required VoidCallback onUpload,
  }) {
    return showModalBottomSheet<void>(
      context: context,
      isScrollControlled: true,
      backgroundColor: Colors.white,
      shape: const RoundedRectangleBorder(borderRadius: BorderRadius.vertical(top: Radius.circular(24))),
      builder: (_) => SignaturePadSheet(title: title, onSave: onSave, onUpload: onUpload),
    );
  }

  @override
  State<SignaturePadSheet> createState() => _SignaturePadSheetState();
}

class _SignaturePadSheetState extends State<SignaturePadSheet> {
  late final SignatureController _padController;

  @override
  void initState() {
    super.initState();
    _padController = SignatureController(penStrokeWidth: 2.4, penColor: AppColors.ink, exportBackgroundColor: Colors.white);
  }

  @override
  void dispose() {
    _padController.dispose();
    super.dispose();
  }

  Future<void> _save() async {
    if (_padController.isEmpty) {
      Navigator.pop(context);
      return;
    }
    final bytes = await _padController.toPngBytes();
    if (bytes != null) await widget.onSave(bytes);
    if (mounted) Navigator.pop(context);
  }

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: EdgeInsets.only(bottom: MediaQuery.of(context).viewInsets.bottom),
      child: SafeArea(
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
              Row(
                mainAxisAlignment: MainAxisAlignment.spaceBetween,
                children: [
                  Text(widget.title, style: const TextStyle(fontWeight: FontWeight.w800, fontSize: 16)),
                  TextButton(
                    onPressed: () {
                      Navigator.pop(context);
                      widget.onUpload();
                    },
                    child: const Text('Upload instead', style: TextStyle(fontSize: 12, fontWeight: FontWeight.w700)),
                  ),
                ],
              ),
              const Text(
                'Sign with your finger below',
                style: TextStyle(color: AppColors.muted, fontSize: 12, fontWeight: FontWeight.w600),
              ),
              const SizedBox(height: 10),
              Container(
                height: 180,
                decoration: BoxDecoration(color: AppColors.surface, borderRadius: BorderRadius.circular(14), border: Border.all(color: AppColors.border)),
                clipBehavior: Clip.antiAlias,
                child: Signature(controller: _padController, backgroundColor: AppColors.surface),
              ),
              const SizedBox(height: 12),
              Row(
                children: [
                  Expanded(
                    child: OutlinedButton(
                      onPressed: () => _padController.clear(),
                      child: const Text('Clear'),
                    ),
                  ),
                  const SizedBox(width: 10),
                  Expanded(
                    child: FilledButton(
                      onPressed: _save,
                      child: const Text('Save Signature'),
                    ),
                  ),
                ],
              ),
            ],
          ),
        ),
      ),
    );
  }
}
