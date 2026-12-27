import 'dart:async';
import 'dart:io';

import 'package:mcp_dart/mcp_dart.dart' hide Logger;

import '../config.dart';
import 'jwt_verifier.dart';

/// Сравнение строк за постоянное время (для внутреннего ключа).
bool constantTimeEquals(String a, String b) {
  final aBytes = a.codeUnits;
  final bBytes = b.codeUnits;
  var diff = aBytes.length ^ bBytes.length;
  final len = aBytes.length > bBytes.length ? aBytes.length : bBytes.length;
  for (var i = 0; i < len; i++) {
    final x = i < aBytes.length ? aBytes[i] : 0;
    final y = i < bBytes.length ? bBytes[i] : 0;
    diff |= x ^ y;
  }
  return diff == 0;
}

/// Создаёт authenticationHandler для StreamableMcpServer.
///
/// Два способа доступа:
/// 1. Публичный: `Authorization: Bearer <JWT>` (aud=assistant,
///    scope=assistant:use), проверяется локально по JWKS.
/// 2. Внутренний (OpenCode -> MCP): заголовок `x-mcp-internal-key` с
///    секретом `MCP_INTERNAL_KEY` (fallback — `API_KEY`). Наружу этот ключ
///    не отдаётся reverse proxy.
FutureOr<StreamableMcpAuthenticationResult> Function(HttpRequest)
    createMcpAuthHandler(
  Config config,
  JwtVerifier verifier,
) {
  return (HttpRequest request) {
    if (config.internalKey.isNotEmpty) {
      final provided = request.headers.value('x-mcp-internal-key');
      if (provided != null &&
          provided.isNotEmpty &&
          constantTimeEquals(provided, config.internalKey)) {
        return const StreamableMcpAuthenticationResult.allow();
      }
    }

    if (!config.authRequired) {
      return const StreamableMcpAuthenticationResult.allow();
    }

    final authHeader = request.headers.value(HttpHeaders.authorizationHeader);
    if (authHeader == null || authHeader.trim().isEmpty) {
      return const StreamableMcpAuthenticationResult.unauthorized(
        errorDescription: 'missing_token',
      );
    }

    return _authenticate(authHeader, verifier, config);
  };
}

Future<StreamableMcpAuthenticationResult> _authenticate(
  String authHeader,
  JwtVerifier verifier,
  Config config,
) async {
  try {
    await verifier.verifyAuthorizationHeader(authHeader);
    return const StreamableMcpAuthenticationResult.allow();
  } on AuthException catch (e) {
    if (e.code == 'insufficient_scope') {
      return StreamableMcpAuthenticationResult.insufficientScope(
        scope: config.authRequiredScope,
        errorDescription: 'insufficient_scope',
      );
    }
    return StreamableMcpAuthenticationResult.unauthorized(
      errorDescription: e.code,
    );
  } catch (_) {
    return const StreamableMcpAuthenticationResult.unauthorized(
      errorDescription: 'invalid_token',
    );
  }
}
