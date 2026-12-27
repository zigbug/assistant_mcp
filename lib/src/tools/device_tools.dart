import 'package:logging/logging.dart';
import 'package:mcp_dart/mcp_dart.dart' hide Logger;

import '../api_client.dart';

/// Регистрирует tools для регистрации FCM-токенов устройств.
///
/// Tools:
/// - `register_device_token` — сохранить/активировать токен устройства
/// - `unregister_device_token` — деактивировать токен устройства
void registerDeviceTools(McpServer server, ApiClient api) {
  final logger = Logger('DeviceTools');

  server.registerTool(
    'register_device_token',
    description:
        'Зарегистрировать FCM-токен устройства для push-уведомлений. '
        'Токен сохраняется в бэкенде и привязывается к устройству.',
    inputSchema: JsonSchema.object(
      properties: {
        'token': JsonSchema.string(
          description: 'FCM registration token устройства.',
        ),
        'platform': JsonSchema.string(
          description: 'Платформа устройства: android, ios, wear.',
        ),
      },
      required: ['token'],
    ),
    callback: (args, extra) async {
      try {
        final token = args['token'];
        if (token is! String || token.trim().isEmpty) {
          return CallToolResult(
            isError: true,
            content: [TextContent(text: 'Не указан token устройства.')],
          );
        }
        final platform = args['platform'];
        final body = <String, dynamic>{'token': token.trim()};
        if (platform is String && platform.trim().isNotEmpty) {
          body['platform'] = platform.trim();
        }
        await api.post('/device-tokens', body);
        return CallToolResult.fromStructuredContent({
          'ok': true,
          'registered': true,
        });
      } catch (e) {
        logger.severe('Error in register_device_token: $e');
        return CallToolResult(
          isError: true,
          content: [TextContent(text: 'Ошибка при регистрации токена: $e')],
        );
      }
    },
  );

  server.registerTool(
    'unregister_device_token',
    description:
        'Удалить (деактивировать) FCM-токен устройства, например при выходе '
        'из аккаунта.',
    inputSchema: JsonSchema.object(
      properties: {
        'token': JsonSchema.string(
          description: 'FCM registration token устройства.',
        ),
      },
      required: ['token'],
    ),
    callback: (args, extra) async {
      try {
        final token = args['token'];
        if (token is! String || token.trim().isEmpty) {
          return CallToolResult(
            isError: true,
            content: [TextContent(text: 'Не указан token устройства.')],
          );
        }
        await api.delete(
          '/device-tokens',
          queryParams: {'token': token.trim()},
        );
        return CallToolResult.fromStructuredContent({
          'ok': true,
          'unregistered': true,
        });
      } catch (e) {
        logger.severe('Error in unregister_device_token: $e');
        return CallToolResult(
          isError: true,
          content: [TextContent(text: 'Ошибка при удалении токена: $e')],
        );
      }
    },
  );
}
