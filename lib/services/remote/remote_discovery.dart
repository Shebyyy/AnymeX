import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:flutter/foundation.dart';

class RemoteBeacon {
  RemoteBeacon({
    required this.id,
    required this.name,
    required this.host,
    required this.port,
    required this.lastSeen,
  });

  final String id;
  final String name;
  final String host;
  final int port;
  DateTime lastSeen;

  String get address => '$host:$port';
}

class RemoteDiscovery {
  RemoteDiscovery._();

  static final RemoteDiscovery instance = RemoteDiscovery._();

  static const int port = 47655;
  static const Duration _beaconEvery = Duration(seconds: 2);
  static const Duration _ttl = Duration(seconds: 7);

  final ValueNotifier<Map<String, RemoteBeacon>> devices =
      ValueNotifier<Map<String, RemoteBeacon>>(<String, RemoteBeacon>{});

  RawDatagramSocket? _socket;
  Timer? _beaconTimer;
  Timer? _sweepTimer;
  String _payload = '';
  bool _advertising = false;
  bool _scanning = false;
  List<InternetAddress> _targets = <InternetAddress>[];
  int _beacons = 0;

  Future<RawDatagramSocket?> _ensureSocket() async {
    if (_socket != null) return _socket;
    try {
      final socket = await RawDatagramSocket.bind(
        InternetAddress.anyIPv4,
        port,
        reuseAddress: true,
        reusePort: true,
      );
      socket.broadcastEnabled = true;
      socket.listen(_onEvent);
      _socket = socket;
    } catch (_) {
      try {
        final socket = await RawDatagramSocket.bind(
          InternetAddress.anyIPv4,
          port,
          reuseAddress: true,
        );
        socket.broadcastEnabled = true;
        socket.listen(_onEvent);
        _socket = socket;
      } catch (_) {
        return null;
      }
    }
    return _socket;
  }

  void _onEvent(RawSocketEvent event) {
    final socket = _socket;
    if (socket == null) return;
    if (event != RawSocketEvent.read) return;
    final datagram = socket.receive();
    if (datagram == null) return;
    if (!_scanning) return;
    try {
      final data = jsonDecode(utf8.decode(datagram.data));
      if (data is! Map<String, dynamic>) return;
      if (data['t'] != 'remote.beacon') return;
      final id = data['id']?.toString() ?? '';
      if (id.isEmpty) return;
      final beacon = RemoteBeacon(
        id: id,
        name: data['name']?.toString() ?? 'AnymeX',
        host: datagram.address.address,
        port: (data['port'] as num?)?.toInt() ?? 47654,
        lastSeen: DateTime.now(),
      );
      final next = Map<String, RemoteBeacon>.of(devices.value);
      next[id] = beacon;
      devices.value = next;
    } catch (_) {}
  }

  Future<void> advertise({
    required String id,
    required String name,
    required int port,
  }) async {
    final socket = await _ensureSocket();
    if (socket == null) return;
    _payload = jsonEncode(<String, dynamic>{
      't': 'remote.beacon',
      'v': 2,
      'id': id,
      'name': name,
      'port': port,
    });
    _advertising = true;
    await _refreshTargets();
    _sendBeacon();
    _beaconTimer?.cancel();
    _beaconTimer = Timer.periodic(_beaconEvery, (_) => _sendBeacon());
  }

  Future<void> _refreshTargets() async {
    final targets = <InternetAddress>[InternetAddress('255.255.255.255')];
    try {
      final interfaces = await NetworkInterface.list(
        type: InternetAddressType.IPv4,
        includeLoopback: false,
      );
      for (final interface in interfaces) {
        for (final address in interface.addresses) {
          final parts = address.address.split('.');
          if (parts.length == 4) {
            targets.add(
                InternetAddress('${parts[0]}.${parts[1]}.${parts[2]}.255'));
          }
        }
      }
    } catch (_) {}
    _targets = targets;
  }

  void _sendBeacon() {
    final socket = _socket;
    if (socket == null || !_advertising) return;
    _beacons++;
    if (_beacons % 10 == 0) unawaited(_refreshTargets());
    final bytes = utf8.encode(_payload);
    for (final target in _targets) {
      try {
        socket.send(bytes, target, port);
      } catch (_) {}
    }
  }

  Future<void> stopAdvertising() async {
    _advertising = false;
    _beaconTimer?.cancel();
    _beaconTimer = null;
  }

  Future<void> startScanning() async {
    await _ensureSocket();
    _scanning = true;
    _sweepTimer?.cancel();
    _sweepTimer = Timer.periodic(const Duration(seconds: 2), (_) => _sweep());
  }

  void _sweep() {
    final now = DateTime.now();
    final next = <String, RemoteBeacon>{};
    var changed = false;
    for (final entry in devices.value.entries) {
      if (now.difference(entry.value.lastSeen) < _ttl) {
        next[entry.key] = entry.value;
      } else {
        changed = true;
      }
    }
    if (changed) devices.value = next;
  }

  void stopScanning() {
    _scanning = false;
    _sweepTimer?.cancel();
    _sweepTimer = null;
    devices.value = <String, RemoteBeacon>{};
  }

  Future<void> dispose() async {
    await stopAdvertising();
    stopScanning();
    _socket?.close();
    _socket = null;
  }
}
