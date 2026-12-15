import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:anymex/services/remote/remote_crypto.dart';
import 'package:anymex/services/remote/remote_protocol.dart';
import 'package:anymex/services/remote/remote_store.dart';
import 'package:flutter/foundation.dart';

enum RemoteClientState {
  idle,
  connecting,
  pairing,
  connected,
  reconnecting,
  failed,
}

class RemoteClient {
  RemoteClient({
    required this.host,
    this.port = RemoteProtocol.defaultPort,
  });

  String host;
  int port;

  final ValueNotifier<RemoteClientState> state =
      ValueNotifier<RemoteClientState>(RemoteClientState.idle);
  final ValueNotifier<String?> lastError = ValueNotifier<String?>(null);
  final ValueNotifier<String?> lastErrorCode = ValueNotifier<String?>(null);
  final ValueNotifier<String?> serverName = ValueNotifier<String?>(null);
  final ValueNotifier<String?> serverId = ValueNotifier<String?>(null);
  final ValueNotifier<List<Map<String, dynamic>>> shortcuts =
      ValueNotifier<List<Map<String, dynamic>>>(const []);
  final ValueNotifier<List<Map<String, dynamic>>> shellTabs =
      ValueNotifier<List<Map<String, dynamic>>>(const []);
  final ValueNotifier<List<List<Map<String, dynamic>>>> screenTabs =
      ValueNotifier<List<List<Map<String, dynamic>>>>(const []);
  final ValueNotifier<int> revision = ValueNotifier<int>(0);
  final ValueNotifier<bool> remoteInputFocused = ValueNotifier<bool>(false);

  final StreamController<Map<String, dynamic>> _events =
      StreamController<Map<String, dynamic>>.broadcast();

  WebSocket? _socket;
  RemoteCipher? _cipher;
  String? _pendingChallenge;
  RemoteCipher? _candidateCipher;
  bool _wasConnected = false;
  String? _pendingSalt;
  String? _code;
  RemotePairedDevice? _device;
  bool _explicitClose = false;
  bool _remoteClosed = false;
  Timer? _keepAlive;
  DateTime _lastPong = DateTime.now();
  int _reconnectAttempts = 0;
  Timer? _reconnectTimer;
  Completer<bool>? _connection;

  Stream<Map<String, dynamic>> get events => _events.stream;

  bool get isConnected => state.value == RemoteClientState.connected;

  bool get remoteClosed => _remoteClosed;

  RemotePairedDevice? get device => _device;

  Future<bool> connect({
    String? code,
    String? name,
    String? platform,
    RemotePairedDevice? device,
  }) async {
    _explicitClose = true;
    await _closeSocket();
    _explicitClose = false;
    host = _cleanHost(host);
    _code = code;
    _device = device ?? (code == null ? _findStoredDevice() : null);
    _wasConnected = false;
    _remoteClosed = false;
    _reconnectAttempts = 0;
    state.value = RemoteClientState.connecting;
    lastError.value = null;
    lastErrorCode.value = null;
    return _open(name: name, platform: platform);
  }

  String _cleanHost(String value) {
    var clean = value.trim();
    clean = clean.replaceFirst(RegExp(r'^wss?://'), '');
    clean = clean.replaceFirst(RegExp(r'^https?://'), '');
    clean = clean.split('/').first;
    final colon = clean.lastIndexOf(':');
    if (colon > 0 && !clean.contains(']')) {
      final maybePort = int.tryParse(clean.substring(colon + 1));
      if (maybePort != null) {
        port = maybePort;
        clean = clean.substring(0, colon);
      }
    }
    return clean;
  }

  RemotePairedDevice? _findStoredDevice() {
    final known = RemoteStore.findDeviceByHost(host, port);
    if (known != null) return known;
    final id = serverId.value;
    if (id == null) return null;
    return RemoteStore.findDevice(id);
  }

  Future<bool> _open({String? name, String? platform}) async {
    final label = name ?? 'AnymeX phone';
    final os = platform ?? Platform.operatingSystem;
    final connection = Completer<bool>();
    _connection = connection;
    try {
      final socket = await WebSocket.connect('ws://$host:$port')
          .timeout(const Duration(seconds: 6));
      _socket = socket;
      _lastPong = DateTime.now();
      socket.listen(
        (dynamic raw) => _onRaw(raw as String, label, os),
        onDone: _onDone,
        onError: (Object error) {
          lastError.value = error.toString();
          if (!connection.isCompleted) connection.complete(false);
          _onDone();
        },
        cancelOnError: true,
      );
      return await connection.future.timeout(
        const Duration(seconds: 12),
        onTimeout: () {
          lastError.value = 'The receiver did not answer in time.';
          lastErrorCode.value = RemoteProtocol.reasonTimeout;
          return false;
        },
      );
    } catch (error) {
      lastErrorCode.value = _reason(error);
      lastError.value = error.toString();
      state.value = RemoteClientState.failed;
      if (!connection.isCompleted) connection.complete(false);
      return false;
    }
  }

  void _onRaw(String raw, String name, String os) {
    Map<String, dynamic> message;
    try {
      final decoded = jsonDecode(raw);
      if (decoded is! Map<String, dynamic>) return;
      message = decoded;
    } catch (_) {
      return;
    }
    final cipher = _cipher;
    if (cipher != null) {
      final payload = cipher.open(raw);
      if (payload == null) return;
      _onPayload(payload);
      return;
    }
    final candidate = _candidateCipher;
    if (candidate != null) {
      final payload = candidate.open(raw);
      if (payload != null) {
        _cipher = candidate;
        _candidateCipher = null;
        _onPayload(payload);
        return;
      }
    }
    switch (message['t']) {
      case RemoteProtocol.challenge:
        _onChallenge(message, name, os);
      case RemoteProtocol.paired:
        _onPaired(message);
      case RemoteProtocol.error:
        _onError(message);
      default:
        break;
    }
  }

  void _onChallenge(
    Map<String, dynamic> message,
    String name,
    String platform,
  ) {
    final challenge = message['challenge']?.toString();
    final salt = message['salt']?.toString();
    final id = message['id']?.toString();
    if (challenge == null || salt == null || id == null) {
      _fail(RemoteProtocol.reasonHandshake,
          'The receiver sent an incomplete handshake.');
      return;
    }
    _pendingSalt = salt;
    _pendingChallenge = challenge;
    serverId.value = id;
    serverName.value = message['name']?.toString();

    final stored = _device;
    if (stored != null && stored.key.isNotEmpty) {
      _candidateCipher = RemoteCipher(
        keyBase64: RemoteCrypto.sessionKey(stored.key, challenge),
        sendDirection: 'client-to-server',
        receiveDirection: 'server-to-client',
      );
      _sendPlain(RemoteProtocol.auth, {
        'v': RemoteProtocol.version,
        'clientId': RemoteStore.deviceId(),
        'name': name,
        'platform': platform,
        'proof': RemoteCrypto.proof(stored.key, challenge),
      });
      return;
    }

    final code = _code;
    if (code == null || code.length != 6) {
      _fail(RemoteProtocol.reasonNotPaired,
          'This receiver is not paired yet. Enter its pairing code.');
      return;
    }
    state.value = RemoteClientState.pairing;
    final codeKey =
        base64Encode(RemoteCrypto.deriveFromCode(code, base64Decode(salt)));
    _sendPlain(RemoteProtocol.auth, {
      'v': RemoteProtocol.version,
      'clientId': RemoteStore.deviceId(),
      'name': name,
      'platform': platform,
      'codeProof': RemoteCrypto.proof(codeKey, challenge),
    });
  }

  void _onPaired(Map<String, dynamic> message) {
    final wrapped = message['wrapped']?.toString();
    final code = _code;
    final salt = _pendingSalt;
    final id = message['serverId']?.toString() ?? serverId.value;
    if (wrapped == null || code == null || salt == null || id == null) {
      _fail(RemoteProtocol.reasonHandshake,
          'The receiver sent an incomplete pairing reply.');
      return;
    }
    final key = RemoteCrypto.unwrapKey(
      wrapped: wrapped,
      code: code,
      saltBase64: salt,
    );
    if (key == null) {
      _fail(RemoteProtocol.reasonUnlock,
          'Could not unlock the pairing key. Check the code and try again.');
      return;
    }
    final device = RemotePairedDevice(
      id: id,
      name: message['serverName']?.toString() ?? serverName.value ?? 'AnymeX',
      key: key,
      host: host,
      port: port,
      lastUsed: DateTime.now(),
    );
    _device = device;
    _candidateCipher = null;
    _cipher = RemoteCipher(
      keyBase64: RemoteCrypto.sessionKey(
        key,
        _pendingChallenge ?? '',
      ),
      sendDirection: 'client-to-server',
      receiveDirection: 'server-to-client',
    );
    RemoteStore.upsertDevice(device);
    serverId.value = id;
    serverName.value = device.name;
    state.value = RemoteClientState.connected;
    _startKeepAlive();
    _finishConnection(true);
  }

  void _onPayload(Map<String, dynamic> message) {
    final type = message['t']?.toString() ?? '';
    switch (type) {
      case RemoteProtocol.ready:
        final id = message['serverId']?.toString();
        final name = message['serverName']?.toString();
        if (id != null) serverId.value = id;
        if (name != null) serverName.value = name;
        final device = _device;
        if (device != null) {
          device.lastUsed = DateTime.now();
          device.host = host;
          device.port = port;
          RemoteStore.upsertDevice(device);
        }
        state.value = RemoteClientState.connected;
        _wasConnected = true;
        _reconnectAttempts = 0;
        _startKeepAlive();
        requestNav();
        _finishConnection(true);
      case RemoteProtocol.ok:
        _events.add(message);
      case RemoteProtocol.error:
        lastError.value = message['message']?.toString();
        _events.add(message);
      case RemoteProtocol.pong:
        _lastPong = DateTime.now();
      case RemoteProtocol.nav:
        _readShellTabs(message['shell']);
        _readScreenTabs(message['screen']);
        _events.add(message);
      case RemoteProtocol.inputFocus:
        remoteInputFocused.value = message['editable'] == true;
        _events.add(message);
      case RemoteProtocol.disconnect:
        _remoteClosed = true;
        _explicitClose = true;
        state.value = RemoteClientState.idle;
        unawaited(_closeSocket());
        revision.value++;
        return;
      case RemoteProtocol.actions:
        final list = message['list'];
        if (list is List) {
          shortcuts.value = list
              .whereType<Map>()
              .map((item) => Map<String, dynamic>.from(item))
              .toList();
        }
        _events.add(message);
      default:
        _events.add(message);
    }
    revision.value++;
  }

  void _onError(Map<String, dynamic> message) {
    final text = message['message']?.toString() ?? 'The receiver refused.';
    final code = message['code']?.toString();
    lastError.value = text;
    lastErrorCode.value = code;
    _candidateCipher = null;
    if (code == RemoteProtocol.errorUnknownDevice) {
      final id = serverId.value;
      if (id != null) {
        RemoteStore.removeDevice(id);
        _device = null;
      }
    }
    if (!(_connection?.isCompleted ?? true)) {
      _finishConnection(false);
    }
    if (state.value != RemoteClientState.connected) {
      state.value = RemoteClientState.failed;
    }
    _events.add(message);
    revision.value++;
  }

  void _fail(String code, String message) {
    lastErrorCode.value = code;
    lastError.value = message;
    state.value = RemoteClientState.failed;
    _finishConnection(false);
  }

  void _finishConnection(bool value) {
    final connection = _connection;
    if (connection != null && !connection.isCompleted) {
      connection.complete(value);
    }
  }

  void _onDone() {
    _stopKeepAlive();
    if (state.value != RemoteClientState.failed) {
      state.value = RemoteClientState.idle;
    }
    if (!_explicitClose &&
        !_remoteClosed &&
        _wasConnected &&
        _device != null &&
        _reconnectAttempts < 5 &&
        state.value != RemoteClientState.failed) {
      _scheduleReconnect();
    }
    revision.value++;
  }

  void _scheduleReconnect() {
    if (_reconnectTimer != null) return;
    if (_remoteClosed) {
      state.value = RemoteClientState.idle;
      revision.value++;
      return;
    }
    _reconnectAttempts++;
    state.value = RemoteClientState.reconnecting;
    _reconnectTimer = Timer(const Duration(seconds: 3), () async {
      _reconnectTimer = null;
      if (_remoteClosed || _explicitClose) return;
      _explicitClose = true;
      await _closeSocket();
      _explicitClose = false;
      _cipher = null;
      final ok = await _open();
      if (!ok && !_remoteClosed && _reconnectAttempts < 5) _scheduleReconnect();
    });
  }

  void _startKeepAlive() {
    _keepAlive?.cancel();
    _lastPong = DateTime.now();
    _keepAlive = Timer.periodic(const Duration(seconds: 15), (_) {
      if (!isConnected) return;
      if (DateTime.now().difference(_lastPong) > const Duration(seconds: 45)) {
        _explicitClose = false;
        unawaited(_closeSocket());
        return;
      }
      send(RemoteProtocol.ping);
    });
  }

  void _stopKeepAlive() {
    _keepAlive?.cancel();
    _keepAlive = null;
    _reconnectTimer?.cancel();
    _reconnectTimer = null;
  }

  void _sendPlain(String type, [Map<String, dynamic> data = const {}]) {
    _socket?.add(jsonEncode(RemoteProtocol.message(type, data)));
  }

  bool send(String type, [Map<String, dynamic> data = const {}]) {
    final cipher = _cipher;
    if (cipher == null) return false;
    try {
      _socket?.add(cipher.seal(RemoteProtocol.message(type, data)));
      return true;
    } catch (_) {
      return false;
    }
  }

  bool tap(double nx, double ny) =>
      send(RemoteProtocol.tap, <String, dynamic>{'nx': nx, 'ny': ny});

  bool doubleTap(double nx, double ny) =>
      send(RemoteProtocol.doubleTap, <String, dynamic>{'nx': nx, 'ny': ny});

  bool rightClick(double nx, double ny) =>
      send(RemoteProtocol.rightClick, <String, dynamic>{'nx': nx, 'ny': ny});

  bool longPress(double nx, double ny) =>
      send(RemoteProtocol.longPress, <String, dynamic>{'nx': nx, 'ny': ny});

  bool move(double nx, double ny) =>
      send(RemoteProtocol.move, <String, dynamic>{'nx': nx, 'ny': ny});

  bool pointerDown(double nx, double ny) =>
      send(RemoteProtocol.down, <String, dynamic>{'nx': nx, 'ny': ny});

  bool pointerUp(double nx, double ny) =>
      send(RemoteProtocol.up, <String, dynamic>{'nx': nx, 'ny': ny});

  bool scroll(double nx, double ny, double dy, {double dx = 0}) =>
      send(RemoteProtocol.scroll, <String, dynamic>{
        'nx': nx,
        'ny': ny,
        'dx': dx,
        'dy': dy,
      });

  bool touchDown(int id, double nx, double ny) => send(
        RemoteProtocol.touchDown,
        <String, dynamic>{'pid': id, 'nx': nx, 'ny': ny},
      );

  bool touchMove(int id, double nx, double ny) => send(
        RemoteProtocol.touchMove,
        <String, dynamic>{'pid': id, 'nx': nx, 'ny': ny},
      );

  bool touchUp(int id, double nx, double ny) => send(
        RemoteProtocol.touchUp,
        <String, dynamic>{'pid': id, 'nx': nx, 'ny': ny},
      );

  bool typeText(String text) =>
      send(RemoteProtocol.type, <String, dynamic>{'text': text});

  bool setText(String text) =>
      send(RemoteProtocol.setText, <String, dynamic>{'text': text});

  bool backspace() => send(RemoteProtocol.backspace);

  bool sendKey(String key) =>
      send(RemoteProtocol.key, <String, dynamic>{'key': key});

  bool focus(String direction) =>
      send(RemoteProtocol.focus, <String, dynamic>{'dir': direction});

  bool runAction(String actionId) =>
      send(RemoteProtocol.action, <String, dynamic>{'action': actionId});

  bool requestActions() => send(RemoteProtocol.actionList);

  bool requestNav() => send(RemoteProtocol.navRequest);

  bool selectTab(String kind, int index, {int group = 0}) => send(
        RemoteProtocol.navTab,
        <String, dynamic>{
          'kind': kind,
          'index': index,
          'group': group,
        },
      );

  void _readShellTabs(Object? raw) {
    if (raw is! List) return;
    final next = raw
        .whereType<Map>()
        .map((item) => <String, dynamic>{
              'label': item['label']?.toString() ?? '',
              'active': item['active'] == true,
            })
        .toList();
    _assignList(shellTabs, next);
  }

  void _readScreenTabs(Object? raw) {
    if (raw is! List) return;
    final next = raw
        .whereType<List>()
        .map((group) => group
            .whereType<Map>()
            .map((item) => <String, dynamic>{
                  'label': item['label']?.toString() ?? '',
                  'active': item['active'] == true,
                })
            .toList())
        .toList();
    _assignList(screenTabs, next);
  }

  void _assignList(
    ValueNotifier<List<dynamic>> target,
    List<dynamic> next,
  ) {
    final current = target.value;
    var same = current.length == next.length;
    if (same) {
      for (var i = 0; i < next.length; i++) {
        if (current[i] != next[i]) {
          same = false;
          break;
        }
      }
    }
    if (same) return;
    target.value = next;
  }

  bool back() => send(RemoteProtocol.back);

  bool home() => send(RemoteProtocol.home);

  Future<void> close() async {
    _explicitClose = true;
    _stopKeepAlive();
    await _closeSocket();
    state.value = RemoteClientState.idle;
  }

  Future<void> _closeSocket() async {
    final socket = _socket;
    _socket = null;
    _cipher = null;
    _candidateCipher = null;
    try {
      await socket?.close();
    } catch (_) {}
  }

  Future<void> dispose() async {
    _explicitClose = true;
    _stopKeepAlive();
    await _closeSocket();
    state.dispose();
    lastError.dispose();
    lastErrorCode.dispose();
    serverName.dispose();
    serverId.dispose();
    shortcuts.dispose();
    shellTabs.dispose();
    screenTabs.dispose();
    revision.dispose();
    remoteInputFocused.dispose();
    await _events.close();
  }

  String _reason(Object error) {
    final text = error.toString();
    if (text.contains('Connection refused')) {
      return RemoteProtocol.reasonRefused;
    }
    if (text.contains('timed out') || text.contains('TimeoutException')) {
      return RemoteProtocol.reasonTimeout;
    }
    if (text.contains('Failed host lookup')) {
      return RemoteProtocol.reasonLookup;
    }
    return RemoteProtocol.reasonSocket;
  }
}
