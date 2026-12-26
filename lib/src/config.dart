import 'dart:io';

import 'package:dotenv/dotenv.dart';

/// Конфигурация MCP-сервера.
///
/// Загружает настройки с приоритетом: переменные окружения > .env файл > дефолты.
///
/// В локальной разработке сервер запускается без .env — используются дефолты,
/// совместимые с локальным бэкендом (localhost:8081, dev-ключ).
/// В продакшене (Docker / VPS) значения задаются через env-переменные.
///
/// Секреты (API_KEY, MCP_INTERNAL_KEY) не попадают в [toString].
class Config {
  /// URL бэкенда (без trailing slash)
  final String backendUrl;

  /// API-ключ для аутентификации на бэкенде (внутренний контур).
  final String apiKey;

  /// Имя MCP-сервера (сообщается клиентам через MCP-протокол)
  final String serverName;

  /// Версия MCP-сервера (сообщается клиентам)
  final String serverVersion;

  /// HTTP-путь MCP-эндпоинта (по умолчанию `/mcp`).
  final String mcpPath;

  /// Включает проверку Bearer JWT на HTTP `/mcp`.
  final bool authRequired;

  /// Ожидаемый `iss` access-токена.
  final String authIssuer;

  /// URL публичных ключей auth-service (JWKS).
  final String authJwksUrl;

  /// Ожидаемый `aud` access-токена (slug сервиса `assistant`).
  final String authAudience;

  /// Требуемый scope в access-токене.
  final String authRequiredScope;

  /// TTL кэша JWKS в секундах.
  final int authJwksTtlSeconds;

  /// Допуск часов при проверке `exp`/`nbf`, в секундах.
  final int authLeewaySeconds;

  /// Внутренний ключ для server-to-server доступа (OpenCode -> MCP).
  /// Пусто — внутренний доступ по ключу отключён.
  final String internalKey;

  /// Публичный URL MCP-ресурса (для OAuth Protected Resource metadata).
  final String publicResourceUrl;

  Config._({
    required this.backendUrl,
    required this.apiKey,
    required this.serverName,
    required this.serverVersion,
    required this.mcpPath,
    required this.authRequired,
    required this.authIssuer,
    required this.authJwksUrl,
    required this.authAudience,
    required this.authRequiredScope,
    required this.authJwksTtlSeconds,
    required this.authLeewaySeconds,
    required this.internalKey,
    required this.publicResourceUrl,
  });

  /// Загружает конфигурацию с учётом приоритетов:
  /// переменные окружения > .env файл > дефолты для локальной разработки.
  factory Config.load() {
    final env = DotEnv(includePlatformEnvironment: true);

    // Пытаемся загрузить .env файл, если он существует в рабочей директории
    final envFile = File('.env');
    if (envFile.existsSync()) {
      env.load(['.env']);
    }

    String path = env['MCP_PATH'] ?? '/mcp';
    if (!path.startsWith('/')) path = '/$path';

    // Внутренний доступ OpenCode: отдельный ключ; для обратной совместимости
    // допускаем API_KEY, если MCP_INTERNAL_KEY не задан явно.
    final internalKey = (env['MCP_INTERNAL_KEY'] ?? env['API_KEY'] ?? '').trim();

    return Config._(
      backendUrl: env['BACKEND_URL'] ?? 'http://localhost:8081/api/v1',
      apiKey: env['API_KEY'] ?? 'dev-key-change-me-in-production',
      serverName: env['SERVER_NAME'] ?? 'assistant-mcp',
      serverVersion: env['SERVER_VERSION'] ?? '0.2.0',
      mcpPath: path == '/' ? '/mcp' : path,
      authRequired: _parseBool(env['AUTH_REQUIRED'], defaultValue: true),
      authIssuer:
          env['AUTH_ISSUER'] ?? 'https://fdsauth.905911.ru',
      authJwksUrl: env['AUTH_JWKS_URL'] ??
          'https://fdsauth.905911.ru/.well-known/jwks.json',
      authAudience: env['AUTH_AUDIENCE'] ?? 'assistant',
      authRequiredScope:
          env['AUTH_REQUIRED_SCOPE'] ?? 'assistant:use',
      authJwksTtlSeconds:
          int.tryParse(env['AUTH_JWKS_TTL_SECONDS'] ?? '') ?? 600,
      authLeewaySeconds:
          int.tryParse(env['AUTH_LEEWAY_SECONDS'] ?? '') ?? 60,
      internalKey: internalKey,
      publicResourceUrl: env['PUBLIC_RESOURCE_URL'] ??
          'https://assistant.905911.ru:8444/mcp',
    );
  }

  static bool _parseBool(String? value, {required bool defaultValue}) {
    if (value == null || value.trim().isEmpty) return defaultValue;
    final v = value.trim().toLowerCase();
    if (const {'1', 'true', 'yes', 'on'}.contains(v)) return true;
    if (const {'0', 'false', 'no', 'off'}.contains(v)) return false;
    return defaultValue;
  }

  @override
  String toString() {
    return 'Config(backendUrl: $backendUrl, serverName: $serverName, '
        'serverVersion: $serverVersion, mcpPath: $mcpPath, '
        'authRequired: $authRequired, authIssuer: $authIssuer, '
        'authAudience: $authAudience, authRequiredScope: $authRequiredScope, '
        'apiKey: ${'*' * apiKey.length}, '
        'internalKey: ${internalKey.isEmpty ? '<disabled>' : '***'})';
  }
}
