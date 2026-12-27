# Assistant MCP Server

MCP-сервер для AI-ассистента. Предоставляет tools для управления задачами, проектами, событиями и планами на день.

## Архитектура

### Режим stdio (локальный):
```
┌─────────────────┐
│  MCP Client     │ ← Qwen Desktop, Claude Desktop, etc.
│  (запускает процесс)│
└────────┬────────┘
         │ stdin/stdout (JSON-RPC)
         ▼
┌─────────────────┐
│  MCP Server     │ ← Этот проект (Dart)
│  (assistant_mcp)│
└────────┬────────┘
         │ HTTP REST API
         ▼
┌─────────────────┐
│  Backend API    │ ← assistant_backend
└─────────────────┘
```

### Режим HTTP (для Qwen Desktop и VPS):
```
┌─────────────────┐
│  Qwen Desktop   │ ← AI-модель (MCP-клиент)
│  (MCP Client)   │
└────────┬────────┘
         │ Streamable HTTP (POST /mcp + SSE GET /mcp)
         ▼
┌─────────────────┐
│  MCP Server     │ ← Этот проект (Dart)
│  (:8082/mcp)    │
└────────┬────────┘
         │ HTTP REST API
         ▼
┌─────────────────┐
│  Backend API    │ ← assistant_backend
└─────────────────┘
```

## Возможности (Tools)

### Tasks (Задачи)

- **`list_tasks`** — Получить список задач с фильтрами (по статусу, проекту, просроченные, запланированные на дату, шаблоны повторяющихся задач)
- **`create_task`** — Создать новую задачу (в т.ч. повторяющуюся: `recurrence`, `repeat_interval`, `repeat_end_date`)
- **`update_task`** — Обновить существующую задачу (статус, поля повтора)
- **`delete_task`** — Удалить задачу (destructive)

### Plans (Планы на день)

- **`get_today_plan`** — Получить план на сегодня
- **`generate_plan`** — Сгенерировать план на указанную дату
- **`get_plan_stats`** — Получить статистику по плану (% выполнения, время)
- **`update_plan_item`** — Обновить элемент плана (статус, reschedule, заметка)
- **`delete_plan`** — Удалить план дня вместе со всеми элементами

### Events (События)

- **`list_events`** — Получить список событий (фильтры `today|upcoming|all`, `days`)
- **`create_event`** — Создать событие (в т.ч. повторяющееся по будням и «мягкое»)
- **`update_event`** — Обновить событие (время, повторение, мягкость)
- **`delete_event`** — Удалить событие (destructive)

Событие — жёсткий блок времени, который нельзя «выполнить», можно только занять.

**Повторение по будням.** `recurrence: "daily"` + `by_weekdays: ["mon","tue","wed","thu","fri"]`.
Поле принимает массив имён дней (`mon`…`sun`).

**Мягкие события (`can_overlap: true`).** Событие, которое может пересекаться с
другими и само не считается конфликтом. Рабочий блок 10:00–12:00 — жёсткий
(`can_overlap: false`), а звонок «записаться на приём к врачу» на 5 минут внутри
него — мягкий (`can_overlap: true`): время занято блоком, но звонок его не ломает.

**`ends_at` обязателен** для событий с временем — без него длительность неизвестна.
Для события на целый день укажите `is_all_day: true` вместо `ends_at`.

### Projects (Проекты)

- **`list_projects`** — Список проектов (активные / все / архивные)
- **`create_project`** — Создать проект
- **`get_project`** — Карточка проекта со счётчиком задач
- **`update_project`** — Переименовать, перекрасить, архивировать/восстановить
- **`delete_project`** — Удалить пустой проект (без привязанных задач)

### Time (Время)

- **`get_current_time`** — Получить текущее время и часовой пояс бэкенда (UTC, локальное время, смещение) — для определения момента «сейчас»

### Devices (Устройства / push)

- **`register_device_token`** — Зарегистрировать FCM-токен устройства
- **`unregister_device_token`** — Деактивировать FCM-токен (при выходе из аккаунта)

### Preferences (Настройки)

- **`get_preferences`** — Получить все настройки пользователя
- **`update_preferences`** — Обновить несколько настроек одним вызовом

Итого: **23 tools**.

## Аутентификация HTTP `/mcp`

Публичный Streamable HTTP-эндпоинт (`/mcp`) защищён проверкой access JWT
по JWKS `auth-service` локально внутри MCP-сервера:

- `alg: EdDSA` (Ed25519), ключ берётся из `AUTH_JWKS_URL` по `kid`;
- проверяются `iss`, `aud` (`assistant`), `exp`/`nbf` (с leeway), `sub`;
- требуется scope `assistant:use` (JWT без scope получает `403 insufficient_scope`);
- `WWW-Authenticate` и OAuth Protected Resource Metadata
  (`/.well-known/oauth-protected-resource/mcp`) отдаются автоматически.

Внутренний доступ (OpenCode → MCP) идёт отдельным заголовком
`x-mcp-internal-key` со значением `MCP_INTERNAL_KEY` (fallback — `API_KEY`).
Reverse proxy НЕ должен пробрасывать этот заголовок снаружи.

Для локальной разработки можно выключить проверку: `AUTH_REQUIRED=false`.

## Установка

### Требования

- Dart SDK >= 3.11.5
- Запущенный бэкенд `assistant_backend` на `http://localhost:8081`

### Шаги

1. **Клонируйте репозиторий:**
   ```bash
   git clone <repo-url>
   cd assistant_mcp
   ```

2. **Установите зависимости:**
   ```bash
   dart pub get
   ```

3. **Настройте конфигурацию:**
   
   Скопируйте `.env.example` в `.env` и отредактируйте:
   ```bash
   cp .env.example .env
   ```
   
   Отредактируйте `.env`:
   ```env
   BACKEND_URL=http://localhost:8081/api/v1
   API_KEY=your-super-secret-api-key-123
   SERVER_NAME=assistant-mcp
   SERVER_VERSION=0.1.0
   ```

4. **Запустите сервер:**
   
   **Режим stdio (по умолчанию):**
   ```bash
   dart run bin/assistant_mcp.dart
   ```
   
   **Режим HTTP (для Qwen Desktop и будущего VPS):**
   ```bash
   dart run bin/assistant_mcp.dart --transport=http
   ```
   
   По умолчанию HTTP-сервер слушает на порту 8082. Можно указать свой порт:
   ```bash
   dart run bin/assistant_mcp.dart --transport=http --port=9090
   ```
   
   Или через переменную окружения:
   ```bash
   export MCP_PORT=9090
   dart run bin/assistant_mcp.dart --transport=http
   ```
   
   Для stdio-режима вы увидите:
   ```
    ============================================================
      Assistant MCP Server is running!
      Transport: stdio (stdin/stdout)
      Backend: http://localhost:8081/api/v1
      Tools: 23 (4 tasks + 5 plans + 4 events + 5 projects + 1 time + 2 devices + 2 preferences)
    ============================================================
   ```
   
   Для HTTP-режима:
   ```
   ============================================================
     Assistant MCP Server is running!
     Transport: Streamable HTTP
     URL: http://localhost:8082/mcp
     Backend: http://localhost:8081/api/v1
     Tools: 23 (4 tasks + 5 plans + 4 events + 5 projects + 1 time + 2 devices + 2 preferences)
   ============================================================
   ```

## Подключение клиентов

### Мобильное приложение (assistant-plan-app)

Приложение ходит на публичный `https://assistant.905911.ru/mcp` (nginx →
`127.0.0.1:8082/mcp`) с заголовком `Authorization: Bearer <access JWT>`
(`aud=assistant`, `scope=assistant:use`). Токен выдаёт `auth-service`.

### OpenCode (внутренний доступ)

OpenCode обращается к MCP по внутреннему ключу, например:
```json
{
  "mcp": {
    "servers": {
      "assistant-vps": {
        "type": "remote",
        "url": "https://assistant.905911.ru:8444/mcp",
        "headers": { "x-mcp-internal-key": "<MCP_INTERNAL_KEY>" }
      }
    }
  }
}
```
Либо по внутреннему URL `http://127.0.0.1:8082/mcp` с тем же заголовком.
Nginx должен отклонять внешние запросы с `x-mcp-internal-key`
(`proxy_set_header x-mcp-internal-key "";`).

### Qwen Desktop

### Вариант 1: Streamable HTTP (рекомендуется)

1. Запустите MCP-сервер в HTTP-режиме:
   ```bash
   dart run bin/assistant_mcp.dart --transport=http
   ```

2. Откройте настройки Qwen Desktop
3. Перейдите в раздел **MCP Servers**
4. Добавьте новый сервер:
   - **Имя:** `assistant`
   - **Описание:** `Личный ассистент: задачи, проекты, планы дня`
   - **Тип:** `StreamableHTTP`
   - **URL:** `http://localhost:8082/mcp`

5. Нажмите **Сохранить и включить**
6. Проверьте, что сервер появился в списке и имеет статус "подключен"

### Вариант 2: STDIO

Если Qwen Desktop поддерживает запуск произвольных команд через stdio:

1. Откройте настройки Qwen Desktop
2. Перейдите в раздел **MCP Servers**
3. Добавьте новый сервер:
   ```json
   {
     "mcpServers": {
       "assistant": {
         "command": "dart",
         "args": ["run", "D:/vibe_projects/assistant_mcp/bin/assistant_mcp.dart"],
         "cwd": "D:/vibe_projects/assistant_mcp"
       }
     }
   }
   ```
4. Перезапустите Qwen Desktop
5. Проверьте, что сервер появился в списке доступных MCP-серверов

## Использование

После подключения к Qwen Desktop вы можете использовать естественный язык:

- "Покажи мои задачи на сегодня"
- "Создай задачу: Изучить MCP протокол с важностью 4"
- "Создай повторяющуюся задачу: Зарядка, каждый день на месяц"
- "Сгенерируй план на завтра"
- "Отметь задачу 1 как выполненную"
- "Покажи статистику по сегодняшнему плану"
- "Какое сейчас время?"

## Разработка

### Структура проекта

```
assistant_mcp/
├── bin/
│   └── assistant_mcp.dart          # Точка входа
├── lib/
│   ├── assistant_mcp.dart          # Публичное API
│   └── src/
│       ├── config.dart             # Конфигурация
│       ├── api_client.dart         # HTTP-клиент
│       ├── server.dart             # Создание MCP-сервера
│       ├── auth/
│       │   ├── jwt_verifier.dart   # Проверка JWT (EdDSA/JWKS)
│       │   └── mcp_auth.dart       # Bearer JWT / x-mcp-internal-key
│       └── tools/
│           ├── tasks_tools.dart    # Tools для задач
│           ├── plans_tools.dart    # Tools для планов
│           ├── events_tools.dart   # Tools для событий
│           ├── projects_tools.dart # Tools для проектов
│           ├── time_tools.dart     # Tool для времени
│           ├── device_tools.dart   # FCM-токены устройств
│           └── preferences_tools.dart # Настройки пользователя
├── test/
│   ├── assistant_mcp_test.dart     # Тесты
│   └── jwt_verifier_test.dart      # Тесты JWT-проверки
├── .env                            # Локальная конфигурация
├── .env.example                    # Шаблон конфигурации
└── pubspec.yaml                    # Зависимости
```

### Добавление новых tools

1. Создайте файл в `lib/src/tools/` (например, `projects_tools.dart`)
2. Реализуйте функцию `registerProjectsTools(McpServer server, ApiClient api)`
3. Используйте `server.registerTool()` для регистрации каждого tool
4. Импортируйте и вызовите функцию в `lib/src/server.dart`

Пример:
```dart
void registerProjectsTools(McpServer server, ApiClient api) {
  server.registerTool(
    'list_projects',
    description: 'Получить список проектов',
    inputSchema: JsonSchema.object(),
    callback: (args, extra) async {
      final projects = await api.get('/projects');
      return CallToolResult(
        content: [TextContent(text: jsonEncode(projects))],
      );
    },
  );
}
```

## Технологии

- **Dart SDK** 3.11.5+
- **mcp_dart** 2.4.1 — MCP SDK с поддержкой MCP 2026-07-28
- **http** 1.2.0 — HTTP-клиент
- **dotenv** 4.2.0 — Конфигурация из .env
- **logging** 1.3.0 — Логирование

## Лицензия

MIT

## Автор

Денис (Senior Flutter/Golang Developer)
