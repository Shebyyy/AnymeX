import 'package:device_info_plus/device_info_plus.dart';
import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:math';

import 'package:anymex/controllers/sync/sync_coordinator.dart'
    show SyncBackend, SyncCoordinator, SyncHandoffDirection;
import 'package:anymex/database/database.dart';
import 'package:anymex/database/isar_models/custom_list.dart';
import 'package:anymex/database/isar_models/daily_activity.dart';
import 'package:anymex/database/isar_models/key_value.dart';
import 'package:anymex/database/isar_models/media_stats.dart';
import 'package:anymex/database/isar_models/offline_media.dart';
import 'package:anymex/database/kv_helper.dart';
import 'package:anymex/main.dart' show isar;
import 'package:anymex/models/profile/user_profile.dart';
import 'package:anymex/services/profile_service.dart';
import 'package:anymex/services/sync_error.dart';
import 'package:anymex/services/sync_setting_policy.dart';
import 'package:get/get.dart';
import 'package:http/http.dart' as http;
import 'package:isar_community/isar.dart';
import 'package:path/path.dart' as path;
import 'package:pocketbase/pocketbase.dart';

class SyncOutboxEntry {
  final String collection;
  final int profileIndex;
  final String recordKey;
  final String op;
  final String updatedAt;
  final Map<String, dynamic>? payload;

  const SyncOutboxEntry({
    required this.collection,
    required this.profileIndex,
    required this.recordKey,
    required this.op,
    required this.updatedAt,
    this.payload,
  });

  String get uniqueId => '$collection:$profileIndex:$recordKey';

  DateTime get updatedAtDate =>
      DateTime.tryParse(updatedAt)?.toUtc() ??
      DateTime.fromMillisecondsSinceEpoch(0, isUtc: true);

  Map<String, dynamic> toJson() {
    return {
      'collection': collection,
      'profileIndex': profileIndex,
      'recordKey': recordKey,
      'op': op,
      'updatedAt': updatedAt,
      'payload': payload,
    };
  }

  factory SyncOutboxEntry.fromJson(Map<String, dynamic> json) {
    return SyncOutboxEntry(
      collection: (json['collection'] as String?) ?? '',
      profileIndex: (json['profileIndex'] as num?)?.toInt() ?? 1,
      recordKey: (json['recordKey'] as String?) ?? '',
      op: (json['op'] as String?) ?? 'upsert',
      updatedAt: (json['updatedAt'] as String?) ??
          DateTime.now().toUtc().toIso8601String(),
      payload: json['payload'] is Map
          ? Map<String, dynamic>.from(json['payload'] as Map)
          : null,
    );
  }
}

class SyncedDevice {
  final String id;
  final String deviceId;
  final String deviceName;
  final String platform;
  final String lastActive;
  final bool revoked;

  const SyncedDevice({
    required this.id,
    required this.deviceId,
    required this.deviceName,
    required this.platform,
    required this.lastActive,
    required this.revoked,
  });

  factory SyncedDevice.fromRecord(RecordModel rec) {
    return SyncedDevice(
      id: rec.id,
      deviceId: rec.getStringValue('device_id'),
      deviceName: rec.getStringValue('device_name'),
      platform: rec.getStringValue('platform'),
      lastActive: rec.getStringValue('last_active'),
      revoked: rec.getBoolValue('revoked'),
    );
  }
}

class SyncConflictResolver {
  SyncConflictResolver._();

  static bool isSecretSettingKey(String key) =>
      SyncSettingPolicy.isSecretSettingKey(key);

  static bool isDeviceLocalSettingKey(String key) =>
      SyncSettingPolicy.isDeviceLocalSettingKey(key);

  static bool shouldSyncSettingKey(String key, {required bool allowSecrets}) =>
      SyncSettingPolicy.shouldSyncSettingKey(key, allowSecrets: allowSecrets);

  static bool shouldApplyRemote({
    required String? localUpdatedAt,
    required String? remoteUpdatedAt,
  }) {
    if (remoteUpdatedAt == null || remoteUpdatedAt.isEmpty) return false;
    final remote = DateTime.tryParse(remoteUpdatedAt)?.toUtc();
    if (remote == null) return false;
    if (localUpdatedAt == null || localUpdatedAt.isEmpty) return true;
    final local = DateTime.tryParse(localUpdatedAt)?.toUtc();
    if (local == null) return true;
    return remote.isAfter(local);
  }

  static Map<String, dynamic> mergeDailyActivity(
    Map<String, dynamic> local,
    Map<String, dynamic> remote,
  ) {
    int maxInt(String key) => max(
          (local[key] as num?)?.toInt() ?? 0,
          (remote[key] as num?)?.toInt() ?? 0,
        );
    final ids = <String>{
      ...((local['activeMediaIds'] as List<dynamic>? ?? [])
          .map((e) => e.toString())),
      ...((remote['activeMediaIds'] as List<dynamic>? ?? [])
          .map((e) => e.toString())),
    }.toList();
    return {
      'date': remote['date'] ?? local['date'],
      'watchTimeMinutes': maxInt('watchTimeMinutes'),
      'readTimeMinutes': maxInt('readTimeMinutes'),
      'episodesWatched': maxInt('episodesWatched'),
      'chaptersRead': maxInt('chaptersRead'),
      'activeMediaIds': ids,
    };
  }

  static Map<String, dynamic> mergeMediaStats(
    Map<String, dynamic> local,
    Map<String, dynamic> remote,
  ) {
    int maxInt(String key) => max(
          (local[key] as num?)?.toInt() ?? 0,
          (remote[key] as num?)?.toInt() ?? 0,
        );
    final localTime =
        DateTime.tryParse((local['lastInteracted'] as String?) ?? '');
    final remoteTime =
        DateTime.tryParse((remote['lastInteracted'] as String?) ?? '');
    final newer = (remoteTime != null &&
            (localTime == null || remoteTime.isAfter(localTime)))
        ? remote
        : local;
    return {
      'mediaId': remote['mediaId'] ?? local['mediaId'],
      'title': newer['title'] ?? '',
      'type': newer['type'] ?? '',
      'poster': newer['poster'],
      'cover': newer['cover'],
      'totalTimeMinutes': maxInt('totalTimeMinutes'),
      'totalUnitsConsumed': maxInt('totalUnitsConsumed'),
      'interactionCount': maxInt('interactionCount'),
      'lastInteracted': newer['lastInteracted'],
    };
  }

  static List<SyncOutboxEntry> coalesceOutbox(
    List<SyncOutboxEntry> existing,
    SyncOutboxEntry incoming,
  ) {
    final result = List<SyncOutboxEntry>.from(existing);
    final idx = result.indexWhere((e) => e.uniqueId == incoming.uniqueId);
    if (idx == -1) {
      result.add(incoming);
      return result;
    }
    if (!incoming.updatedAtDate.isBefore(result[idx].updatedAtDate)) {
      result[idx] = incoming;
    }
    return result;
  }
}

enum SyncConnectionState { signedOut, synced, syncing, offline }

class PocketBaseSyncService {
  PocketBaseSyncService._();

  static const String defaultServerUrl = 'https://anymex-sync.duckdns.org';
  static const String _stateFileName = 'sync_state.json';
  static const String _outboxFileName = 'sync_outbox.json';
  static const List<int> _backoffSeconds = [5, 15, 60, 300];
  static const List<String> _syncedCollections = [
    'profiles',
    'profile_settings',
    'watch_progress',
    'custom_lists',
    'profile_stats',
    'user_devices',
  ];

  static final Rx<SyncConnectionState> statusRx =
      SyncConnectionState.signedOut.obs;
  static final RxString serverUrlRx = defaultServerUrl.obs;
  static final RxnString userEmailRx = RxnString();
  static final RxnString usernameRx = RxnString();
  static final RxnString userIdRx = RxnString();
  static final RxnString lastSyncAtRx = RxnString();
  static final RxnString lastErrorRx = RxnString();
  static final RxInt pendingCountRx = 0.obs;
  static final RxBool autoSyncRx = true.obs;
  static final RxBool wifiOnlyRx = false.obs;
  static final RxBool emailVerifiedRx = false.obs;
  static final RxBool twoFactorEnabledRx = false.obs;
  static final RxnInt serverPingMsRx = RxnInt();
  static final RxList<SyncedDevice> devicesRx = <SyncedDevice>[].obs;

  static String currentDeviceId = '';
  static Directory? _dbDir;
  static PocketBase? _client;
  static final List<SyncOutboxEntry> _outbox = [];
  static final Map<String, String?> _pendingSettings = {};
  static Timer? _settingsDebounce;
  static Timer? _retryTimer;
  static int _retryAttempt = 0;
  static bool _initialized = false;
  static bool _listenerAttached = false;
  static bool _isSyncing = false;
  static bool _subscribed = false;

  static String get displayName {
    final name = usernameRx.value?.trim() ?? '';
    if (name.isNotEmpty) return name;
    final email = userEmailRx.value?.trim() ?? '';
    if (email.contains('@')) return email.split('@').first;
    return 'Account';
  }

  static bool get isSignedIn =>
      userIdRx.value != null &&
      userIdRx.value!.isNotEmpty &&
      _client != null &&
      _client!.authStore.isValid;

  static String get _platformLabel {
    if (Platform.isAndroid) return 'Android';
    if (Platform.isIOS) return 'iOS';
    if (Platform.isWindows) return 'Windows';
    if (Platform.isMacOS) return 'macOS';
    if (Platform.isLinux) return 'Linux';
    return 'Device';
  }

  static String? _cachedDeviceName;

  static Future<String> _resolveDeviceName() async {
    try {
      final plugin = DeviceInfoPlugin();
      if (Platform.isAndroid) {
        final info = await plugin.androidInfo;
        final brand = info.brand.trim();
        final model = info.model.trim();
        final name = [brand, model].where((e) => e.isNotEmpty).join(' ').trim();
        if (name.isNotEmpty) return name;
      } else if (Platform.isIOS) {
        final info = await plugin.iosInfo;
        final iosName = (info.name).trim();
        final name = iosName.isNotEmpty ? iosName : info.model.trim();
        if (name.isNotEmpty) return name;
      } else if (Platform.isWindows) {
        final info = await plugin.windowsInfo;
        final name = info.computerName.trim();
        if (name.isNotEmpty) return name;
      } else if (Platform.isMacOS) {
        final info = await plugin.macOsInfo;
        final name = info.computerName.trim().isNotEmpty
            ? info.computerName.trim()
            : info.model.trim();
        if (name.isNotEmpty) return name;
      } else if (Platform.isLinux) {
        final info = await plugin.linuxInfo;
        final name = info.prettyName.trim().isNotEmpty
            ? info.prettyName.trim()
            : info.name.trim();
        if (name.isNotEmpty && name.toLowerCase() != 'linux') return name;
      }
    } catch (_) {}
    final host = Platform.localHostname.trim();
    if (host.isNotEmpty && host.toLowerCase() != 'localhost') return host;
    return '$_platformLabel Device';
  }

  static Future<String> _deviceName() async {
    _cachedDeviceName ??= await _resolveDeviceName();
    return _cachedDeviceName!;
  }

  static Future<File> _file(String name) async {
    _dbDir ??= await Database().getDatabaseDirectory();
    return File(path.join(_dbDir!.path, name));
  }

  static String _generateId(int bytes) {
    final rng = Random.secure();
    return base64UrlEncode(List<int>.generate(bytes, (_) => rng.nextInt(256)))
        .replaceAll('=', '');
  }

  static Future<void> init() async {
    if (_initialized) return;
    _initialized = true;
    await _loadState();
    await _loadOutbox();
  }

  static void attachSettingsListener() {
    if (_listenerAttached || !SyncCoordinator.isOurCloudActive) return;
    _listenerAttached = true;
    KvHelper.onChanged = (key, encoded) {
      if (!SyncCoordinator.isOurCloudActive ||
          !isSignedIn ||
          !autoSyncRx.value) {
        return;
      }
      final profile = ProfileService.activeProfile;
      if (!profile.syncSettingsEnabled) return;
      if (!SyncConflictResolver.shouldSyncSettingKey(
        key,
        allowSecrets: profile.syncSecretsEnabled,
      )) {
        return;
      }
      _pendingSettings[key] = encoded;
      _settingsDebounce?.cancel();
      _settingsDebounce = Timer(
        const Duration(milliseconds: 1200),
        _flushPendingSettings,
      );
    };
    if (isSignedIn) {
      unawaited(syncNow());
    }
  }

  static Future<void> _flushPendingSettings() async {
    if (!SyncCoordinator.isOurCloudActive ||
        !isSignedIn ||
        _pendingSettings.isEmpty) {
      return;
    }
    final profileId = ProfileService.activeProfileId;
    final batch = Map<String, String?>.from(_pendingSettings);
    _pendingSettings.clear();
    final now = DateTime.now().toUtc().toIso8601String();
    for (final entry in batch.entries) {
      await _enqueue(
        SyncOutboxEntry(
          collection: 'profile_settings',
          profileIndex: profileId,
          recordKey: entry.key,
          op: entry.value == null ? 'delete' : 'upsert',
          updatedAt: now,
          payload: {
            'setting_key': entry.key,
            'value_json': {'value': entry.value},
          },
        ),
        triggerSync: false,
      );
    }
    if (autoSyncRx.value) {
      unawaited(syncNow());
    }
  }

  static PocketBase _ensureClient({String? url}) {
    final target = _normalizeUrl(url ?? serverUrlRx.value);
    if (_client != null && _client!.baseURL == target) {
      return _client!;
    }
    _client = PocketBase(target);
    serverUrlRx.value = target;
    return _client!;
  }

  static String _normalizeUrl(String raw) {
    final trimmed = raw.trim();
    if (trimmed.isEmpty) return defaultServerUrl;
    return trimmed.endsWith('/')
        ? trimmed.substring(0, trimmed.length - 1)
        : trimmed;
  }

  static Future<void> _loadState() async {
    try {
      final f = await _file(_stateFileName);
      if (!await f.exists()) {
        currentDeviceId = _generateId(12);
        await _saveState();
        return;
      }
      final map = jsonDecode(await f.readAsString()) as Map<String, dynamic>;
      final savedUrl = _normalizeUrl(
        (map['serverUrl'] as String?) ?? defaultServerUrl,
      );
      serverUrlRx.value = savedUrl;
      lastSyncAtRx.value = map['lastSyncAt'] as String?;
      autoSyncRx.value = (map['autoSync'] as bool?) ?? true;
      wifiOnlyRx.value = (map['wifiOnly'] as bool?) ?? false;
      twoFactorEnabledRx.value = (map['twoFactorEnabled'] as bool?) ?? false;
      currentDeviceId = (map['deviceId'] as String?)?.isNotEmpty == true
          ? map['deviceId'] as String
          : _generateId(12);
      final token = map['token'] as String?;
      final recordJson = map['record'];
      final pb = _ensureClient(url: savedUrl);
      if (token != null && token.isNotEmpty && recordJson is Map) {
        final rec = RecordModel.fromJson(
          Map<String, dynamic>.from(recordJson),
        );
        pb.authStore.save(token, rec);
        _applyAuthRecord(rec);
        statusRx.value = SyncConnectionState.synced;
      } else {
        statusRx.value = SyncConnectionState.signedOut;
      }
    } catch (_) {
      if (currentDeviceId.isEmpty) {
        currentDeviceId = _generateId(12);
      }
    }
  }

  static void _applyAuthRecord(RecordModel rec) {
    userIdRx.value = rec.id;
    userEmailRx.value = rec.getStringValue('email');
    final rawName = rec.getStringValue('name').trim();
    usernameRx.value = rawName.isNotEmpty ? rawName : null;
    emailVerifiedRx.value = rec.getBoolValue('verified');
  }

  static Future<void> _saveState() async {
    try {
      final f = await _file(_stateFileName);
      final rec = _client?.authStore.record;
      final payload = jsonEncode({
        'serverUrl': serverUrlRx.value,
        'lastSyncAt': lastSyncAtRx.value,
        'autoSync': autoSyncRx.value,
        'wifiOnly': wifiOnlyRx.value,
        'twoFactorEnabled': twoFactorEnabledRx.value,
        'deviceId': currentDeviceId,
        'token': _client?.authStore.token,
        'record': rec?.toJson(),
      });
      final tmp = File('${f.path}.tmp');
      await tmp.writeAsString(payload, flush: true);
      await tmp.rename(f.path);
    } catch (_) {}
  }

  static Future<void> setAutoSync(bool value) async {
    autoSyncRx.value = value;
    await _saveState();
  }

  static Future<void> setWifiOnly(bool value) async {
    wifiOnlyRx.value = value;
    await _saveState();
  }

  static Future<void> setTwoFactorEnabled(bool value) async {
    twoFactorEnabledRx.value = value;
    await _saveState();
  }

  static Future<void> _loadOutbox() async {
    try {
      final f = await _file(_outboxFileName);
      if (!await f.exists()) return;
      final list = jsonDecode(await f.readAsString()) as List<dynamic>;
      _outbox
        ..clear()
        ..addAll(
          list.whereType<Map>().map(
              (e) => SyncOutboxEntry.fromJson(Map<String, dynamic>.from(e))),
        );
      pendingCountRx.value = _outbox.length;
    } catch (_) {}
  }

  static Future<void> _saveOutbox() async {
    try {
      final f = await _file(_outboxFileName);
      final payload = jsonEncode(_outbox.map((e) => e.toJson()).toList());
      final tmp = File('${f.path}.tmp');
      await tmp.writeAsString(payload, flush: true);
      await tmp.rename(f.path);
    } catch (_) {}
  }

  static Future<SyncError?> setCustomServerUrl(String url) async {
    final trimmed = url.trim();
    final uri = Uri.tryParse(trimmed);
    if (uri == null ||
        !uri.hasScheme ||
        (uri.scheme != 'http' && uri.scheme != 'https') ||
        !uri.hasAuthority) {
      return const SyncError(SyncErrorKind.invalidServerUrl);
    }
    final normalized = _normalizeUrl(trimmed);
    final probe = PocketBase(normalized);
    try {
      final res = await http
          .get(Uri.parse('${probe.baseURL}/api/health'))
          .timeout(const Duration(seconds: 6));
      if (res.statusCode != 200) {
        return const SyncError(SyncErrorKind.serverUnreachable);
      }
    } catch (_) {
      return const SyncError(SyncErrorKind.serverUnreachable);
    }
    if (normalized == serverUrlRx.value) return null;
    await _unsubscribeRealtime();
    serverUrlRx.value = normalized;
    _client = probe;
    userIdRx.value = null;
    userEmailRx.value = null;
    usernameRx.value = null;
    lastSyncAtRx.value = null;
    devicesRx.clear();
    statusRx.value = SyncConnectionState.signedOut;
    await _saveState();
    return null;
  }

  static Future<int?> checkServerHealth() async {
    final sw = Stopwatch()..start();
    try {
      final uri = Uri.parse('${serverUrlRx.value}/api/health');
      final res = await http.get(uri).timeout(const Duration(seconds: 6));
      sw.stop();
      if (res.statusCode == 200) {
        serverPingMsRx.value = sw.elapsedMilliseconds;
        return sw.elapsedMilliseconds;
      }
      serverPingMsRx.value = null;
      return null;
    } catch (_) {
      serverPingMsRx.value = null;
      return null;
    }
  }

  static Future<SyncError?> signUp({
    required String username,
    required String email,
    required String password,
    required String passwordConfirm,
    SyncHandoffDirection? handoffDirection,
  }) async {
    try {
      final pb = _ensureClient();
      await pb.collection('users').create(body: {
        'name': username.trim(),
        'email': email.trim(),
        'password': password,
        'passwordConfirm': passwordConfirm,
      });
      return await signIn(
        email: email,
        password: password,
        handoffDirection: handoffDirection,
      );
    } on ClientException catch (e) {
      return SyncError.fromClientException(e);
    } catch (e) {
      return SyncError.fromException(e);
    }
  }

  static Future<SyncError?> signIn({
    required String email,
    required String password,
    SyncHandoffDirection? handoffDirection,
  }) async {
    try {
      final pb = _ensureClient();
      final auth = await pb.collection('users').authWithPassword(
            email.trim(),
            password,
          );
      _applyAuthRecord(auth.record);
      lastSyncAtRx.value = null;
      _pendingSettings.clear();
      lastErrorRx.value = null;
      statusRx.value = SyncConnectionState.synced;
      await _saveState();
      if (handoffDirection != null) {
        return await SyncCoordinator.switchTo(
          SyncBackend.ourCloud,
          direction: handoffDirection,
        );
      }
      await SyncCoordinator.activateOurCloud();
      unawaited(_initialSyncAfterSignIn());
      return null;
    } on ClientException catch (e) {
      return SyncError.fromClientException(e);
    } catch (e) {
      return SyncError.fromException(e);
    }
  }

  static Future<SyncError?> signInWithToken(
    String token, {
    SyncHandoffDirection? handoffDirection,
  }) async {
    try {
      final pb = _ensureClient();
      pb.authStore.save(token, null);
      final refreshed = await pb.collection('users').authRefresh();
      _applyAuthRecord(refreshed.record);
      lastSyncAtRx.value = null;
      _pendingSettings.clear();
      lastErrorRx.value = null;
      statusRx.value = SyncConnectionState.synced;
      await _saveState();
      if (handoffDirection != null) {
        return await SyncCoordinator.switchTo(
          SyncBackend.ourCloud,
          direction: handoffDirection,
        );
      }
      await SyncCoordinator.activateOurCloud();
      unawaited(_initialSyncAfterSignIn());
      return null;
    } on ClientException catch (e) {
      pbClearAuth();
      return SyncError.fromClientException(e);
    } catch (e) {
      pbClearAuth();
      return SyncError.fromException(e);
    }
  }

  static void pbClearAuth() {
    _client?.authStore.clear();
  }

  static Future<SyncError?> updateUsername(String newUsername) async {
    if (!isSignedIn) return const SyncError(SyncErrorKind.sessionExpired);
    final clean = newUsername.trim();
    if (clean.isEmpty) return const SyncError(SyncErrorKind.nameRequired);
    try {
      final pb = _ensureClient();
      final uid = userIdRx.value!;
      final updated = await pb.collection('users').update(
        uid,
        body: {'name': clean},
      );
      pb.authStore.save(pb.authStore.token, updated);
      usernameRx.value = clean;
      await _saveState();
      return null;
    } on ClientException catch (e) {
      return SyncError.fromClientException(e);
    } catch (e) {
      return SyncError.fromException(e);
    }
  }

  static Future<SyncError?> requestEmailChange(String newEmail) async {
    if (!isSignedIn) return const SyncError(SyncErrorKind.sessionExpired);
    try {
      final pb = _ensureClient();
      await pb.collection('users').requestEmailChange(newEmail.trim());
      return null;
    } on ClientException catch (e) {
      return SyncError.fromClientException(e);
    } catch (e) {
      return SyncError.fromException(e);
    }
  }

  static Future<SyncError?> requestPasswordReset(String email) async {
    try {
      final pb = _ensureClient();
      await pb.collection('users').requestPasswordReset(email.trim());
      return null;
    } on ClientException catch (e) {
      return SyncError.fromClientException(e);
    } catch (e) {
      return SyncError.fromException(e);
    }
  }

  static Future<SyncError?> deleteAccount() async {
    if (!isSignedIn) return const SyncError(SyncErrorKind.sessionExpired);
    try {
      final pb = _ensureClient();
      final uid = userIdRx.value!;
      await pb.collection('users').delete(uid);
      await signOut();
      return null;
    } on ClientException catch (e) {
      return SyncError.fromClientException(e);
    } catch (e) {
      return SyncError.fromException(e);
    }
  }

  static Future<SyncError?> deleteProfileSecretsOnServer(int profileId) async {
    if (!isSignedIn) return const SyncError(SyncErrorKind.sessionExpired);
    try {
      final pb = _ensureClient();
      await pb.send(
        '/api/anymex/account/delete-secrets',
        method: 'POST',
        body: {'profile_index': profileId},
      );
      return null;
    } on ClientException catch (e) {
      return SyncError.fromClientException(e);
    } catch (e) {
      return SyncError.fromException(e);
    }
  }

  static Future<void> signOut() async {
    _retryTimer?.cancel();
    _retryTimer = null;
    _retryAttempt = 0;
    _settingsDebounce?.cancel();
    _pendingSettings.clear();
    await _unsubscribeRealtime();
    _client?.authStore.clear();
    userIdRx.value = null;
    userEmailRx.value = null;
    usernameRx.value = null;
    lastSyncAtRx.value = null;
    lastErrorRx.value = null;
    emailVerifiedRx.value = false;
    devicesRx.clear();
    _outbox.clear();
    pendingCountRx.value = 0;
    statusRx.value = SyncConnectionState.signedOut;
    await _saveState();
    await _saveOutbox();
    if (SyncCoordinator.isOurCloudActive) {
      await SyncCoordinator.deactivateAll();
    }
  }

  static Future<void> registerCurrentDevice() async {
    if (!isSignedIn) return;
    final pb = _ensureClient();
    final uid = userIdRx.value!;
    final filter = 'user = "$uid" && device_id = "$currentDeviceId"';
    final existing = await pb.collection('user_devices').getList(
          page: 1,
          perPage: 1,
          filter: filter,
        );
    final body = {
      'user': uid,
      'device_id': currentDeviceId,
      'device_name': await _deviceName(),
      'platform': _platformLabel,
      'last_active': DateTime.now().toUtc().toIso8601String(),
      'revoked': false,
    };
    if (existing.items.isNotEmpty) {
      final rec = existing.items.first;
      if (rec.getBoolValue('revoked')) {
        await signOut();
        return;
      }
      await pb.collection('user_devices').update(rec.id, body: body);
    } else {
      await pb.collection('user_devices').create(body: body);
    }
  }

  static Future<void> loadDevices() async {
    if (!isSignedIn) return;
    try {
      final pb = _ensureClient();
      final uid = userIdRx.value!;
      final items = await pb.collection('user_devices').getFullList(
            filter: 'user = "$uid" && revoked = false',
            sort: '-last_active',
          );
      devicesRx.assignAll(items.map(SyncedDevice.fromRecord).toList());
    } catch (_) {}
  }

  static Future<SyncError?> revokeDevice(String recordId) async {
    if (!isSignedIn) return const SyncError(SyncErrorKind.sessionExpired);
    try {
      final pb = _ensureClient();
      await pb
          .collection('user_devices')
          .update(recordId, body: {'revoked': true});
      devicesRx.removeWhere((d) => d.id == recordId);
      return null;
    } catch (e) {
      return SyncError.fromException(e);
    }
  }

  static Future<SyncError?> signOutOtherDevices() async {
    if (!isSignedIn) return const SyncError(SyncErrorKind.sessionExpired);
    final others =
        devicesRx.where((d) => d.deviceId != currentDeviceId).toList();
    for (final d in others) {
      final err = await revokeDevice(d.id);
      if (err != null) return err;
    }
    return null;
  }

  static Future<({String? code, SyncError? error})> createQrLoginCode() async {
    try {
      final pb = _ensureClient();
      final code = _generateId(6).toUpperCase();
      final expires = DateTime.now()
          .toUtc()
          .add(const Duration(minutes: 2))
          .toIso8601String();
      await pb.collection('device_login_requests').create(body: {
        'code': code,
        'status': 'pending',
        'device_id': currentDeviceId,
        'device_name': await _deviceName(),
        'platform': _platformLabel,
        'expires_at': expires,
      });
      return (code: code, error: null);
    } catch (e) {
      return (code: null, error: SyncError.fromException(e));
    }
  }

  static Future<SyncError?> watchQrLoginCode(
    String code,
    void Function(String token) onApproved,
  ) async {
    try {
      final pb = _ensureClient();
      await pb.collection('device_login_requests').subscribe('*', (e) async {
        final rec = e.record;
        if (rec == null || rec.getStringValue('code') != code) return;
        if (rec.getStringValue('status') == 'approved') {
          final token = rec.getStringValue('approved_token');
          if (token.isNotEmpty) {
            await pb.collection('device_login_requests').unsubscribe('*');
            onApproved(token);
          }
        }
      });
      return null;
    } catch (e) {
      return SyncError.fromException(e);
    }
  }

  static Future<void> stopWatchingQrLoginCode() async {
    try {
      await _client?.collection('device_login_requests').unsubscribe('*');
    } catch (_) {}
  }

  static Future<SyncError?> approveQrLogin(String code) async {
    if (!isSignedIn) return const SyncError(SyncErrorKind.sessionExpired);
    try {
      final pb = _ensureClient();
      await pb.send(
        '/api/anymex/qr/approve',
        method: 'POST',
        body: {'code': code.trim().toUpperCase()},
      );
      return null;
    } on ClientException catch (e) {
      return SyncError.fromClientException(e);
    } catch (e) {
      return SyncError.fromException(e);
    }
  }

  static Future<void> enqueueProfileUpsert(UserProfile profile) async {
    if (!isSignedIn || !profile.syncProfilesEnabled) return;
    final entry = SyncOutboxEntry(
      collection: 'profiles',
      profileIndex: profile.id,
      recordKey: '${profile.id}',
      op: 'upsert',
      updatedAt: DateTime.now().toUtc().toIso8601String(),
      payload: {
        'profile_index': profile.id,
        'name': profile.name,
        'avatar_color_hex': profile.avatarColorHex,
        'avatar_url': profile.avatarUrl,
        'pin_salt': profile.pinSalt,
        'pin_hash': profile.pinHash,
        'deleted': false,
      },
    );
    await _enqueue(entry);
  }

  static Future<void> enqueueProfileDelete(int profileId) async {
    if (!isSignedIn) return;
    final entry = SyncOutboxEntry(
      collection: 'profiles',
      profileIndex: profileId,
      recordKey: '$profileId',
      op: 'delete',
      updatedAt: DateTime.now().toUtc().toIso8601String(),
      payload: {
        'profile_index': profileId,
        'deleted': true,
      },
    );
    await _enqueue(entry);
  }

  static Future<void> enqueueWatchProgressUpsert(OfflineMedia media) async {
    if (!isSignedIn) return;
    final profile = ProfileService.activeProfile;
    if (!profile.syncProgressEnabled) return;
    final key =
        '${media.serviceIndex ?? 0}:${media.mediaTypeIndex ?? 0}:${media.mediaId ?? ''}';
    if (key.endsWith(':')) return;
    await _enqueue(
      SyncOutboxEntry(
        collection: 'watch_progress',
        profileIndex: profile.id,
        recordKey: key,
        op: 'upsert',
        updatedAt: DateTime.now().toUtc().toIso8601String(),
        payload: {
          'media_key': key,
          'progress_json': media.toJson(),
          'deleted': false,
        },
      ),
    );
  }

  static Future<void> enqueueCustomListUpsert(CustomList list) async {
    if (!isSignedIn) return;
    final profile = ProfileService.activeProfile;
    if (!profile.syncListsEnabled) return;
    final name = (list.listName ?? 'Default').trim();
    final key = '${list.mediaTypeIndex}:$name';
    await _enqueue(
      SyncOutboxEntry(
        collection: 'custom_lists',
        profileIndex: profile.id,
        recordKey: key,
        op: 'upsert',
        updatedAt: DateTime.now().toUtc().toIso8601String(),
        payload: {
          'list_key': key,
          'data_json': list.toJson(),
          'deleted': false,
        },
      ),
    );
  }

  static Future<void> enqueueAllLocalDataForProfile(int profileId) async {
    if (!isSignedIn) return;
    final profile = ProfileService.profiles.firstWhereOrNull(
      (p) => p.id == profileId,
    );
    if (profile == null) return;
    final now = DateTime.now().toUtc().toIso8601String();

    if (profile.syncSettingsEnabled) {
      final kvs = await isar.collection<KeyValue>().where().findAll();
      for (final kv in kvs) {
        if (!SyncConflictResolver.shouldSyncSettingKey(
          kv.key,
          allowSecrets: profile.syncSecretsEnabled,
        )) {
          continue;
        }
        await _enqueue(
          SyncOutboxEntry(
            collection: 'profile_settings',
            profileIndex: profileId,
            recordKey: kv.key,
            op: 'upsert',
            updatedAt: now,
            payload: {
              'setting_key': kv.key,
              'value_json': {'value': kv.value},
            },
          ),
          triggerSync: false,
        );
      }
    }

    if (profile.syncProgressEnabled) {
      final items = await isar.collection<OfflineMedia>().where().findAll();
      for (final media in items) {
        if (media.mediaId == null || media.mediaId!.isEmpty) continue;
        final key =
            '${media.serviceIndex ?? 0}:${media.mediaTypeIndex ?? 0}:${media.mediaId}';
        await _enqueue(
          SyncOutboxEntry(
            collection: 'watch_progress',
            profileIndex: profileId,
            recordKey: key,
            op: 'upsert',
            updatedAt: now,
            payload: {
              'media_key': key,
              'progress_json': media.toJson(),
              'deleted': false,
            },
          ),
          triggerSync: false,
        );
      }
    }

    if (profile.syncListsEnabled) {
      final lists = await isar.collection<CustomList>().where().findAll();
      for (final list in lists) {
        final name = (list.listName ?? 'Default').trim();
        final key = '${list.mediaTypeIndex}:$name';
        await _enqueue(
          SyncOutboxEntry(
            collection: 'custom_lists',
            profileIndex: profileId,
            recordKey: key,
            op: 'upsert',
            updatedAt: now,
            payload: {
              'list_key': key,
              'data_json': list.toJson(),
              'deleted': false,
            },
          ),
          triggerSync: false,
        );
      }
    }

    if (profile.syncStatsEnabled) {
      final daily = await isar.collection<DailyActivity>().where().findAll();
      for (final d in daily) {
        final dateStr = d.date.toUtc().toIso8601String().split('T').first;
        final key = 'daily:$dateStr';
        await _enqueue(
          SyncOutboxEntry(
            collection: 'profile_stats',
            profileIndex: profileId,
            recordKey: key,
            op: 'upsert',
            updatedAt: now,
            payload: {
              'stat_key': key,
              'data_json': {
                'date': d.date.toUtc().toIso8601String(),
                'watchTimeMinutes': d.watchTimeMinutes,
                'readTimeMinutes': d.readTimeMinutes,
                'episodesWatched': d.episodesWatched,
                'chaptersRead': d.chaptersRead,
                'activeMediaIds': d.activeMediaIds,
              },
              'deleted': false,
            },
          ),
          triggerSync: false,
        );
      }
      final stats = await isar.collection<MediaStats>().where().findAll();
      for (final s in stats) {
        final key = 'media:${s.mediaId}';
        await _enqueue(
          SyncOutboxEntry(
            collection: 'profile_stats',
            profileIndex: profileId,
            recordKey: key,
            op: 'upsert',
            updatedAt: now,
            payload: {
              'stat_key': key,
              'data_json': {
                'mediaId': s.mediaId,
                'title': s.title,
                'type': s.type,
                'poster': s.poster,
                'cover': s.cover,
                'totalTimeMinutes': s.totalTimeMinutes,
                'totalUnitsConsumed': s.totalUnitsConsumed,
                'interactionCount': s.interactionCount,
                'lastInteracted': s.lastInteracted.toUtc().toIso8601String(),
              },
              'deleted': false,
            },
          ),
          triggerSync: false,
        );
      }
    }
  }

  static Future<void> _initialSyncAfterSignIn() async {
    await syncNow();
    if (!isSignedIn) return;
    if (!ProfileService.onboardingCompleted) {
      await ProfileService.completeOnboarding();
    }
    await _enqueueAllLocalProfiles();
    await enqueueAllLocalDataForProfile(ProfileService.activeProfileId);
    await syncNow();
  }

  static Future<void> prepareForHandoff() async {
    lastSyncAtRx.value = null;
    _pendingSettings.clear();
    await _saveState();
  }

  static Future<void> enqueueAllLocalProfiles() => _enqueueAllLocalProfiles();

  static Future<void> _enqueueAllLocalProfiles() async {
    for (final p in ProfileService.profiles) {
      await enqueueProfileUpsert(p);
    }
  }

  static Future<void> _enqueue(
    SyncOutboxEntry entry, {
    bool triggerSync = true,
  }) async {
    if (!SyncCoordinator.isOurCloudActive) return;
    final merged = SyncConflictResolver.coalesceOutbox(_outbox, entry);
    _outbox
      ..clear()
      ..addAll(merged);
    pendingCountRx.value = _outbox.length;
    await _saveOutbox();
    if (triggerSync && autoSyncRx.value) {
      unawaited(syncNow());
    }
  }

  static Future<void> syncNow() async {
    if (!SyncCoordinator.isOurCloudActive || !isSignedIn || _isSyncing) return;
    _isSyncing = true;
    statusRx.value = SyncConnectionState.syncing;
    try {
      await registerCurrentDevice();
      if (!isSignedIn) return;
      await _pullProfilesDelta();
      await _pullSettingsDelta();
      await _pullWatchProgressDelta();
      await _pullCustomListsDelta();
      await _pullStatsDelta();
      await _pushOutbox();
      await loadDevices();
      lastSyncAtRx.value = DateTime.now().toUtc().toIso8601String();
      lastErrorRx.value = null;
      _retryAttempt = 0;
      _retryTimer?.cancel();
      statusRx.value = SyncConnectionState.synced;
      await _saveState();
      await _ensureRealtimeSubscribed();
    } catch (e) {
      lastErrorRx.value = e.toString();
      statusRx.value = SyncConnectionState.offline;
      _scheduleRetry();
    } finally {
      _isSyncing = false;
    }
  }

  static String _deltaFilter(String uid, {int? profileId}) {
    final last = lastSyncAtRx.value;
    final parts = <String>['user = "$uid"'];
    if (profileId != null) {
      parts.add('profile_index = $profileId');
    }
    if (last != null && last.isNotEmpty) {
      parts.add('updated_at > "$last"');
    }
    return parts.join(' && ');
  }

  static Future<void> _pullProfilesDelta() async {
    final pb = _ensureClient();
    final records = await pb
        .collection('profiles')
        .getFullList(filter: _deltaFilter(userIdRx.value!));
    for (final rec in records) {
      await _applyRemoteProfile(rec);
    }
  }

  static Future<void> _pullSettingsDelta() async {
    final profile = ProfileService.activeProfile;
    if (!profile.syncSettingsEnabled) return;
    final pb = _ensureClient();
    final records = await pb.collection('profile_settings').getFullList(
          filter: _deltaFilter(userIdRx.value!, profileId: profile.id),
        );
    for (final rec in records) {
      await _applyRemoteSetting(rec, profile);
    }
  }

  static Future<void> _pullWatchProgressDelta() async {
    final profile = ProfileService.activeProfile;
    if (!profile.syncProgressEnabled) return;
    final pb = _ensureClient();
    final records = await pb.collection('watch_progress').getFullList(
          filter: _deltaFilter(userIdRx.value!, profileId: profile.id),
        );
    for (final rec in records) {
      await _applyRemoteWatchProgress(rec);
    }
  }

  static Future<void> _pullCustomListsDelta() async {
    final profile = ProfileService.activeProfile;
    if (!profile.syncListsEnabled) return;
    final pb = _ensureClient();
    final records = await pb.collection('custom_lists').getFullList(
          filter: _deltaFilter(userIdRx.value!, profileId: profile.id),
        );
    for (final rec in records) {
      await _applyRemoteCustomList(rec);
    }
  }

  static Future<void> _pullStatsDelta() async {
    final profile = ProfileService.activeProfile;
    if (!profile.syncStatsEnabled) return;
    final pb = _ensureClient();
    final records = await pb.collection('profile_stats').getFullList(
          filter: _deltaFilter(userIdRx.value!, profileId: profile.id),
        );
    for (final rec in records) {
      await _applyRemoteStat(rec);
    }
  }

  static Future<void> _applyRemoteProfile(RecordModel rec) async {
    final profileIndex = rec.getIntValue('profile_index');
    if (profileIndex < 1 || profileIndex > kMaxProfiles) return;
    final remoteUpdated = rec.getStringValue('updated_at');
    final pendingLocal = _outbox.firstWhereOrNull(
      (e) => e.collection == 'profiles' && e.profileIndex == profileIndex,
    );
    if (pendingLocal != null &&
        !SyncConflictResolver.shouldApplyRemote(
          localUpdatedAt: pendingLocal.updatedAt,
          remoteUpdatedAt: remoteUpdated,
        )) {
      return;
    }

    if (rec.getBoolValue('deleted')) {
      if (profileIndex != 1) {
        await ProfileService.deleteProfile(profileIndex, fromSync: true);
      }
      return;
    }

    final existing = ProfileService.profiles.firstWhereOrNull(
      (p) => p.id == profileIndex,
    );
    final rawAvatar = rec.getStringValue('avatar_url');
    final rawSalt = rec.getStringValue('pin_salt');
    final rawHash = rec.getStringValue('pin_hash');

    final merged = UserProfile(
      id: profileIndex,
      name: rec.getStringValue('name').isNotEmpty
          ? rec.getStringValue('name')
          : 'Profile $profileIndex',
      avatarColorHex: rec.getStringValue('avatar_color_hex').isNotEmpty
          ? rec.getStringValue('avatar_color_hex')
          : '#1E88E5',
      avatarUrl: rawAvatar.isNotEmpty ? rawAvatar : null,
      localAvatarPath: existing?.localAvatarPath,
      pinSalt: rawSalt.isNotEmpty ? rawSalt : null,
      pinHash: rawHash.isNotEmpty ? rawHash : null,
      createdAt:
          existing?.createdAt ?? DateTime.now().toUtc().toIso8601String(),
    );
    await ProfileService.upsertFromSync(merged);
  }

  static Future<void> _applyRemoteSetting(
    RecordModel rec,
    UserProfile profile,
  ) async {
    final key = rec.getStringValue('setting_key');
    if (key.isEmpty) return;
    if (!SyncConflictResolver.shouldSyncSettingKey(
      key,
      allowSecrets: profile.syncSecretsEnabled,
    )) {
      return;
    }
    final pendingLocal = _outbox.firstWhereOrNull(
      (e) =>
          e.collection == 'profile_settings' &&
          e.profileIndex == profile.id &&
          e.recordKey == key,
    );
    if (pendingLocal != null &&
        !SyncConflictResolver.shouldApplyRemote(
          localUpdatedAt: pendingLocal.updatedAt,
          remoteUpdatedAt: rec.getStringValue('updated_at'),
        )) {
      return;
    }
    final rawMap = rec.data['value_json'];
    final encoded = rawMap is Map ? rawMap['value'] as String? : null;
    await KvHelper.setRawFromSync(key, encoded);
  }

  static Future<void> _applyRemoteWatchProgress(RecordModel rec) async {
    final profileId = rec.getIntValue('profile_index');
    if (profileId != ProfileService.activeProfileId) return;
    final key = rec.getStringValue('media_key');
    final raw = rec.data['progress_json'];
    if (raw is! Map) return;
    final map = Map<String, dynamic>.from(raw);
    final media = OfflineMedia.fromJson(map);
    if (media.mediaId == null || media.mediaId!.isEmpty) return;

    final col = isar.collection<OfflineMedia>();
    final existing = await col
        .filter()
        .mediaIdEqualTo(media.mediaId)
        .and()
        .mediaTypeIndexEqualTo(media.mediaTypeIndex)
        .findFirst();

    if (rec.getBoolValue('deleted')) {
      if (existing != null) {
        await isar.writeTxn(() async => col.delete(existing.id));
      }
      return;
    }

    final pendingLocal = _outbox.firstWhereOrNull(
      (e) =>
          e.collection == 'watch_progress' &&
          e.profileIndex == profileId &&
          e.recordKey == key,
    );
    if (pendingLocal != null &&
        !SyncConflictResolver.shouldApplyRemote(
          localUpdatedAt: pendingLocal.updatedAt,
          remoteUpdatedAt: rec.getStringValue('updated_at'),
        )) {
      return;
    }

    if (existing != null) {
      media.id = existing.id;
    }
    await isar.writeTxn(() async => col.put(media));
  }

  static Future<void> _applyRemoteCustomList(RecordModel rec) async {
    final profileId = rec.getIntValue('profile_index');
    if (profileId != ProfileService.activeProfileId) return;
    final raw = rec.data['data_json'];
    if (raw is! Map) return;
    final list = CustomList.fromJson(Map<String, dynamic>.from(raw));
    final col = isar.collection<CustomList>();
    final existing = await col
        .filter()
        .listNameEqualTo(list.listName)
        .and()
        .mediaTypeIndexEqualTo(list.mediaTypeIndex)
        .findFirst();

    if (rec.getBoolValue('deleted')) {
      if (existing != null) {
        await isar.writeTxn(() async => col.delete(existing.id));
      }
      return;
    }
    if (existing != null) {
      list.id = existing.id;
    }
    await isar.writeTxn(() async => col.put(list));
  }

  static Future<void> _applyRemoteStat(RecordModel rec) async {
    final profileId = rec.getIntValue('profile_index');
    if (profileId != ProfileService.activeProfileId) return;
    final statKey = rec.getStringValue('stat_key');
    final raw = rec.data['data_json'];
    if (raw is! Map) return;
    final remote = Map<String, dynamic>.from(raw);

    if (statKey.startsWith('daily:')) {
      final date = DateTime.tryParse((remote['date'] as String?) ?? '');
      if (date == null) return;
      final col = isar.collection<DailyActivity>();
      final existing = await col.filter().dateEqualTo(date).findFirst();
      final merged = existing == null
          ? remote
          : SyncConflictResolver.mergeDailyActivity(
              {
                'date': existing.date.toUtc().toIso8601String(),
                'watchTimeMinutes': existing.watchTimeMinutes,
                'readTimeMinutes': existing.readTimeMinutes,
                'episodesWatched': existing.episodesWatched,
                'chaptersRead': existing.chaptersRead,
                'activeMediaIds': existing.activeMediaIds,
              },
              remote,
            );
      final entity = DailyActivity()
        ..date = date
        ..watchTimeMinutes = (merged['watchTimeMinutes'] as num?)?.toInt() ?? 0
        ..readTimeMinutes = (merged['readTimeMinutes'] as num?)?.toInt() ?? 0
        ..episodesWatched = (merged['episodesWatched'] as num?)?.toInt() ?? 0
        ..chaptersRead = (merged['chaptersRead'] as num?)?.toInt() ?? 0
        ..activeMediaIds = (merged['activeMediaIds'] as List<dynamic>? ?? [])
            .map((e) => e.toString())
            .toList();
      if (existing != null) entity.id = existing.id;
      await isar.writeTxn(() async => col.put(entity));
    } else if (statKey.startsWith('media:')) {
      final mediaId = (remote['mediaId'] as String?) ?? '';
      if (mediaId.isEmpty) return;
      final col = isar.collection<MediaStats>();
      final existing = await col.filter().mediaIdEqualTo(mediaId).findFirst();
      final merged = existing == null
          ? remote
          : SyncConflictResolver.mergeMediaStats(
              {
                'mediaId': existing.mediaId,
                'title': existing.title,
                'type': existing.type,
                'poster': existing.poster,
                'cover': existing.cover,
                'totalTimeMinutes': existing.totalTimeMinutes,
                'totalUnitsConsumed': existing.totalUnitsConsumed,
                'interactionCount': existing.interactionCount,
                'lastInteracted':
                    existing.lastInteracted.toUtc().toIso8601String(),
              },
              remote,
            );
      final entity = MediaStats()
        ..mediaId = mediaId
        ..title = (merged['title'] as String?) ?? ''
        ..type = (merged['type'] as String?) ?? ''
        ..poster = merged['poster'] as String?
        ..cover = merged['cover'] as String?
        ..totalTimeMinutes = (merged['totalTimeMinutes'] as num?)?.toInt() ?? 0
        ..totalUnitsConsumed =
            (merged['totalUnitsConsumed'] as num?)?.toInt() ?? 0
        ..interactionCount = (merged['interactionCount'] as num?)?.toInt() ?? 0
        ..lastInteracted =
            DateTime.tryParse((merged['lastInteracted'] as String?) ?? '') ??
                DateTime.now().toUtc();
      if (existing != null) entity.id = existing.id;
      await isar.writeTxn(() async => col.put(entity));
    }
  }

  static Future<void> _pushOutbox() async {
    if (_outbox.isEmpty) return;
    final pb = _ensureClient();
    final uid = userIdRx.value!;
    final snapshot = List<SyncOutboxEntry>.from(_outbox);
    final sent = <String>{};

    for (final entry in snapshot) {
      final keyField = switch (entry.collection) {
        'profiles' => null,
        'profile_settings' => 'setting_key',
        'watch_progress' => 'media_key',
        'custom_lists' => 'list_key',
        'profile_stats' => 'stat_key',
        _ => null,
      };
      if (entry.collection != 'profiles' && keyField == null) {
        sent.add(entry.uniqueId);
        continue;
      }

      final filter = keyField == null
          ? 'user = "$uid" && profile_index = ${entry.profileIndex}'
          : 'user = "$uid" && profile_index = ${entry.profileIndex} && $keyField = "${entry.recordKey.replaceAll('"', '\\"')}"';

      final existing = await pb.collection(entry.collection).getList(
            page: 1,
            perPage: 1,
            filter: filter,
          );
      final body = <String, dynamic>{
        'user': uid,
        'profile_index': entry.profileIndex,
        'updated_at': entry.updatedAt,
        ...?entry.payload,
      };

      if (existing.items.isNotEmpty) {
        final remote = existing.items.first;
        final remoteUpdated = remote.getStringValue('updated_at');
        if (!SyncConflictResolver.shouldApplyRemote(
          localUpdatedAt: remoteUpdated,
          remoteUpdatedAt: entry.updatedAt,
        )) {
          sent.add(entry.uniqueId);
          continue;
        }
        await pb.collection(entry.collection).update(remote.id, body: body);
      } else if (entry.op == 'upsert') {
        await pb.collection(entry.collection).create(body: body);
      }
      sent.add(entry.uniqueId);
    }

    _outbox.removeWhere((e) => sent.contains(e.uniqueId));
    pendingCountRx.value = _outbox.length;
    await _saveOutbox();
  }

  static Future<void> _ensureRealtimeSubscribed() async {
    if (_subscribed || !isSignedIn || !SyncCoordinator.isOurCloudActive) return;
    final pb = _ensureClient();
    _subscribed = true;

    await pb.collection('profiles').subscribe('*', (e) async {
      final rec = e.record;
      if (rec == null || rec.getStringValue('user') != userIdRx.value) return;
      if (e.action == 'delete') {
        final idx = rec.getIntValue('profile_index');
        if (idx > 1) {
          await ProfileService.deleteProfile(idx, fromSync: true);
        }
        return;
      }
      await _applyRemoteProfile(rec);
    });

    await pb.collection('profile_settings').subscribe('*', (e) async {
      final rec = e.record;
      if (rec == null || rec.getStringValue('user') != userIdRx.value) return;
      final profile = ProfileService.activeProfile;
      if (!profile.syncSettingsEnabled ||
          rec.getIntValue('profile_index') != profile.id) {
        return;
      }
      await _applyRemoteSetting(rec, profile);
    });

    await pb.collection('watch_progress').subscribe('*', (e) async {
      final rec = e.record;
      if (rec == null || rec.getStringValue('user') != userIdRx.value) return;
      if (!ProfileService.activeProfile.syncProgressEnabled) return;
      await _applyRemoteWatchProgress(rec);
    });

    await pb.collection('custom_lists').subscribe('*', (e) async {
      final rec = e.record;
      if (rec == null || rec.getStringValue('user') != userIdRx.value) return;
      if (!ProfileService.activeProfile.syncListsEnabled) return;
      await _applyRemoteCustomList(rec);
    });

    await pb.collection('profile_stats').subscribe('*', (e) async {
      final rec = e.record;
      if (rec == null || rec.getStringValue('user') != userIdRx.value) return;
      if (!ProfileService.activeProfile.syncStatsEnabled) return;
      await _applyRemoteStat(rec);
    });

    await pb.collection('user_devices').subscribe('*', (e) async {
      final rec = e.record;
      if (rec == null || rec.getStringValue('user') != userIdRx.value) return;
      if (rec.getStringValue('device_id') == currentDeviceId &&
          rec.getBoolValue('revoked')) {
        await signOut();
        return;
      }
      unawaited(loadDevices());
    });
  }

  static Future<void> _unsubscribeRealtime() async {
    if (!_subscribed) return;
    _subscribed = false;
    for (final col in _syncedCollections) {
      try {
        await _client?.collection(col).unsubscribe('*');
      } catch (_) {}
    }
  }

  static Future<String> exportBackupJson() async {
    final kvs = await isar.collection<KeyValue>().where().findAll();
    final media = await isar.collection<OfflineMedia>().where().findAll();
    final lists = await isar.collection<CustomList>().where().findAll();
    return jsonEncode({
      'version': 1,
      'exportedAt': DateTime.now().toUtc().toIso8601String(),
      'profiles': ProfileService.profiles.map((p) => p.toJson()).toList(),
      'settings': kvs.map((k) => {'key': k.key, 'value': k.value}).toList(),
      'watchProgress': media.map((m) => m.toJson()).toList(),
      'customLists': lists.map((l) => l.toJson()).toList(),
    });
  }

  static Future<void> importBackupJson(String raw) async {
    final map = jsonDecode(raw) as Map<String, dynamic>;
    final profList = map['profiles'] as List<dynamic>? ?? [];
    for (final item in profList.whereType<Map>()) {
      await ProfileService.upsertFromSync(
        UserProfile.fromJson(Map<String, dynamic>.from(item)),
      );
    }
    final settings = map['settings'] as List<dynamic>? ?? [];
    for (final s in settings.whereType<Map>()) {
      final key = s['key'] as String?;
      if (key != null && key.isNotEmpty) {
        await KvHelper.setRawFromSync(key, s['value'] as String?);
      }
    }
    final mediaList = map['watchProgress'] as List<dynamic>? ?? [];
    for (final m in mediaList.whereType<Map>()) {
      final obj = OfflineMedia.fromJson(Map<String, dynamic>.from(m));
      if (obj.mediaId == null || obj.mediaId!.isEmpty) continue;
      final existing = await isar
          .collection<OfflineMedia>()
          .filter()
          .mediaIdEqualTo(obj.mediaId)
          .and()
          .mediaTypeIndexEqualTo(obj.mediaTypeIndex)
          .findFirst();
      if (existing != null) obj.id = existing.id;
      await isar.writeTxn(() async => isar.collection<OfflineMedia>().put(obj));
    }
    final customLists = map['customLists'] as List<dynamic>? ?? [];
    for (final l in customLists.whereType<Map>()) {
      final obj = CustomList.fromJson(Map<String, dynamic>.from(l));
      final existing = await isar
          .collection<CustomList>()
          .filter()
          .listNameEqualTo(obj.listName)
          .and()
          .mediaTypeIndexEqualTo(obj.mediaTypeIndex)
          .findFirst();
      if (existing != null) obj.id = existing.id;
      await isar.writeTxn(() async => isar.collection<CustomList>().put(obj));
    }
  }

  static void _scheduleRetry() {
    _retryTimer?.cancel();
    final idx = _retryAttempt.clamp(0, _backoffSeconds.length - 1);
    final delay = Duration(seconds: _backoffSeconds[idx]);
    _retryAttempt++;
    _retryTimer = Timer(delay, () {
      if (isSignedIn && SyncCoordinator.isOurCloudActive) {
        unawaited(syncNow());
      }
    });
  }
}
