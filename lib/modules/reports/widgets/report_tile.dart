import 'package:flutter/material.dart';
import 'package:get/get.dart';
import 'package:intl/intl.dart';

import '../../../data/models/ecg_record_model.dart';
import '../../../routes/app_routes.dart';
import '../../../theme/app_colors.dart';

/// One saved recording's row — shared between the Reports tab's full
/// list and Home's "Recent Reports" preview, so both stay visually
/// identical without duplicating this markup.
class ReportTile extends StatelessWidget {
  const ReportTile({super.key, required this.record, this.onShare, this.onSync, this.isSyncing = false});
  final EcgRecordModel record;

  /// Shown (as a cloud-upload button) only for a report that isn't on the
  /// server yet; null hides it.
  final VoidCallback? onSync;
  final bool isSyncing;

  /// Port of `ReportActivity`'s per-report "Share" action
  /// (`downloadAndSharePDF`) — null hides the share button entirely
  /// (Home's "Recent Reports" preview keeps the row compact; Reports'
  /// own list passes a callback).
  final VoidCallback? onShare;

  @override
  Widget build(BuildContext context) {
    return Material(
      color: Colors.white,
      borderRadius: BorderRadius.circular(16),
      child: InkWell(
        borderRadius: BorderRadius.circular(16),
        onTap: () => Get.toNamed(AppRoutes.pdfViewer, arguments: record),
        child: Container(
          padding: const EdgeInsets.all(14),
          decoration: BoxDecoration(
            borderRadius: BorderRadius.circular(16),
            boxShadow: [BoxShadow(color: AppColors.ink.withValues(alpha: 0.04), blurRadius: 10, offset: const Offset(0, 2))],
          ),
          child: Row(
            children: [
              ClipRRect(
                borderRadius: BorderRadius.circular(10),
                child: Container(
                  width: 64,
                  height: 42,
                  decoration: BoxDecoration(
                    color: _paper,
                    borderRadius: BorderRadius.circular(10),
                    border: Border.all(color: _gridMajor.withValues(alpha: 0.6), width: 0.8),
                  ),
                  child: CustomPaint(painter: _MiniTracePainter(record.leadData.length > 1 ? record.leadData[1] : const [])),
                ),
              ),
              const SizedBox(width: 12),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(record.patient.name, style: const TextStyle(fontWeight: FontWeight.w700, fontSize: 14)),
                    const SizedBox(height: 2),
                    Text(
                      '${record.patient.age} / ${record.patient.sex} · ${DateFormat('d MMM, h:mm a').format(record.dateTime)}',
                      style: const TextStyle(color: AppColors.muted2, fontSize: 12, fontWeight: FontWeight.w600),
                    ),
                  ],
                ),
              ),
              _StatusBadge(status: record.syncStatus),
              if (onSync != null && record.syncStatus != SyncStatus.synced) ...[
                const SizedBox(width: 6),
                SizedBox(
                  width: 30,
                  height: 30,
                  child: isSyncing
                      ? const Padding(
                          padding: EdgeInsets.all(7),
                          child: CircularProgressIndicator(strokeWidth: 2, color: AppColors.brandRed),
                        )
                      : IconButton(
                          onPressed: onSync,
                          icon: const Icon(Icons.cloud_upload_outlined, size: 19, color: AppColors.brandRed),
                          tooltip: 'Sync now',
                          padding: EdgeInsets.zero,
                        ),
                ),
              ],
              if (onShare != null) ...[
                const SizedBox(width: 2),
                IconButton(
                  onPressed: onShare,
                  icon: const Icon(Icons.share_rounded, size: 17, color: AppColors.muted),
                  tooltip: 'Share',
                  padding: EdgeInsets.zero,
                  constraints: const BoxConstraints(),
                ),
              ],
              const SizedBox(width: 6),
              const Icon(Icons.chevron_right, color: AppColors.muted2, size: 18),
            ],
          ),
        ),
      ),
    );
  }
}

class _StatusBadge extends StatelessWidget {
  const _StatusBadge({required this.status});
  final SyncStatus status;

  @override
  Widget build(BuildContext context) {
    late Color fg, bg;
    late String label;
    switch (status) {
      case SyncStatus.synced:
        fg = AppColors.success;
        bg = AppColors.successBg;
        label = 'Synced';
        break;
      case SyncStatus.pending:
        fg = AppColors.pending;
        bg = AppColors.pendingBg;
        label = 'Pending';
        break;
      case SyncStatus.failed:
      case SyncStatus.offline:
        fg = AppColors.offline;
        bg = AppColors.offlineBg;
        label = 'Offline';
        break;
    }
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 4),
      decoration: BoxDecoration(color: bg, borderRadius: BorderRadius.circular(999)),
      child: Text(label, style: TextStyle(color: fg, fontSize: 10.5, fontWeight: FontWeight.w700)),
    );
  }
}

const _paper = Color(0xFFFFF6F8);
const _gridMinor = Color(0xFFFBDDE6);
const _gridMajor = Color(0xFFF2A7BD);
const _trace = Color(0xFF1E2A3A);

/// A small piece of ECG paper with ~2.4s of lead II: pink 1mm/5mm-style
/// grid, dark trace, auto-scaled to the thumbnail. Was a fixed-scale
/// yellow-on-black trace that got clipped into a flat, scribbled block.
class _MiniTracePainter extends CustomPainter {
  _MiniTracePainter(this.samples);
  final List<double> samples;

  /// Samples drawn: ~2.4s at the stored 50Hz chart rate, about 2-3 beats.
  static const _window = 120;

  @override
  void paint(Canvas canvas, Size size) {
    _paintGrid(canvas, size);
    if (samples.length < 2) {
      final flat = Paint()
        ..color = _trace.withValues(alpha: 0.35)
        ..strokeWidth = 1.2;
      canvas.drawLine(Offset(4, size.height * 0.6), Offset(size.width - 4, size.height * 0.6), flat);
      return;
    }

    // Take the stretch from the middle of the recording: the very start
    // and end often carry start-up or electrode-handling artefacts.
    final n = samples.length < _window ? samples.length : _window;
    final from = (samples.length - n) ~/ 2;
    final window = samples.sublist(from, from + n);

    // Baseline = median; scale so the bigger deflections (98th percentile,
    // so one spike can't flatten everything else) fill most of the height.
    final sorted = [...window]..sort();
    final median = sorted[sorted.length ~/ 2];
    final deviations = window.map((v) => (v - median).abs()).toList()..sort();
    var spread = deviations[((deviations.length - 1) * 0.98).round()];
    if (spread <= 0) spread = 1;

    const padY = 5.0;
    final baseline = size.height * 0.6; // more room above for R waves
    final up = baseline - padY;
    final down = size.height - padY - baseline;
    final scale = up / spread;

    final path = Path();
    final dx = (size.width - 6) / (n - 1);
    for (var i = 0; i < n; i++) {
      final x = 3 + i * dx;
      final y = baseline - ((window[i] - median) * scale).clamp(-down, up);
      if (i == 0) {
        path.moveTo(x, y);
      } else {
        path.lineTo(x, y);
      }
    }
    canvas.drawPath(
      path,
      Paint()
        ..color = _trace
        ..strokeWidth = 1.3
        ..style = PaintingStyle.stroke
        ..strokeJoin = StrokeJoin.round
        ..strokeCap = StrokeCap.round
        ..isAntiAlias = true,
    );
  }

  void _paintGrid(Canvas canvas, Size size) {
    const step = 4.0;
    final minor = Paint()
      ..color = _gridMinor
      ..strokeWidth = 0.5;
    final major = Paint()
      ..color = _gridMajor.withValues(alpha: 0.55)
      ..strokeWidth = 0.7;
    var i = 0;
    for (var x = 0.0; x <= size.width; x += step, i++) {
      canvas.drawLine(Offset(x, 0), Offset(x, size.height), i % 5 == 0 ? major : minor);
    }
    i = 0;
    for (var y = 0.0; y <= size.height; y += step, i++) {
      canvas.drawLine(Offset(0, y), Offset(size.width, y), i % 5 == 0 ? major : minor);
    }
  }

  @override
  bool shouldRepaint(covariant _MiniTracePainter oldDelegate) => oldDelegate.samples != samples;
}
