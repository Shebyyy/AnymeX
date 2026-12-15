import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'package:anymex/database/kv_helper.dart';
import 'package:anymex/l10n/l10n_extension.dart';
import 'package:anymex/services/remote/remote_crypto.dart';
import 'package:anymex/services/remote/remote_cursor.dart';
import 'package:anymex/services/remote/remote_discovery.dart';
import 'package:anymex/services/remote/remote_input.dart';
import 'package:anymex/services/remote/remote_nav.dart';
import 'package:anymex/services/remote/remote_protocol.dart';
import 'package:anymex/services/remote/remote_store.dart';
import 'package:anymex/services/shortcuts/shortcut_action.dart';
import 'package:anymex/services/shortcuts/shortcut_service.dart';
import 'package:anymex/widgets/anymex_widgets/anymex_dialog.dart';
import 'package:flutter/material.dart';
import 'package:get/get.dart';

class _RemoteSession {
  _RemoteSession(this.socket, {this.isLoopback = false});

  final WebSocket socket;
  final bool isLoopback;
  RemoteCipher? cipher;
  RemoteClientRecord? client;
  DateTime lastSeen = DateTime.now();
  bool closed = false;

  void send(Map<String, dynamic> message) {
    if (closed) return;
    final cipher = this.cipher;
    try {
      socket.add(cipher == null ? jsonEncode(message) : cipher.seal(message));
    } catch (_) {}
  }
}

class RemoteServer extends GetxService {
  static const String _enabledKey = 'remote_control_enabled_v1';
  static const String _portKey = 'remote_control_port_v1';
  static const String _codeKey = 'remote_control_code_v1';
  static const String _nameKey = 'remote_control_name_v1';

  static RemoteServer? get maybe =>
      Get.isRegistered<RemoteServer>() ? Get.find<RemoteServer>() : null;

  final RxBool enabled = false.obs;
  final RxBool running = false.obs;
  final RxInt port = RemoteProtocol.defaultPort.obs;
  final RxString code = ''.obs;
  final RxString serverName = ''.obs;
  final RxnString connectedDevice = RxnString();
  final RxString lastError = ''.obs;
  final RxList<RemoteClientRecord> pairedClients = <RemoteClientRecord>[].obs;

  HttpServer? _server;
  Timer? _idleTimer;
  Uint8List? _salt;
  final Map<WebSocket, _RemoteSession> _sessions =
      <WebSocket, _RemoteSession>{};

  bool _pairingInProgress = false;
  DateTime? _deniedUntil;
  DateTime? _blockedUntil;
  int _failures = 0;

  bool get hasClients => _sessions.values.any((s) => s.client != null);

  @override
  void onInit() {
    super.onInit();
    enabled.value = KvHelper.get<bool>(_enabledKey, defaultVal: false);
    port.value =
        KvHelper.get<int>(_portKey, defaultVal: RemoteProtocol.defaultPort);
    final storedCode = KvHelper.get<String>(_codeKey, defaultVal: '');
    code.value = storedCode.length == 6 ? storedCode : _rotateCode();
    serverName.value = KvHelper.get<String>(_nameKey, defaultVal: '');
    pairedClients.assignAll(RemoteStore.loadClients());
    final nav = RemoteNav.maybe;
    nav?.shellTabs.listen((_) => _broadcastNav());
    nav?.screenTabGroups.listen((_) => _broadcastNav());
    if (enabled.value) {
      unawaited(start());
    }
  }

  @override
  void onClose() {
    unawaited(stop());
    super.onClose();
  }

  String get displayName {
    final stored = serverName.value;
    if (stored.isNotEmpty) return stored;
    final host = Platform.localHostname;
    if (host.isEmpty || host.toLowerCase() == 'localhost') {
      return 'AnymeX (${Platform.operatingSystem})';
    }
    return host;
  }

  Future<void> setEnabled(bool value) async {
    enabled.value = value;
    KvHelper.set(_enabledKey, value);
    if (value) {
      await start();
    } else {
      await stop();
    }
  }

  Future<void> setName(String value) async {
    final name = value.trim();
    if (name.isEmpty) return;
    serverName.value = name;
    KvHelper.set(_nameKey, name);
    if (running.value) {
      await RemoteDiscovery.instance.advertise(
        id: RemoteStore.deviceId(),
        name: name,
        port: port.value,
      );
    }
  }

  Future<bool> start() async {
    if (_server != null) return true;
    try {
      final server = await HttpServer.bind(InternetAddress.anyIPv4, port.value);
      _server = server;
      _salt = RemoteCrypto.randomBytes(16);
      server.listen(
        _handleRequest,
        onError: (Object error) {
          lastError.value = 'Server error: $error';
        },
      );
      _idleTimer?.cancel();
      _idleTimer = Timer.periodic(const Duration(seconds: 30), (_) => _sweep());
      running.value = true;
      lastError.value = '';
      await RemoteDiscovery.instance.advertise(
        id: RemoteStore.deviceId(),
        name: displayName,
        port: port.value,
      );
      return true;
    } catch (error) {
      running.value = false;
      lastError.value = 'Could not listen on port ${port.value}: $error';
      return false;
    }
  }

  Future<void> stop() async {
    _idleTimer?.cancel();
    _idleTimer = null;
    final sessions = List<_RemoteSession>.of(_sessions.values);
    _sessions.clear();
    connectedDevice.value = null;
    for (final session in sessions) {
      session.closed = true;
      try {
        await session.socket.close();
      } catch (_) {}
    }
    final server = _server;
    _server = null;
    running.value = false;
    RemoteCursor.instance.dispose();
    await RemoteDiscovery.instance.stopAdvertising();
    try {
      await server?.close(force: true);
    } catch (_) {}
  }

  Future<void> setPort(int value) async {
    if (value < 1024 || value > 65535) {
      lastError.value = 'Port must be between 1024 and 65535.';
      return;
    }
    final wasRunning = running.value;
    await stop();
    port.value = value;
    KvHelper.set(_portKey, value);
    if (wasRunning) await start();
  }

  String rotateCode() {
    final value = _rotateCode();
    code.value = value;
    return value;
  }

  String _rotateCode() {
    final value = RemoteCrypto.randomCode();
    KvHelper.set(_codeKey, value);
    return value;
  }

  void revokeClient(String id) {
    RemoteStore.removeClient(id);
    pairedClients.assignAll(RemoteStore.loadClients());
    final sessions = _sessions.values.where((s) => s.client?.id == id).toList();
    for (final session in sessions) {
      session.send(RemoteProtocol.errorFor(
        'This device was removed by the receiver.',
        code: RemoteProtocol.errorUnknownDevice,
      ));
      session.closed = true;
      unawaited(session.socket.close());
      _sessions.remove(session.socket);
    }
    _refreshConnected();
  }

  void disconnectAll() {
    for (final session in List<_RemoteSession>.of(_sessions.values)) {
      try {
        session.send(
          RemoteProtocol.message(RemoteProtocol.disconnect),
        );
      } catch (_) {}
      session.closed = true;
      unawaited(session.socket.close());
    }
    _sessions.clear();
    _refreshConnected();
  }

  void _refreshConnected() {
    final names = _sessions.values
        .where((s) => s.client != null)
        .map((s) => s.client!.name)
        .toSet()
        .toList();
    connectedDevice.value = names.isEmpty ? null : names.join(', ');
  }

  Future<void> _sweep() async {
    final now = DateTime.now();
    for (final session in List<_RemoteSession>.of(_sessions.values)) {
      if (now.difference(session.lastSeen) > const Duration(minutes: 3)) {
        _sessions.remove(session.socket);
        session.closed = true;
        try {
          await session.socket.close();
        } catch (_) {}
      }
    }
    _refreshConnected();
  }

  Future<void> _handleRequest(HttpRequest request) async {
    if (!WebSocketTransformer.isUpgradeRequest(request)) {
      request.response
        ..statusCode = HttpStatus.notFound
        ..headers.contentType = ContentType.text
        ..write('AnymeX remote speaks WebSocket only.');
      await request.response.close();
      return;
    }
    if (_sessions.length >= 16) {
      final socket = await WebSocketTransformer.upgrade(request);
      socket.add(jsonEncode(RemoteProtocol.errorFor(
        'Too many open connections.',
        code: RemoteProtocol.errorTooMany,
      )));
      await socket.close();
      return;
    }
    final live = _sessions.values.where((s) => s.client != null).length;
    if (live >= RemoteProtocol.maxClients) {
      final socket = await WebSocketTransformer.upgrade(request);
      socket.add(jsonEncode(RemoteProtocol.errorFor(
        'Too many connected devices.',
        code: RemoteProtocol.errorTooMany,
      )));
      await socket.close();
      return;
    }
    final socket = await WebSocketTransformer.upgrade(request);
    final loopback = request.connectionInfo?.remoteAddress.isLoopback ?? false;
    await _serve(socket, loopback);
  }

  Future<void> _serve(WebSocket socket, bool loopback) async {
    final session = _RemoteSession(socket, isLoopback: loopback);
    _sessions[socket] = session;
    final challenge = RemoteCrypto.randomBase64(32);
    final salt = _salt ??= RemoteCrypto.randomBytes(16);
    session.send(RemoteProtocol.message(RemoteProtocol.challenge, {
      'v': RemoteProtocol.version,
      'id': RemoteStore.deviceId(),
      'name': displayName,
      'salt': base64Encode(salt),
      'challenge': challenge,
    }));

    socket.listen(
      (dynamic raw) async {
        session.lastSeen = DateTime.now();
        if (session.cipher == null) {
          await _handleAuth(session, raw, challenge, salt);
        } else {
          await _handleMessage(session, raw);
        }
      },
      onDone: () {
        _sessions.remove(socket);
        _refreshConnected();
      },
      onError: (Object _) {
        _sessions.remove(socket);
        _refreshConnected();
      },
      cancelOnError: true,
    );
  }

  Future<void> _handleAuth(
    _RemoteSession session,
    dynamic raw,
    String challenge,
    Uint8List salt,
  ) async {
    Map<String, dynamic> message;
    try {
      message = jsonDecode(raw as String) as Map<String, dynamic>;
    } catch (_) {
      _reject(session, 'Malformed handshake.', RemoteProtocol.errorPairing);
      return;
    }
    if (message['t'] != RemoteProtocol.auth) {
      _reject(
          session, 'Expected an auth message.', RemoteProtocol.errorPairing);
      return;
    }
    final version = (message['v'] as num?)?.toInt();
    if (version != RemoteProtocol.version) {
      _reject(session, 'This app version cannot talk to that one.',
          RemoteProtocol.errorVersion);
      return;
    }
    final blocked = _blockedUntil;
    if (blocked != null && DateTime.now().isBefore(blocked)) {
      _reject(session, 'Too many failed attempts. Try again shortly.',
          RemoteProtocol.errorCooldown);
      return;
    }
    final clientId = message['clientId']?.toString() ?? '';
    if (clientId.isEmpty) {
      _reject(session, 'Missing device id.', RemoteProtocol.errorPairing);
      return;
    }
    final name = message['name']?.toString().trim().isNotEmpty == true
        ? message['name'].toString().trim()
        : 'Phone';
    final platform = message['platform']?.toString() ?? '';

    final proof = message['proof']?.toString();
    if (proof != null && proof.isNotEmpty) {
      final record = RemoteStore.findClient(clientId);
      if (record == null) {
        _reject(session, 'This device is not paired with this receiver.',
            RemoteProtocol.errorUnknownDevice);
        return;
      }
      final expected = RemoteCrypto.proof(record.key, challenge);
      if (expected != proof) {
        _registerFailure();
        _reject(session, 'Pairing check failed.', RemoteProtocol.errorPairing);
        return;
      }
      record.lastSeen = DateTime.now();
      record.name = name;
      record.platform = platform;
      RemoteStore.upsertClient(record);
      pairedClients.assignAll(RemoteStore.loadClients());
      _completeAuth(session, record, challenge);
      return;
    }

    final codeProof = message['codeProof']?.toString() ?? '';
    if (codeProof.isEmpty) {
      _reject(
          session, 'No pairing proof supplied.', RemoteProtocol.errorPairing);
      return;
    }
    final codeKey = base64Encode(RemoteCrypto.deriveFromCode(code.value, salt));
    if (RemoteCrypto.proof(codeKey, challenge) != codeProof) {
      _registerFailure();
      _reject(session, 'Wrong pairing code.', RemoteProtocol.errorPairing);
      return;
    }
    final denied = _deniedUntil;
    if (denied != null && DateTime.now().isBefore(denied)) {
      _reject(session, 'Pairing was denied. Try again in a moment.',
          RemoteProtocol.errorCooldown);
      return;
    }
    if (_pairingInProgress) {
      _reject(
          session, 'Another pairing is in progress.', RemoteProtocol.errorBusy);
      return;
    }
    _pairingInProgress = true;
    bool allowed;
    try {
      allowed = await _askUser(session, name);
    } finally {
      _pairingInProgress = false;
    }
    if (!allowed) {
      _deniedUntil = DateTime.now().add(const Duration(seconds: 20));
      _reject(session, 'Pairing was denied.', RemoteProtocol.errorDenied);
      return;
    }

    final key = RemoteCrypto.randomBase64(32);
    final wrapped = RemoteCrypto.wrapKey(
      deviceKey: key,
      code: code.value,
      salt: salt,
    );
    final record = RemoteClientRecord(
      id: clientId,
      name: name,
      key: key,
      lastSeen: DateTime.now(),
      platform: platform,
    );
    RemoteStore.upsertClient(record);
    pairedClients.assignAll(RemoteStore.loadClients());
    session.send(RemoteProtocol.message(RemoteProtocol.paired, {
      'wrapped': wrapped,
      'serverId': RemoteStore.deviceId(),
      'serverName': displayName,
    }));
    _failures = 0;
    _completeAuth(session, record, challenge);
  }

  Future<bool> _askUser(_RemoteSession session, String name) async {
    if (session.isLoopback) return true;
    if (!RemotePrefs.requireConfirm) return true;
    final context = Get.context;
    if (context == null || !context.mounted) return true;
    final l10n = context.l10n;
    final result = await showDialog<bool>(
      context: context,
      barrierDismissible: false,
      builder: (dialogContext) => AnymeXDialog(
        title: l10n.remotePairRequestTitle(name),
        message: l10n.remotePairRequestBody,
        forceAction: true,
        confirmText: l10n.remotePairAllow,
        cancelText: l10n.remotePairDeny,
        confirmResultGetter: () => true,
        cancelResultGetter: () => false,
        onConfirm: () {},
        onCancel: () {},
      ),
    );
    return result ?? false;
  }

  void _completeAuth(
    _RemoteSession session,
    RemoteClientRecord record,
    String challenge,
  ) {
    for (final other in List<_RemoteSession>.of(_sessions.values)) {
      if (other != session && other.client?.id == record.id) {
        other.closed = true;
        unawaited(other.socket.close());
        _sessions.remove(other.socket);
      }
    }
    session.client = record;
    session.cipher = RemoteCipher(
      keyBase64: RemoteCrypto.sessionKey(record.key, challenge),
      sendDirection: 'server-to-client',
      receiveDirection: 'client-to-server',
    );
    session.send(RemoteProtocol.message(RemoteProtocol.ready, {
      'serverId': RemoteStore.deviceId(),
      'serverName': displayName,
      'version': RemoteProtocol.version,
    }));
    session.send(RemoteProtocol.message(RemoteProtocol.nav, _navPayload()));
    _refreshConnected();
  }

  void _registerFailure() {
    _failures++;
    if (_failures >= 5) {
      _failures = 0;
      _blockedUntil = DateTime.now().add(const Duration(minutes: 1));
    }
  }

  void _reject(_RemoteSession session, String message, String code) {
    session.send(RemoteProtocol.errorFor(message, code: code));
    session.closed = true;
    unawaited(session.socket.close());
    _sessions.remove(session.socket);
  }

  Future<void> _handleMessage(_RemoteSession session, dynamic raw) async {
    final message = session.cipher?.open(raw as String);
    if (message == null) {
      session.send(RemoteProtocol.errorFor('Could not read that message.'));
      return;
    }
    final type = message['t']?.toString() ?? '';
    final ackId = message['id'];
    final input = RemoteInput.instance;
    final point = _point(message);

    switch (type) {
      case RemoteProtocol.move:
        if (point == null) {
          _fail(session, ackId, 'Missing position.');
          return;
        }
        RemoteCursor.instance.moveTo(point);
        input.moveTo(point);
      case RemoteProtocol.tap:
        if (point == null) {
          _fail(session, ackId, 'Missing position.');
          return;
        }
        RemoteCursor.instance.moveTo(point);
        input.tap(point);
        _ok(session, ackId);
        _notifyInputFocus(session);
      case RemoteProtocol.down:
        if (point == null) {
          _fail(session, ackId, 'Missing position.');
          return;
        }
        RemoteCursor.instance.moveTo(point);
        input.pointerDown(point);
        _ok(session, ackId);
      case RemoteProtocol.up:
        if (point == null) {
          _fail(session, ackId, 'Missing position.');
          return;
        }
        input.pointerUp(point);
        _ok(session, ackId);
        _notifyInputFocus(session);
      case RemoteProtocol.doubleTap:
        if (point == null) {
          _fail(session, ackId, 'Missing position.');
          return;
        }
        RemoteCursor.instance.moveTo(point);
        await input.doubleTap(point);
        _ok(session, ackId);
        _notifyInputFocus(session);
      case RemoteProtocol.rightClick:
        if (point == null) {
          _fail(session, ackId, 'Missing position.');
          return;
        }
        RemoteCursor.instance.moveTo(point);
        input.tap(point, secondary: true);
        _ok(session, ackId);
        _notifyInputFocus(session);
      case RemoteProtocol.longPress:
        if (point == null) {
          _fail(session, ackId, 'Missing position.');
          return;
        }
        RemoteCursor.instance.moveTo(point);
        await input.longPress(point);
        _ok(session, ackId);
        _notifyInputFocus(session);
      case RemoteProtocol.drag:
        final target = _point(message, prefix: 'to');
        if (point == null || target == null) {
          _fail(session, ackId, 'Missing drag positions.');
          return;
        }
        RemoteCursor.instance.moveTo(target);
        await input.drag(point, target);
        _ok(session, ackId);
      case RemoteProtocol.scroll:
        final dy = _number(message['dy']);
        final dx = _number(message['dx']) ?? 0;
        if (point == null || dy == null) {
          _fail(session, ackId, 'Missing scroll position or delta.');
          return;
        }
        RemoteCursor.instance.moveTo(point);
        input.scroll(point, dy, deltaX: dx);
      case RemoteProtocol.pinch:
        final scale = _number(message['scale']);
        if (point == null || scale == null || scale <= 0) {
          _fail(session, ackId, 'Missing pinch position or scale.');
          return;
        }
        RemoteCursor.instance.moveTo(point);
        await input.pinch(point, scale);
        _ok(session, ackId);
      case RemoteProtocol.touchDown:
        final pid = _pointerId(message);
        if (point == null || pid == null) {
          _fail(session, ackId, 'Missing touch position or id.');
          return;
        }
        input.touchDown(pid, point);
      case RemoteProtocol.touchMove:
        final pid = _pointerId(message);
        if (point == null || pid == null) {
          _fail(session, ackId, 'Missing touch position or id.');
          return;
        }
        input.touchMove(pid, point);
      case RemoteProtocol.touchUp:
        final pid = _pointerId(message);
        if (point == null || pid == null) {
          _fail(session, ackId, 'Missing touch position or id.');
          return;
        }
        input.touchUp(pid, point);
        _notifyInputFocus(session);
      case RemoteProtocol.type:
        final text = message['text']?.toString() ?? '';
        if (input.typeText(text)) {
          _ok(session, ackId);
        } else {
          _fail(session, ackId, 'No focused text field.',
              code: RemoteProtocol.errorNoField);
        }
      case RemoteProtocol.setText:
        final text = message['text']?.toString() ?? '';
        if (input.setText(text)) {
          _ok(session, ackId);
        } else {
          _fail(session, ackId, 'No focused text field.',
              code: RemoteProtocol.errorNoField);
        }
      case RemoteProtocol.backspace:
        if (input.backspace()) {
          _ok(session, ackId);
        } else {
          _fail(session, ackId, 'No focused text field.',
              code: RemoteProtocol.errorNoField);
        }
      case RemoteProtocol.key:
        if (input.sendKeyName(message['key']?.toString() ?? '')) {
          _ok(session, ackId);
        } else {
          _fail(session, ackId, 'Unknown key.',
              code: RemoteProtocol.errorUnknownKey);
        }
      case RemoteProtocol.focus:
        if (input.focusByName(message['dir']?.toString() ?? '')) {
          _ok(session, ackId);
          _notifyInputFocus(session);
        } else {
          _fail(session, ackId, 'Unknown focus direction.',
              code: RemoteProtocol.errorUnknownFocus);
        }
      case RemoteProtocol.action:
        final actionId = message['action']?.toString() ?? '';
        if (ShortcutService.maybe?.invoke(actionId) ?? false) {
          _ok(session, ackId);
        } else {
          _fail(
            session,
            ackId,
            'Action "$actionId" is not available here.',
            code: RemoteProtocol.errorNoAction,
          );
        }
      case RemoteProtocol.actionList:
        session.send(RemoteProtocol.message(RemoteProtocol.actions, {
          'list': ShortcutActions.all
              .map((action) => <String, dynamic>{
                    'id': action.id,
                    'title': action.title,
                    'category': action.category,
                    'scope': action.scope.label,
                  })
              .toList(),
        }));
        _ok(session, ackId);
      case RemoteProtocol.back:
        if (input.back()) {
          _ok(session, ackId);
        } else {
          _fail(session, ackId, 'No route to go back to.',
              code: RemoteProtocol.errorNoBack);
        }
      case RemoteProtocol.home:
        final handled = ShortcutService.maybe?.invoke('nav.home') ?? false;
        if (!handled) input.back();
        _ok(session, ackId);
      case RemoteProtocol.navRequest:
        session.send(RemoteProtocol.message(RemoteProtocol.nav, _navPayload()));
        _ok(session, ackId);
      case RemoteProtocol.navTab:
        final kind = message['kind']?.toString();
        final index = _number(message['index'])?.toInt();
        final nav = RemoteNav.maybe;
        if (index == null || nav == null) {
          _fail(session, ackId, 'That tab is not available.');
          return;
        }
        if (kind == 'screen') {
          final group = (message['group'] as num?)?.toInt() ?? index;
          nav.selectScreen(group, index);
        } else {
          nav.selectShell(index);
        }
        _ok(session, ackId);
        _notifyInputFocus(session);
      case RemoteProtocol.ping:
        session.send(RemoteProtocol.message(RemoteProtocol.pong, {
          'at': DateTime.now().millisecondsSinceEpoch,
        }));
      default:
        _fail(session, ackId, 'Unknown message "$type".');
    }
  }

  Map<String, dynamic> _navPayload() {
    final nav = RemoteNav.maybe;
    return <String, dynamic>{
      'shell': nav?.shellTabs.map((tab) => tab.toJson()).toList() ?? const [],
      'screen': nav?.screenTabGroups
              .map((group) => group.tabs.map((tab) => tab.toJson()).toList())
              .toList() ??
          const <List<Map<String, dynamic>>>[],
    };
  }

  void _broadcastNav() {
    final payload = RemoteProtocol.message(RemoteProtocol.nav, _navPayload());
    for (final session in List<_RemoteSession>.of(_sessions.values)) {
      if (session.cipher == null) continue;
      session.send(payload);
    }
  }

  void _notifyInputFocus(_RemoteSession session) {
    Future<void>.delayed(const Duration(milliseconds: 60), () {
      if (session.closed || session.cipher == null) return;
      final has = RemoteInput.instance.hasEditableFocus;
      session.send(RemoteProtocol.message(
        RemoteProtocol.inputFocus,
        <String, dynamic>{'editable': has},
      ));
    });
  }

  void _ok(_RemoteSession session, Object? id) {
    session.send(RemoteProtocol.okFor(id));
  }

  void _fail(
    _RemoteSession session,
    Object? id,
    String message, {
    String? code,
  }) {
    session.send(RemoteProtocol.errorFor(message, id: id, code: code));
  }

  int? _pointerId(Map<String, dynamic> message) {
    final value = message['pid'];
    if (value is num) return value.toInt();
    return int.tryParse(value?.toString() ?? '');
  }

  double? _number(Object? value) {
    if (value is num) return value.toDouble();
    return double.tryParse(value?.toString() ?? '');
  }

  Offset? _point(Map<String, dynamic> message, {String prefix = ''}) {
    final nx = _number(message['${prefix}nx']);
    final ny = _number(message['${prefix}ny']);
    if (nx != null && ny != null) {
      final size = _viewSize();
      return Offset(
        nx.clamp(0.0, 1.0).toDouble() * size.width,
        ny.clamp(0.0, 1.0).toDouble() * size.height,
      );
    }
    final x = _number(message['${prefix}x']);
    final y = _number(message['${prefix}y']);
    if (x == null || y == null) return null;
    return Offset(x, y);
  }

  Size _viewSize() {
    final views = WidgetsBinding.instance.platformDispatcher.views;
    if (views.isEmpty) {
      final context = Get.context;
      return context == null
          ? const Size(1920, 1080)
          : MediaQuery.of(context).size;
    }
    final view = views.first;
    if (view.devicePixelRatio <= 0) return const Size(1920, 1080);
    return view.physicalSize / view.devicePixelRatio;
  }
}
