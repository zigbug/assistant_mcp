import 'dart:convert';

import 'package:cryptography/dart.dart';
import 'package:cryptography/cryptography.dart';
import 'package:http/http.dart' as http;
import 'package:logging/logging.dart';

/// Ошибка проверки access-токена.
///
/// Не содержит исходный токен и другие секреты.
class AuthException implements Exception {
  const AuthException(this.code, this.message, {this.statusCode = 401});

  final String code;
  final String message;
  final int statusCode;

  @override
  String toString() => 'AuthException($statusCode, $code)';
}

/// Проверенные claims access-токена.
class AuthClaims {
  const AuthClaims({
    required this.sub,
    required this.login,
    required this.scopes,
    required this.claims,
  });

  final String sub;
  final String? login;
  final List<String> scopes;
  final Map<String, dynamic> claims;
}

/// Кэш публичных ключей JWKS (Ed25519/OKP) с периодическим обновлением.
class JwksCache {
  JwksCache({
    required this.jwksUrl,
    http.Client? client,
    this.ttl = const Duration(minutes: 10),
    DateTime Function()? clock,
  })  : _client = client ?? http.Client(),
        _clock = clock ?? DateTime.now;

  final String jwksUrl;
  final Duration ttl;
  final http.Client _client;
  final DateTime Function() _clock;
  final Logger _logger = Logger('JwksCache');

  final Map<String, List<int>> _keys = {};
  DateTime? _fetchedAt;
  DateTime? _lastForcedRefreshAt;
  Future<void>? _inFlight;

  bool get hasKeys => _keys.isNotEmpty;

  bool get _isFresh {
    final fetchedAt = _fetchedAt;
    if (fetchedAt == null || _keys.isEmpty) return false;
    return _clock().difference(fetchedAt) < ttl;
  }

  Future<void> refresh({bool force = false}) {
    if (!force && _isFresh) return Future<void>.value();
    final existing = _inFlight;
    if (existing != null) return existing;
    final future = _doRefresh().whenComplete(() => _inFlight = null);
    _inFlight = future;
    return future;
  }

  Future<void> _doRefresh() async {
    try {
      final response = await _client.get(
        Uri.parse(jwksUrl),
        headers: const {'Accept': 'application/json'},
      ).timeout(const Duration(seconds: 10));
      if (response.statusCode != 200) {
        throw StateError('JWKS HTTP ${response.statusCode}');
      }
      final decoded = jsonDecode(response.body);
      if (decoded is! Map) throw const FormatException('JWKS is not an object');
      final rawKeys = decoded['keys'];
      if (rawKeys is! List) throw const FormatException('JWKS keys missing');

      final loaded = <String, List<int>>{};
      for (final item in rawKeys) {
        if (item is! Map) continue;
        final kid = item['kid'];
        final kty = item['kty'];
        final crv = item['crv'];
        final alg = item['alg'];
        if (kid is! String || kid.isEmpty) continue;
        if (kty != 'OKP' || crv != 'Ed25519') continue;
        if (alg != null && alg != 'EdDSA') continue;
        final x = item['x'];
        if (x is! String || x.isEmpty) continue;
        try {
          final bytes = base64Url.decode(base64Url.normalize(x));
          if (bytes.length != 32) continue;
          loaded[kid] = bytes;
        } on FormatException {
          continue;
        }
      }
      if (loaded.isEmpty) {
        throw const FormatException('JWKS has no Ed25519 keys');
      }
      _keys
        ..clear()
        ..addAll(loaded);
      _fetchedAt = _clock();
      _logger.info('JWKS loaded: ${_keys.length} key(s)');
    } catch (e) {
      // Если есть кэш — продолжаем работать по нему (до истечения токенов).
      if (_keys.isNotEmpty) {
        _logger.warning('JWKS refresh failed, using cached keys: $e');
        return;
      }
      _logger.severe('JWKS refresh failed: $e');
      throw const AuthException(
        'auth_unavailable',
        'authentication key service is unavailable',
      );
    }
  }

  Future<List<int>> keyForKid(String kid) async {
    var key = _keys[kid];
    if (key != null) {
      if (!_isFresh) {
        try {
          await refresh(force: true);
        } on AuthException {
          // оставляем кэшированный ключ
        }
        key = _keys[kid] ?? key;
      }
      return key;
    }

    final now = _clock();
    final last = _lastForcedRefreshAt;
    if (last != null && now.difference(last) < const Duration(seconds: 5)) {
      throw const AuthException('invalid_token', 'unknown signing key');
    }
    _lastForcedRefreshAt = now;
    await refresh(force: true);
    key = _keys[kid];
    if (key == null) {
      throw const AuthException('invalid_token', 'unknown signing key');
    }
    return key;
  }
}

/// Локальная проверка access JWT (EdDSA/Ed25519) по JWKS auth-service.
///
/// Проверяет подпись, `iss`, `aud`, `exp`, `nbf`, `sub` и требуемый scope.
/// Никогда не логирует токен.
class JwtVerifier {
  JwtVerifier({
    required this.issuer,
    required this.audience,
    required this.requiredScope,
    required this.jwksCache,
    this.leeway = const Duration(seconds: 60),
    DateTime Function()? clock,
  }) : _clock = clock ?? DateTime.now;

  final String issuer;
  final String audience;
  final String requiredScope;
  final JwksCache jwksCache;
  final Duration leeway;
  final DateTime Function() _clock;

  Future<void> warmUp() async {
    await jwksCache.refresh();
  }

  Future<AuthClaims> verifyAuthorizationHeader(String? authorization) async {
    if (authorization == null || authorization.trim().isEmpty) {
      throw const AuthException('missing_token', 'missing bearer token');
    }
    final parts = authorization.trim().split(RegExp(r'\s+'));
    if (parts.length != 2 ||
        parts[0].toLowerCase() != 'bearer' ||
        parts[1].isEmpty) {
      throw const AuthException(
        'invalid_token',
        'invalid authorization header',
      );
    }
    return verifyToken(parts[1]);
  }

  Future<AuthClaims> verifyToken(String token) async {
    final segments = token.split('.');
    if (segments.length != 3) {
      throw const AuthException('invalid_token', 'malformed token');
    }

    final Map<String, dynamic> header;
    final Map<String, dynamic> payload;
    final List<int> signatureBytes;
    try {
      header = _decodeJsonObject(segments[0]);
      payload = _decodeJsonObject(segments[1]);
      signatureBytes = base64Url.decode(base64Url.normalize(segments[2]));
    } catch (_) {
      throw const AuthException('invalid_token', 'malformed token');
    }

    if (header['alg'] != 'EdDSA') {
      throw const AuthException('invalid_token', 'unsupported token algorithm');
    }
    final kid = header['kid'];
    if (kid is! String || kid.isEmpty) {
      throw const AuthException('invalid_token', 'missing signing key id');
    }
    if (signatureBytes.length != 64) {
      throw const AuthException('invalid_token', 'malformed signature');
    }

    final keyBytes = await jwksCache.keyForKid(kid);
    final signingInput = utf8.encode('${segments[0]}.${segments[1]}');
    bool signatureOk;
    try {
      signatureOk = await DartEd25519().verify(
        signingInput,
        signature: Signature(
          signatureBytes,
          publicKey: SimplePublicKey(keyBytes, type: KeyPairType.ed25519),
        ),
      );
    } catch (_) {
      signatureOk = false;
    }
    if (!signatureOk) {
      throw const AuthException('invalid_token', 'invalid token signature');
    }

    // Проверка claims.
    final now = _clock().toUtc().millisecondsSinceEpoch ~/ 1000;
    final leewaySeconds = leeway.inSeconds;

    if (payload['iss'] != issuer) {
      throw const AuthException('invalid_token', 'invalid token issuer');
    }

    final exp = _asSeconds(payload['exp']);
    if (exp == null) {
      throw const AuthException('invalid_token', 'token has no expiration');
    }
    if (now > exp + leewaySeconds) {
      throw const AuthException('token_expired', 'token expired');
    }

    final nbf = _asSeconds(payload['nbf']);
    if (nbf != null && now + leewaySeconds < nbf) {
      throw const AuthException('invalid_token', 'token not yet valid');
    }

    final audiences = _stringList(payload['aud']);
    if (!audiences.contains(audience)) {
      throw const AuthException(
        'forbidden',
        'token audience not allowed',
        statusCode: 403,
      );
    }

    final sub = payload['sub'];
    if (sub is! String || sub.isEmpty) {
      throw const AuthException('invalid_token', 'invalid token subject');
    }

    final scopes = _stringList(payload['scope']);
    if (requiredScope.isNotEmpty && !scopes.contains(requiredScope)) {
      throw const AuthException(
        'insufficient_scope',
        'insufficient scope',
        statusCode: 403,
      );
    }

    return AuthClaims(
      sub: sub,
      login: payload['login'] is String ? payload['login'] as String : null,
      scopes: scopes,
      claims: Map<String, dynamic>.unmodifiable(payload),
    );
  }

  static Map<String, dynamic> _decodeJsonObject(String segment) {
    final decoded = utf8.decode(base64Url.decode(base64Url.normalize(segment)));
    final value = jsonDecode(decoded);
    if (value is! Map) throw const FormatException('not a JSON object');
    return Map<String, dynamic>.from(value);
  }

  static int? _asSeconds(dynamic value) {
    if (value is num) return value.toInt();
    if (value is String) return int.tryParse(value);
    return null;
  }

  static List<String> _stringList(dynamic value) {
    if (value is List) {
      return value.map((e) => e.toString()).where((e) => e.isNotEmpty).toList();
    }
    if (value is String) {
      // OAuth scope может быть строкой, разделённой пробелами; на всякий случай
      // поддерживаем и запятые.
      return value
          .split(RegExp(r'[\s,]+'))
          .where((e) => e.isNotEmpty)
          .toList();
    }
    return const [];
  }
}
