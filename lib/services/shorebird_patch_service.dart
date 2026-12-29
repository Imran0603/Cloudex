import 'package:flutter/foundation.dart';
import 'package:shorebird_code_push/shorebird_code_push.dart';
import 'ota_notification_service.dart';
import 'system_notice_service.dart';

enum ShorebirdPatchPhase {
  idle,
  checking,
  downloading,
  restartRequired,
  upToDate,
  unavailable,
  error,
}

class ShorebirdPatchState {
  final ShorebirdPatchPhase phase;
  final int? currentPatchNumber;
  final String message;

  const ShorebirdPatchState({
    this.phase = ShorebirdPatchPhase.idle,
    this.currentPatchNumber,
    this.message = '',
  });
}

/// Manages instant incremental Dart/UI code-push patches via Shorebird
/// (~200 KB - 2 MB binary diff) on both Android and iOS without downloading a full APK/IPA.
class ShorebirdPatchService {
  static final ShorebirdPatchService instance =
      ShorebirdPatchService._internal();
  ShorebirdPatchService._internal();

  final ShorebirdUpdater _updater = ShorebirdUpdater();
  final ValueNotifier<ShorebirdPatchState> state =
      ValueNotifier<ShorebirdPatchState>(const ShorebirdPatchState());

  bool _checking = false;
  bool _notifiedRestart = false;

  bool get isAvailable => !kIsWeb && _updater.isAvailable;

  Future<int?> readCurrentPatchNumber() async {
    if (!isAvailable) return null;
    try {
      final patch = await _updater.readCurrentPatch();
      return patch?.number;
    } catch (_) {
      return null;
    }
  }

  /// Checks Shorebird for an incremental Dart patch and downloads it in the background.
  /// Returns true if a patch is ready and waiting for app restart.
  Future<bool> checkAndDownloadPatch({bool notifyUser = true}) async {
    if (_checking) {
      return state.value.phase == ShorebirdPatchPhase.restartRequired;
    }
    if (!isAvailable) {
      state.value = const ShorebirdPatchState(
        phase: ShorebirdPatchPhase.unavailable,
        message: 'Shorebird patch hanya aktif pada binaan release.',
      );
      return false;
    }

    _checking = true;
    try {
      final currentNum = await readCurrentPatchNumber();
      state.value = ShorebirdPatchState(
        phase: ShorebirdPatchPhase.checking,
        currentPatchNumber: currentNum,
        message: 'Menyemak patch pantas...',
      );

      final status = await _updater.checkForUpdate();
      if (status == UpdateStatus.restartRequired) {
        state.value = ShorebirdPatchState(
          phase: ShorebirdPatchPhase.restartRequired,
          currentPatchNumber: currentNum,
          message: 'Patch pantas sedia. Tutup & buka semula CloudeX.',
        );
        if (notifyUser && !_notifiedRestart) {
          _notifiedRestart = true;
          _notifyRestartReady();
        }
        return true;
      }

      if (status == UpdateStatus.outdated) {
        state.value = ShorebirdPatchState(
          phase: ShorebirdPatchPhase.downloading,
          currentPatchNumber: currentNum,
          message: 'Memuat turun kemas kini pantas (saiz kecil)...',
        );
        if (notifyUser) {
          SystemNoticeService.instance.show(
            'Memuat turun patch pantas CloudeX (tanpa APK penuh)...',
            type: SystemNoticeType.progress,
          );
        }

        await _updater.update();

        state.value = ShorebirdPatchState(
          phase: ShorebirdPatchPhase.restartRequired,
          currentPatchNumber: currentNum,
          message: 'Patch pantas siap! Tutup & buka semula CloudeX.',
        );
        if (notifyUser && !_notifiedRestart) {
          _notifiedRestart = true;
          _notifyRestartReady();
        }
        return true;
      }

      state.value = ShorebirdPatchState(
        phase: ShorebirdPatchPhase.upToDate,
        currentPatchNumber: currentNum,
        message: 'Tiada patch pantas baharu.',
      );
      return false;
    } on UpdateException catch (e) {
      debugPrint('[ShorebirdPatch] UpdateException: ${e.message}');
      state.value = ShorebirdPatchState(
        phase: ShorebirdPatchPhase.error,
        currentPatchNumber: state.value.currentPatchNumber,
        message: e.message,
      );
      return false;
    } catch (e) {
      debugPrint('[ShorebirdPatch] Unexpected error: $e');
      state.value = ShorebirdPatchState(
        phase: ShorebirdPatchPhase.error,
        currentPatchNumber: state.value.currentPatchNumber,
        message: e.toString(),
      );
      return false;
    } finally {
      _checking = false;
    }
  }

  void _notifyRestartReady() {
    SystemNoticeService.instance.show(
      'Kemas kini pantas siap dipasang! Tutup & buka semula CloudeX.',
      type: SystemNoticeType.success,
    );
    OtaNotificationService.showUpdateReadyNotification(
      versionName: 'Patch Pantas',
      notes:
          'Hanya fail perubahan kecil dimuat turun. Tutup & buka semula CloudeX untuk mengaktifkan.',
    );
  }
}
