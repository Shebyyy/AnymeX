import 'dart:convert';

import 'package:anymex/database/kv_helper.dart';
import 'package:anymex/services/remote/remote_crypto.dart';

class RemoteClientRecord {
  RemoteClientRecord({
    required this.id,
    required this.name,
    required this.key,
    required this.lastSeen,
    this.platform = '',
  });

  final String id;
  String name;
  String key;
  DateTime lastSeen;
  String platform;

  Map<String, dynamic> toJson() => <String, dynamic>{
        'id': id,
        'name': name,
        'key': key,
        'lastSeen': lastSeen.millisecondsSinceEpoch,
        'platform': platform,
      };

  factory RemoteClientRecord.fromJson(Map<String, dynamic> json) =>
      RemoteClientRecord(
        id: json['id'] as String? ?? '',
        name: json['name'] as String? ?? 'Phone',
        key: json['key'] as String? ?? '',
        lastSeen:
            DateTime.fromMillisecondsSinceEpoch(json['lastSeen'] as int? ?? 0),
        platform: json['platform'] as String? ?? '',
      );
}

class RemotePairedDevice {
  RemotePairedDevice({
    required this.id,
    required this.name,
    required this.key,
    required this.host,
    required this.port,
    required this.lastUsed,
  });

  final String id;
  String name;
  final String key;
  String host;
  int port;
  DateTime lastUsed;

  Map<String, dynamic> toJson() => <String, dynamic>{
        'id': id,
        'name': name,
        'key': key,
        'host': host,
        'port': port,
        'lastUsed': lastUsed.millisecondsSinceEpoch,
      };

  factory RemotePairedDevice.fromJson(Map<String, dynamic> json) =>
      RemotePairedDevice(
        id: json['id'] as String? ?? '',
        name: json['name'] as String? ?? 'AnymeX',
        key: json['key'] as String? ?? '',
        host: json['host'] as String? ?? '',
        port: json['port'] as int? ?? 0,
        lastUsed:
            DateTime.fromMillisecondsSinceEpoch(json['lastUsed'] as int? ?? 0),
      );
}

class RemoteStore {
  static const String _clientsKey = 'remote_paired_clients_v1';
  static const String _devicesKey = 'remote_paired_devices_v1';
  static const String _deviceIdKey = 'remote_device_id_v1';
  static const String _deviceNameKey = 'remote_device_name_v1';

  static String deviceId() {
    final existing = KvHelper.get<String>(_deviceIdKey, defaultVal: '');
    if (existing.isNotEmpty) return existing;
    final created = RemoteCrypto.randomBase64(9);
    KvHelper.set(_deviceIdKey, created);
    return created;
  }

  static String deviceName(String fallback) {
    final existing = KvHelper.get<String>(_deviceNameKey, defaultVal: '');
    if (existing.isNotEmpty) return existing;
    KvHelper.set(_deviceNameKey, fallback);
    return fallback;
  }

  static void setDeviceName(String name) => KvHelper.set(_deviceNameKey, name);

  static List<RemoteClientRecord> loadClients() {
    final raw = KvHelper.get<String>(_clientsKey, defaultVal: '');
    if (raw.isEmpty) return <RemoteClientRecord>[];
    try {
      final list = jsonDecode(raw) as List<dynamic>;
      return list
          .map((item) =>
              RemoteClientRecord.fromJson(item as Map<String, dynamic>))
          .toList();
    } catch (_) {
      return <RemoteClientRecord>[];
    }
  }

  static void saveClients(List<RemoteClientRecord> clients) {
    KvHelper.set(
      _clientsKey,
      jsonEncode(clients.map((c) => c.toJson()).toList()),
    );
  }

  static void upsertClient(RemoteClientRecord client) {
    final clients = loadClients();
    final index = clients.indexWhere((c) => c.id == client.id);
    if (index == -1) {
      clients.add(client);
    } else {
      clients[index] = client;
    }
    saveClients(clients);
  }

  static RemoteClientRecord? findClient(String id) {
    for (final client in loadClients()) {
      if (client.id == id) return client;
    }
    return null;
  }

  static void removeClient(String id) {
    final clients = loadClients()..removeWhere((c) => c.id == id);
    saveClients(clients);
  }

  static List<RemotePairedDevice> loadDevices() {
    final raw = KvHelper.get<String>(_devicesKey, defaultVal: '');
    if (raw.isEmpty) return <RemotePairedDevice>[];
    try {
      final list = jsonDecode(raw) as List<dynamic>;
      return list
          .map((item) =>
              RemotePairedDevice.fromJson(item as Map<String, dynamic>))
          .toList();
    } catch (_) {
      return <RemotePairedDevice>[];
    }
  }

  static void saveDevices(List<RemotePairedDevice> devices) {
    KvHelper.set(
      _devicesKey,
      jsonEncode(devices.map((d) => d.toJson()).toList()),
    );
  }

  static void upsertDevice(RemotePairedDevice device) {
    final devices = loadDevices();
    final index = devices.indexWhere((d) => d.id == device.id);
    if (index == -1) {
      devices.add(device);
    } else {
      devices[index] = device;
    }
    saveDevices(devices);
  }

  static RemotePairedDevice? findDevice(String id) {
    for (final device in loadDevices()) {
      if (device.id == id) return device;
    }
    return null;
  }

  static RemotePairedDevice? findDeviceByHost(String host, int port) {
    for (final device in loadDevices()) {
      if (device.host == host && device.port == port) return device;
    }
    return null;
  }

  static void removeDevice(String id) {
    final devices = loadDevices()..removeWhere((d) => d.id == id);
    saveDevices(devices);
  }
}

class RemotePrefs {
  static const String _speedKey = 'remote_cursor_speed_v1';
  static const String _invertKey = 'remote_invert_scroll_v1';
  static const String _hapticsKey = 'remote_haptics_v1';
  static const String _accelerationKey = 'remote_acceleration_v1';
  static const String _confirmKey = 'remote_require_confirm_v1';
  static const String _keepAwakeKey = 'remote_keep_awake_v1';
  static const String _cursorStyleKey = 'remote_cursor_style_v1';

  static double get cursorSpeed =>
      KvHelper.get<double>(_speedKey, defaultVal: 1.0);

  static void setCursorSpeed(double value) => KvHelper.set(_speedKey, value);

  static bool get invertScroll =>
      KvHelper.get<bool>(_invertKey, defaultVal: false);

  static void setInvertScroll(bool value) => KvHelper.set(_invertKey, value);

  static bool get haptics => KvHelper.get<bool>(_hapticsKey, defaultVal: true);

  static void setHaptics(bool value) => KvHelper.set(_hapticsKey, value);

  static bool get acceleration =>
      KvHelper.get<bool>(_accelerationKey, defaultVal: true);

  static void setAcceleration(bool value) =>
      KvHelper.set(_accelerationKey, value);

  static bool get requireConfirm =>
      KvHelper.get<bool>(_confirmKey, defaultVal: true);

  static void setRequireConfirm(bool value) => KvHelper.set(_confirmKey, value);

  static bool get keepAwake =>
      KvHelper.get<bool>(_keepAwakeKey, defaultVal: true);

  static void setKeepAwake(bool value) => KvHelper.set(_keepAwakeKey, value);

  static int get cursorStyle =>
      KvHelper.get<int>(_cursorStyleKey, defaultVal: 0);

  static void setCursorStyle(int value) => KvHelper.set(_cursorStyleKey, value);
}
