import 'dart:convert';
import 'dart:math';
import 'dart:typed_data';

import 'package:crypto/crypto.dart' as crypto;
import 'package:pointycastle/export.dart';

class RemoteCrypto {
  static const int iterations = 120000;

  static final Random _random = Random.secure();

  static Uint8List randomBytes(int length) {
    final bytes = Uint8List(length);
    for (var i = 0; i < length; i++) {
      bytes[i] = _random.nextInt(256);
    }
    return bytes;
  }

  static String randomBase64(int length) => base64Encode(randomBytes(length));

  static String randomCode() =>
      List<int>.generate(6, (_) => _random.nextInt(10)).join();

  static Uint8List deriveFromCode(String code, Uint8List salt) {
    final derivator = PBKDF2KeyDerivator(HMac(SHA256Digest(), 64))
      ..init(Pbkdf2Parameters(salt, iterations, 32));
    return derivator.process(Uint8List.fromList(utf8.encode(code)));
  }

  static String proof(String keyBase64, String challengeBase64) {
    final hmac = crypto.Hmac(crypto.sha256, base64Decode(keyBase64));
    return base64Encode(hmac.convert(base64Decode(challengeBase64)).bytes);
  }

  static String sessionKey(String keyBase64, String challengeBase64) {
    final hmac = crypto.Hmac(crypto.sha256, base64Decode(keyBase64));
    return base64Encode(
      hmac
          .convert(
              utf8.encode('anymex-session:') + base64Decode(challengeBase64))
          .bytes,
    );
  }

  static Uint8List gcmEncrypt(
    Uint8List key,
    Uint8List nonce,
    Uint8List clear,
  ) {
    final cipher = GCMBlockCipher(AESEngine())
      ..init(
        true,
        AEADParameters(
          KeyParameter(key),
          128,
          nonce,
          Uint8List.fromList(utf8.encode('anymex-remote-v2')),
        ),
      );
    return cipher.process(clear);
  }

  static Uint8List gcmDecrypt(
    Uint8List key,
    Uint8List nonce,
    Uint8List cipherText,
  ) {
    final cipher = GCMBlockCipher(AESEngine())
      ..init(
        false,
        AEADParameters(
          KeyParameter(key),
          128,
          nonce,
          Uint8List.fromList(utf8.encode('anymex-remote-v2')),
        ),
      );
    return cipher.process(cipherText);
  }

  static String wrapKey({
    required String deviceKey,
    required String code,
    required Uint8List salt,
  }) {
    final wrappingKey = deriveFromCode(code, salt);
    final nonce = randomBytes(12);
    final sealed = gcmEncrypt(
      wrappingKey,
      nonce,
      Uint8List.fromList(base64Decode(deviceKey)),
    );
    return base64Encode(Uint8List.fromList([...nonce, ...sealed]));
  }

  static String? unwrapKey({
    required String wrapped,
    required String code,
    required String saltBase64,
  }) {
    try {
      final raw = base64Decode(wrapped);
      final nonce = Uint8List.fromList(raw.sublist(0, 12));
      final sealed = Uint8List.fromList(raw.sublist(12));
      final clear = gcmDecrypt(
        deriveFromCode(code, Uint8List.fromList(base64Decode(saltBase64))),
        nonce,
        sealed,
      );
      return base64Encode(clear);
    } catch (_) {
      return null;
    }
  }

  static Uint8List directionTag(String direction) {
    final digest =
        crypto.sha256.convert(utf8.encode('anymex-remote-v2:$direction')).bytes;
    return Uint8List.fromList(digest.sublist(0, 4));
  }
}

class RemoteCipher {
  RemoteCipher({
    required String keyBase64,
    required String sendDirection,
    required String receiveDirection,
  })  : _key = Uint8List.fromList(base64Decode(keyBase64)),
        _sendTag = RemoteCrypto.directionTag(sendDirection),
        _receiveTag = RemoteCrypto.directionTag(receiveDirection);

  final Uint8List _key;
  final Uint8List _sendTag;
  final Uint8List _receiveTag;

  int _sendCounter = 0;
  int _receiveCounter = 0;

  Uint8List _nonce(Uint8List tag, int counter) {
    final nonce = Uint8List(12);
    nonce.setRange(0, 4, tag);
    final view = ByteData.sublistView(nonce, 4);
    view.setUint64(0, counter);
    return nonce;
  }

  String seal(Map<String, dynamic> message) {
    final nonce = _nonce(_sendTag, _sendCounter++);
    final plain = Uint8List.fromList(utf8.encode(jsonEncode(message)));
    final sealed = RemoteCrypto.gcmEncrypt(_key, nonce, plain);
    return jsonEncode(<String, dynamic>{
      't': 'enc',
      'd': base64Encode(sealed),
    });
  }

  Map<String, dynamic>? open(String raw) {
    try {
      final envelope = jsonDecode(raw) as Map<String, dynamic>;
      if (envelope['t'] != 'enc') return null;
      final sealed = base64Decode(envelope['d'] as String);
      final nonce = _nonce(_receiveTag, _receiveCounter);
      final plain = RemoteCrypto.gcmDecrypt(_key, nonce, sealed);
      _receiveCounter++;
      return jsonDecode(utf8.decode(plain)) as Map<String, dynamic>;
    } catch (_) {
      return null;
    }
  }

  int get sendCounter => _sendCounter;
  int get receiveCounter => _receiveCounter;
}
