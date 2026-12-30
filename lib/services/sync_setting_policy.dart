class SyncSettingPolicy {
  SyncSettingPolicy._();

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
    'gistgithubtoken',
    'webdavpassword',
  ];

  static const Set<String> _deviceLocalKeys = {
    'watchOfflinePath',
    'watchOfflinePathHistory',
    'watchOfflineDownloadPath',
    'watchOfflineDownloadPathHistory',
    'downloadPath',
    'customAnimeFolders',
    'customMangaFolders',
    'customNovelFolders',
    'cachedScanSnapshot',
    'runtimeHostInstalledVersion',
    'runtimeHostInstalledReleaseTitle',
    'writeLogToFile',
    'customLogDirectory',
    'imageCacheThresholdGb',
    'hasSeenDownloadGuide',
    'lastSyncTime',
    'lastSyncSuccess',
    'lastSyncError',
    'lastPayloadHash',
    'lastRemoteVersion',
  };

  static Set<String> get deviceLocalKeys => _deviceLocalKeys;

  static bool isSecretSettingKey(String key) {
    final lower = key.toLowerCase();
    return _secretFragments.any(lower.contains);
  }

  static bool isDeviceLocalSettingKey(String key) {
    return _deviceLocalKeys.contains(key);
  }

  static bool shouldSyncSettingKey(String key, {required bool allowSecrets}) {
    if (isDeviceLocalSettingKey(key)) return false;
    if (isSecretSettingKey(key) && !allowSecrets) return false;
    return true;
  }

  static bool shouldSyncExternalSettingKey(String key) {
    if (isDeviceLocalSettingKey(key)) return false;
    if (isSecretSettingKey(key)) return false;
    final lower = key.toLowerCase();
    if (lower.startsWith('authkeys_') ||
        lower.contains('token') ||
        lower.contains('auth') ||
        lower.contains('session')) {
      return false;
    }
    return true;
  }
}
