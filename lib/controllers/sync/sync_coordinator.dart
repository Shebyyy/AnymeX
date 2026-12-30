import 'dart:io';

import 'package:anymex/controllers/sync/cloud/cloud_sync_controller.dart';
import 'package:anymex/database/database.dart';
import 'package:anymex/database/data_keys/keys.dart';
import 'package:anymex/services/pocketbase_sync_service.dart';
import 'package:anymex/services/profile_service.dart';
import 'package:anymex/services/sync_error.dart';
import 'package:anymex/utils/logger.dart';
import 'package:get/get.dart';
import 'package:path/path.dart' as path;

enum SyncBackend { none, ourCloud, external }

enum SyncHandoffDirection { keepLocal, useRemote, cancel }

class SyncCoordinator {
  SyncCoordinator._();

  static const String manifestFileName = 'anymex_profiles.json';

  static final Rx<SyncBackend> backendRx = SyncBackend.none.obs;
  static final RxString externalProviderRx = ''.obs;
  static final RxBool busyRx = false.obs;

  static SyncBackend get backend => backendRx.value;
  static bool get isOurCloudActive => backend == SyncBackend.ourCloud;
  static bool get isExternalActive => backend == SyncBackend.external;

  static Future<void> init() async {
    await PocketBaseSyncService.init();
    final saved = SyncKeys.activeBackend.get<String>('');
    SyncBackend resolved;
    if (saved == 'ourCloud') {
      resolved = PocketBaseSyncService.isSignedIn
          ? SyncBackend.ourCloud
          : SyncBackend.none;
    } else if (saved == 'external') {
      resolved = CloudSyncKeys.provider.get<String>('').isNotEmpty
          ? SyncBackend.external
          : SyncBackend.none;
    } else if (PocketBaseSyncService.isSignedIn) {
      resolved = SyncBackend.ourCloud;
    } else if (CloudSyncKeys.provider.get<String>('').isNotEmpty) {
      resolved = SyncBackend.external;
    } else {
      resolved = SyncBackend.none;
    }
    backendRx.value = resolved;
    externalProviderRx.value = CloudSyncKeys.provider.get<String>('');
    SyncKeys.activeBackend.set(_nameOf(resolved));
    PocketBaseSyncService.attachSettingsListener();
  }

  static Future<void> activateOurCloud() async {
    await _deactivateExternal();
    backendRx.value = SyncBackend.ourCloud;
    SyncKeys.activeBackend.set('ourCloud');
  }

  static Future<void> activateExternal() async {
    if (PocketBaseSyncService.isSignedIn) {
      await PocketBaseSyncService.signOut();
    }
    if (Get.isRegistered<CloudSyncController>()) {
      Get.find<CloudSyncController>().activateConfiguredProvider();
    }
    externalProviderRx.value = CloudSyncKeys.provider.get<String>('');
    backendRx.value = SyncBackend.external;
    SyncKeys.activeBackend.set('external');
  }

  static Future<void> deactivateAll() async {
    await _deactivateExternal();
    backendRx.value = SyncBackend.none;
    SyncKeys.activeBackend.set('none');
  }

  static Future<void> _deactivateExternal() async {
    if (Get.isRegistered<CloudSyncController>()) {
      Get.find<CloudSyncController>().deactivate();
    }
  }

  static Future<void> scheduleAutoSync() async {
    if (isExternalActive && Get.isRegistered<CloudSyncController>()) {
      Get.find<CloudSyncController>().scheduleAutoSync();
      return;
    }
    if (isOurCloudActive) {
      await PocketBaseSyncService.syncNow();
    }
  }

  static Future<void> syncNow({bool userInitiated = true}) async {
    if (isExternalActive && Get.isRegistered<CloudSyncController>()) {
      await Get.find<CloudSyncController>().syncNow(
        userInitiated: userInitiated,
      );
      return;
    }
    if (isOurCloudActive) {
      await PocketBaseSyncService.syncNow();
    }
  }

  static Future<SyncError?> switchTo(
    SyncBackend target, {
    required SyncHandoffDirection direction,
  }) async {
    if (busyRx.value) return const SyncError(SyncErrorKind.switchInProgress);
    if (target == backendRx.value) return null;
    if (direction == SyncHandoffDirection.cancel) {
      return const SyncError(SyncErrorKind.handoffCancelled);
    }
    if (target == SyncBackend.none) {
      await deactivateAll();
      return null;
    }
    if (target == SyncBackend.external &&
        CloudSyncKeys.provider.get<String>('').isEmpty) {
      return const SyncError(SyncErrorKind.externalNotConfigured);
    }

    busyRx.value = true;
    try {
      final backup = await exportBackupBeforeSwitch();
      if (backup == null) return const SyncError(SyncErrorKind.backupFailed);

      if (target == SyncBackend.external) {
        await PocketBaseSyncService.signOut();
        await _deactivateExternal();
        if (!Get.isRegistered<CloudSyncController>()) {
          return const SyncError(SyncErrorKind.externalNotConfigured);
        }
        final controller = Get.find<CloudSyncController>();
        controller.rebindForActiveProfile();
        externalProviderRx.value = CloudSyncKeys.provider.get<String>('');
        backendRx.value = SyncBackend.external;
        SyncKeys.activeBackend.set('external');
        if (direction == SyncHandoffDirection.keepLocal) {
          await controller.uploadAllProfiles();
        } else {
          await controller.syncNow(userInitiated: false);
        }
        return null;
      }

      await activateOurCloud();
      await PocketBaseSyncService.prepareForHandoff();
      if (direction == SyncHandoffDirection.keepLocal) {
        await PocketBaseSyncService.enqueueAllLocalProfiles();
        await PocketBaseSyncService.enqueueAllLocalDataForProfile(
          ProfileService.activeProfileId,
        );
      }
      await PocketBaseSyncService.syncNow();
      if (direction == SyncHandoffDirection.useRemote) {
        await PocketBaseSyncService.enqueueAllLocalProfiles();
        await PocketBaseSyncService.enqueueAllLocalDataForProfile(
          ProfileService.activeProfileId,
        );
        await PocketBaseSyncService.syncNow();
      }
      return null;
    } catch (e) {
      return SyncError.fromExternalException(e);
    } finally {
      busyRx.value = false;
    }
  }

  static String remoteFileNameForProfile(int profileId) {
    if (profileId <= 1) return CloudSyncController.syncFileName;
    return 'anymex_cloud_sync_profile_$profileId.json.gz';
  }

  static Future<void> onProfileSwitched(int profileId) async {
    if (isExternalActive && Get.isRegistered<CloudSyncController>()) {
      Get.find<CloudSyncController>().rebindForActiveProfile();
      return;
    }
    if (isOurCloudActive) {
      await PocketBaseSyncService.enqueueAllLocalDataForProfile(profileId);
      await PocketBaseSyncService.syncNow();
    }
  }

  static Future<String?> exportBackupBeforeSwitch() async {
    try {
      final raw = await PocketBaseSyncService.exportBackupJson();
      final dir = await Database().getDatabaseDirectory();
      if (dir == null) return null;
      final stamp = DateTime.now()
          .toUtc()
          .toIso8601String()
          .replaceAll(':', '-')
          .replaceAll('.', '-');
      final file = File(path.join(dir.path, 'anymex_sync_backup_$stamp.json'));
      await file.writeAsString(raw, flush: true);
      return file.path;
    } catch (e) {
      Logger.e('SyncCoordinator backup failed: $e');
      return null;
    }
  }

  static String _nameOf(SyncBackend value) {
    switch (value) {
      case SyncBackend.ourCloud:
        return 'ourCloud';
      case SyncBackend.external:
        return 'external';
      case SyncBackend.none:
        return 'none';
    }
  }
}
