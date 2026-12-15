import 'dart:convert';

import 'package:anymex/services/remote/remote_crypto.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  test('wrapped keys only open with the right code', () {
    final key = RemoteCrypto.randomBase64(32);
    final salt = RemoteCrypto.randomBytes(16);
    final wrapped = RemoteCrypto.wrapKey(
      deviceKey: key,
      code: '123456',
      salt: salt,
    );
    expect(
      RemoteCrypto.unwrapKey(
        wrapped: wrapped,
        code: '123456',
        saltBase64: base64Encode(salt),
      ),
      key,
    );
    expect(
      RemoteCrypto.unwrapKey(
        wrapped: wrapped,
        code: '654321',
        saltBase64: base64Encode(salt),
      ),
      isNull,
    );
  });

  test('proofs are stable and key specific', () {
    final key = RemoteCrypto.randomBase64(32);
    final other = RemoteCrypto.randomBase64(32);
    final challenge = RemoteCrypto.randomBase64(32);
    final proof = RemoteCrypto.proof(key, challenge);
    expect(RemoteCrypto.proof(key, challenge), proof);
    expect(RemoteCrypto.proof(other, challenge), isNot(proof));
  });

  test('session keys are stable and per session', () {
    final key = RemoteCrypto.randomBase64(32);
    final first = RemoteCrypto.randomBase64(32);
    final second = RemoteCrypto.randomBase64(32);
    expect(RemoteCrypto.sessionKey(key, first),
        RemoteCrypto.sessionKey(key, first));
    expect(RemoteCrypto.sessionKey(key, first),
        isNot(RemoteCrypto.sessionKey(key, second)));
  });

  test('both directions round trip', () {
    final key = RemoteCrypto.randomBase64(32);
    final server = RemoteCipher(
      keyBase64: key,
      sendDirection: 'server-to-client',
      receiveDirection: 'client-to-server',
    );
    final client = RemoteCipher(
      keyBase64: key,
      sendDirection: 'client-to-server',
      receiveDirection: 'server-to-client',
    );
    expect(client.open(server.seal(<String, dynamic>{'t': 'ready'}))?['t'],
        'ready');
    expect(
        server.open(client.seal(<String, dynamic>{'t': 'ping'}))?['t'], 'ping');
    expect(
        client.open(server.seal(<String, dynamic>{'t': 'ok', 'id': 7}))?['id'],
        7);
  });

  test('counters advance per message', () {
    final key = RemoteCrypto.randomBase64(32);
    final server = RemoteCipher(
      keyBase64: key,
      sendDirection: 'server-to-client',
      receiveDirection: 'client-to-server',
    );
    final first = server.seal(<String, dynamic>{'t': 'ok'});
    final second = server.seal(<String, dynamic>{'t': 'ok'});
    expect(first, isNot(second));
    expect(server.sendCounter, 2);
  });
}
