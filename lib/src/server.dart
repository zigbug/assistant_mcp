import 'package:logging/logging.dart';
import 'package:mcp_dart/mcp_dart.dart' hide Logger;

import 'api_client.dart';
import 'config.dart';
import 'tools/device_tools.dart';
import 'tools/events_tools.dart';
import 'tools/plans_tools.dart';
import 'tools/preferences_tools.dart';
import 'tools/projects_tools.dart';
import 'tools/tasks_tools.dart';
import 'tools/time_tools.dart';

/// Создаёт и настраивает MCP-сервер.
///
/// Регистрирует все tools, resources и prompts.
/// Сервер использует stdio транспорт для локального взаимодействия
/// с MCP-клиентами (Qwen Desktop, Claude Desktop и др.).
McpServer createMcpServer(Config config, ApiClient api) {
  final logger = Logger('McpServer');

  // Создаём MCP-сервер с объявлением capabilities
  final server = McpServer(
    Implementation(name: config.serverName, version: config.serverVersion),
    options: McpServerOptions(
      capabilities: ServerCapabilities(tools: ServerCapabilitiesTools()),
    ),
  );

  // Регистрируем tools для задач
  logger.info('Registering tasks tools...');
  registerTasksTools(server, api);

  // Регистрируем tools для планов
  logger.info('Registering plans tools...');
  registerPlansTools(server, api);

  // Регистрируем tools для событий
  logger.info('Registering events tools...');
  registerEventsTools(server, api);

  // Регистрируем tool для времени
  logger.info('Registering projects tools...');
  registerProjectsTools(server, api);

  logger.info('Registering time tools...');
  registerTimeTools(server, api);

  // Регистрируем tools для device tokens и настроек
  logger.info('Registering device token tools...');
  registerDeviceTools(server, api);

  logger.info('Registering preferences tools...');
  registerPreferencesTools(server, api);

  logger.info('✓ All tools registered successfully');
  logger.info('  - Tasks: list_tasks, create_task, update_task, delete_task');
  logger.info(
    '  - Plans: get_today_plan, generate_plan, get_plan_stats, '
    'update_plan_item, delete_plan',
  );
  logger.info(
    '  - Events: list_events, create_event, update_event, delete_event',
  );
  logger.info('  - Time: get_current_time');
  logger.info(
    '  - Projects: list_projects, create_project, get_project, '
    'update_project, delete_project',
  );
  logger.info(
    '  - Devices: register_device_token, unregister_device_token',
  );
  logger.info('  - Preferences: get_preferences, update_preferences');

  return server;
}
