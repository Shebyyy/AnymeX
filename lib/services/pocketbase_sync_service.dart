import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:anymex/database/database.dart';
import 'package:anymex/models/profile/user_profile.dart';
import 'package:anymex/services/profile_service.dart';
import 'package:get/get.dart';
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

class SyncConflictResolver {
  SyncConflictResolver._();

  static const List<String> _secretFragments = [
    'authtoken',
    'refreshtoken',
    'sessionid',
    'password',
    'secret',
    'apikey',
    'access_token',
    'refresh_token',
    'discordtoken',
  ];

  static bool isSecretSettingKey(String key) {
    final lower = key.toLowerCase();
    return _secretFragments.any(lower.contains);
  }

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

  static final Rx<SyncConnectionState> statusRx =
      SyncConnectionState.signedOut.obs;
  static final RxString serverUrlRx = defaultServerUrl.obs;
  static final RxnString userEmailRx = RxnString();
  static final RxnString userIdRx = RxnString();
  static final RxnString lastSyncAtRx = RxnString();
  static final RxnString lastErrorRx = RxnString();
  static final RxInt pendingCountRx = 0.obs;

  static Directory? _dbDir;
  static PocketBase? _client;
  static final List<SyncOutboxEntry> _outbox = [];
  static bool _initialized = false;
  static bool _isSyncing = false;
  static bool _subscribed = false;
  static Timer? _retryTimer;
  static int _retryAttempt = 0;

  static bool get isSignedIn =>
      userIdRx.value != null &&
      userIdRx.value!.isNotEmpty &&
      _client != null &&
      _client!.authStore.isValid;

  static Future<File> _file(String name) async {
    _dbDir ??= await Database().getDatabaseDirectory();
    return File(path.join(_dbDir!.path, name));
  }

  static Future<void> init() async {
    if (_initialized) return;
    _initialized = true;
    await _loadState();
    await _loadOutbox();
    if (isSignedIn) {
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
      if (!await f.exists()) return;
      final map = jsonDecode(await f.readAsString()) as Map<String, dynamic>;
      final savedUrl = _normalizeUrl(
        (map['serverUrl'] as String?) ?? defaultServerUrl,
      );
      serverUrlRx.value = savedUrl;
      lastSyncAtRx.value = map['lastSyncAt'] as String?;
      final token = map['token'] as String?;
      final recordJson = map['record'];
      final pb = _ensureClient(url: savedUrl);
      if (token != null && token.isNotEmpty && recordJson is Map) {
        final rec = RecordModel.fromJson(
          Map<String, dynamic>.from(recordJson),
        );
        pb.authStore.save(token, rec);
        userIdRx.value = rec.id;
        userEmailRx.value = rec.getStringValue('email');
        statusRx.value = SyncConnectionState.synced;
      } else {
        statusRx.value = SyncConnectionState.signedOut;
      }
    } catch (_) {}
  }

  static Future<void> _saveState() async {
    try {
      final f = await _file(_stateFileName);
      final rec = _client?.authStore.record;
      final payload = jsonEncode({
        'serverUrl': serverUrlRx.value,
        'lastSyncAt': lastSyncAtRx.value,
        'token': _client?.authStore.token,
        'record': rec?.toJson(),
      });
      final tmp = File('${f.path}.tmp');
      await tmp.writeAsString(payload, flush: true);
      await tmp.rename(f.path);
    } catch (_) {}
  }

  static Future<void> _loadOutbox() async {
    try {
      final f = await _file(_outboxFileName);
      if (!await f.exists()) return;
      final list = jsonDecode(await f.readAsString()) as List<dynamic>;
      _outbox
        ..clear()
        ..addAll(
          list
              .whereType<Map>()
              .map((e) => SyncOutboxEntry.fromJson(Map<String, dynamic>.from(e))),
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

  static Future<void> setCustomServerUrl(String url) async {
    final normalized = _normalizeUrl(url);
    if (normalized == serverUrlRx.value) return;
    await _unsubscribeRealtime();
    serverUrlRx.value = normalized;
    _client = PocketBase(normalized);
    userIdRx.value = null;
    userEmailRx.value = null;
    lastSyncAtRx.value = null;
    statusRx.value = SyncConnectionState.signedOut;
    await _saveState();
  }

  static Future<String?> signUp({
    required String email,
    required String password,
    required String passwordConfirm,
  }) async {
    try {
      final pb = _ensureClient();
      await pb.collection('users').create(body: {
        'email': email.trim(),
        'password': password,
        'passwordConfirm': passwordConfirm,
      });
      return await signIn(email: email, password: password);
    } on ClientException catch (e) {
      return _extractError(e);
    } catch (e) {
      return e.toString();
    }
  }

  static Future<String?> signIn({
    required String email,
    required String password,
  }) async {
    try {
      final pb = _ensureClient();
      final auth = await pb.collection('users').authWithPassword(
            email.trim(),
            password,
          );
      userIdRx.value = auth.record.id;
      userEmailRx.value = auth.record.getStringValue('email');
      lastErrorRx.value = null;
      statusRx.value = SyncConnectionState.synced;
      await _saveState();
      await _enqueueAllLocalProfiles();
      unawaited(syncNow());
      return null;
    } on ClientException catch (e) {
      return _extractError(e);
    } catch (e) {
      return e.toString();
    }
  }

  static Future<String?> requestPasswordReset(String email) async {
    try {
      final pb = _ensureClient();
      await pb.collection('users').requestPasswordReset(email.trim());
      return null;
    } on ClientException catch (e) {
      return _extractError(e);
    } catch (e) {
      return e.toString();
    }
  }

  static Future<void> signOut() async {
    _retryTimer?.cancel();
    _retryTimer = null;
    _retryAttempt = 0;
    await _unsubscribeRealtime();
    _client?.authStore.clear();
    userIdRx.value = null;
    userEmailRx.value = null;
    lastSyncAtRx.value = null;
    lastErrorRx.value = null;
    _outbox.clear();
    pendingCountRx.value = 0;
    statusRx.value = SyncConnectionState.signedOut;
    await _saveState();
    await _saveOutbox();
  }

  static Future<void> enqueueProfileUpsert(UserProfile profile) async {
    if (!isSignedIn) return;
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

  static Future<void> _enqueueAllLocalProfiles() async {
    for (final p in ProfileService.profiles) {
      await enqueueProfileUpsert(p);
    }
  }

  static Future<void> _enqueue(SyncOutboxEntry entry) async {
    final merged = SyncConflictResolver.coalesceOutbox(_outbox, entry);
    _outbox
      ..clear()
      ..addAll(merged);
    pendingCountRx.value = _outbox.length;
    await _saveOutbox();
    unawaited(syncNow());
  }

  static Future<void> syncNow() async {
    if (!isSignedIn || _isSyncing) return;
    _isSyncing = true;
    statusRx.value = SyncConnectionState.syncing;
    try {
      await _pullProfilesDelta();
      await _pushOutbox();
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

  static Future<void> _pullProfilesDelta() async {
    final pb = _ensureClient();
    final uid = userIdRx.value!;
    final last = lastSyncAtRx.value;
    final filter = last != null && last.isNotEmpty
        ? 'user = "$uid" && updated_at > "$last"'
        : 'user = "$uid"';
    final records = await pb.collection('profiles').getFullList(filter: filter);
    for (final rec in records) {
      await _applyRemoteProfile(rec);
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

    final deleted = rec.getBoolValue('deleted');
    if (deleted) {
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
      createdAt: existing?.createdAt ?? DateTime.now().toUtc().toIso8601String(),
    );
    await ProfileService.upsertFromSync(merged);
  }

  static Future<void> _pushOutbox() async {
    if (_outbox.isEmpty) return;
    final pb = _ensureClient();
    final uid = userIdRx.value!;
    final snapshot = List<SyncOutboxEntry>.from(_outbox);
    final sent = <String>{};

    for (final entry in snapshot) {
      if (entry.collection == 'profiles') {
        final filter = 'user = "$uid" && profile_index = ${entry.profileIndex}';
        final existing = await pb.collection('profiles').getList(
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
          await pb.collection('profiles').update(remote.id, body: body);
        } else if (entry.op == 'upsert') {
          await pb.collection('profiles').create(body: body);
        }
        sent.add(entry.uniqueId);
      } else {
        sent.add(entry.uniqueId);
      }
    }

    _outbox.removeWhere((e) => sent.contains(e.uniqueId));
    pendingCountRx.value = _outbox.length;
    await _saveOutbox();
  }

  static Future<void> _ensureRealtimeSubscribed() async {
    if (_subscribed || !isSignedIn) return;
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
  }

  static Future<void> _unsubscribeRealtime() async {
    if (!_subscribed) return;
    _subscribed = false;
    try {
      await _client?.collection('profiles').unsubscribe('*');
    } catch (_) {}
  }

  static void _scheduleRetry() {
    _retryTimer?.cancel();
    final idx = _retryAttempt.clamp(0, _backoffSeconds.length - 1);
    final delay = Duration(seconds: _backoffSeconds[idx]);
    _retryAttempt++;
    _retryTimer = Timer(delay, () {
      if (isSignedIn) unawaited(syncNow());
    });
  }

  static String _extractError(ClientException e) {
    final msg = e.response['message'];
    if (msg is String && msg.isNotEmpty) return msg;
    return e.originalError?.toString() ?? 'Request failed';
  }
}
