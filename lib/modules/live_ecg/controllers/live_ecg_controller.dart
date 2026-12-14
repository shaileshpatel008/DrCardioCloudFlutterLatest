import 'dart:async';
import 'dart:math';

import 'package:flutter/material.dart';
import 'package:geolocator/geolocator.dart';
import 'package:get/get.dart';

import '../../../core/services/app_logger.dart';
import '../../../core/services/bluetooth/bluetooth_service.dart';
import '../../../core/services/csv_export_service.dart';
import '../../../core/services/dat_file_service.dart';
import '../../../core/services/ecg/ecg_analysis_service.dart';
import '../../../core/services/ecg/ecg_data.dart';
import '../../../core/services/ecg/ecg_engine.dart';
import '../../../core/services/ecg/lead_placement_checker.dart';
import '../../../core/services/ecg/report_window.dart';
import '../../../core/services/pdf_report_service.dart';
import '../../../core/services/storage_service.dart';
import '../../../core/widgets/app_confirm_sheet.dart';
import '../../../core/widgets/app_toast.dart';
import '../../../data/models/ecg_record_model.dart';
import '../../../data/models/patient_model.dart';
import '../../../data/repositories/ecg_repository.dart';
import '../../../routes/app_routes.dart';
import '../../../theme/app_colors.dart';
import '../../home/controllers/home_controller.dart';
import '../../settings/controllers/settings_controller.dart';
import 'package:flutter/foundation.dart';

class LiveEcgController extends GetxController {
  LiveEcgController({EcgRepository? repository}) : _repository = repository ?? EcgRepository();

  /// Port of `NewEcgActivity.min_saved_seconds` — the shortest recording
  /// the original ever lets you save; below this it just shows a toast on
  /// Stop instead of enabling Save.
  static const minRecordingSeconds = 20;

  final BluetoothService bluetoothService = Get.find<BluetoothService>();
  final EcgRepository _repository;
  late final EcgEngine engine;

  /// Reactive (not `late final`) because Load Data's "Change Patient Data"
  /// option can replace it mid-visit — a fresh recording never changes it
  /// after `onInit`, so this is a no-op extra layer for that flow.
  late final Rx<PatientModel> patient;

  /// Real time spent recording, cumulative across Start/Stop attempts.
  final Stopwatch _recordingClock = Stopwatch();
  DateTime? _attemptStartedAt;
  Timer? _clockTicker;

  /// Set when this screen was opened from Load Data (Get.arguments is the
  /// saved [EcgRecordModel] instead of a bare [PatientModel]) — port of
  /// `NewEcgActivity.checkFromLoadData()`: the 12-lead charts are filled
  /// from the record's already-captured, already-filtered samples instead
  /// of a live BLE stream, so there's nothing to Start/Stop, and Save
  /// regenerates the report in place rather than creating a new recording.
  EcgRecordModel? loadedRecord;
  bool get isLoadedMode => loadedRecord != null;

  /// True when this screen was opened directly from Home with no patient
  /// yet (Settings' "Patient info before recording" off — the original
  /// app's own order) — [patient] holds an empty placeholder until
  /// [saveAndExit] collects the real one right before generating the
  /// report, matching `NewEcgActivity`'s `openPatientFormToGenerateReport`.
  bool _patientPending = false;

  final RxInt elapsedSeconds = 0.obs;
  final RxBool isReading = false.obs;
  final RxBool isSaving = false.obs;
  ValueNotifier<int> get revision => engine.revision;

  /// Review slider position after Stop (and in Load Data): the first chart
  /// sample shown, null while recording (charts follow the live tail).
  /// Port of `NewEcgActivity`'s post-Stop seekbar — it scrolls all leads
  /// through the whole recording, and for a new recording also picks the
  /// stretch the report uses ("Select clean data for Report").
  final ValueNotifier<int?> reviewStart = ValueNotifier<int?>(null);

  int get chartLength => EcgData.instance.chartData.first.length;
  int get reviewMax => max(0, chartLength - EcgData.instance.displayDataRangeX);

  /// Chart samples per second (the 500Hz signal down-sampled for display).
  int get chartRate => EcgData.instance.sampleRatePerSec ~/ EcgData.instance.downSamplingRate;

  /// `showSeekBar()`: start 2s before the end of the last full window.
  void _enterReview() {
    if (chartLength == 0) return;
    reviewStart.value = max(0, reviewMax - 2 * chartRate);
  }

  void setReviewStart(int value) => reviewStart.value = value.clamp(0, reviewMax);
  ValueNotifier<List<bool>> get leadStatus => EcgData.instance.leadStatus;
  ValueNotifier<int?> get heartRateBpm => engine.heartRateBpm;

  /// Suspected electrode-swap advisories for the recording in progress —
  /// see [LeadPlacementChecker]. Re-evaluated every [_placementCheckInterval]
  /// while actively recording (not continuously — a few beats need to
  /// accumulate for the amplitude medians to mean anything) and carried
  /// into the saved [EcgRecordModel] so the PDF report documents the same
  /// caveat. Loaded Data's existing warnings (if any) pass straight
  /// through via `copyWith` in [_buildRecordToSave] instead, since there's
  /// no live stream to re-check there.
  final RxList<LeadPlacementWarning> leadPlacementWarnings = <LeadPlacementWarning>[].obs;
  Timer? _placementCheckTimer;
  // Lead interchange (electrode swap) detection is hidden for this release — uncomment to restore.
  // static const _placementCheckInterval = Duration(seconds: 2);

  /// How much of [EcgData.chartData]'s tail to analyze each check — about
  /// 8 seconds at this buffer's ~50Hz downsampled rate, comfortably more
  /// than [LeadPlacementChecker.minBeats] needs even at a slow heart rate.
  // static const _placementCheckWindowSamples = 400;

  /// Real seconds spent recording this screen visit, cumulative across
  /// Start/Stop attempts. Deliberately wall-clock, not the original's
  /// `rawDataCount / sampleRatePerSec`: that sample count skips the first
  /// 3s (DC-baseline capture) and every packet dropped on a weak Bluetooth
  /// link, so a real 30s recording could still count as under 20s and be
  /// flagged "too short". Whether enough data actually arrived is checked
  /// separately by [hasEnoughData]. [elapsedSeconds] (header chip) is the
  /// current attempt only.
  int get recordedSeconds => _recordingClock.elapsed.inSeconds;

  /// Whether enough raw samples arrived for the report's measurements.
  bool get hasEnoughData => EcgData.instance.rawDataCount >= EcgAnalysisService.minSamplesForReport;

  /// Why Save isn't available yet for a live recording, or null if it is.
  static String? saveBlockedReasonFor({required int recordedSeconds, required int rawSamples}) {
    if (recordedSeconds < minRecordingSeconds) return 'Recording too short - needs at least ${minRecordingSeconds}s';
    if (rawSamples < EcgAnalysisService.minSamplesForReport) {
      return 'Not enough ECG data received - check the device connection and record again';
    }
    return null;
  }

  String? get saveBlockedReason => saveBlockedReasonFor(recordedSeconds: recordedSeconds, rawSamples: EcgData.instance.rawDataCount);

  /// Loaded data has no `rawDataCount` of its own (it's already-filtered
  /// samples, not a raw stream) and no minimum-duration gate to satisfy —
  /// the record was already long enough to have been saved once.
  bool get canSave => isLoadedMode ? !isSaving.value : (!isReading.value && !isSaving.value && saveBlockedReason == null);

  /// 0 once the minimum duration is reached; counts down the seconds still
  /// needed so the Save button's progress ring has something to animate toward.
  int get secondsUntilSaveReady => (minRecordingSeconds - recordedSeconds).clamp(0, minRecordingSeconds);

  /// Port of `settings.test_mode`: true acquires the device's built-in
  /// fixed calibration waveform (`CMD_TEST_START`) instead of the
  /// patient's real signal (`CMD_START`) — read once per screen the same
  /// way gain/filter are, since switching it mid-recording isn't a
  /// supported flow in the original either.
  late final bool isTestMode;

  @override
  void onInit() {
    super.onInit();
    final args = Get.arguments;
    engine = EcgEngine(bluetoothService);

    final storage = StorageService.instance;
    isTestMode = storage.testMode;

    if (args is EcgRecordModel) {
      loadedRecord = args;
      patient = args.patient.obs;
      _loadIntoChart(args);
    } else {
      _patientPending = args is! PatientModel;
      patient = (_patientPending ? _emptyPatient() : args as PatientModel).obs;
      // Port of `NewEcgActivity.checkFromLoadData()`'s fresh-recording
      // branch, which calls `setGain(settings.gain)` — both telling the
      // device which hardware gain to use for this session (it doesn't
      // remember this across connections/power cycles) and setting the
      // chart display scale to match.
      EcgData.instance.graphScale = double.tryParse(storage.gain) ?? 1;
      final actualGain = int.tryParse(storage.actualGain);
      if (actualGain != null) bluetoothService.sendGain(actualGain);

      if (_patientPending) {
        // Normally PatientInfoController.continueToRecording() resets and
        // sizes the acquisition buffers right before navigating here; with
        // Settings' "Patient info before recording" off, this screen is
        // opened directly instead, so it has to do that setup itself.
        final ecg = EcgData.instance;
        ecg.resetEcgData();
        ecg.initDataWithLength(maxReadSeconds: 300);
        ecg.deviceName = bluetoothService.connectedDeviceName.value;
      }
    }
  }

  static PatientModel _emptyPatient() => PatientModel(patientId: '', name: '', age: '', sex: '');

  /// Called by `PatientInfoController` (edit-mode branch) once the user
  /// submits — covers both the plain mid-recording "Patient" edit and, when
  /// [_patientPending] was true, the post-recording collection [saveAndExit]
  /// is awaiting.
  void setPatient(PatientModel value) {
    patient.value = value;
    _patientPending = false;
  }

  /// Port of `ecgData.parseInfo()`/`mFile.readDatFile()`'s chart-filling
  /// half — the record's samples are already down-sampled and filtered
  /// (this app stores `chartData` directly, not raw ADC counts), so this
  /// is just a copy into the singleton the chart widgets read, followed by
  /// one manual `revision` bump so they actually repaint with it (nothing
  /// else will — there's no live packet stream driving it in this mode).
  void _loadIntoChart(EcgRecordModel record) {
    final ecg = EcgData.instance;
    for (var ch = 0; ch < EcgData.noOfChannels; ch++) {
      ecg.chartData[ch]
        ..clear()
        ..addAll(ch < record.leadData.length ? record.leadData[ch] : const []);
    }
    ecg.deviceName = record.deviceName;
    ecg.graphScale = double.tryParse(record.gain) ?? 1;
    engine.revision.value++;
    _enterReview();
  }

  /// Port of the "Patient Data" menu item's edit flow — opens the same
  /// Patient Details form pre-filled with the current values.
  /// `PatientInfoController.continueToRecording()`'s edit-mode branch
  /// writes the edited patient straight into [patient] (this controller is
  /// still registered underneath while that screen is pushed on top) and
  /// pops back, rather than routing the value back through a typed
  /// `Get.back(result:)`/`Get.toNamed<T>()` round trip.
  ///
  /// Wrapped in try/catch (unlike a plain fire-and-forget navigation)
  /// specifically so a failure here is never silent: this button has no
  /// other feedback affordance (no progress spinner, no disabled state),
  /// so an uncaught error would just look like the tap did nothing.
  Future<void> changePatientData() async {
    try {
      await Get.toNamed(AppRoutes.patientInfo, arguments: patient.value);
    } catch (e, st) {
      AppLogger.e('Could not open Patient Details from Load Data', e, st);
      AppToast.error('Could not open patient details. Please try again.');
    }
  }

  @override
  void onReady() {
    super.onReady();
    // Port of `NewEcgActivity.showTestModePopup()` — a one-time, must-
    // acknowledge notice so a fixed calibration waveform is never mistaken
    // for a patient's real ECG. Meaningless for already-captured data, so
    // skipped in loaded mode.
    if (isTestMode && !isLoadedMode) {
      AppConfirmSheet.show(
        Get.context!,
        icon: Icons.science_outlined,
        title: 'Test Mode',
        message: "This device is set to Test Mode. The waveform shown is the device's built-in fixed "
            "calibration signal, not a real ECG — switch to ECG Mode in Settings to acquire from a patient.",
        confirmText: 'OK',
        cancelText: null,
        confirmColor: AppColors.ink,
      );
    }
  }

  /// Port of `NewEcgActivity.startReading()`'s connection guard
  /// (`appbt.conn == null || !appbt.conn.isAlive()` -> toast + abort
  /// instead of proceeding): without it, a connection that dropped after
  /// this screen opened (or a write the transport silently rejected) left
  /// this screen showing "recording" — Stop lit, Start dimmed — while no
  /// data ever arrived, with no indication anything had gone wrong.
  Future<void> startRecording() async {
    if (bluetoothService.state.value != BtConnectionState.connected) {
      AppToast.error('Error communicating to the device. Please go back and connect again.', title: 'Not Connected');
      return;
    }
    EcgData.instance.isReading = true;
    isReading.value = true;
    elapsedSeconds.value = 0;
    reviewStart.value = null;
    leadPlacementWarnings.clear();
    engine.resetHeartRate();
    final sent = isTestMode ? await bluetoothService.sendTestStart() : await bluetoothService.sendStart();
    if (!sent) {
      EcgData.instance.isReading = false;
      isReading.value = false;
      AppToast.error('Error communicating to the device. Please go back and connect again.', title: 'Not Connected');
      return;
    }
    _attemptStartedAt = DateTime.now();
    _recordingClock.start();
    _clockTicker?.cancel();
    _clockTicker = Timer.periodic(const Duration(milliseconds: 250), (_) {
      elapsedSeconds.value = DateTime.now().difference(_attemptStartedAt!).inSeconds;
    });
    // Lead interchange (electrode swap) detection is hidden for this release — uncomment to restore.
    // Test Mode's fixed calibration waveform has no real electrodes to
    // check placement on — same condition the lead-off banner already
    // uses.
    // if (!isTestMode) {
    //   _placementCheckTimer = Timer.periodic(_placementCheckInterval, (_) => _runPlacementCheck());
    // }
  }

  void stopRecording() {
    bluetoothService.sendStop();
    EcgData.instance.isReading = false;
    isReading.value = false;
    _placementCheckTimer?.cancel();
    _placementCheckTimer = null;
    _recordingClock.stop();
    _clockTicker?.cancel();
    _clockTicker = null;
    final ecg = EcgData.instance;
    AppLogger.i('Recording stopped: ${recordedSeconds}s real time, '
        '${ecg.rawDataCount} samples (${ecg.rawDataCount ~/ ecg.sampleRatePerSec}s at ${ecg.sampleRatePerSec}Hz)');
    _warnIfCannotSave();
    _enterReview();
  }

  void _warnIfCannotSave() {
    final reason = saveBlockedReason;
    if (reason == null) return;
    if (recordedSeconds < minRecordingSeconds) {
      AppToast.warning('Need to acquire for at least $minRecordingSeconds seconds.', title: 'Recording too short');
    } else {
      AppToast.warning('$reason.', title: 'Not enough data');
    }
  }

  // Lead interchange (electrode swap) detection is hidden for this release — uncomment to restore.
  /*
  /// Runs [LeadPlacementChecker] against the most recent stretch of each
  /// lead's chart buffer and the live electrode status, replacing
  /// [leadPlacementWarnings] with whatever it finds (which may be nothing,
  /// clearing a stale warning once the signal looks normal again).
  void _runPlacementCheck() {
    if (!isReading.value) return;
    final ecg = EcgData.instance;
    final recent = ecg.chartData.map((lead) {
      return lead.length > _placementCheckWindowSamples ? lead.sublist(lead.length - _placementCheckWindowSamples) : List<double>.from(lead);
    }).toList();
    // chartData is in raw-ADC units scaled by the current display gain
    // (see EcgEngine._prepareEntryPerChannel's `graphScale * hpfVal`), so
    // the floor needs the same scaling to land in real millivolts — 0.15mV
    // is comfortably under a real QRS deflection but above the kind of
    // baseline noise a weak/loose contact produces, which is what let a
    // near-flat test signal falsely trigger a "chest swap" warning before
    // this floor existed.
    final minSignalAmplitude = 0.15 * ecg.valPerMv * ecg.graphScale;
    final warnings = LeadPlacementChecker.check(recent, electrodeStatus: ecg.leadStatus.value, minSignalAmplitude: minSignalAmplitude);
    leadPlacementWarnings.assignAll(warnings);
  }
  */

  /// Applied immediately: `EcgFilter.filter()`/`highPassFilter()` read the
  /// persisted filter on every sample, so this takes effect on the very
  /// next one, same as the original's always-available toolbar menu.
  void changeFilter(String label) => Get.find<SettingsController>().setFilter(label);

  /// Unlike filter, gain is partly hardware-side: `sendGain` re-arms the
  /// device's analog front-end, and `graphScale` re-scales the chart to
  /// match, matching what `onInit` does for the gain already selected
  /// when this screen opens.
  void changeGain(String label) {
    Get.find<SettingsController>().setGain(label);
    EcgData.instance.graphScale = double.tryParse(label) ?? 1;
    final actualGain = int.tryParse(StorageService.instance.actualGain);
    if (actualGain != null) bluetoothService.sendGain(actualGain);
  }

  /// Save button's tap handler — unlike the button itself (disabled via
  /// `onTap: ready ? controller.saveAndExit : null`, so a tap while
  /// disabled does nothing at all and looks broken), this is wired up
  /// unconditionally so a tap while not ready still tells the user why,
  /// same as Stop already does for a recording that's too short.
  void handleSaveTap() {
    if (!canSave) {
      if (isReading.value) {
        AppToast.warning('Stop the recording before you can save the report.', title: 'Still Recording');
      } else if (!isSaving.value) {
        _warnIfCannotSave();
      }
      return;
    }
    saveAndExit();
  }

  /// Port of `NewEcgActivity`'s `fab_generate_report` handler: generates
  /// straight away when the patient is already known, otherwise opens
  /// Patient Info first (`openPatientForm()` /
  /// `openPatientFormToGenerateReport = true`) and only proceeds once that
  /// comes back with a name — `PatientInfoController.setPatient()` clears
  /// [_patientPending] and pops back, which is what this `await` resumes
  /// on. Backing out of that form without submitting leaves
  /// [_patientPending] true, so this aborts instead of generating a report
  /// for an unnamed patient — the recording itself is untouched either way,
  /// so Save can just be tapped again.
  Future<void> saveAndExit() async {
    if (_patientPending) {
      await Get.toNamed(AppRoutes.patientInfo, arguments: patient.value);
      if (_patientPending) return;
    }
    isSaving.value = true;
    try {
      var record = await _buildRecordToSave();

      // All exports are written to local storage first, unconditionally —
      // same as the original (`NewEcgActivity.generateReport()` always
      // writes .dat/.csv/.pdf/Filtered-Data before ever checking
      // connectivity). Uploading is a separate, best-effort step below.
      final pdfFile = await PdfReportService.generate(record);
      final csvFile = await CsvExportService.generate(record);
      final filteredCsvFile = await CsvExportService.generateFiltered(record);
      final datFile = await DatFileService.generate(record);
      record = record.copyWith(
        pdfPath: pdfFile.path,
        csvPath: csvFile.path,
        datPath: datFile.path,
        filteredCsvPath: filteredCsvFile.path,
      );

      await _repository.saveLocally(record);
      // Returns immediately while offline (ConnectivityService gate inside
      // syncPendingQueue), so this never blocks getting to the report —
      // same as the original, which always writes the PDF/dat/csv first
      // and opens the viewer regardless of connectivity or upload result.
      await _repository.syncPendingQueue();
      // Home stays alive underneath; update its Reports list (and the
      // "not synced" count) so the new report is there on the way back.
      if (Get.isRegistered<HomeController>()) unawaited(Get.find<HomeController>().refreshReports());
      // Port of `NewEcgActivity.generateReport()` -> `openGeneratedPDF()`:
      // the original opens the just-written PDF straight from disk rather
      // than returning to the main screen, and does this unconditionally
      // (no network involved) — PdfViewerController already prefers
      // record.pdfPath, which was just written above, so this works fully
      // offline the same way. Replaces this screen (not a plain push) so
      // Back from the viewer returns to wherever this screen was opened
      // from, not back into a finished recording/edit session.
      Get.offNamed(AppRoutes.pdfViewer, arguments: record);
      AppToast.success(isLoadedMode ? 'Report updated for ${patient.value.name}.' : 'Recording saved for ${patient.value.name}.');
    } finally {
      isSaving.value = false;
    }
  }

  /// Loaded mode reuses the existing record's id/dateTime/leadData (so
  /// `saveLocally`'s `ConflictAlgorithm.replace` updates the same row in
  /// place instead of creating a duplicate) with just the patient info
  /// possibly edited via [changePatientData] — matching the original's
  /// `checkFromLoadData()` regenerating the report from the same
  /// `ecgData.date_time`/samples rather than starting a fresh capture. A
  /// fresh recording builds the record from scratch from the live buffer,
  /// same as before this mode existed.
  Future<EcgRecordModel> _buildRecordToSave() async {
    if (isLoadedMode) {
      return loadedRecord!.copyWith(patient: patient.value, syncStatus: SyncStatus.pending);
    }
    final ecg = EcgData.instance;
    final storage = StorageService.instance;
    final position = await _tryGetLocation();

    // Port of NewEcgActivity.generateReport()'s ECGAnalysis pass — must run
    // here, against the live EcgData.filteredData buffer, and not later:
    // that buffer is full-resolution (500Hz) and gets reset by the next
    // recording, whereas the leadData saved below is down-sampled 10x for
    // charting/storage and would give this algorithm the wrong sample rate.
    // Same stretch the original measured and printed by default (see
    // ReportWindow.defaultStart), so the report's values describe the
    // waveforms it shows.
    // The stretch on screen under the review slider (chart sample k is raw
    // sample k * downSamplingRate), or the original's default if it was
    // never shown.
    final review = reviewStart.value;
    final reportStart = review == null
        ? ReportWindow.defaultStart(ecg.rawDataCount)
        : ReportWindow.startFor(review * ecg.downSamplingRate, ecg.rawDataCount);
    final analysis = EcgAnalysisService.analyze(
      filteredData: ecg.filteredData,
      rawDataCount: ecg.rawDataCount,
      leadArrange: EcgData.leadArrange,
      valPerMv: ecg.valPerMv,
      start: reportStart,
    );
    final reportData = ecg.rawDataCount >= ReportWindow.length
        ? ReportWindow.extract(filteredData: ecg.filteredData, start: reportStart, leadArrange: EcgData.leadArrange, testMode: isTestMode)
        : const <List<double>>[];

    return EcgRecordModel(
      id: DateTime.now().millisecondsSinceEpoch.toString(),
      dateTime: DateTime.now(),
      patient: patient.value,
      deviceName: ecg.deviceName ?? '',
      filter: storage.filter,
      gain: storage.gain,
      leadData: ecg.chartData.map((l) => List<double>.from(l)).toList(),
      deviceId: storage.savedDeviceName,
      latitude: position?.latitude.toString() ?? '',
      longitude: position?.longitude.toString() ?? '',
      hr: analysis == null ? '' : analysis.heartRateBpm.toString(),
      r: analysis == null ? '' : _formatMeasurement(analysis.rAmplitudeMv),
      rr: analysis == null ? '' : analysis.rrIntervalMs.toString(),
      pr: analysis == null ? '' : analysis.prIntervalMs.toString(),
      qrs: analysis == null ? '' : analysis.qrsDurationMs.toString(),
      qt: analysis == null ? '' : analysis.qtIntervalMs.toString(),
      qtc: analysis == null ? '' : analysis.qtcMs.toString(),
      qtByQtc: analysis == null ? '' : _formatMeasurement(analysis.qtOverQtc),
      leadPlacementWarnings: leadPlacementWarnings.toList(),
      reportData: reportData,
    );
  }

  /// Matches `PdfGenerator.getEcgAnalysis()`'s `new DecimalFormat()` default
  /// formatting for R(II) and QT/QTc — up to 2 fraction digits, trailing
  /// zeros (and a trailing bare decimal point) trimmed.
  static String _formatMeasurement(double value) {
    var text = value.toStringAsFixed(2);
    if (text.contains('.')) {
      text = text.replaceFirst(RegExp(r'0+$'), '');
      text = text.replaceFirst(RegExp(r'\.$'), '');
    }
    return text;
  }

  /// Best-effort location tag for the upload payload's latitude/longitude
  /// fields — never blocks saving the recording if permission is denied
  /// or location is unavailable.
  Future<Position?> _tryGetLocation() async {
    try {
      var permission = await Geolocator.checkPermission();
      if (permission == LocationPermission.denied) {
        permission = await Geolocator.requestPermission();
      }
      if (permission == LocationPermission.denied || permission == LocationPermission.deniedForever) {
        return null;
      }
      if (!await Geolocator.isLocationServiceEnabled()) return null;
      return await Geolocator.getCurrentPosition(
        locationSettings: const LocationSettings(accuracy: LocationAccuracy.reduced, timeLimit: Duration(seconds: 5)),
      );
    } catch (e, st) {
      AppLogger.w('Could not get location for recording', e, st);
      return null;
    }
  }

  @override
  void onClose() {
    reviewStart.dispose();
    if (EcgData.instance.isReading) {
      bluetoothService.sendStop();
      EcgData.instance.isReading = false;
    }
    _placementCheckTimer?.cancel();
    _clockTicker?.cancel();
    engine.dispose();
    super.onClose();
  }
}
