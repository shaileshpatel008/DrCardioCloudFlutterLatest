import 'package:flutter/material.dart';
import 'package:get/get.dart';

import '../../../core/services/app_logger.dart';
import '../../../core/services/bluetooth/bluetooth_service.dart';
import '../../../core/services/connectivity_service.dart';
import '../../../core/services/storage_service.dart';
import '../../../core/widgets/app_confirm_sheet.dart';
import '../../../core/widgets/app_qr_code_sheet.dart';
import '../../../core/widgets/app_toast.dart';
import '../../../data/models/ecg_record_model.dart';
import '../../../data/models/remote_report_model.dart';
import '../../../data/repositories/auth_repository.dart';
import '../../../data/repositories/ecg_repository.dart';
import '../../../routes/app_routes.dart';
import '../../reports/controllers/reports_controller.dart';

/// Port of `MainActivity`'s dashboard: shows connection state, the
/// "New ECG" call-to-action (disabled with a pulsing "tap to connect"
/// affordance when nothing is connected, highlighted once a device is),
/// and the bottom navigation between New ECG / Reports / Help / Settings
/// — matching `act_menu_new.xml`'s real tab set (not a generic "Home").
class HomeController extends GetxController with WidgetsBindingObserver {
  HomeController({EcgRepository? ecgRepository, AuthRepository? authRepository})
      : _ecgRepository = ecgRepository ?? EcgRepository(),
        _authRepository = authRepository ?? AuthRepository();

  final BluetoothService bluetoothService = Get.find<BluetoothService>();
  final EcgRepository _ecgRepository;
  final AuthRepository _authRepository;
  final storage = StorageService.instance;
  final connectivity = Get.find<ConnectivityService>();

  final RxInt tabIndex = 0.obs;
  final RxInt pendingSyncCount = 0.obs;

  /// Home's "Reports" section: up to [_recentLimit] reports, online and
  /// offline together. Reports saved on this phone that haven't reached
  /// the server yet ([recentRecords] — pending, failed or saved offline)
  /// come first, each with its own Sync button; then the account's server
  /// history ([recentCloudRecords]) fills the rest. Offline (or if the
  /// server list can't be loaded) every report saved on this phone is
  /// shown instead, synced ones included, so the section is never empty
  /// just because there's no signal.
  static const _recentLimit = 20;
  final RxList<EcgRecordModel> recentRecords = <EcgRecordModel>[].obs;
  final RxList<RemoteReportModel> recentCloudRecords = <RemoteReportModel>[].obs;

  /// Local record ids with an upload in flight (per-row spinner), and
  /// whether "Sync all" is running.
  final RxSet<String> syncingIds = <String>{}.obs;
  final RxBool isSyncingAll = false.obs;

  /// Port of `MainActivity`'s "ECG Left" plan-count badge
  /// (`layout_plan_count`/`tvCount`), seeded from whatever `login()` last
  /// persisted so the badge doesn't flash hidden-then-shown, then
  /// refreshed from `api/get-token` every time Home becomes current again
  /// — see [didChangeAppLifecycleState] — matching `callGetLatestTokenApi()`
  /// (called from `MainActivity.onResume()`, which fires on every return to
  /// the foreground, not just once at launch).
  final RxBool reportLimitEnabled = false.obs;
  final RxInt reportLimit = 0.obs;

  BtConnectionState get connectionState => bluetoothService.state.value;

  @override
  void onInit() {
    super.onInit();
    _refreshPendingCount();
    _refreshRecentRecords();
    reportLimitEnabled.value = storage.reportLimitEnabled;
    reportLimit.value = storage.reportLimit;
    _refreshReportLimit();
    // Port of `MainActivity.checkLastConnectedDevice()`, called from Home
    // the same way it's called from `onCreate()`/app launch — reconnects
    // to whatever device was last used without sending the user back
    // through Device Scan for a device that's already connected and
    // therefore won't show up in a fresh scan.
    bluetoothService.autoReconnectIfNeeded();
    ever(bluetoothService.state, (_) {});
    ever(connectivity.isOnline, (_) {
      _refreshRecentRecords();
      _refreshReportLimit();
    });

    // This controller is created once per login (Get.offAllNamed on
    // login/logout) and then lives for the rest of the session — every
    // other screen is pushed on top of Home rather than replacing it, so
    // onInit() above only ever runs once. The original re-hits
    // api/get-token on every single MainActivity.onResume() (app reopened,
    // returned from background, unlocked, etc.), which is what actually
    // keeps its token from going stale over a long session. Without this
    // observer, this port's token/report-limit/recent-records only ever
    // refreshed at login, so API calls could start failing hours into a
    // session with no obvious cause short of logging out and back in.
    WidgetsBinding.instance.addObserver(this);
  }

  @override
  void onClose() {
    WidgetsBinding.instance.removeObserver(this);
    super.onClose();
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state == AppLifecycleState.resumed) {
      _refreshPendingCount();
      _refreshRecentRecords();
      _refreshReportLimit();
    }
  }

  void changeTab(int index) => tabIndex.value = index;

  Future<void> _refreshPendingCount() async {
    final pending = await _ecgRepository.pendingUploads();
    pendingSyncCount.value = pending.length;
  }

  Future<void> _refreshRecentRecords() async {
    // Already newest-first (EcgLocalDataSource.all() orders by
    // date_time DESC).
    final local = await _ecgRepository.allRecords();
    pendingSyncCount.value = local.where((r) => r.syncStatus != SyncStatus.synced).length;
    if (connectivity.isOnline.value) {
      try {
        final remote = await _ecgRepository.fetchRemoteReports();
        final unsynced = local.where((r) => r.syncStatus != SyncStatus.synced).take(_recentLimit).toList();
        recentRecords.assignAll(unsynced);
        recentCloudRecords.assignAll(remote.take(_recentLimit - unsynced.length));
        return;
      } catch (e, st) {
        AppLogger.w('Could not load recent cloud reports for dashboard', e, st);
      }
    }
    recentCloudRecords.clear();
    recentRecords.assignAll(local.take(_recentLimit));
  }

  /// Pull-to-refresh / after a sync.
  Future<void> refreshReports() => _refreshRecentRecords();

  /// Uploads one report saved on this phone, showing the server's answer.
  Future<void> syncRecord(EcgRecordModel record) async {
    if (!connectivity.isOnline.value) {
      AppToast.warning('Connect to the internet to sync this report.', title: 'Offline');
      return;
    }
    if (syncingIds.contains(record.id)) return;
    syncingIds.add(record.id);
    try {
      final outcome = await _ecgRepository.syncOne(record);
      if (outcome.alreadyUploaded) {
        AppToast.info(outcome.message!);
      } else if (outcome.success) {
        AppToast.success('Report synced.');
      } else {
        AppToast.error(outcome.message ?? 'Could not upload this report.', title: 'Sync failed');
      }
    } finally {
      syncingIds.remove(record.id);
      await _refreshRecentRecords();
    }
  }

  /// Uploads every report on this phone that isn't on the server yet.
  Future<void> syncAll() async {
    if (!connectivity.isOnline.value) {
      AppToast.warning('Connect to the internet to sync your reports.', title: 'Offline');
      return;
    }
    if (isSyncingAll.value) return;
    isSyncingAll.value = true;
    var synced = 0;
    String? lastFailure;
    try {
      final queue = await _ecgRepository.pendingUploads();
      for (final record in queue) {
        if (!connectivity.isOnline.value) break;
        syncingIds.add(record.id);
        final outcome = await _ecgRepository.syncOne(record);
        syncingIds.remove(record.id);
        if (outcome.success) {
          synced++;
        } else {
          lastFailure = outcome.message;
        }
      }
    } finally {
      isSyncingAll.value = false;
      await _refreshRecentRecords();
    }
    if (lastFailure != null) {
      AppToast.error(lastFailure, title: 'Some reports did not sync');
    } else if (synced > 0) {
      AppToast.success('$synced report${synced == 1 ? '' : 's'} synced.');
    }
  }

  Future<void> _refreshReportLimit() async {
    // Matches `if(PathUtil.INTERNET_STATUS) { callGetLatestTokenApi(); }` —
    // skip silently when offline rather than showing an error for a
    // background refresh nobody asked for; the seeded value from storage
    // (above) stands until the next successful load.
    if (!connectivity.isOnline.value) return;
    try {
      final user = await _authRepository.refreshToken();
      reportLimitEnabled.value = user.reportLimitEnabled;
      reportLimit.value = user.reportLimit;
      // Port of `callGetLatestTokenApi()`'s own
      // `if (report_limit == 0) showRechargeDialog(count);` — the plan
      // having already run out surfaces the recharge prompt the moment
      // that's known, not only if/when the user happens to tap the badge.
      if (user.reportLimitEnabled && user.reportLimit == 0) {
        final context = Get.context;
        if (context != null && context.mounted) _showRechargeFlow(context, 0);
      }
    } catch (e, st) {
      AppLogger.w('Could not refresh report-limit quota', e, st);
    }
  }

  /// Port of `MainActivity`'s "ECG Left" badge tap -> `showRechargeDialog()`
  /// -> `showQRCodeDialog()` chain. Gated to a plan that's actually run
  /// out (`reportLimit == 0`) — tapping with recordings still left does
  /// nothing, same as the original ignoring the tap once `count >= 10`
  /// (this app's own account always has far more than 10 left, so `== 0`
  /// is the gate that matches how it's actually used here).
  void handleEcgLeftTap(BuildContext context) {
    if (reportLimit.value > 0) return;
    _showRechargeFlow(context, reportLimit.value);
  }

  Future<void> _showRechargeFlow(BuildContext context, int leftCount) async {
    final expired = leftCount <= 0;
    final confirmed = await AppConfirmSheet.show(
      context,
      icon: Icons.redeem_outlined,
      title: expired ? 'Plan Expired' : 'Plan Expiring Soon',
      message: expired
          ? "Your ECG reporting plan has expired. Recharge to continue receiving doctor-reviewed ECG reports."
          : 'You have $leftCount ${leftCount == 1 ? 'count' : 'counts'} left in your doctor reporting plan. '
              'Please recharge soon to continue receiving doctor-reviewed ECG reports.',
      confirmText: 'Recharge Now',
      cancelText: 'Later',
    );
    if (confirmed && context.mounted) await AppQrCodeSheet.show(context);
  }

  /// "View All" on the dashboard's Recent Reports section — Reports is a
  /// bottom-nav tab, not a separate route, so this just switches tabs.
  void viewAllReports() => changeTab(1);

  /// "Sent to Reporting" on Home's recent reports — the same call as the
  /// Reports tab's button, then refreshes this list (so the button goes)
  /// and the plan count it uses up.
  Future<void> sendToReporting(String ecgRecordId) async {
    await Get.find<ReportsController>().assignToCardiologist(ecgRecordId);
    await Future.wait([_refreshRecentRecords(), _refreshReportLimit()]);
  }

  RxSet<String> get sendingIds => Get.find<ReportsController>().assigningIds;

  // DeviceScanController.connect() already handles connecting, server
  // validation, and updating storage.savedDeviceName on success — this
  // just opens that screen.
  Future<void> connectDevice() async {
    await Get.toNamed(AppRoutes.deviceScan);
  }

  /// Port of `MainActivity`'s "Acquire New ECG" click handler: connected ->
  /// proceed; still connecting -> toast rather than doing anything (a
  /// second tap shouldn't kick off a second connection attempt); not
  /// connected at all -> straight to Device Scan instead of just refusing,
  /// since that's the only thing tapping this button could sensibly do
  /// next anyway.
  ///
  /// Which screen opens first once connected is a Settings toggle
  /// (`patientInfoFirst`) — the original always went straight to Live ECG
  /// and collected patient info afterward, right before generating the
  /// report; this port's own default flips that order (Patient Info
  /// first), so this only takes the original's path when a client has
  /// explicitly asked to switch back.
  void startNewEcg() {
    switch (bluetoothService.state.value) {
      case BtConnectionState.connecting:
        AppToast.warning('Please wait, trying to connect…', title: 'Connecting');
        return;
      case BtConnectionState.disconnected:
        connectDevice();
        return;
      case BtConnectionState.connected:
        Get.toNamed(storage.patientInfoFirst ? AppRoutes.patientInfo : AppRoutes.liveEcg);
    }
  }
}
