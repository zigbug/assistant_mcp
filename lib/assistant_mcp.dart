/// Assistant MCP Server — MCP-сервер для AI-ассистента.
///
/// Предоставляет tools для управления задачами, проектами, событиями
/// и планами на день через взаимодействие с бэкендом assistant_backend.
library;

export 'src/api_client.dart';
export 'src/auth/jwt_verifier.dart';
export 'src/auth/mcp_auth.dart';
export 'src/config.dart';
export 'src/server.dart';
export 'src/tools/device_tools.dart';
export 'src/tools/events_tools.dart';
export 'src/tools/plans_tools.dart';
export 'src/tools/preferences_tools.dart';
export 'src/tools/projects_tools.dart';
export 'src/tools/tasks_tools.dart';
export 'src/tools/time_tools.dart';
