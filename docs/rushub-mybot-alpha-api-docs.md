# API rushub-mybot-alpha — master

> База документации: локальная ветка `master`, commit `774a69f3a6317011ec19b9e71f5fdb53a072fd5b` (2016-01-15). Описание относится только к исходникам этой версии. README называет проект alpha-ботом для RusHub, опубликованным «дабы не потерять», и прямо запрещает production-использование (`README.md:1–6`). Здесь нет v2/fusion API и нет HTTP API.

## 1. Как устроен интерфейс

Это Lua-скрипт для Lua API RusHub: при загрузке он ожидает глобальные таблицы и функции хоста, в частности `Core` и `Config`, объявляет глобальные callbacks RusHub и загружает конфигурацию, команды и плагины через `dofile` (`mybot.lua:25–45, 48–59, 77–165`). Модули и данные также в основном экспортируются в глобальную среду, а не как изолированные `require`-модули.

Точки расширения проекта:

- **Callbacks хоста** — функции `On...` в корневом `mybot.lua`, вызываемые RusHub.
- **Команды** — Lua-файлы в `mybot/commands/`, каждый задаёт глобальную таблицу `command`; loader помещает её в `def_commands` по имени файла (`mybot.lua:93–126`).
- **Plugin events** — файлы, перечисленные в manifest под `mybot/plugin/<name>/`; loader ограничивает имена файлов whitelist-ом `api:plugin_events_validator` (`mybot.lua:128–164`, `mybot/classes/api.lua:131–136`).
- **Глобальные таблицы-сервисы** — `api`, `account`, `ban`, `filter`, `types`, `def_config`, `acl` и загружаемые данные (`mybot/classes/api.lua:21–136`, `mybot/classes/account.lua:21–144`, `mybot/classes/ban.lua:22–138`, `mybot/classes/filter.lua:21–116`, `mybot/classes/types.lua:3–54`, `mybot/etc/main.lua:21+`, `mybot/etc/acl.lua:21+`).

Пути ниже относительно корня репозитория `master`; номера строк привязаны к указанному commit.

## 2. Зависимости от RusHub и жизненный цикл

Скрипт использует `Core.sScriptsDir`, `Config.sLangPath`, `Config.sLang`, `Config.sHubBot` при начальной настройке (`mybot.lua:25–33, 77–91`). В `OnStartup` устанавливаются имя бота и время старта, загружаются команды и плагины, затем настраивается периодический autosave через `Core.AddTimer` (`mybot.lua:77–91`).

### Callbacks, объявленные ботом

- `OnStartup()` — загрузка команд/плагинов и запуск autosave.
- `OnValidateNick(UID, sData)` — фильтр ника, поиск локальной учётной записи, привязка IP и заполнение некоторых полей UID из ACL; для зарегистрированной записи возвращает `true` (`mybot.lua:166–191`).
- `OnMyPass(UID, sData)` — проверка пароля локальной записи, вызов plugin events `OnBadPass`/`OnSuccessAuth`, обновление полей сессии (`mybot.lua:193–226`).
- `OnUserEnter(UID)` — лимиты входа, проверка IP-бана и отключение нарушителя (`mybot.lua:228–242`).
- `OnChat(UID, sData)` — разбор команд в main chat, проверка prefix/alias/ACL и вызов обработчика команды; при распознанной команде возвращает `1` для блокировки дальнейшей обработки (`mybot.lua:244–270`).
- `OnTo(UID, sData)` — маршрутизация адресованных боту PM-команд; возвращает `1` для обработанной команды (`mybot.lua:272–299`).
- `OnConfigChange(sName, sValue)` — обновляет имя бота или повторно загружает language file (`mybot.lua:301–312`).
- `OnExit()` — объявлен, тело пустое (`mybot.lua:314–316`).
- `OnError(msg)` — уведомляет владельцев/консоль, опционально зовёт bugreport-модуль и возвращает `true` (`mybot.lua:318–324`).

Это имена функций, присутствующие в исходнике, а не независимая гарантия, что конкретная версия RusHub вызывает каждую из них с указанной семантикой. Для host-контрактов нужна сверка с документацией/сборкой RusHub.

## 3. Контракт command-файла

Файл команды исполняется loader-ом в общем глобальном окружении; ожидается присваивание вида `command = { ... }`. После успешного `dofile` loader регистрирует таблицу по нижнему регистру имени файла, вызывает необязательный `command.onload()` и очищает глобальный `command` (`mybot.lua:93–126`). Файлы, отмеченные `def_config.command_loader.ignore`, пропускаются (`mybot.lua:93–96`; настройки — `mybot/etc/main.lua`).

Обычная форма включает:

```lua
command = {
    options = { short_description = ... },
    ["acl"] = function(UID, cmd, sData) ... end,
    ["cmd"] = function(UID, cmd, sData) ... end,
    ["man"] = function(UID, cmd, sData) ... end,
}
```

Фактические варианты видны, например, в `mybot/commands/help.lua:21–44` и `mybot/commands/regme.lua:20–72`.

- `options.short_description` используется командой help (`mybot/commands/help.lua:21–39`).
- `acl(UID, cmd, sData)` обычно передаёт решение в `account:check_acl`; та проверяет `acl[UID.iProfile].tcmds[cmd]` или `root` и возвращает `true` либо `false, message` (`mybot/classes/account.lua:27–39`).
- `cmd(UID, cmd, sData)` реализует команду. Главный dispatcher вызывает его для разрешённой команды и посылает `msg` пользователю, если `res` truthy; факт аудита успешного вызова также зависит от ветви dispatcher (`mybot.lua:244–270, 272–299`).
- `man(UID, cmd, sData)` используется для help/man-документации (`mybot/commands/man.lua:29–48`, `mybot/commands/buildcmddocs.lua:11–20`). Возврат и наличие этой функции не унифицированы во всех командах.
- `onload()` — необязательный hook загрузчика, вызываемый при наличии функции (`mybot.lua:110–118`).

Разрешённые command prefixes задаются `def_config.allow_prefix`, alias-ы — `command_aliases`; сами значения конфигурации читаются в `mybot.lua:244–257` и определены в `mybot/etc/main.lua`. ACL команд задаётся отдельно по числовому профилю в `mybot/etc/acl.lua`.

### Команды по исходным файлам

Loader обнаруживает `.lua` файлы динамически; список ниже — имена файлов, присутствующие в `master`, а не гарантия, что каждый файл загружается или корректно работает при любой конфигурации (`mybot.lua:93–126`).

- Справка/документация: `help`, `man`, `buildcmddocs`.
- Учётная запись: `regme`, `passwd`, `rmmyaccount`, `bindip`, `unbindip`.
- Модерация/обращения: `banip`, `dropuser`, `report`, `myip`.
- Управление скриптами: `lsscript`, `startscript`, `stopscript`, `restartscript`, `moveupscript`, `movedownscript`, `reloadcmds`.
- Настройки/информация: `rhgetconf`, `rhsetconf`, `showtopic`.
- Тестовые/примерные: `test`, `testcommand1` (последняя исключена из загрузки в исходной конфигурации), другие экспериментальные файлы.

Описания/примеры синтаксиса частично присутствуют в `mybot/commands.doc.txt`; этот файл может отставать от исполняемого кода. У ряда handlers есть незавершённые ветки или сомнительная обработка результата, поэтому список не следует считать гарантией работоспособности.

## 4. Глобальный `api`

`mybot/classes/api.lua` создаёт глобальную таблицу `api`; большинство функций вызывается методом через `:`:

- `api:get_lang_string(int) -> string` — строка перевода или placeholder; при отсутствии аргумента вызывает `error` (`mybot/classes/api.lua:23–31`).
- `api:get_lang_info() -> string` — форматированная информация из `lang.info` (`:33–35`).
- `api:get_hub_users_limit() -> number` — лимит из `Config.iUsersLimit`, `-1` преобразуется в `32000` (`:37–43`).
- `api:get_online_ops() -> table` — выбирает онлайн-пользователей, профиль которых отмечен `is_real_operator` в ACL (`:45–54`).
- `api:send_to_ops(data, pm?)` — рассылает текст найденным операторам; ветка PM меняет параметры `Core.SendToUser` (`:56–66`).
- `api:send_to_hub_owners(msg)` — отправляет сообщение онлайн-владельцам из `def_config.hub_owners` (`:68–85`).
- `api:save(name) -> true | nil, error` — сохраняет `accounts`, `bans` или `command_aliases` в соответствующие файлы `.t`, используя `tables.Save_File`; прочие имена явно не описаны как поддерживаемые (`:88–109`).
- `api:save_all()` — вызывает `save` для этих трёх наборов данных и уведомляет владельцев об ошибке (`:111–123`).
- `api:set_hub_config(variable, value) -> boolean` — присваивает значение в `Config`; комментарий указывает, что метод сделан как обход проблем с `Core.SetConfig` (`:125–129`).
- `api:plugin_events_validator(name) -> true | nil` — разрешает только `OnSuccessAuth.lua` и `OnThisIsLoad.lua` (`:131–136`).

Timer callback `api_save_all()` просто делегирует `api:save_all()` (`mybot/G.lua:21–23`).

## 5. Остальные сервисные таблицы

### `account`

Глобальная таблица учётных записей и ACL helpers (`mybot/classes/account.lua:21–144`):

- `check_acl(UID, cmd) -> true | false, message` — проверка разрешения по `UID.iProfile` и ACL.
- `new(nick, data)`, `rm(nick)` — изменение таблицы `accounts` с последующим сохранением.
- `get(nick) -> account | nil`; `get_total_count()`, `get_count_for_profile(profile)`, `get_users_with_profile(profile)`, `get_users_regged_by(by)` — запросы по локальной таблице.
- `is_higher_user(src_uid, dst_uid)`, `is_higher(src_nick, dst_nick)`, `is_reg(nick)`, `is_hub_owner(nick)` — проверки профиля/регистрации/владельца.
- `mod(nick, param)` присутствует как пустой каркас (`:56–60`).

Сохранение зависит от глобальных `accounts`, `api` и файловой конфигурации; это не отдельный database service.

### `ban`

`mybot/classes/ban.lua:22–138` реализует `get_default_ban_time`, `drop_user`, `newban`, `banip`, `disconnect_all_users_by_ip` и `expiration`. Внутри используются RusHub globals, `bans`, `account`, `tables`, `util`, `def_config`; поддерживаемый список ban-list в коде ограничен, а часть веток выглядит незавершённой. Проверяйте конкретную функцию до использования.

### `filter`

`mybot/classes/filter.lua:21–116` содержит `nick_chars`, `check_password`, `get_field_limit`, `check_login_limits`. Методы читают глобальные настройки, профиль и UID, вызывая `Core.SendToUser`/`Core.Disconnect` при нарушении проверок.

### `types`

`mybot/classes/types.lua:3–54` предоставляет простые методы-предикаты: `is_string`, `is_array` (проверяет только Lua type table), `is_number`, `is_funcion` (так написан ключ в исходнике), `is_bool`, `is_in_array`.

### `util` и `tables`

`mybot/modules/util.lua` (подключается через `require "util"`) содержит функции для IP, share-size и duration conversion, сетевых диапазонов и строк (`:21+`). `mybot/modules/tables.lua` (подключается как `tables`) содержит сериализацию/запись Lua-таблиц, `append`, `update`, `is_in_array` (`:21–112`). Эти файлы используют старый Lua `module(...)` стиль экспорта.

## 6. Plugin event API

Manifest примера объявляет `manifest = { __name__ = ..., files = {...} }` (`mybot/plugin/test/manifest.lua:1–8`). Loader читает manifest из подпапки, проверяет имя Lua-файла через `api:plugin_events_validator`, исполняет его через `dofile` и сохраняет возвращённую функцию в таблице событий плагина (`mybot.lua:128–164`).

В `master` whitelist содержит только:

- `OnSuccessAuth.lua` — callback-функция получает `(plugin_name, UID, account)`; пример шлёт приветствие (`mybot/plugin/test/OnSuccessAuth.lua:1–3`). Вызывается после успешной проверки пароля (`mybot.lua:193–226`).
- `OnThisIsLoad.lua` — callback-функция получает имя плагина и вызывается loader-ом (`mybot/plugin/test/OnThisIsLoad.lua:1–3`, `mybot.lua:128–164`).

`OnBadPass` вызывается из callback dispatcher (`mybot.lua:193–207`), но whitelist `plugin_events_validator` не разрешает `OnBadPass.lua`; это расхождение реализации и расширяемого контракта, а не поддерживаемая точка регистрации в чистом `master`.

## 7. Конфигурация и данные

`mybot/etc/main.lua` задаёт глобальную `def_config`: prefixes, default profile, ограничения пароля, владельцев, ignore-list command loader, правила входа, alias toggle, блокировку пробелов перед командой, default ban time и autosave interval (`mybot/etc/main.lua:21+`). `mybot/etc/acl.lua` задаёт capabilities и наборы команд по числовому профилю, включая `-1` (`mybot/etc/acl.lua:21+`).

Постоянные данные хранятся как Lua-таблицы в `.t` файлах, перечисленных в `mybot.lua:33–44`; `tables.Save_File` сериализует их в файл (`mybot/modules/tables.lua:45–72`), а `api:save` выбирает доступные имена datasets (`mybot/classes/api.lua:88–123`). Формат представляет собой исполняемый Lua-код, не независимый формат хранения.

## 8. Ограничения достоверности

- Это описание статического исходника `master`, не запуск на реальном RusHub. Подписи Core API и callback semantics следует сверять с конкретной версией хоста.
- README называет версию alpha и предупреждает не запускать в production (`README.md:3–6`). В исходниках видны TODO/пустые функции, неодинаковые return contracts и глобальные зависимости; наличие имени API не означает надёжно реализованное поведение.
- В tracked tree `master` нет тестовой директории или Makefile (перечень файлов можно проверить через `git ls-tree -r master`). Следовательно, эта документация не заявляет автоматическое прохождение тестов.
- `mybot/commands.doc.txt` и комментарии — справочные материалы; при расхождении источником текущего поведения служит соответствующий Lua handler.

## 9. Краткая карта файлов

- `mybot.lua` — entrypoint, callbacks RusHub, command/plugin loader.
- `mybot/classes/api.lua` — глобальный bot helper API.
- `mybot/classes/account.lua`, `ban.lua`, `filter.lua`, `types.lua` — сервисные таблицы.
- `mybot/etc/main.lua`, `acl.lua` — настройки и разрешения.
- `mybot/commands/*.lua` — команды.
- `mybot/plugin/<name>/manifest.lua` и hooks — plugin event расширения.
- `mybot/modules/*.lua` — вспомогательные модули.
- `mybot/etc/*.t` — сериализованные данные.
