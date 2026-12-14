import 'package:pdf/pdf.dart';
import 'package:pdf/widgets.dart' as pw;

import '../../../data/models/ecg_record_model.dart';
import '../ecg/ecg_data.dart';
import '../storage_service.dart';
import 'classic_ecg_grid.dart';
import 'pdf_report_shared.dart';

/// "Classic" — the original app's report (`PdfGenerator`): the ECG area is
/// drawn at the same true paper scale (see [ClassicEcgGrid]), under a
/// refreshed header — letterhead, aligned patient-info fields, comments,
/// the 8 ECG parameters and a signature box.
class ClassicReportBuilder {
  ClassicReportBuilder._();

  static final _blue = PdfColor.fromHex('#2C3FB0');
  static final _blueFaint = PdfColor.fromHex('#B9C2E8');

  // Page budget (A4 landscape, 841.89 x 595.28pt). Side margins match the
  // original's 19pt `report_page_padding`, so the grid is the same 283.6mm
  // wide; the header is sized so a 4x3 page keeps the original's full
  // 4 x 40mm grid rows.
  static const _sideMargin = 19.0;
  static const _verticalMargin = 8.0;
  static const _contentWidth = 841.89 - 2 * _sideMargin;
  static const _gap = 4.0;
  static const _letterheadHeight = 32.0;
  static const _ruleGap = 2.0;
  static const _ruleHeight = 1.5;
  static const _infoBoxHeight = 58.0;
  static const _footerHeight = 17.0;

  static void addPages(
    pw.Document doc,
    EcgRecordModel record,
    StorageService storage,
    List<String> reportTypes,
    pw.ImageProvider? patientPhoto,
    pw.ImageProvider? patientSignature,
    pw.ImageProvider? doctorSignature,
    pw.ImageProvider? hospitalLogo,
  ) {
    final traces = ReportTraces.fromRecord(record);
    for (final reportType in reportTypes) {
      doc.addPage(
        // One fixed-layout page per report type (not MultiPage): the ECG
        // grid is drawn at true paper size, so its height is known exactly
        // and everything else is sized to fit around it.
        pw.Page(
          pageFormat: PdfPageFormat.a4.landscape,
          margin: const pw.EdgeInsets.symmetric(horizontal: _sideMargin, vertical: _verticalMargin),
          build: (context) => pw.Column(
            crossAxisAlignment: pw.CrossAxisAlignment.start,
            children: [
              _buildLetterhead(storage, record, hospitalLogo),
              pw.SizedBox(height: _gap),
              _buildInfoBox(record, patientPhoto, patientSignature, doctorSignature),
              pw.SizedBox(height: _gap),
              ClassicEcgGrid.build(
                traces: traces,
                reportType: reportType,
                longLead: storage.longLead,
                width: _contentWidth,
                xMmPerSec: storage.xAxisScale,
                valPerMv: EcgData.instance.valPerMv,
              ),
              // Shorter grids (6x2, 12x1) leave room here; the footer stays
              // at the bottom of the page either way.
              pw.Spacer(),
              _buildFooter(record, storage, reportType, traces),
            ],
          ),
        ),
      );
    }
  }

  /// Hospital logo (from My Profile; nothing if none) with the hospital
  /// name, doctor and address beside it.
  static pw.Widget _buildLetterhead(StorageService storage, EcgRecordModel record, pw.ImageProvider? hospitalLogo) {
    final doctorName = storage.doctorName.isEmpty ? storage.userName : storage.doctorName;
    final doctorLine = [doctorName, storage.doctorContactNo, storage.doctorEmail].where((s) => s.isNotEmpty).join('   |   ');
    // Lead interchange (electrode swap) detection is hidden for this release — uncomment to restore.
    // final warning = record.leadPlacementWarnings.isEmpty ? null : record.leadPlacementWarnings.first;
    return pw.Column(
      children: [
        pw.SizedBox(
          height: _letterheadHeight,
          child: pw.Row(
            crossAxisAlignment: pw.CrossAxisAlignment.center,
            children: [
              if (hospitalLogo != null) ...[
                pw.ConstrainedBox(
                  constraints: const pw.BoxConstraints(maxWidth: 120, maxHeight: _letterheadHeight),
                  child: pw.Image(hospitalLogo, fit: pw.BoxFit.contain),
                ),
                pw.SizedBox(width: 10),
              ],
              pw.Expanded(
                child: pw.Column(
                  crossAxisAlignment: pw.CrossAxisAlignment.start,
                  mainAxisAlignment: pw.MainAxisAlignment.center,
                  children: [
                    if (storage.clinicName.isNotEmpty)
                      pw.Text(storage.clinicName, maxLines: 1, style: pw.TextStyle(fontSize: 11, fontWeight: pw.FontWeight.bold, color: _blue)),
                    if (doctorLine.isNotEmpty)
                      pw.Text(doctorLine, maxLines: 1, style: pw.TextStyle(fontSize: 8, fontWeight: pw.FontWeight.bold, color: PdfReportShared.inkColor)),
                    if (storage.doctorAddress.isNotEmpty)
                      pw.Text(storage.doctorAddress, maxLines: 1, style: pw.TextStyle(fontSize: 7.5, color: PdfReportShared.mutedColor)),
                  ],
                ),
              ),
              pw.SizedBox(width: 10),
              pw.Column(
                crossAxisAlignment: pw.CrossAxisAlignment.end,
                mainAxisAlignment: pw.MainAxisAlignment.center,
                children: [
                  pw.Text('12 Channel ECG Report', style: pw.TextStyle(fontSize: 9, fontWeight: pw.FontWeight.bold, color: PdfReportShared.inkColor)),
                  pw.Text('Acquired: ${PdfReportShared.formatDate(record.dateTime)}', style: pw.TextStyle(fontSize: 8, color: PdfReportShared.mutedColor)),
                  // if (warning != null) ... the swap-warning chip, hidden with the line above:
                  /*
                  if (warning != null)
                    pw.Container(
                      margin: const pw.EdgeInsets.only(top: 1.5),
                      padding: const pw.EdgeInsets.symmetric(horizontal: 4, vertical: 1),
                      decoration: pw.BoxDecoration(
                        color: PdfReportShared.warningBg,
                        border: pw.Border.all(color: PdfReportShared.warningBorder, width: 0.6),
                        borderRadius: pw.BorderRadius.circular(2.5),
                      ),
                      child: pw.Text(
                        '${warning.title} (${warning.electrodes.join('/')}) - verify before clinical use',
                        maxLines: 1,
                        style: pw.TextStyle(fontSize: 6.3, fontWeight: pw.FontWeight.bold, color: PdfReportShared.warningInk),
                      ),
                    ),
                  */
                ],
              ),
            ],
          ),
        ),
        pw.SizedBox(height: _ruleGap),
        pw.Container(height: _ruleHeight, color: _blue),
      ],
    );
  }

  static pw.Widget _buildInfoBox(EcgRecordModel record, pw.ImageProvider? patientPhoto, pw.ImageProvider? patientSignature, pw.ImageProvider? doctorSignature) {
    final medications = record.patient.medications.trim();
    final comments = record.patient.comments.trim();
    final params = PdfReportShared.analysisItems(record);
    final text = pw.TextStyle(fontSize: 7.8, color: PdfReportShared.inkColor);
    final hasSignature = doctorSignature != null || patientSignature != null;

    pw.Widget cell(String title, pw.Widget content, {bool last = false, String? note}) => pw.Expanded(
          child: pw.Container(
            height: _infoBoxHeight,
            padding: const pw.EdgeInsets.symmetric(horizontal: 9, vertical: 4),
            decoration: pw.BoxDecoration(border: last ? null : pw.Border(right: pw.BorderSide(color: _blueFaint, width: 0.8))),
            child: pw.Column(
              crossAxisAlignment: pw.CrossAxisAlignment.start,
              children: [
                pw.Row(
                  crossAxisAlignment: pw.CrossAxisAlignment.center,
                  children: [
                    pw.Text(title, style: pw.TextStyle(fontSize: 7.5, fontWeight: pw.FontWeight.bold, color: _blue)),
                    // Small bracketed caveat beside the title, wrapping to
                    // two lines when the signature column narrows the cell.
                    if (note != null)
                      pw.Expanded(
                        child: pw.Padding(
                          padding: const pw.EdgeInsets.only(left: 4),
                          child: pw.Text('($note)', maxLines: 2, style: pw.TextStyle(fontSize: 5.2, color: PdfReportShared.mutedColor)),
                        ),
                      ),
                  ],
                ),
                pw.SizedBox(height: note != null ? 1 : 2),
                content,
              ],
            ),
          ),
        );

    return pw.Container(
      height: _infoBoxHeight,
      decoration: pw.BoxDecoration(border: pw.Border.all(color: _blue, width: 0.8), borderRadius: pw.BorderRadius.circular(3)),
      child: pw.Row(
        children: [
          cell(
            'PATIENT INFO',
            pw.Row(
              crossAxisAlignment: pw.CrossAxisAlignment.start,
              children: [
                pw.Expanded(
                  child: pw.Column(
                    crossAxisAlignment: pw.CrossAxisAlignment.start,
                    children: [
                      pw.Text('Name : ${record.patient.name.isEmpty ? '-' : record.patient.name}', maxLines: 1, style: text),
                      pw.Text('Age / Sex : ${record.patient.age.isEmpty ? '-' : record.patient.age} / ${record.patient.sex.isEmpty ? '-' : record.patient.sex}', maxLines: 1, style: text),
                      pw.Text('ID : ${record.patient.patientId.isEmpty ? '-' : record.patient.patientId}', maxLines: 1, style: text),
                      pw.Text('Device : ${record.deviceName.isEmpty ? '-' : record.deviceName}', maxLines: 1, style: text),
                    ],
                  ),
                ),
                if (patientPhoto != null)
                  pw.Padding(
                    padding: const pw.EdgeInsets.only(left: 4),
                    child: pw.ClipRRect(
                      horizontalRadius: 3,
                      verticalRadius: 3,
                      child: pw.Image(patientPhoto, width: 34, height: 34, fit: pw.BoxFit.cover),
                    ),
                  ),
              ],
            ),
          ),
          cell(
            'COMMENTS',
            comments.isEmpty && medications.isEmpty
                ? pw.Text('-', style: pw.TextStyle(fontSize: 7.8, color: PdfReportShared.mutedColor))
                : pw.Column(
                    crossAxisAlignment: pw.CrossAxisAlignment.start,
                    children: [
                      if (comments.isNotEmpty) pw.Text(comments, maxLines: medications.isEmpty ? 4 : 3, style: text),
                      if (medications.isNotEmpty) ...[
                        if (comments.isNotEmpty) pw.SizedBox(height: 2),
                        pw.Text('Medications: $medications', maxLines: 1, style: pw.TextStyle(fontSize: 7.3, color: PdfReportShared.mutedColor)),
                      ],
                    ],
                  ),
          ),
          cell(
            last: !hasSignature,
            note: 'Software calculated values. To be verified manually',
            'ECG PARAMETERS',
            params.isEmpty
                ? pw.Text('-', style: pw.TextStyle(fontSize: 7.8, color: PdfReportShared.mutedColor))
                // Two fixed columns of four, not a Wrap: inside this
                // fixed-height box the pdf package's Wrap drops whatever
                // doesn't fit instead of overflowing.
                : pw.Row(
                    crossAxisAlignment: pw.CrossAxisAlignment.start,
                    children: [
                      for (final half in [params.take(4), params.skip(4)])
                        pw.Expanded(
                          child: pw.Column(
                            crossAxisAlignment: pw.CrossAxisAlignment.start,
                            children: [for (final e in half) pw.Text('${e.key}: ${e.value}', maxLines: 1, style: pw.TextStyle(fontSize: 7.6, color: PdfReportShared.inkColor))],
                          ),
                        ),
                    ],
                  ),
          ),
          // A slot is only shown for a signature that was actually added;
          // with neither, the whole box is left out.
          if (hasSignature)
            cell(
              'SIGNATURE',
              pw.Row(
                children: [
                  if (doctorSignature != null) pw.Expanded(child: _signatureSlot(doctorSignature, "Doctor's Signature")),
                  if (doctorSignature != null && patientSignature != null) pw.SizedBox(width: 6),
                  if (patientSignature != null) pw.Expanded(child: _signatureSlot(patientSignature, "Patient's Signature")),
                ],
              ),
              last: true,
            ),
        ],
      ),
    );
  }

  static pw.Widget _signatureSlot(pw.ImageProvider image, String label) {
    return pw.Column(
      children: [
        pw.SizedBox(height: 26, child: pw.Image(image, fit: pw.BoxFit.contain)),
        pw.Container(height: 0.8, color: _blueFaint, margin: const pw.EdgeInsets.only(top: 2)),
        pw.Text(label, style: pw.TextStyle(fontSize: 6.3, color: PdfReportShared.mutedColor)),
      ],
    );
  }

  static pw.Widget _buildFooter(EcgRecordModel record, StorageService storage, String reportType, ReportTraces traces) {
    // `drawGraphInfo()`: Y is printed as 10mm/mV x the scale the traces
    // were actually drawn at — the display gain, or less on 12x1 when the
    // waves had to be shrunk to fit their rows.
    final scale = ClassicEcgGrid.amplitudeScale(
      traces: traces,
      reportType: reportType,
      xMmPerSec: storage.xAxisScale,
      valPerMv: EcgData.instance.valPerMv,
    );
    final mm = ClassicEcgGrid.mmPerMv * scale;
    final yScale = mm == mm.roundToDouble() ? mm.toInt().toString() : mm.toString();
    return pw.SizedBox(
      height: _footerHeight,
      child: pw.Row(
        crossAxisAlignment: pw.CrossAxisAlignment.center,
        children: [
          pw.Expanded(
            child: pw.Text(
              'X = ${storage.xAxisScale}mm/s  Y = ${yScale}mm/mV  ${record.filter} Filter',
              style: pw.TextStyle(fontSize: 7.5, color: PdfReportShared.inkColor),
            ),
          ),
          pw.Expanded(
            child: pw.Column(
              mainAxisAlignment: pw.MainAxisAlignment.center,
              children: [
                pw.Text('To be Finally Confirmed by the doctor', textAlign: pw.TextAlign.center, style: pw.TextStyle(fontSize: 7.5, color: PdfReportShared.inkColor)),
              ],
            ),
          ),
          pw.Expanded(
            child: pw.Text(reportType, textAlign: pw.TextAlign.right, style: pw.TextStyle(fontSize: 7.5, color: PdfReportShared.inkColor)),
          ),
        ],
      ),
    );
  }
}
