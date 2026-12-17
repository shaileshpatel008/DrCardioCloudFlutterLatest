import 'dart:typed_data';

import 'package:flutter/material.dart';
import 'package:image/image.dart' as im;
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
    final bytes = SignatureRaster.toPng(_padController.pointsToStrokes(1), strokeWidth: _padController.penStrokeWidth);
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

/// Turns the pad's strokes into a PNG on the CPU with the `image` package.
///
/// The `signature` package's own `toPngBytes()` renders through the GPU
/// (`Picture.toImage` + `toByteData`); on Android with the Impeller renderer
/// that read-back intermittently returned uninitialised memory, so a
/// signature — typically the first one after opening the app — was saved
/// as a block of coloured noise and printed that way on the report.
class SignatureRaster {
  SignatureRaster._();

  /// Pixels per logical pixel, so the printed signature stays sharp.
  static const int _scale = 3;
  static final im.Color _ink = im.ColorRgba8(0x20, 0x1F, 0x1E, 255);
  static final im.Color _paper = im.ColorRgba8(255, 255, 255, 255);

  static Uint8List? toPng(List<List<Point>> strokes, {required double strokeWidth}) {
    final points = [for (final s in strokes) ...s];
    if (points.isEmpty) return null;

    var minX = points.first.offset.dx, maxX = minX;
    var minY = points.first.offset.dy, maxY = minY;
    for (final p in points) {
      if (p.offset.dx < minX) minX = p.offset.dx;
      if (p.offset.dx > maxX) maxX = p.offset.dx;
      if (p.offset.dy < minY) minY = p.offset.dy;
      if (p.offset.dy > maxY) maxY = p.offset.dy;
    }
    final pad = strokeWidth * 2;
    // Drawn at twice the output size without anti-aliasing, then averaged
    // down: the image package's own anti-aliased thick lines have ragged
    // edges.
    const ss = _scale * 2;
    final width = ((maxX - minX + 2 * pad) * ss).ceil().clamp(2, 8000);
    final height = ((maxY - minY + 2 * pad) * ss).ceil().clamp(2, 8000);

    final canvas = im.Image(width: width, height: height, numChannels: 4);
    im.fill(canvas, color: _paper);

    final thickness = strokeWidth * ss;
    final radius = (thickness / 2).round();
    int x(Point p) => ((p.offset.dx - minX + pad) * ss).round();
    int y(Point p) => ((p.offset.dy - minY + pad) * ss).round();

    for (final stroke in strokes) {
      for (var i = 0; i < stroke.length; i++) {
        final p = stroke[i];
        // Round caps and joins (and a lone tap): a dot at every point.
        im.fillCircle(canvas, x: x(p), y: y(p), radius: radius, color: _ink);
        if (i > 0) {
          final q = stroke[i - 1];
          im.drawLine(canvas, x1: x(q), y1: y(q), x2: x(p), y2: y(p), color: _ink, thickness: thickness);
        }
      }
    }
    final image = im.copyResize(canvas, width: width ~/ 2, height: height ~/ 2, interpolation: im.Interpolation.average);
    return im.encodePng(image);
  }
}
