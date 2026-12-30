import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:math';
import 'dart:typed_data';

import 'package:anymex/controllers/sync/cloud/cloud_sync_controller.dart';
import 'package:anymex/database/data_keys/keys.dart';
import 'package:crypto/crypto.dart';
import 'package:encrypt/encrypt.dart' as enc;
import 'package:get/get.dart';

class ExternalSyncTransferResult {
  final bool ok;
  final String? message;
  const ExternalSyncTransferResult._(this.ok, this.message);
  const ExternalSyncTransferResult.success() : this._(true, null);
  const ExternalSyncTransferResult.failure(String message)
      : this._(false, message);
}

class ExternalSyncTransferService {
  ExternalSyncTransferService._();

  static HttpServer? _server;
  static RawDatagramSocket? _udp;
  static Timer? _broadcastTimer;
  static String? _activeCode;
  static int? _activePort;
  static void Function()? _onReceived;

  static String generateCode() {
    final rng = Random.secure();
    return List.generate(6, (_) => rng.nextInt(10)).join();
  }

  static String _digest(String input) {
    return sha256.convert(utf8.encode(input)).toString();
  }

  static enc.Key _keyFromCode(String code, String salt) {
    final bytes = sha256.convert(utf8.encode('$salt|$code')).bytes;
    return enc.Key(Uint8List.fromList(bytes));
  }

  static String _encryptPayload(String json, String code) {
    final salt = DateTime.now().microsecondsSinceEpoch.toString();
    final key = _keyFromCode(code, salt);
    final iv = enc.IV.fromSecureRandom(16);
    final encrypter = enc.Encrypter(enc.AES(key, mode: enc.AESMode.gcm));
    final encrypted = encrypter.encrypt(json, iv: iv);
    return jsonEncode({
      'salt': salt,
      'iv': iv.base64,
      'data': encrypted.base64,
    });
  }

  static String? _decryptPayload(String body, String code) {
    try {
      final map = jsonDecode(body) as Map<String, dynamic>;
      final salt = map['salt'] as String? ?? '';
      final iv = enc.IV.fromBase64(map['iv'] as String);
      final data = map['data'] as String;
      final key = _keyFromCode(code, salt);
      final encrypter = enc.Encrypter(enc.AES(key, mode: enc.AESMode.gcm));
      return encrypter.decrypt(enc.Encrypted.fromBase64(data), iv: iv);
    } catch (_) {
      return null;
    }
  }

  static Map<String, dynamic> exportConfig() {
    final provider = CloudSyncKeys.provider.get<String>('');
    final map = <String, dynamic>{
      'provider': provider,
      'webdavUrl': CloudSyncKeys.webdavUrl.get<String>(''),
      'webdavUsername': CloudSyncKeys.webdavUsername.get<String>(''),
      'webdavPassword': CloudSyncKeys.webdavPassword.get<String>(''),
      'gistGithubToken': SyncKeys.gistGithubToken.get<String>(''),
      'gistGithubUsername': SyncKeys.gistGithubUsername.get<String>(''),
    };
    return map;
  }

  static Future<void> importConfig(Map<String, dynamic> map) async {
    final provider = (map['provider'] as String?) ?? '';
    if (provider == 'webdav') {
      CloudSyncKeys.provider.set('webdav');
      CloudSyncKeys.webdavUrl.set((map['webdavUrl'] as String?) ?? '');
      CloudSyncKeys.webdavUsername
          .set((map['webdavUsername'] as String?) ?? '');
      CloudSyncKeys.webdavPassword
          .set((map['webdavPassword'] as String?) ?? '');
    } else if (provider == 'gist') {
      CloudSyncKeys.provider.set('gist');
      SyncKeys.gistGithubToken.set((map['gistGithubToken'] as String?) ?? '');
      SyncKeys.gistGithubUsername
          .set((map['gistGithubUsername'] as String?) ?? '');
    } else {
      throw const FormatException('invalid provider');
    }
    if (Get.isRegistered<CloudSyncController>()) {
      Get.find<CloudSyncController>().selectedProvider.value = provider;
      Get.find<CloudSyncController>().webdavUrl.value =
          (map['webdavUrl'] as String?) ?? '';
      Get.find<CloudSyncController>().webdavUsername.value =
          (map['webdavUsername'] as String?) ?? '';
      Get.find<CloudSyncController>().webdavPassword.value =
          (map['webdavPassword'] as String?) ?? '';
    }
  }

  static Future<String> startReceiver({
    required void Function() onReceived,
  }) async {
    await stop();
    final code = generateCode();
    _activeCode = code;
    _onReceived = onReceived;
    _server = await HttpServer.bind(InternetAddress.anyIPv4, 0);
    _activePort = _server!.port;
    _server!.listen((req) async {
      if (req.method != 'POST' || req.uri.path != '/anymex-sync-setup') {
        req.response.statusCode = HttpStatus.notFound;
        await req.response.close();
        return;
      }
      final body = await utf8.decoder.bind(req).join();
      final json = _decryptPayload(body, _activeCode ?? '');
      if (json == null) {
        req.response.statusCode = HttpStatus.unauthorized;
        await req.response.close();
        return;
      }
      try {
        final map = jsonDecode(json) as Map<String, dynamic>;
        if ((map['codeDigest'] as String?) != _digest(_activeCode ?? '')) {
          req.response.statusCode = HttpStatus.unauthorized;
          await req.response.close();
          return;
        }
        await importConfig(map);
        req.response.statusCode = HttpStatus.ok;
        req.response.write('ok');
        await req.response.close();
        _onReceived?.call();
        await stop();
      } catch (_) {
        req.response.statusCode = HttpStatus.badRequest;
        await req.response.close();
      }
    });

    _udp = await RawDatagramSocket.bind(InternetAddress.anyIPv4, 53318,
        reuseAddress: true, reusePort: false);
    _udp!.listen((event) {
      if (event != RawSocketEvent.read) return;
      final dg = _udp!.receive();
      if (dg == null) return;
      final msg = utf8.decode(dg.data);
      if (msg != 'ANYMEX_SETUP_DISCOVER|$_activeCode') return;
      final response = 'ANYMEX_SETUP_HERE|$_activePort';
      _udp!.send(utf8.encode(response), dg.address, dg.port);
    });

    _broadcastTimer = Timer.periodic(const Duration(seconds: 2), (_) {});
    return code;
  }

  static Future<ExternalSyncTransferResult> sendSetup(String code) async {
    if (code.trim().length != 6) {
      return const ExternalSyncTransferResult.failure('Invalid code');
    }
    final config = exportConfig();
    if ((config['provider'] as String).isEmpty) {
      return const ExternalSyncTransferResult.failure('No external setup');
    }
    config['codeDigest'] = _digest(code.trim());

    final socket = await RawDatagramSocket.bind(InternetAddress.anyIPv4, 0);
    try {
      socket.broadcastEnabled = true;
      final payload = utf8.encode('ANYMEX_SETUP_DISCOVER|${code.trim()}');
      InternetAddress? target;
      int? port;
      final completer = Completer<void>();
      socket.listen((event) {
        if (event != RawSocketEvent.read) return;
        final dg = socket.receive();
        if (dg == null) return;
        final msg = utf8.decode(dg.data);
        if (msg.startsWith('ANYMEX_SETUP_HERE|')) {
          target = dg.address;
          port = int.tryParse(msg.split('|').last);
          if (!completer.isCompleted) completer.complete();
        }
      });

      for (var i = 0; i < 6 && target == null; i++) {
        socket.send(payload, InternetAddress('255.255.255.255'), 53318);
        try {
          await completer.future.timeout(const Duration(milliseconds: 700));
        } catch (_) {}
      }

      if (target == null || port == null) {
        return const ExternalSyncTransferResult.failure('Device not found');
      }

      final client = HttpClient();
      try {
        final req = await client.postUrl(
            Uri.parse('http://${target!.address}:$port/anymex-sync-setup'));
        req.headers.contentType = ContentType.json;
        req.write(_encryptPayload(jsonEncode(config), code.trim()));
        final res = await req.close();
        if (res.statusCode == HttpStatus.ok) {
          return const ExternalSyncTransferResult.success();
        }
        if (res.statusCode == HttpStatus.unauthorized) {
          return const ExternalSyncTransferResult.failure('Invalid code');
        }
        return const ExternalSyncTransferResult.failure('Transfer failed');
      } finally {
        client.close(force: true);
      }
    } finally {
      socket.close();
    }
  }

  static Future<void> stop() async {
    _broadcastTimer?.cancel();
    _broadcastTimer = null;
    _udp?.close();
    _udp = null;
    await _server?.close(force: true);
    _server = null;
    _activeCode = null;
    _activePort = null;
    _onReceived = null;
  }
}
