import 'dart:typed_data';

import 'baseline_wavelet_remover.dart';

/// Which stretch of a recording the PDF report plots and measures — port of
/// `NewEcgActivity.generateReport()` + `PdfGenerator.getChannelData()`.
class ReportWindow {
  ReportWindow._();

  /// `PdfGenerator.report_data_length` — 13s at 500Hz.
  static const int length = 6500;

  /// `getChannelData()` drops the first 0.5s of the baseline-corrected
  /// window "to let the corrected signal settle down".
  static const int settleSamples = 250;

  /// Sample rate the report data is captured at (`ecgData.sampleRatePerSec`).
  static const int sampleRate = 500;

  /// The original's default report position: after Stop, `showSeekBar()`
  /// parks the review seekbar 2s before the end of its 13s view, which sets
  /// `report_x_position` to 15s before the end; `generateReport()` then
  /// pulls it back if fewer than [length] samples would follow.
  static int defaultStart(int rawDataCount) => startFor(rawDataCount - 15 * sampleRate, rawDataCount);

  /// The report window for a requested start (the review slider's
  /// position, in raw samples), pulled back the way `generateReport()` does
  /// when fewer than [length] samples would follow it.
  static int startFor(int requested, int rawDataCount) {
    var start = requested < 0 ? 0 : requested;
    if (rawDataCount - start < length) start = rawDataCount - length;
    return start < 0 ? 0 : start;
  }

  /// Per-lead report samples in display order (`EcgData.leadName`), in the
  /// same units as `EcgData.filteredData` (not yet multiplied by the display
  /// gain). Outside test mode each lead is baseline-corrected with the same
  /// wavelet routine the original used and its first [settleSamples]
  /// dropped; test mode plots the filtered window as-is, as the original did.
  static List<List<double>> extract({
    required List<List<double>> filteredData,
    required int start,
    required List<int> leadArrange,
    required bool testMode,
  }) {
    return [
      for (final ch in leadArrange)
        () {
          final window = List<double>.generate(length, (i) {
            final x = start + i;
            return x < filteredData.length ? filteredData[x][ch] : 0.0;
          });
          if (testMode) return window;
          return BaselineWaveletRemover.remove(window).sublist(settleSamples);
        }(),
    ];
  }

  /// Compact storage form: lead count (uint32), then every lead's samples
  /// as float32, all little-endian. Leads must be the same length.
  static Uint8List encode(List<List<double>> leads) {
    final perLead = leads.isEmpty ? 0 : leads.first.length;
    final bytes = ByteData(4 + leads.length * perLead * 4);
    bytes.setUint32(0, leads.length, Endian.little);
    var offset = 4;
    for (final lead in leads) {
      for (final v in lead) {
        bytes.setFloat32(offset, v, Endian.little);
        offset += 4;
      }
    }
    return bytes.buffer.asUint8List();
  }

  static List<List<double>> decode(Uint8List? blob) {
    if (blob == null || blob.length < 4) return const [];
    final bytes = ByteData.sublistView(blob);
    final leadCount = bytes.getUint32(0, Endian.little);
    if (leadCount == 0) return const [];
    final perLead = (blob.length - 4) ~/ 4 ~/ leadCount;
    return List.generate(leadCount, (l) => List<double>.generate(perLead, (i) => bytes.getFloat32(4 + (l * perLead + i) * 4, Endian.little)));
  }
}
