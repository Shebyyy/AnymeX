import 'dart:convert';
import 'dart:io';
import 'dart:math';

import 'package:anymex/database/database.dart';
import 'package:anymex/models/profile/user_profile.dart';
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
  static final RxBool isLoaded = false.obs;
  static Directory? _dbDir;

  static int get activeProfileId => activeProfileIdRx.value;
  static bool get rememberLastProfile => rememberLastProfileRx.value;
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
      activeProfileIdRx.value = list.any((p) => p.id == savedActive)
          ? savedActive
          : list.first.id;
      rememberLastProfileRx.value =
          (map['rememberLastProfile'] as bool?) ?? false;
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
      isLoaded.value = true;
    }
  }

  static Future<void> _persist() async {
    final file = await _registryFile();
    final payload = jsonEncode({
      'activeProfileId': activeProfileIdRx.value,
      'rememberLastProfile': rememberLastProfileRx.value,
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

  static Future<UserProfile?> createProfile({
    required String name,
    required String avatarColorHex,
    String? avatarUrl,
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
      pinSalt: salt,
      pinHash: hash,
      createdAt: DateTime.now().toUtc().toIso8601String(),
    );

    profiles.add(profile);
    profiles.sort((a, b) => a.id.compareTo(b.id));
    await _persist();
    return profile;
  }

  static Future<void> updateProfile({
    required int id,
    required String name,
    required String avatarColorHex,
    String? avatarUrl,
    bool clearAvatarUrl = false,
    String? newPin,
    bool clearPin = false,
  }) async {
    final idx = profiles.indexWhere((p) => p.id == id);
    if (idx == -1) return;

    var updated = profiles[idx].copyWith(
      name: name.trim().isNotEmpty ? name.trim() : profiles[idx].name,
      avatarColorHex: avatarColorHex,
      avatarUrl: avatarUrl?.trim(),
      clearAvatarUrl: clearAvatarUrl ||
          (avatarUrl != null && avatarUrl.trim().isEmpty),
    );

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
  }

  static bool verifyPin(int id, String pin) {
    final profile = profiles.firstWhereOrNull((p) => p.id == id);
    if (profile == null || !profile.hasPin) return true;
    return _hashPin(id, profile.pinSalt!, pin) == profile.pinHash;
  }

  static Future<bool> deleteProfile(int id) async {
    if (id == 1 || profiles.length <= 1) return false;
    final idx = profiles.indexWhere((p) => p.id == id);
    if (idx == -1) return false;

    final wasActive = activeProfileIdRx.value == id;
    profiles.removeAt(idx);
    if (wasActive) {
      activeProfileIdRx.value = profiles.first.id;
    }
    await _persist();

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
