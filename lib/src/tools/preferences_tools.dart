import 'package:logging/logging.dart';
import 'package:mcp_dart/mcp_dart.dart' hide Logger;

import '../api_client.dart';

/// Регистрирует tools для настроек пользователя (preferences).
///
/// Tools:
/// - `get_preferences` — получить все настройки
/// - `update_preferences` — обновить несколько настроек одним вызовом
void registerPreferencesTools(McpServer server, ApiClient api) {
  final logger = Logger('PreferencesTools');

  server.registerTool(
    'get_preferences',
    description:
        'Получить все настройки пользователя (часовой пояс, рабочее время, '
        'пиковые часы и т.п.). Возвращает JSON-объект с настройками.',
    inputSchema: JsonSchema.object(),
    callback: (args, extra) async {
      try {
        logger.info('get_preferences called');
        final prefs = await api.get('/preferences');
        final map = prefs is Map
            ? Map<String, dynamic>.from(prefs)
            : <String, dynamic>{};
        return CallToolResult.fromStructuredContent({
          'ok': true,
          'preferences': map,
        });
      } catch (e) {
        logger.severe('Error in get_preferences: $e');
        return CallToolResult(
          isError: true,
          content: [TextContent(text: 'Ошибка при получении настроек: $e')],
        );
      }
    },
  );

  server.registerTool(
    'update_preferences',
    description:
        'Обновить настройки пользователя. Передай объект preferences с '
        'парами ключ-значение (значения строками), например '
        '{"work_start":"08:30","timezone":"Europe/Moscow"}. '
        'Возвращает полный обновлённый набор настроек.',
    inputSchema: JsonSchema.object(
      properties: {
        'preferences': JsonSchema.object(
          description: 'Пары ключ-значение для обновления.',
          additionalProperties: JsonSchema.string(
            description: 'Новое значение настройки (строка).',
          ),
        ),
      },
      required: ['preferences'],
    ),
    callback: (args, extra) async {
      try {
        final raw = args['preferences'];
        if (raw is! Map || raw.isEmpty) {
          return CallToolResult(
            isError: true,
            content: [
              TextContent(text: 'Поле preferences должно быть непустым объектом.'),
            ],
          );
        }
        final updates = <String, String>{};
        raw.forEach((key, value) {
          updates[key.toString()] = value.toString();
        });
        final result = await api.patch('/preferences', updates);
        final map = result is Map
            ? Map<String, dynamic>.from(result)
            : <String, dynamic>{};
        return CallToolResult.fromStructuredContent({
          'ok': true,
          'preferences': map,
        });
      } catch (e) {
        logger.severe('Error in update_preferences: $e');
        return CallToolResult(
          isError: true,
          content: [TextContent(text: 'Ошибка при обновлении настроек: $e')],
        );
      }
    },
  );
}
