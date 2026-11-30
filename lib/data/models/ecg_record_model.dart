import '../../core/services/ecg/lead_placement_checker.dart';
import 'patient_model.dart';

enum SyncStatus { synced, pending, failed, offline }

/// Mirrors `ECGDataModel` (the original's per-recording record) plus the
/// upload payload fields `MainActivity.uploadPDF()` sends to
/// `api/upload-pdf` (hr, r, rr, pr, qrs, qt, qtc, qt_by_qtc, device_id,
/// lat/long, device_info, patient_info, address).
class EcgRecordModel {
  EcgRecordModel({
    required this.id,
    required this.dateTime,
    required this.patient,
    required this.deviceName,
    required this.filter,
    required this.gain,
    required this.leadData,
    this.pdfPath,
    this.csvPath,
    this.datPath,
    this.filteredCsvPath,
    this.deviceId = '',
    this.latitude = '',
    this.longitude = '',
    this.address = '',
    this.hr = '',
    this.r = '',
    this.rr = '',
    this.pr = '',
    this.qrs = '',
    this.qt = '',
    this.qtc = '',
    this.qtByQtc = '',
    this.syncStatus = SyncStatus.pending,
    this.leadPlacementWarnings = const [],
    this.reportData = const [],
  });

  final String id;
  final DateTime dateTime;
  final PatientModel patient;
  final String deviceName;
  final String filter;
  final String gain;

  /// Down-sampled, filtered samples per lead (I, II, III, aVR, aVL, aVF,
  /// V1-V6), same order as `EcgData.leadName`.
  final List<List<double>> leadData;

  final String? pdfPath;
  final String? csvPath;

  /// Raw waveform export path — see `DatFileService`. Nullable because
  /// records saved before this field existed have none.
  final String? datPath;

  /// "Filtered Data" export path — see `CsvExportService.generateFiltered`.
  /// Nullable for the same reason as [datPath].
  final String? filteredCsvPath;

  final String deviceId;
  final String latitude;
  final String longitude;
  final String address;
  final String hr;
  final String r;
  final String rr;
  final String pr;
  final String qrs;
  final String qt;
  final String qtc;
  final String qtByQtc;

  /// Suspected electrode-placement problems (limb/chest swaps) detected
  /// live while this was recorded — see `LeadPlacementChecker`. Carried
  /// through to the PDF report so a misplaced-electrode recording
  /// documents its own caveat instead of looking like a silent wrong
  /// result.
  final List<LeadPlacementWarning> leadPlacementWarnings;

  /// The full-rate (500Hz), baseline-corrected stretch the PDF report plots,
  /// per lead in `EcgData.leadName` order — see `ReportWindow`. Empty for
  /// records saved before this existed (or imported), which fall back to
  /// [leadData].
  final List<List<double>> reportData;

  SyncStatus syncStatus;

  EcgRecordModel copyWith({
    SyncStatus? syncStatus,
    String? pdfPath,
    String? csvPath,
    String? datPath,
    String? filteredCsvPath,
    PatientModel? patient,
  }) {
    return EcgRecordModel(
      id: id,
      dateTime: dateTime,
      patient: patient ?? this.patient,
      deviceName: deviceName,
      filter: filter,
      gain: gain,
      leadData: leadData,
      pdfPath: pdfPath ?? this.pdfPath,
      csvPath: csvPath ?? this.csvPath,
      datPath: datPath ?? this.datPath,
      filteredCsvPath: filteredCsvPath ?? this.filteredCsvPath,
      deviceId: deviceId,
      latitude: latitude,
      longitude: longitude,
      address: address,
      hr: hr,
      r: r,
      rr: rr,
      pr: pr,
      qrs: qrs,
      qt: qt,
      qtc: qtc,
      qtByQtc: qtByQtc,
      syncStatus: syncStatus ?? this.syncStatus,
      leadPlacementWarnings: leadPlacementWarnings,
      reportData: reportData,
    );
  }
}
