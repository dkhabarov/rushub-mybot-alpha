# mybot-alpha

Существующий `mybot.lua` и legacy-команды пока не удаляются. Новая изолированная v2-основа ориентирована на NMDC и общую политику для RusHub/PtokaX; это не замена сетевому ядру хабов.

## Требования

- Lua 5.1 или Lua 5.3 (код ограничен грамматикой Lua 5.1).
- `busted` и `luacheck` для тестов/линта.
- В системе могут отсутствовать тестовые зависимости для обоих Lua ABI. `make test-lua53` проверяет наличие `busted.runner`; если Lua 5.3 есть, а Busted dependencies нет, цель выполняет `luac5.3 -p` на каждом v2 модуле и сообщает об этом, не выдавая синтаксическую проверку за запуск тестов.

## Проверки

```sh
make lint
make test
make test-lua51
make test-lua53
make check
```

`make check` = luacheck + Busted на текущем `busted` runtime. Цели версии запускают тесты только когда их тестовый runtime доступен; недостающий interpreter пропускается. Для отдельной syntax validation все файлы v2 совместимы с `luac5.1 -p` и `luac5.3 -p`.

## Ядро и тестовый запуск

```lua
local App = require("core.app")
local Adapter = require("adapters.rushub")
local adapter = Adapter.new(Core, Ban) -- Ban: verified RusHub helper, if installed
local app = App.new({ adapter = adapter, prefix = "!" })
assert(app:load_base_plugins())
local callbacks = app.callbacks
-- передать callbacks в поддерживаемую script-entry конфигурацию этого build
```

Для PtokaX используйте `require("adapters.ptokax").new(api)` или параметры адаптера. Типовые пространства `Core`, `BanMan`, `TmrMan` берутся из globals именно хост-скрипта; наружу они не протекают в plugins. См. `docs/01-nmdc-api-matrix.md` и `docs/03-architecture-blueprint.md`.

## Важная граница интеграции

В текущем репозитории есть существующие `mybot.lua`, loader и 24 legacy command files, плотно связанные с RusHub и globals. v2 добавлен изолированно, без переписывания основного entrypoint. Перед production необходимо:

1. Подключить тонкий host script shim, который создаёт adapter/app и публикует callbacks точными глобальными именами, которые принимает целевой hub.
2. На staging проверить raw `$To:` frame, `SendToNick/SendPmToNick`, timers, user info и блокировку (`true`/numeric return) на версийном build хоста.
3. Проверить бан API отдельно. RusHub `Ban.BanUser` — внешний helper Ekzekutor/Ban manager, не `Core.BanUser`; передавать его адаптеру явно. PtokaX `BanMan.BanNick` / `TempBanNick` имеет отдельные signatures и время в минутах.
4. Проверить callback lifecycle/connect/disconnect и вызовы по классу пользователя. PtokaX использует `UserConnected`, `RegConnected`, `OpConnected` и аналоги disconnect, не callback `NewUserConnected`.
5. Включать модерационные команды только после RBAC mapping, audit и live-server verification.

Сейчас полный mock suite покрывает ядро, plugins и оба адаптера; он не доказывает live integration. Полная NMDC parser/auth state machine и persistence backend не входят в этот первый срез. ADC и GUI не переносились.

## Дерево v2

- `core/` — ordered event bus, module lifecycle, NMDC router, named RBAC, scheduler, settings и bounded frame guard.
- `adapters/` — host callback/action translation.
- `plugins/` — profile command, anti-flood, rooms, help, warnings/bans.
- `tests/` — Busted mock hub / contract tests.
- `docs/` — API map, source synthesis, architecture blueprint.
