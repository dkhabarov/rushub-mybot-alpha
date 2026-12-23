# Синтез архитектуры: FlexHub + Ekzekutor

## Экспертное резюме

FlexHub — самостоятельный NMDC hub с собственным ядром Lua и крупной модульной серверной логикой; Ekzekutor — кросс-хаб бот, который выносит общий сценарий отдельно от адаптеров RusHub/PtokaX/прочих DC-хабов. Для mybot-alpha v2 рационально перенести не внутреннее ядро FlexHub, а разделение ответственности: NMDC-host adapter -> нормализованные события/actions -> политика плагинов. Из Ekzekutor полезны его адаптер `Ekzekutor/rushub.lua`, события и практические модули анти-рекламы/комнат; из FlexHub — системное управление профилями, банами, таймерами и явные permission checks.

## FlexHub: NMDC-серверная логика (без ADC и GUI)

### Ядро и protocol boundary

- `FlexHub/protocols/Hub-NMDC.lua` — отдельная реализация NMDC-команд и пользовательских кадров; `NMDC_DataArrival` в строках 37+ является точкой входа. Протокольный слой содержит сборку nick lists, user/IP lists и negotiation/capability handling. В v2 полезен принцип локализации protocol details; собственный hub networking stack FlexHub не нужен.
- `FlexHub/core/Hub-Start.lua` задаёт глобальный bootstrap и загружает core modules. Архитектурно это сильно связано с глобальным состоянием, runtime и самим hub; не переносить globals напрямую в библиотечное bot core.
- Источники `Hub-Cmds.lua`, `Hub-Funcs.lua`, `Hub-Check.lua` показывают большой набор управляющих команд и проверок. Использовать как каталог требований, не как переносимый код.

### Hooks / command routing

- В FlexHub имеются глобальные command/function handlers и framework-методы, но доступный source review не обнаружил единую независимую priority event bus API. В `Hub-Check.lua:207-219` `PatternPriority` сортирует patterns по priority flags — это приоритет проверок, не доказательство приоритетных NMDC event hooks.
- Поэтому v2 не приписывает FlexHub несуществующий hook contract. Мы реализуем явную стабильную сортировку NMDC handlers по priority и фиксируем false-as-stop semantics.

### Profiles / RBAC

- `core/Hub-ProfileManager.lua:25+` централизует profile operations: profile lookup, protected profile handling, replacement, update и account profile changes (`:48-116,134-170,287+`).
- API profile permission operations видны в `api/Api-Ptokax-1-Set.lua:548-560`: get profile permission(s), set permission. Соответствующие metadata в `Api-Ptokax-1-Val.lua:121-188`.
- Урок: profile operations и permissions должны жить в одном permission service; plugins объявляют необходимые capabilities. Не перенимать конкретные уровни/имена FlexHub, не связывать RBAC с цифровыми host profile IDs.

### Storage, timers, bans

- `core/Hub-Timers.lua` — отдельный модуль, включает проверку timer records (`tTimerFuncs.VerifyTimer`, строки 39+) и периодические задачи (строки 75+). Идея структурированного timer registry переносима; сама реализация связана с hub threads.
- `core/Hub-Ban.lua` — отдельный ban domain service (706 строк), что подтверждает отдельную границу между командами и enforcement. В v2 действие бана только через host adapter/бан-менеджер, а не «самодельная» NMDC-disconnect подмена.
- `core/Hub-SetVars.lua` / `Hub-SetCmds.lua` ведут к настройкам и командам; v2 отделяет конфигурацию от runtime plugin state.

## Ekzekutor: bot logic / plugin behavior

### RusHub API — основная исходная точка

В `Ekzekutor/Ekzekutor/rushub.lua` (499 строк) adapter оборачивает:
- startup/timers/registration: `MyMain`, `BotRegister`, `BotUnRegister`, `Core.AddTimer` (стр. 8-39);
- send-to-user/all/profile, операторские рассылки и `Core.GetUsers` (стр. 58-163);
- user lookup и metadata: `GetUsrClass`, `GetIP`, `GetMyInfo`, `GetConMode`, `GetUsrShare`, client/connection/email/description (стр. 166-248);
- ban/disconnect: `DoBan`, `DoFullBan`, `DoDisconnect`, зависимость на `Ban.BanUser` (стр. 248-264);
- NMDC hooks: `OnChat`, `OnTo`, `OnUserEnter`, `OnUserExit`, `OnTimer`, `OnSearch`, `OnMyINFO`, `OnConnectToMe`, `OnRevConnectToMe` (стр. 268-417).

Практический архитектурный вывод: адаптер должен переводить нативные callback-и и параметры на внутренние события/действия; антифлуд, RBAC и чат-комнаты не должны обращаться к `Core` напрямую.

### Plugin dispatch и reload

- `Ekzekutor.lua` создаёт отдельные registry для `OnCommand`, `OnPlugTimer`, `OnPlugError` и загружает plugin manifests/files для выбранной host adapter directory (стр. 161-168, 365-410, 419-492).
- Это даёт модульность и per-host code, но plugin lifecycle зависит от глобального текущего плагина и `dofile`; атомарный rollback reload не виден в этом механизме.
- v2 сохраняет host-agnostic plugins, вводит factory + `start/stop` контракт, проверяет reload и восстанавливает прежний модуль при ошибке старта.

### Anti-advertising / NMDC safety / rooms

- `PLUGINS/Antireklama.AntiAD` имеет отдельные host implementations (`rushub`, `ptokax04`, `verlihub`, `eximius`) и handlers на Chat, generic PM, MyINFO, Search, timers. Это подтверждает расширение защиты за пределы public chat.
- `PLUGINS/Komnaty.Rooms` также содержит per-host variants, handlers на Chat, login/logout, generic message, command, unload. Комнаты — plugin-level routing/state, не обязательная часть transport API.
- `UnknownCommandBlock_PtokaX.lua` и `UnknownCommandBlock_Eximius.lua` указывают на отдельную защиту неизвестных команд. v2 должен отклонять malformed/oversized frames перед event bus, но не пытаться заменить hub's parser.
- Ban/rate-limits/features зашиты в разных источниках и native APIs; кросс-хаб поведение требует capability flags и явно возвращаемой ошибки, а не silent noop.

### Admin/statistics surface

- RusHub adapter получает online users/регистрационные глобальные таблицы и профильную выборку (`rushub.lua:66-149`), exposes nick/IP/MyINFO/profile helpers (`:166-248`), timers и plugin commands (`Ekzekutor.lua:161-168`).
- PtokaX adapter использует user table и `BanMan` functions; не все RusHub convenience wrappers совпадают с PtokaX signatures. Административные функции должны иметь RBAC guard и проверенный host capability.

## Таблица синтеза

| Слой | FlexHub: подтверждено кодом | Ekzekutor: подтверждено кодом | mybot-alpha v2 fusion |
|---|---|---|---|
| NMDC boundary | Отдельный `Hub-NMDC.lua` protocol path | Распределённые callbacks через `rushub.lua`/`ptokax04.lua` | Небольшой строгий NMDC frame guard + per-host adapters + common semantic event vocabulary |
| Events | Глобальная внутренняя архитектура hub; общего priority hook API не подтверждено | Раздельные plugin registries и host callback wrappers | Priority event bus, стабильный порядок, error isolation, cancellation mapping на реальные callback semantics |
| RBAC | Dedicated ProfileManager + permission get/set | Host profile helpers, роли/проверки в bot scripts | named permission contracts; fail-closed; независимость от numeric host profile |
| Commands | Большой встроенный hub command catalog | `OnCommand` plugin registry | Router с именем, каналом chat/private и permission requirement |
| Reload | Core bootstrap tightly coupled | `dofile` plugin load, per-host handlers | lifecycle factory/start/stop с rollback; no ADC/plugin GUI |
| Abuse controls | Hub checks, timers, ban manager | AntiAD plugin and NMDC hooks for chat/PM/MyINFO/Search | Rate limiting before command routing; configurable bounded buckets; test clock; host ban only through adapter capability |
| Rooms | Не hub core primitive | Separate `Komnaty.Rooms` plugin per host | host-neutral membership/room PM routing plugin |
| Testing | Hub internals require running host | Plugins depend on global host tables | mock server + deterministic input vectors, no live hub required |

## Почему v2 будет надёжнее — не «быстрее» без измерений

- Cross-platform host adapters заменяют прямые global API calls в plugins.
- Независимая normal event contract означает testable semantics и один набор plugin policy.
- Строгий framing/validation ограничивает некорректные данные; host still owns real NMDC parsing and network state.
- Priority, cancellation, ordering, handler errors, hot reload and permissions have explicit tests.
- Capabilities report unsupported actions instead of pretending both hosts behave identically.
- We make no performance claim until representative benchmark exists; robustness claims are supported by deterministic tests and defensive contracts, not invented throughput numbers.

## Известные ограничения текущего начального ядра

- RustHub actual callback returns numeric 1 to block; PtokaX requires boolean `true`. Each adapter must use exact native return contract.
- RusHub source's embedded Lua header is Lua 5.1; project code is intentionally Lua 5.1 syntax and also syntax-checks in 5.3. Don't use 5.3-only language features.
- This first implementation is bot/plugin architecture, not a network NMDC hub. `core/nmdc.lua` is frame sanity-check, not complete protocol parser/authentication logic.
- No production test against running RusHub/PtokaX binary yet. Ban, timer and PM arities must be checked against exact deployed versions before enabling destructive moderation operations.
