import 'package:drcardio_flutter/core/services/ecg/ecg_data.dart';
import 'package:drcardio_flutter/core/services/ecg/report_window.dart';
import 'package:drcardio_flutter/core/services/pdf/classic_ecg_grid.dart';
import 'package:drcardio_flutter/data/models/ecg_record_model.dart';
import 'package:drcardio_flutter/data/models/patient_model.dart';
import 'package:flutter_test/flutter_test.dart';

EcgRecordModel _record({List<List<double>> leadData = const [], List<List<double>> reportData = const [], String gain = '1'}) => EcgRecordModel(
      id: 't',
      dateTime: DateTime(2026),
      patient: PatientModel(patientId: '', name: '', age: '', sex: ''),
      deviceName: '',
      filter: '0 to 40 Hz',
      gain: gain,
      leadData: leadData,
      reportData: reportData,
    );

void main() {
  group('ReportWindow.defaultStart (NewEcgActivity seekbar default)', () {
    test('starts 15s before the end of a long recording', () {
      expect(ReportWindow.defaultStart(30 * 500), 15 * 500);
    });

    test('a recording shorter than 15s starts from the beginning (the seekbar clamps at 0)', () {
      expect(ReportWindow.defaultStart(14 * 500), 0);
    });

    test('never negative', () {
      expect(ReportWindow.defaultStart(100), 0);
    });
  });

  group('ReportWindow.startFor (review slider position)', () {
    test('uses the requested start when a full window follows it', () {
      expect(ReportWindow.startFor(5000, 40 * 500), 5000);
    });

    test('pulls back so a full 13s window still fits before the end', () {
      expect(ReportWindow.startFor(39 * 500, 40 * 500), 40 * 500 - ReportWindow.length);
    });

    test('never negative', () {
      expect(ReportWindow.startFor(-10, 40 * 500), 0);
    });
  });

  test('extract returns 12 leads in display order, settle period dropped', () {
    final filtered = List.generate(8000, (x) => List<double>.generate(12, (ch) => ch.toDouble()));
    final leads = ReportWindow.extract(filteredData: filtered, start: 0, leadArrange: EcgData.leadArrange, testMode: true);
    expect(leads, hasLength(12));
    expect(leads.first, hasLength(ReportWindow.length));
    // Test mode plots the raw window: display lead 0 (I) is hardware channel leadArrange[0].
    expect(leads[0].first, EcgData.leadArrange[0].toDouble());

    final corrected = ReportWindow.extract(filteredData: filtered, start: 0, leadArrange: EcgData.leadArrange, testMode: false);
    expect(corrected.first, hasLength(ReportWindow.length - ReportWindow.settleSamples));
  });

  test('encode/decode round-trips through the SQLite blob format', () {
    final leads = List.generate(12, (l) => List<double>.generate(50, (i) => l * 100 + i * 0.5));
    expect(ReportWindow.decode(ReportWindow.encode(leads)), leads);
    expect(ReportWindow.decode(null), isEmpty);
  });

  group('ReportTraces.fromRecord', () {
    test('full-rate report data plots at 500Hz with the display gain applied', () {
      final traces = ReportTraces.fromRecord(_record(reportData: [List.filled(10, 1.0)], gain: '2'));
      expect(traces.sampleRate, 500);
      expect(traces.amplitudeScale, 2);
    });

    test('older records fall back to the 50Hz chart data (already gained), same window', () {
      final lead = List<double>.generate(40 * 50, (i) => i.toDouble());
      final traces = ReportTraces.fromRecord(_record(leadData: [lead], gain: '2'));
      expect(traces.sampleRate, 50);
      expect(traces.amplitudeScale, 1);
      // 15s before the end (at 50Hz), plus the 0.5s settle period.
      expect(traces.lead(0).first, (40 * 50 - 15 * 50 + 25).toDouble());
      expect(traces.lead(0), hasLength(650 - 25));
    });
  });

  test('4x3 layout matches PdfGenerator: 70mm x 40mm cells, 2.8s each, plus rhythm row', () {
    final layout = ClassicGridLayout.forReportType('Simultaneous 4x3');
    expect(layout.cellMm, 70);
    expect(layout.rowMm, 40);
    expect(layout.cellSeconds, 2.8);
    expect(layout.cellMm, closeTo(layout.cellSeconds * 25, 1e-9), reason: '25mm/s fills the cell exactly');
    expect(layout.totalRows, 4);
  });

  test('every layout puts its baselines on thick (5mm) grid lines', () {
    for (final type in ['Simultaneous 4x3', 'Sequential 4x3', 'Simultaneous 6x2', 'Sequential 6x2', '12x1']) {
      final layout = ClassicGridLayout.forReportType(type);
      expect(layout.rowMm % 5, 0, reason: '$type rows');
      expect(layout.baselineMm % 5, 0, reason: '$type baseline');
      expect(layout.baselineMm, inExclusiveRange(0, layout.rowMm), reason: '$type baseline inside its row');
    }
    expect(ClassicGridLayout.forReportType('Simultaneous 6x2').baselineMm, 15);
    expect(ClassicGridLayout.forReportType('12x1').rowMm, 10);
  });

  test('12x1 shrinks the amplitude until the tallest wave fits half a row', () {
    const valPerMv = 100.0;
    ReportTraces traces(double peakMv, double gain) => ReportTraces(
          leads: List.generate(12, (_) => List.filled(5000, 0.0)..[100] = peakMv * valPerMv),
          sampleRate: 500,
          amplitudeScale: gain,
        );
    double scale(String type, ReportTraces t) => ClassicEcgGrid.amplitudeScale(traces: t, reportType: type, xMmPerSec: 25, valPerMv: valPerMv);
    // 4x3 always keeps the display gain.
    expect(scale('Simultaneous 4x3', traces(3, 1)), 1);
    // 10mm rows: 1mV (calibration) needs 5mm/mV; a 2mV R wave needs 2.5mm/mV.
    expect(scale('12x1', traces(0.5, 1)), 0.5);
    expect(scale('12x1', traces(2, 1)), 0.25);
    expect(scale('12x1', traces(2, 2)), 0.25);
  });
}
