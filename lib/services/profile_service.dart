import 'dart:convert';
import 'dart:io';
import 'dart:math';
import 'dart:typed_data';

import 'package:anymex/controllers/sync/sync_coordinator.dart';
import 'package:anymex/database/database.dart';
import 'package:anymex/models/profile/user_profile.dart';
import 'package:anymex/services/pocketbase_sync_service.dart';
import 'package:crypto/crypto.dart';
import 'package:flutter/material.dart';
import 'package:get/get.dart';
import 'package:path/path.dart' as path;

class ProfileService {
  ProfileService._();

  static const String _registryFileName = 'profiles.json';
  static final RxList<UserProfile> profiles = <UserProfile>[].obs;
  static final RxInt activeProfileIdRx = 1.obs;
  static final RxBool rememberLastProfileRx = false.obs;
  static final RxBool onboardingCompletedRx = false.obs;
  static final RxBool isLoaded = false.obs;
  static Directory? _dbDir;

  static int get activeProfileId => activeProfileIdRx.value;
  static bool get rememberLastProfile => rememberLastProfileRx.value;
  static bool get onboardingCompleted => onboardingCompletedRx.value;
  static bool get hasMultipleProfiles => profiles.length > 1;
  static bool get canAddProfile => profiles.length < kMaxProfiles;

  static UserProfile get activeProfile {
    return profiles.firstWhere(
      (p) => p.id == activeProfileId,
      orElse: () => profiles.isNotEmpty
          ? profiles.first
          : const UserProfile(id: 1, name: 'Profile 1'),
    );
  }

  static String databaseNameForProfile(int id) {
    return id == 1 ? 'AnymeX' : 'AnymeX_profile_$id';
  }

  static Color parseHexColor(String hex) {
    final cleaned = hex.replaceAll('#', '').trim();
    final value = int.tryParse(
      cleaned.length == 6 ? 'FF$cleaned' : cleaned,
      radix: 16,
    );
    return Color(value ?? 0xFF1E88E5);
  }

  static String _generateSalt() {
    final rng = Random.secure();
    final bytes = List<int>.generate(16, (_) => rng.nextInt(256));
    return base64UrlEncode(bytes);
  }

  static String _hashPin(int profileId, String salt, String pin) {
    final input = utf8.encode('profile:$profileId:$salt:$pin');
    return sha256.convert(input).toString();
  }

  static Future<File> _registryFile() async {
    _dbDir ??= await Database().getDatabaseDirectory();
    return File(path.join(_dbDir!.path, _registryFileName));
  }

  static Future<void> load() async {
    final file = await _registryFile();
    if (!await file.exists()) {
      profiles.assignAll([
        UserProfile(
          id: 1,
          name: 'Profile 1',
          avatarColorHex: kProfileColors.first,
          createdAt: DateTime.now().toUtc().toIso8601String(),
        ),
      ]);
      activeProfileIdRx.value = 1;
      rememberLastProfileRx.value = false;
      onboardingCompletedRx.value = false;
      isLoaded.value = true;
      await _persist();
      return;
    }

    try {
      final raw = await file.readAsString();
      final map = jsonDecode(raw) as Map<String, dynamic>;
      final list = (map['profiles'] as List<dynamic>? ?? [])
          .whereType<Map>()
          .map((e) => UserProfile.fromJson(Map<String, dynamic>.from(e)))
          .toList()
        ..sort((a, b) => a.id.compareTo(b.id));

      if (list.isEmpty) {
        list.add(
          UserProfile(
            id: 1,
            name: 'Profile 1',
            avatarColorHex: kProfileColors.first,
            createdAt: DateTime.now().toUtc().toIso8601String(),
          ),
        );
      }

      profiles.assignAll(list);
      final savedActive = (map['activeProfileId'] as num?)?.toInt() ?? 1;
      activeProfileIdRx.value =
          list.any((p) => p.id == savedActive) ? savedActive : list.first.id;
      rememberLastProfileRx.value =
          (map['rememberLastProfile'] as bool?) ?? false;
      onboardingCompletedRx.value =
          (map['onboardingCompleted'] as bool?) ?? false;
      isLoaded.value = true;
    } catch (_) {
      profiles.assignAll([
        UserProfile(
          id: 1,
          name: 'Profile 1',
          avatarColorHex: kProfileColors.first,
          createdAt: DateTime.now().toUtc().toIso8601String(),
        ),
      ]);
      activeProfileIdRx.value = 1;
      rememberLastProfileRx.value = false;
      onboardingCompletedRx.value = true;
      isLoaded.value = true;
    }
  }

  static Future<void> _persist() async {
    final file = await _registryFile();
    final payload = jsonEncode({
      'activeProfileId': activeProfileIdRx.value,
      'rememberLastProfile': rememberLastProfileRx.value,
      'onboardingCompleted': onboardingCompletedRx.value,
      'profiles': profiles.map((p) => p.toJson()).toList(),
    });
    final tmp = File('${file.path}.tmp');
    await tmp.writeAsString(payload, flush: true);
    await tmp.rename(file.path);
  }

  static Future<void> setRememberLastProfile(bool value) async {
    if (rememberLastProfileRx.value == value) return;
    rememberLastProfileRx.value = value;
    await _persist();
  }

  static Future<void> completeOnboarding() async {
    if (onboardingCompletedRx.value) return;
    onboardingCompletedRx.value = true;
    await _persist();
  }

  static bool get isFreshLocalProfileState {
    return !onboardingCompletedRx.value &&
        profiles.length == 1 &&
        profiles.first.id == 1;
  }

  static Future<void> markOnboardingCompleteForRestore() async {
    if (onboardingCompletedRx.value) return;
    onboardingCompletedRx.value = true;
    await _persist();
  }

  static Future<String> saveLocalAvatar({
    required int profileId,
    required Uint8List bytes,
    required String fileName,
  }) async {
    _dbDir ??= await Database().getDatabaseDirectory();
    final avatarsDir = Directory(path.join(_dbDir!.path, 'profile_avatars'));
    if (!await avatarsDir.exists()) {
      await avatarsDir.create(recursive: true);
    }
    final dot = fileName.lastIndexOf('.');
    final ext = dot >= 0 ? fileName.substring(dot) : '.png';
    final target = File(path.join(
      avatarsDir.path,
      'profile_${profileId}_${DateTime.now().millisecondsSinceEpoch}$ext',
    ));
    await target.writeAsBytes(bytes, flush: true);
    return target.path;
  }

  static Future<void> deleteLocalAvatarFile(String? filePath) async {
    if (filePath == null || filePath.isEmpty) return;
    try {
      final f = File(filePath);
      if (await f.exists()) {
        await f.delete();
      }
    } catch (_) {}
  }

  static Future<UserProfile?> createProfile({
    required String name,
    required String avatarColorHex,
    String? avatarUrl,
    String? localAvatarPath,
    String? pin,
  }) async {
    if (!canAddProfile) return null;
    final usedIds = profiles.map((p) => p.id).toSet();
    final nextId = List<int>.generate(kMaxProfiles, (i) => i + 1)
        .firstWhere((id) => !usedIds.contains(id), orElse: () => -1);
    if (nextId == -1) return null;

    String? salt;
    String? hash;
    if (pin != null && pin.isNotEmpty) {
      salt = _generateSalt();
      hash = _hashPin(nextId, salt, pin);
    }

    final cleanUrl = avatarUrl?.trim();
    final profile = UserProfile(
      id: nextId,
      name: name.trim().isNotEmpty ? name.trim() : 'Profile $nextId',
      avatarColorHex: avatarColorHex,
      avatarUrl: cleanUrl != null && cleanUrl.isNotEmpty ? cleanUrl : null,
      localAvatarPath: localAvatarPath,
      pinSalt: salt,
      pinHash: hash,
      createdAt: DateTime.now().toUtc().toIso8601String(),
    );

    profiles.add(profile);
    profiles.sort((a, b) => a.id.compareTo(b.id));
    await _persist();
    if (SyncCoordinator.isOurCloudActive) {
      await PocketBaseSyncService.enqueueProfileUpsert(profile);
    }
    return profile;
  }

  static Future<void> updateProfile({
    required int id,
    required String name,
    required String avatarColorHex,
    String? avatarUrl,
    bool clearAvatarUrl = false,
    String? localAvatarPath,
    bool clearLocalAvatarPath = false,
    String? newPin,
    bool clearPin = false,
  }) async {
    final idx = profiles.indexWhere((p) => p.id == id);
    if (idx == -1) return;

    final previousLocal = profiles[idx].localAvatarPath;
    var updated = profiles[idx].copyWith(
      name: name.trim().isNotEmpty ? name.trim() : profiles[idx].name,
      avatarColorHex: avatarColorHex,
      avatarUrl: avatarUrl?.trim(),
      clearAvatarUrl:
          clearAvatarUrl || (avatarUrl != null && avatarUrl.trim().isEmpty),
      localAvatarPath: localAvatarPath,
      clearLocalAvatarPath: clearLocalAvatarPath,
    );

    if (clearLocalAvatarPath ||
        (localAvatarPath != null && localAvatarPath != previousLocal)) {
      await deleteLocalAvatarFile(previousLocal);
    }

    if (clearPin) {
      updated = updated.copyWith(clearPin: true);
    } else if (newPin != null && newPin.isNotEmpty) {
      final salt = _generateSalt();
      final hash = _hashPin(id, salt, newPin);
      updated = updated.copyWith(pinSalt: salt, pinHash: hash);
    }

    profiles[idx] = updated;
    profiles.refresh();
    await _persist();
    if (SyncCoordinator.isOurCloudActive) {
      await PocketBaseSyncService.enqueueProfileUpsert(updated);
    }
  }

  static Future<void> updateSyncPreferences({
    required int id,
    bool? syncSecretsEnabled,
    bool? syncProfilesEnabled,
    bool? syncProgressEnabled,
    bool? syncListsEnabled,
    bool? syncSettingsEnabled,
    bool? syncStatsEnabled,
  }) async {
    final idx = profiles.indexWhere((p) => p.id == id);
    if (idx == -1) return;
    final updated = profiles[idx].copyWith(
      syncSecretsEnabled: syncSecretsEnabled,
      syncProfilesEnabled: syncProfilesEnabled,
      syncProgressEnabled: syncProgressEnabled,
      syncListsEnabled: syncListsEnabled,
      syncSettingsEnabled: syncSettingsEnabled,
      syncStatsEnabled: syncStatsEnabled,
    );
    profiles[idx] = updated;
    profiles.refresh();
    await _persist();
  }

  static Future<void> upsertFromSync(UserProfile profile) async {
    final wasFresh = isFreshLocalProfileState;
    final idx = profiles.indexWhere((p) => p.id == profile.id);
    if (idx == -1) {
      profiles.add(profile);
      profiles.sort((a, b) => a.id.compareTo(b.id));
    } else {
      final existing = profiles[idx];
      profiles[idx] = profile.copyWith(
        syncSecretsEnabled: existing.syncSecretsEnabled,
        syncProfilesEnabled: existing.syncProfilesEnabled,
        syncProgressEnabled: existing.syncProgressEnabled,
        syncListsEnabled: existing.syncListsEnabled,
        syncSettingsEnabled: existing.syncSettingsEnabled,
        syncStatsEnabled: existing.syncStatsEnabled,
      );
      profiles.refresh();
    }
    if (wasFresh && !onboardingCompletedRx.value) {
      onboardingCompletedRx.value = true;
    }
    await _persist();
  }

  static bool verifyPin(int id, String pin) {
    final profile = profiles.firstWhereOrNull((p) => p.id == id);
    if (profile == null || !profile.hasPin) return true;
    return _hashPin(id, profile.pinSalt!, pin) == profile.pinHash;
  }

  static Future<bool> deleteProfile(int id, {bool fromSync = false}) async {
    if (id == 1 || profiles.length <= 1) return false;
    final idx = profiles.indexWhere((p) => p.id == id);
    if (idx == -1) return false;

    final wasActive = activeProfileIdRx.value == id;
    final oldLocalAvatar = profiles[idx].localAvatarPath;
    profiles.removeAt(idx);
    if (wasActive) {
      activeProfileIdRx.value = profiles.first.id;
    }
    await _persist();
    await deleteLocalAvatarFile(oldLocalAvatar);
    if (!fromSync && SyncCoordinator.isOurCloudActive) {
      await PocketBaseSyncService.enqueueProfileDelete(id);
    }

    try {
      _dbDir ??= await Database().getDatabaseDirectory();
      final dbName = databaseNameForProfile(id);
      for (final suffix in const ['.isar', '.isar.lock', '.isar-lck']) {
        final f = File(path.join(_dbDir!.path, '$dbName$suffix'));
        if (await f.exists()) {
          await f.delete();
        }
      }
    } catch (_) {}

    return true;
  }

  static Future<void> setActiveProfile(int id) async {
    if (!profiles.any((p) => p.id == id)) return;
    activeProfileIdRx.value = id;
    await _persist();
  }
}
