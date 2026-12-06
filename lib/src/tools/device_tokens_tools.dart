import 'package:logging/logging.dart';
import 'package:mcp_dart/mcp_dart.dart' hide Logger;

import '../api_client.dart';

/// Регистрирует tools для FCM-токенов устройств.
///
/// Tools:
/// - `register_device_token` — сохранить/обновить FCM token устройства
/// - `unregister_device_token` — деактивировать FCM token устройства
void registerDeviceTokensTools(McpServer server, ApiClient api) {
  final logger = Logger('DeviceTokensTools');

  server.registerTool(
    'register_device_token',
    description:
        'Зарегистрировать FCM-токен устройства для push-уведомлений. '
        'Вызывать при старте приложения и при обновлении токена. '
        'Повторный вызов с тем же токеном безопасен (upsert).',
    inputSchema: JsonSchema.object(
      properties: {
        'token': JsonSchema.string(
          description: 'FCM registration token устройства',
        ),
        'platform': JsonSchema.string(
          description: 'Платформа устройства (например: android, ios, wearos)',
        ),
      },
      required: ['token'],
    ),
    callback: (args, extra) async {
      try {
        final token = (args['token'] as String?)?.trim();
        if (token == null || token.isEmpty) {
          return CallToolResult(
            isError: true,
            content: [TextContent(text: 'Параметр "token" обязателен.')],
          );
        }
        final platform = (args['platform'] as String?)?.trim();
        logger.info('register_device_token called (platform=${platform ?? "-"})');
        await api.post('/device-tokens', {
          'token': token,
          if (platform != null && platform.isNotEmpty) 'platform': platform,
        });
        return CallToolResult(
          content: [TextContent(text: 'FCM token registered.')],
        );
      } catch (e) {
        logger.severe('Error in register_device_token: $e');
        return CallToolResult(
          isError: true,
          content: [TextContent(text: 'Ошибка регистрации FCM token: $e')],
        );
      }
    },
  );

  server.registerTool(
    'unregister_device_token',
    description: 'Деактивировать FCM-токен устройства (logout/отключение пушей).',
    inputSchema: JsonSchema.object(
      properties: {
        'token': JsonSchema.string(
          description: 'FCM registration token устройства',
        ),
      },
      required: ['token'],
    ),
    callback: (args, extra) async {
      try {
        final token = (args['token'] as String?)?.trim();
        if (token == null || token.isEmpty) {
          return CallToolResult(
            isError: true,
            content: [TextContent(text: 'Параметр "token" обязателен.')],
          );
        }
        logger.info('unregister_device_token called');
        // Backend принимает token в query.
        await api.delete('/device-tokens?token=${Uri.encodeQueryComponent(token)}');
        return CallToolResult(
          content: [TextContent(text: 'FCM token unregistered.')],
        );
      } catch (e) {
        logger.severe('Error in unregister_device_token: $e');
        return CallToolResult(
          isError: true,
          content: [TextContent(text: 'Ошибка деактивации FCM token: $e')],
        );
      }
    },
  );
}
