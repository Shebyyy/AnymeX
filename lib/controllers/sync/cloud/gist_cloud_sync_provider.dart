import 'package:anymex/controllers/sync/gist_sync_service.dart';
import 'package:anymex/database/data_keys/keys.dart';
import 'package:anymex/services/sync_error.dart';
import 'package:anymex/utils/logger.dart';
import 'cloud_sync_provider.dart';

class GistCloudSyncProvider implements CloudSyncProvider {
  GistCloudSyncProvider({this.profileId = 1});

  final GistSyncService _service = GistSyncService();
  final int profileId;

  @override
  String get id => 'gist';

  @override
  String get displayName => 'GitHub Gist';

  void _ensureToken() {
    final token = SyncKeys.gistGithubToken.get<String>('');
    if (token.isNotEmpty) {
      _service.setToken(token);
    }
  }

  Map<String, dynamic> _extractProgress(Map<String, dynamic> raw) {
    if (raw['progress'] is Map) {
      return Map<String, dynamic>.from(raw['progress'] as Map);
    }
    const metaKeys = {
      'schemaVersion',
      'lastUpdated',
      'library',
      'settings',
      'sourceMappings',
      'stats',
      'profiles',
      'activeProfileId',
      'profileData',
    };
    final progressMap = <String, dynamic>{};
    for (final entry in raw.entries) {
      if (!metaKeys.contains(entry.key) && entry.value is Map) {
        progressMap[entry.key] = entry.value;
      }
    }
    return progressMap;
  }

  Map<String, dynamic> _emptySections() => {
        'anime': [],
        'manga': [],
        'novel': [],
        'customLists': [],
        'settings': [],
        'sourceMappings': [],
        'dailyActivities': [],
        'mediaStats': [],
      };

  Map<String, dynamic> _flattenProfileEntry(Map<String, dynamic> entry) {
    final library = (entry['library'] as Map?) ?? const {};
    final stats = (entry['stats'] as Map?) ?? const {};
    return {
      'anime': entry['anime'] ?? library['anime'] ?? [],
      'manga': entry['manga'] ?? library['manga'] ?? [],
      'novel': entry['novel'] ?? library['novel'] ?? [],
      'customLists': entry['customLists'] ?? library['customLists'] ?? [],
      'settings': entry['settings'] ?? [],
      'sourceMappings': entry['sourceMappings'] ?? [],
      'dailyActivities':
          entry['dailyActivities'] ?? stats['dailyActivities'] ?? [],
      'mediaStats': entry['mediaStats'] ?? stats['mediaStats'] ?? [],
      'progress': entry['progress'] ?? {},
    };
  }

  Map<String, dynamic> _sectionPayload(
    Map<String, dynamic> data,
    Map<String, dynamic> progressMap,
  ) {
    return {
      'library': {
        'anime': data['anime'] ?? [],
        'manga': data['manga'] ?? [],
        'novel': data['novel'] ?? [],
        'customLists': data['customLists'] ?? [],
      },
      'settings': data['settings'] ?? [],
      'sourceMappings': data['sourceMappings'] ?? [],
      'stats': {
        'dailyActivities': data['dailyActivities'] ?? [],
        'mediaStats': data['mediaStats'] ?? [],
      },
      'progress': progressMap,
    };
  }

  @override
  Future<bool> testConnection() async {
    _ensureToken();
    if (!_service.isReady) return false;
    try {
      return await _service.hasSyncGist();
    } catch (e) {
      Logger.e('GistCloudSyncProvider testConnection: $e');
      return false;
    }
  }

  @override
  Future<void> uploadData(Map<String, dynamic> data) async {
    _ensureToken();
    if (!_service.isReady) {
      throw const SyncError(SyncErrorKind.externalAuthFailed);
    }

    final raw = await _service.downloadRaw();
    final progressMap = _extractProgress(raw);

    final profileData = <String, dynamic>{};
    if (raw['profileData'] is Map) {
      profileData.addAll(Map<String, dynamic>.from(raw['profileData'] as Map));
    } else if (profileId == 1 &&
        (raw['library'] is Map || raw['schemaVersion'] != null)) {
      profileData['1'] = _sectionPayload(
        _flattenProfileEntry(raw),
        progressMap,
      );
    }
    profileData['$profileId'] = _sectionPayload(data, progressMap);

    final profiles = raw['profiles'] is List ? raw['profiles'] : <dynamic>[];

    final updated = <String, dynamic>{
      ...raw,
      'schemaVersion': 3,
      'lastUpdated': DateTime.now().millisecondsSinceEpoch,
      'activeProfileId': profileId,
      'profiles': profiles,
      'profileData': profileData,
      'progress': progressMap,
    };

    await _service.uploadRaw(updated);
  }

  @override
  Future<Map<String, dynamic>?> downloadData() async {
    _ensureToken();
    if (!_service.isReady) return null;

    final raw = await _service.downloadRaw();
    if (raw.isEmpty) return null;

    if ((raw['schemaVersion'] as num?)?.toInt() == 3 ||
        raw['profileData'] is Map) {
      final profileData = raw['profileData'] as Map?;
      final entry = profileData?['$profileId'];
      if (entry is! Map) return null;
      final flat = _flattenProfileEntry(Map<String, dynamic>.from(entry));
      return {
        'schemaVersion': 3,
        ...flat,
        'progress':
            flat['progress'] is Map && (flat['progress'] as Map).isNotEmpty
                ? flat['progress']
                : _extractProgress(raw),
      };
    }

    if (profileId != 1) return null;

    if (raw['library'] is Map || raw['schemaVersion'] != null) {
      return {
        'schemaVersion': raw['schemaVersion'] ?? 2,
        ..._flattenProfileEntry(raw),
        'progress': raw['progress'] ?? {},
      };
    }

    return {
      'schemaVersion': 1,
      ..._emptySections(),
      'progress': _extractProgress(raw),
    };
  }

  @override
  Future<CloudFileMetadata?> getMetadata() async {
    _ensureToken();
    if (!_service.isReady) return null;

    final lastVer = CloudSyncKeys.lastRemoteVersion.get<String>('');
    final etagMarker = lastVer.indexOf('|etag:');
    final knownEtag =
        etagMarker != -1 ? lastVer.substring(etagMarker + 6) : null;
    final meta = await _service.fetchMetadata(knownEtag: knownEtag);
    if (meta == null) return null;

    return CloudFileMetadata(
      name: 'anymex_progress.json',
      sizeBytes: meta.sizeBytes,
      modifiedTime:
          meta.updatedAt == null ? null : DateTime.tryParse(meta.updatedAt!),
      etag: meta.etag,
    );
  }

  @override
  Future<void> uploadManifest(Map<String, dynamic> manifest) async {
    _ensureToken();
    if (!_service.isReady) return;

    final raw = await _service.downloadRaw();
    raw['profiles'] = manifest['profiles'] ?? <dynamic>[];
    raw['activeProfileId'] = manifest['activeProfileId'] ?? profileId;
    await _service.uploadRaw(raw);
  }

  @override
  Future<Map<String, dynamic>?> downloadManifest() async {
    _ensureToken();
    if (!_service.isReady) return null;

    final raw = await _service.downloadRaw();
    if (raw.isEmpty || raw['profiles'] is! List) return null;
    return {
      'activeProfileId': raw['activeProfileId'] ?? 1,
      'profiles': raw['profiles'],
    };
  }

  @override
  Future<bool> deleteFile() async {
    _ensureToken();
    if (!_service.isReady) return false;

    final raw = await _service.downloadRaw();
    if (raw['profileData'] is Map) {
      final profileData = Map<String, dynamic>.from(raw['profileData'] as Map);
      profileData.remove('$profileId');
      raw['profileData'] = profileData;
    } else {
      raw.remove('library');
      raw.remove('settings');
      raw.remove('sourceMappings');
      raw.remove('stats');
      raw.remove('schemaVersion');
    }
    await _service.uploadRaw(raw);
    return true;
  }
}
