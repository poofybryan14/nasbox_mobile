import 'dart:convert';
import 'dart:math';

import 'package:cryptography/cryptography.dart';

String newNonce() {
  final r = Random.secure();
  return List.generate(16, (_) => r.nextInt(256).toRadixString(16).padLeft(2, '0')).join();
}

/// Vérifie la réponse au ping signé (voir backend/ping_signed.go).
Future<bool> verifyPing(Map<dynamic, dynamic> json, String nonce, String publicKey) async {
  final sig = json['sig'];
  if (sig is! String) return false;
  try {
    return await Ed25519().verify(
      utf8.encode('nasbox-ping:$nonce'),
      signature: Signature(
        base64Decode(sig),
        publicKey: SimplePublicKey(base64Decode(publicKey), type: KeyPairType.ed25519),
      ),
    );
  } catch (_) {
    return false;
  }
}
