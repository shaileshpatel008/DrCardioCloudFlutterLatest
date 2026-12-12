import 'package:pdf/pdf.dart';
import 'package:pdf/widgets.dart' as pw;

import '../../../data/models/ecg_record_model.dart';
import '../ecg/ecg_data.dart';
import '../ecg/report_window.dart';

/// The samples a report plots, plus what's needed to put them on paper.
class ReportTraces {
  const ReportTraces({required this.leads, required this.sampleRate, required this.amplitudeScale});

  /// Per lead, `EcgData.leadName` order.
  final List<List<double>> leads;
  final int sampleRate;

  /// Multiplier applied on top of 10mm/mV — the display gain for
  /// [EcgRecordModel.reportData] (stored un-gained, like the original's
  /// `filtered_data`), 1 for the [EcgRecordModel.leadData] fallback (already
  /// multiplied by the gain when it was captured).
  final double amplitudeScale;

  factory ReportTraces.fromRecord(EcgRecordModel record) {
    final gain = double.tryParse(record.gain) ?? 1;
    if (record.reportData.isNotEmpty) {
      return ReportTraces(leads: record.reportData, sampleRate: ReportWindow.sampleRate, amplitudeScale: gain);
    }
    // Older/imported records only have the 50Hz chart data — pick the same
    // window ReportWindow would have, at that rate.
    final ecg = EcgData.instance;
    final rate = ecg.sampleRatePerSec ~/ ecg.downSamplingRate;
    final length = ReportWindow.length * rate ~/ ReportWindow.sampleRate;
    final settle = ReportWindow.settleSamples * rate ~/ ReportWindow.sampleRate;
    final leads = record.leadData.map((lead) {
      var start = lead.length - 15 * rate;
      if (start < 0) start = 0;
      if (lead.length - start < length) start = lead.length - length;
      if (start < 0) start = 0;
      final from = (start + settle).clamp(0, lead.length);
      final to = (start + length).clamp(from, lead.length);
      return lead.sublist(from, to);
    }).toList();
    return ReportTraces(leads: leads, sampleRate: rate, amplitudeScale: 1);
  }

  List<double> lead(int index) => index < leads.length ? leads[index] : const [];
}

/// Layout of one report type, in the original `PdfGenerator`'s units.
class ClassicGridLayout {
  const ClassicGridLayout._({
    required this.columns,
    required this.rows,
    required this.cellMm,
    required this.rowMm,
    required this.cellSeconds,
    required this.rhythmStrip,
    required this.clipEachRow,
  });

  final int columns;
  final int rows;

  /// Width of one lead column (`x_boxes * mmPerBox`).
  final double cellMm;

  /// Height of one lead row (`y_boxes * mmPerBox`), always whole 5mm boxes.
  final double rowMm;

  /// Seconds of signal per cell (`graph_duration`).
  final double cellSeconds;

  /// 4x3 only: a full-width long lead in an extra bottom row.
  final bool rhythmStrip;

  /// 12x1 only: each lead is clipped to its own row (`canvas.clipRect`),
  /// and its amplitude is reduced if needed to fit (see
  /// [ClassicEcgGrid.amplitudeScale]).
  final bool clipEachRow;

  int get totalRows => rows + (rhythmStrip ? 1 : 0);

  /// Baseline's distance from the top of its row: the thick (5mm) line
  /// nearest the middle, rounding towards more room above for the R wave —
  /// 20mm in a 40mm row, 15mm in a 25mm row, 5mm in a 10mm row. A plain
  /// `rowMm / 2` put 6x2's baselines (12.5mm) between grid lines.
  double get baselineMm => (rowMm / 2 / 5).ceil() * 5.0;

  static ClassicGridLayout forReportType(String reportType) {
    if (reportType.contains('6x2')) {
      // Original rows are 30mm (6 boxes); 25mm keeps the same mm/s and
      // mm/mV scale while leaving room for this report's header. Baselines
      // sit 15mm down each row so they land on a thick line.
      return const ClassicGridLayout._(columns: 2, rows: 6, cellMm: 140, rowMm: 25, cellSeconds: 5.6, rhythmStrip: false, clipEachRow: false);
    }
    if (reportType.contains('12x1')) {
      // 12 x 10mm rows: the original split whatever height was left into
      // 12 (~13mm here), which put baselines between grid lines; 15mm rows
      // don't fit under the header. 10s at 25mm/s is 250mm wide.
      return const ClassicGridLayout._(columns: 1, rows: 12, cellMm: 250, rowMm: 10, cellSeconds: 10.0, rhythmStrip: false, clipEachRow: true);
    }
    // 4x3: 14 x 8 big boxes per cell, 2.5s + 0.3s to fill the 14 boxes.
    return const ClassicGridLayout._(columns: 4, rows: 3, cellMm: 70, rowMm: 40, cellSeconds: 2.8, rhythmStrip: true, clipEachRow: false);
  }
}

/// Port of `PdfGenerator`'s ECG area: `drawGridLines()`, `drawBlueGridLines()`,
/// `drawBlueOutlines()`, `plotCalibration()` and `plotGraph()`, drawn at true
/// paper scale — 1mm small boxes, 5mm large boxes, X = [xMmPerSec] mm/s,
/// Y = 10mm/mV x gain.
class ClassicEcgGrid {
  ClassicEcgGrid._();

  /// `PS_PT_per_mm`.
  static const double ptPerMm = 2.835;
  static const int _mmPerBox = 5;

  /// `Y_Scale_mm_per_mv`.
  static const double mmPerMv = 10;

  /// `calibration_signal_length_mm`.
  static const double _calibrationMm = 5;

  static final _thin = PdfColor.fromHex('#FFB9DC');
  static final _thick = PdfColor.fromHex('#FF3399');
  static final _blue = PdfColor.fromHex('#0000FF');
  static final _black = PdfColor.fromHex('#000000');

  /// Height the grid needs for [layout].
  static double heightFor(ClassicGridLayout layout) => layout.totalRows * layout.rowMm * ptPerMm;

  /// Multiplier on 10mm/mV the traces are drawn at — the footer's
  /// "Y = ...mm/mV" is 10 x this. Normally just the display gain; on 12x1
  /// (rows too short for a full-size QRS) it's halved until the tallest
  /// deflection on the page, and the 1mV calibration pulse, fit in half a
  /// row, so no wave is cut off. Port of `draw12x1Graphs()`'s `safeScale`
  /// (`min(scale, maxScale)` over the global max), stepped to standard
  /// halvings (5, 2.5mm/mV...) instead of an arbitrary value.
  static double amplitudeScale({
    required ReportTraces traces,
    required String reportType,
    required int xMmPerSec,
    required double valPerMv,
  }) {
    final layout = ClassicGridLayout.forReportType(reportType);
    var scale = traces.amplitudeScale;
    if (!layout.clipEachRow) return scale;
    final length = (layout.cellSeconds * traces.sampleRate).toInt() * 25 ~/ xMmPerSec;
    var peak = 0.0;
    for (final lead in traces.leads) {
      for (var i = 0; i < length && i < lead.length; i++) {
        final v = lead[i].abs();
        if (v > peak) peak = v;
      }
    }
    final peakMv = peak / valPerMv;
    final needMv = peakMv > 1 ? peakMv : 1.0;
    while (scale > 0.125 && needMv * mmPerMv * scale > layout.rowMm / 2) {
      scale /= 2;
    }
    return scale;
  }

  static pw.Widget build({
    required ReportTraces traces,
    required String reportType,
    required String longLead,
    required double width,
    required int xMmPerSec,
    required double valPerMv,
  }) {
    final layout = ClassicGridLayout.forReportType(reportType);
    final simultaneous = !reportType.startsWith('Sequential');
    final height = heightFor(layout);
    final rowPt = layout.rowMm * ptPerMm;
    final baselinePt = layout.baselineMm * ptPerMm;
    final scale = amplitudeScale(traces: traces, reportType: reportType, xMmPerSec: xMmPerSec, valPerMv: valPerMv);
    const leftPt = _mmPerBox * ptPerMm;
    final cellPt = layout.cellMm * ptPerMm;
    final longLeadIndex = _leadIndex(longLead);

    final plots = <_Plot>[];
    final labels = <pw.Widget>[];
    for (var ch = 0; ch < EcgData.leadName.length; ch++) {
      final col = ch ~/ layout.rows;
      final row = ch % layout.rows;
      final x = col * cellPt + leftPt;
      final base = row * rowPt + baselinePt;
      plots.add(_Plot(
        samples: traces.lead(ch),
        x: x,
        base: base,
        startSec: simultaneous ? 0 : col * layout.cellSeconds,
        seconds: layout.cellSeconds,
        calibration: col == 0,
        clipTop: layout.clipEachRow ? row * rowPt : 0,
        clipBottom: layout.clipEachRow ? (row + 1) * rowPt : height,
      ));
      labels.add(_label(EcgData.leadName[ch], x, row * rowPt, rowPt));
    }
    if (layout.rhythmStrip) {
      final base = height - rowPt + baselinePt;
      plots.add(_Plot(
        samples: traces.lead(longLeadIndex),
        x: leftPt,
        base: base,
        startSec: 0,
        seconds: layout.cellSeconds * 4,
        calibration: true,
        clipTop: 0,
        clipBottom: height,
      ));
      labels.add(_label(EcgData.leadName[longLeadIndex], leftPt, height - rowPt, rowPt));
    }

    return pw.SizedBox(
      width: width,
      height: height,
      child: pw.Stack(children: [
        pw.Positioned(
          left: 0,
          top: 0,
          child: pw.CustomPaint(
            size: PdfPoint(width, height),
            painter: (canvas, size) {
              _paintGrid(canvas, size, layout, rowPt, cellPt, leftPt);
              final drawer = _TraceDrawer(canvas, size, traces.sampleRate, xMmPerSec, valPerMv, scale);
              for (final plot in plots) {
                drawer.draw(plot);
              }
            },
          ),
        ),
        ...labels,
      ]),
    );
  }

  static int _leadIndex(String name) {
    final i = EcgData.leadName.indexOf(name);
    return i == -1 ? 1 : i;
  }

  /// `drawText(label, x + padding, y - y_range / 4 + line_height)`, 8pt.
  static pw.Widget _label(String text, double x, double rowTop, double rowPt) {
    const fontSize = 8.0;
    // Rows under ~20mm (12x1) would put this on the baseline, right over
    // the trace — there it goes at the top of the row instead.
    final baseline = rowPt < 20 * ptPerMm ? rowTop + fontSize + 1 : rowTop + rowPt / 4 + 10;
    return pw.Positioned(
      left: x + 5,
      top: baseline - fontSize * 0.8,
      child: pw.Text(text, style: pw.TextStyle(fontSize: fontSize, color: _blue)),
    );
  }

  static void _paintGrid(PdfGraphics canvas, PdfPoint size, ClassicGridLayout layout, double rowPt, double cellPt, double leftPt) {
    double flip(double y) => size.y - y;
    void line(double x1, double y1, double x2, double y2) {
      canvas.moveTo(x1, flip(y1));
      canvas.lineTo(x2, flip(y2));
      canvas.strokePath();
    }

    canvas.setFillColor(PdfColors.white);
    canvas.drawRect(0, 0, size.x, size.y);
    canvas.fillPath();

    canvas.setLineWidth(0.5);
    final hLines = (size.y / ptPerMm).floor();
    for (var i = 0; i <= hLines; i++) {
      canvas.setStrokeColor(i % _mmPerBox == 0 ? _thick : _thin);
      line(0, i * ptPerMm, size.x, i * ptPerMm);
    }
    final vLines = (size.x / ptPerMm).floor();
    for (var j = 0; j <= vLines; j++) {
      canvas.setStrokeColor(j % _mmPerBox == 0 ? _thick : _thin);
      line(j * ptPerMm, 0, j * ptPerMm, size.y);
    }

    // Blue lines between rows and at the start of every column; on 4x3 the
    // column lines after the first stop above the full-width rhythm row.
    canvas.setStrokeColor(_blue);
    if (!layout.clipEachRow) {
      for (var r = 1; r < layout.totalRows; r++) {
        line(0, r * rowPt, size.x, r * rowPt);
      }
    }
    for (var x = leftPt; x < size.x; x += cellPt) {
      final stop = layout.rhythmStrip && x > leftPt ? size.y - rowPt : size.y;
      line(x, 0, x, stop);
    }
    canvas.setLineWidth(1);
    canvas.drawRect(0, 0, size.x, size.y);
    canvas.strokePath();
  }
}

class _Plot {
  const _Plot({
    required this.samples,
    required this.x,
    required this.base,
    required this.startSec,
    required this.seconds,
    required this.calibration,
    required this.clipTop,
    required this.clipBottom,
  });

  final List<double> samples;
  final double x;
  final double base;
  final double startSec;
  final double seconds;
  final bool calibration;
  final double clipTop;
  final double clipBottom;
}

/// Draws in top-down coordinates (like the original's Android Canvas) and
/// flips to this package's bottom-up PDF coordinates only when emitting.
class _TraceDrawer {
  _TraceDrawer(this.canvas, this.size, this.sampleRate, this.xMmPerSec, double valPerMv, this.scale)
      : samplesPerMm = sampleRate ~/ xMmPerSec,
        ptPerUnit = ClassicEcgGrid.ptPerMm * ClassicEcgGrid.mmPerMv / valPerMv;

  final PdfGraphics canvas;
  final PdfPoint size;
  final int sampleRate;
  final int xMmPerSec;
  final double scale;

  /// `x_sample_per_mm` — integer division, as in the original.
  final int samplesPerMm;

  /// `y_PS_PT_per_mV`: points per raw unit at 10mm/mV.
  final double ptPerUnit;

  double get _ptPerSample => ClassicEcgGrid.ptPerMm / samplesPerMm;

  void draw(_Plot plot) {
    canvas.setStrokeColor(ClassicEcgGrid._black);
    canvas.setLineWidth(1);
    if (plot.calibration) _calibration(plot);
    _graph(plot);
  }

  /// `plotCalibration()`: a 5mm-wide 1mV pulse at the grid's left edge.
  void _calibration(_Plot plot) {
    final length = (ClassicEcgGrid._calibrationMm * samplesPerMm).toInt();
    final pulse = ClassicEcgGrid.mmPerMv * ClassicEcgGrid.ptPerMm * scale;
    final path = _Path(this, plot);
    var x = 0.0;
    path.start(x, plot.base);
    for (var i = 0; i < length; i++) {
      final y = (i < length / 5 || i > length * 4 / 5) ? plot.base : plot.base - pulse;
      path.to(x, y, alwaysDraw: true);
      x += _ptPerSample;
    }
    path.finish();
  }

  /// `plotGraph()`: one sample per `x_PS_PT_per_sample` from the cell's
  /// left edge, segments kept only where the new point is on the paper.
  void _graph(_Plot plot) {
    final start = (plot.startSec * sampleRate).toInt() * 25 ~/ xMmPerSec;
    final length = (plot.seconds * sampleRate).toInt() * 25 ~/ xMmPerSec;
    final path = _Path(this, plot);
    var x = plot.x;
    path.start(x, plot.base);
    for (var i = start; i < start + length && i < plot.samples.length; i++) {
      path.to(x, plot.base - plot.samples[i] * ptPerUnit * scale);
      x += _ptPerSample;
    }
    path.finish();
  }
}

class _Path {
  _Path(this.d, this.plot);

  final _TraceDrawer d;
  final _Plot plot;
  double _px = 0, _py = 0;
  bool _open = false;

  double _clipY(double y) => y.clamp(plot.clipTop, plot.clipBottom);
  double _flip(double y) => d.size.y - _clipY(y);

  void start(double x, double y) {
    _px = x;
    _py = y;
  }

  void to(double x, double y, {bool alwaysDraw = false}) {
    final visible = alwaysDraw || (x > 0 && x < d.size.x && y > plot.clipTop && y < plot.clipBottom);
    if (visible) {
      if (!_open) {
        d.canvas.moveTo(_px, _flip(_py));
        _open = true;
      }
      d.canvas.lineTo(x, _flip(y));
    } else {
      finish();
    }
    _px = x;
    _py = y;
  }

  void finish() {
    if (_open) d.canvas.strokePath();
    _open = false;
  }
}
