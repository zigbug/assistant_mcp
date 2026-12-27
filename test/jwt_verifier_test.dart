import 'dart:convert';

import 'package:assistant_mcp/assistant_mcp.dart';
import 'package:cryptography/cryptography.dart';
import 'package:cryptography/dart.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:test/test.dart';

String _b64u(List<int> bytes) =>
    base64Url.encode(bytes).replaceAll('=', '');

String _b64uJson(Object value) => _b64u(utf8.encode(jsonEncode(value)));

class _TestSigner {
  _TestSigner(this.keyPair, this.publicKey, this.kid);

  final SimpleKeyPair keyPair;
  final SimplePublicKey publicKey;
  final String kid;

  static Future<_TestSigner> create({String kid = 'test-key-1'}) async {
    final keyPair = await DartEd25519().newKeyPair();
    final publicKey = await keyPair.extractPublicKey();
    return _TestSigner(keyPair, publicKey, kid);
  }

  Map<String, dynamic> get jwks => {
        'keys': [
          {
            'kty': 'OKP',
            'crv': 'Ed25519',
            'alg': 'EdDSA',
            'use': 'sig',
            'kid': kid,
            'x': _b64u(publicKey.bytes),
          },
        ],
      };

  Future<String> sign(
    Map<String, dynamic> payload, {
    String? alg,
    String? headerKid,
  }) async {
    final header = {
      'alg': alg ?? 'EdDSA',
      'kid': headerKid ?? kid,
      'typ': 'JWT',
    };
    final signingInput = '${_b64uJson(header)}.${_b64uJson(payload)}';
    final signature = await DartEd25519().sign(
      utf8.encode(signingInput),
      keyPair: keyPair,
    );
    return '$signingInput.${_b64u(signature.bytes)}';
  }
}

void main() {
  const issuer = 'https://fdsauth.905911.ru';
  const audience = 'assistant';
  const scope = 'assistant:use';

  late _TestSigner signer;
  late JwtVerifier verifier;

  Map<String, dynamic> claims({Map<String, dynamic> overrides = const {}}) {
    final now = DateTime.now().toUtc().millisecondsSinceEpoch ~/ 1000;
    return {
      'iss': issuer,
      'sub': 'user-1',
      'login': 'denis',
      'aud': [audience, issuer],
      'scope': [scope],
      'iat': now - 10,
      'nbf': now - 10,
      'exp': now + 900,
      ...overrides,
    };
  }

  setUp(() async {
    signer = await _TestSigner.create();
    final client = MockClient((request) async {
      if (request.url.toString() == '$issuer/.well-known/jwks.json') {
        return http.Response(
          jsonEncode(signer.jwks),
          200,
          headers: {'content-type': 'application/json'},
        );
      }
      return http.Response('not found', 404);
    });
    final cache = JwksCache(
      jwksUrl: '$issuer/.well-known/jwks.json',
      client: client,
      ttl: const Duration(minutes: 10),
    );
    verifier = JwtVerifier(
      issuer: issuer,
      audience: audience,
      requiredScope: scope,
      jwksCache: cache,
    );
  });

  test('accepts valid EdDSA token and returns claims', () async {
    final token = await signer.sign(claims());
    final result = await verifier.verifyAuthorizationHeader('Bearer $token');
    expect(result.sub, 'user-1');
    expect(result.login, 'denis');
    expect(result.scopes, contains(scope));
  });

  test('rejects expired token', () async {
    final past = DateTime.now().toUtc().millisecondsSinceEpoch ~/ 1000 - 3600;
    final token = await signer.sign(claims(overrides: {'exp': past}));
    await expectLater(
      verifier.verifyToken(token),
      throwsA(
        isA<AuthException>().having((e) => e.code, 'code', 'token_expired'),
      ),
    );
  });

  test('rejects missing audience', () async {
    final token = await signer.sign(claims(overrides: {'aud': ['other']}));
    await expectLater(
      verifier.verifyToken(token),
      throwsA(
        isA<AuthException>().having((e) => e.code, 'code', 'forbidden'),
      ),
    );
  });

  test('rejects missing scope', () async {
    final token = await signer.sign(claims(overrides: {'scope': ['other:use']}));
    await expectLater(
      verifier.verifyToken(token),
      throwsA(
        isA<AuthException>()
            .having((e) => e.code, 'code', 'insufficient_scope'),
      ),
    );
  });

  test('rejects token with invalid signature', () async {
    final token = await signer.sign(claims());
    final parts = token.split('.');
    final tamperedPayload = _b64uJson(
      claims(overrides: {'login': 'someone-else'}),
    );
    final tampered = '${parts[0]}.$tamperedPayload.${parts[2]}';
    await expectLater(
      verifier.verifyToken(tampered),
      throwsA(
        isA<AuthException>().having((e) => e.code, 'code', 'invalid_token'),
      ),
    );
  });

  test('rejects unknown signing key', () async {
    final token = await signer.sign(claims(), headerKid: 'unknown-kid');
    await expectLater(
      verifier.verifyToken(token),
      throwsA(
        isA<AuthException>().having((e) => e.code, 'code', 'invalid_token'),
      ),
    );
  });

  test('missing bearer token', () async {
    await expectLater(
      verifier.verifyAuthorizationHeader(null),
      throwsA(
        isA<AuthException>().having((e) => e.code, 'code', 'missing_token'),
      ),
    );
  });

  test('constant time compare', () {
    expect(constantTimeEquals('abc', 'abc'), isTrue);
    expect(constantTimeEquals('abc', 'abd'), isFalse);
    expect(constantTimeEquals('abc', 'abcd'), isFalse);
  });
}
