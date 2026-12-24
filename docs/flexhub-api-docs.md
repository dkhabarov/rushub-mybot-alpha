# FlexHub: обзор API и контрактов исходного кода

## Статус документа

Это обзор фактически найденных Lua API, модульных таблиц, обработчиков и данных FlexHub, а не утверждение о совместимости с PtokaX или о готовности каждой функции. Источник исследования: checkout `../flexhub/FlexHub`, revision `7f5de1c`, ветка `main`. В дереве найдено 42 Lua-файла: 27 в `core/`, 2 в `api/`, 5 в `protocols/`, 1 в `scripts/`, 6 в `lib/` (остальные Lua-файлы находятся в `lib/modules/`). Основной runtime FlexHub — собственный standalone hub с потоками, сокетами и protocol parser, не скрипт-хост PtokaX.

Ссылки на `file.lua:line` ниже ведут к checkout FlexHub. Функции, описанные комментарием или TODO, обозначены как контракт/заготовка, а не действующая реализация.

## Архитектурная модель

Запуск начинается в `FlexHub.lua`: задаются пакетные пути и аргументы командной строки, затем загружается `core/Hub-Start.lua`. Startup настраивает runtime, зависимости, базовые переменные, функции, потоки, локализацию, менеджеры, таймеры и GUI. Состояние преимущественно хранится в глобальных таблицах, создаваемых в `core/Hub-StartVars.lua`, а модули подключаются через `dofile`.

Упрощённый поток соединения:

1. `Hub-Threads.lua` принимает соединение, выделяет client/SID и буферы, определяет протокол и разделитель сообщения.
2. NMDC и ADC parser вызывают таблицы protocol handlers (`NMDC_Commands`, `ADC_Commands`) после проверки framing и состояния соединения.
3. Handlers вызывают общие проверки (`tCheck`), работу с user/client, профиль/аккаунт/ban services и обработчики бизнес-событий.
4. `tSend`/`tHub` в `protocols/Hub-ALL.lua` формируют protocol-independent отправку, а `Hub-NMDC.lua` и `Hub-ADC.lua` кодируют/маршрутизируют wire data.
5. `Hub-Timers.lua` и thread services выполняют периодические фоновые операции.

Это тесно связанная архитектура: SID, состояние клиента, конфигурация и сервисы берутся из глобальных таблиц. Переносимый API в современном смысле (инъекция зависимостей, стабильный versioned contract, модульная изоляция) здесь не сформирован.

## Глобальные данные и главные сервисы

### Данные (`core/Hub-StartVars.lua`)

Важные глобальные таблицы и назначение по месту объявления:

- `tAccounts` — зарегистрированные аккаунты; `tProfiles` — профили; `tBans` — типизированные ban/warn/autoban/kick списки; `tBlocks` — блокировки/ограничения.
- `tClient`, `tClientWait`, `tClientDelete`, `tClientSSL`, `tClientWaitSSL`, `tClientLog` — живые соединения, очереди регистрации/удаления и SSL; client record меняется на протяжении login states.
- `tBuffer`, `tListenBuffer`, `tLoginList` — данные транспортных потоков и handshake.
- `tHubSettings`, `tSettings`, `tSecurity` — настройки хаба, приложения и безопасности; эти пространства не следует считать взаимозаменяемыми.
- `tCommands`, `tCmdAlias`, `tFlood`, `tPatterns`, `tLanguage`, `tLogs`, `tStats`, `tTimers`, `tThreads`, `tRedirects` — команды, защита, язык, аудит/статистика, фоновые службы и redirect state.

Глобальная таблица — изменяемое внутреннее состояние, а не автоматически безопасный публичный API. Особенно опасно обновлять client/buffer/ban таблицы из стороннего кода без соблюдения thread/mutex правил.

### Сервисы из `core/`

- `Hub-Check.lua` — `tCheck`: фильтрация, pattern/rules, проверки state/SID/CID/IP/nick/password, flood/hammer и набор действий `Disabled`, `Ignore`, `Notify`, `Warn`, `Mute`, `Disconnect`, `Kick`, `Ban`, `Redirect`, `LockMain`, `Replace`, `ReplaceLine` (примерно строки 39–468; IP/ник/pass проверки — далее в файле). Часть правил вызывает ban/moderation/settings API.
- `Hub-Ban.lua` — `tBan`: `AddBlock`, `DelBlock`, `AddBan`, `DropUser`, `RediUser`, `NotifyUser`, `NotifyOpchat`, `UnWarnUser`, `WarnUser`, `KickUser`, `KillUser`, `BanIp`, `BanNick`, `BanRange`, `Unban` (строки 27–658). Длительность и категория влияют на запись, выдачу наказания и cleanup; `BanIp`/`BanNick` используют соглашение `stime < 0` permanent, `0` default/max, `> 0` секунд на строках 481–590. `BanRange` документирован отдельно в часах — не считать единицы идентичными без проверки.
- `Hub-ProfileManager.lua` — `ProfileManager`: `GetByLevel`, `GetName`, `GetData`, `Add`, `Delete`, `Set`, `Allow`, `Override` (строки 28–398). Профили содержат level/operator/key/fakekey/description/message/share-поля, разрешения на команды и override. Есть защищённые профили и распространение изменений на комнаты/клиентов.
- `Hub-AccountManager.lua` — `AccountManager`: `AddComment`, `GetName`, `Check`, `Add`, `Delete`, `SetProfile`, `GetProfileAccounts`, `FindNoPassAccounts` (строки 28–436). Работает с реестром и профилями; исходная схема хранит `sPassword` прямо в account record (строки 169–171), может включать пароль в registration message (198–200). Это небезопасный legacy-контракт, не копировать в другой продукт.
- `Hub-SetManager.lua` — `SetManager`: `Send`, `Initialize`, `Get`, `Set`, `CheckSettingFile` (строки 38–406). Схема задаётся через `Set.Settings`, `Set.Files`, callbacks и global setting trees; `Get`/`Set` возвращают несколько значений, включая успех/значение/сообщение. Реестр конкретных настроек находится в `Hub-Set.lua`, базовые значения и файлы — `Hub-SetVars.lua`. Типы/ограничения не полностью нормализованы; initialize содержит TODO о проверке старых типов.
- `Hub-Deflood.lua` — `tDeflood`: категории `BandWidth`, `Main`, `Buffer`, `CT`, `RC`, `SA`, `SP`, `PR`, `MC`, `HC`, `PM` плюс actions; использует временные окна, security settings, protocol state и ban/action services. Вызывается обработчиками протокола, а не как изолированный rate-limiter.
- `Hub-Cmds.lua` — `HubCmd`: декларативные записи команды обычно содержат `allowed(ssid,line,cmd)`, `cmd(...)`, `help(...)`, `outputtype`, `ucmd`. Реестр смешан с большой коллекцией встроенных команд. Условия доступа проверяются повторно dispatcher-ом; меню — не механизм авторизации.
- `Hub-SetCmds.lua` — `SetCmd`: команды настройки и связанная справка/права, интегрированы с `SetManager` и `HubCmd`.
- `Hub-UserCmds.lua` — `tUserCmds`: `Replace`, `Build`, `CreateUC` (строки 27–164); формирует NMDC UserCommand меню из команд, настроек и триггеров с фильтрацией прав. Это только UI-поверхность; dispatch обязан отдельно проверять permission.
- `Hub-Lang.lua` — `Lang(...)`, `Lang_Replace`, `LangEscape` (строки 25–67). `Lang` получает `(ssid, num, text, ...)`, делает позиционную подстановку. По строке 30 lookup языка помечен TODO; файл не реализует загрузку/выбор языкового каталога.
- `Hub-Timers.lua` — `tTimerFuncs`: `VerifyTimer`, `Initialize`, `FlexTimer`, `TStart`, `TStop`, `TGetName`, `TAddTimer`, `TDelTimer`, `TEditTimer`, `DoTimers`, `GetTimers`, `AddTimer`, `DelTimer`, `StartTimer` и внутренние задачи. Проверка таймера требует таблицу с полями и callback; некоторые задачи порождают отдельные threads.
- `Hub-ScriptManager.lua` — `tScript`: GUI-ориентированный список Internal/External scripts и `Init`, `StartManager`, `AddScript`, `ReloadInternalScripts`, `ReloadExternalScripts`, `OpenScript`, `SaveScript` (строки 27–108). `StartManager`, `AddScript`, `OpenScript`, `SaveScript` пусты; reload вызывает `dofile` на путях из настроек. Это не полноценный lifecycle manager и не безопасная модель hot reload.
- `Hub-Threads.lua` — `tThread`/`tCore`: TCP listener/SSL, buffer lifecycle и protocol dispatch (`TCPWaitForUsers`, `TCPListen`, `TCPSSL`, `SafeUserAdd`, `SafeUserDelete`, `SafeSSLAdd`, `CreateBuffer`, `PreLogin`, `Wait`, `Listen`, `SSLHandshake`, `Protocol`). `TCPLogin` присутствует в закомментированном блоке, не перечислять как активный handler. Это внутренний transport runtime, не plugin hook API.
- `Hub-Info.lua` — `tInfo:ParseNMDC`, `CreateNMDC`, `CreateADC`, `ParseADC`, `SetCT`: parsing/validation и преобразование профиля пользователя в протокольные MyINFO/BINF формы.
- `Hub-ALL.lua` — общие отправка/обработка (`tSend`, `tHub`): `ChatToUser/All/Ops/Prof/ProfLevel`, `PmToUser/All/Ops/Prof/Level`, `ChatRoom`, `Feedroom`, `Raw`, `MyInf`, `MyInfUpdate`, `Disconnect`, `Autoban` и др. Это внутреннее protocol-independent facade; сигнатуры часто используют SID и mutating client state.
- `Hub-Redirect.lua` — `tRedirect`: выбор адреса, health/status, redirect history, проверка и подключение к другим хабам.
- `Hub-Funcs.lua` — `tFuncs`, большой utility/service object: serialization/settings/filesystem, users/stats/SID, sockets/ports, send, logging, template replacement, dates/durations/bytes, DNS, HTTP/download/update, script execution. Не считать монолит стабильной библиотекой; многие функции напрямую обращаются к глобальным таблицам и I/O.
- `Hub-Api.lua` — экспериментальный loader для скриптов `scripts/`; строка его загрузки в `Hub-SetVars.lua` закомментирована, поэтому обычный startup его не включает. Подробности и ограничения ниже.
- `Hub-Escape.lua` — NMDC escaping helper.
- `Hub-Gui.lua`, `Hub-GuiFunc.lua` — wx GUI, console events, account focus и port listing; в no-GUI режиме часть недоступна.
- `Hub-Import.lua` — importers `Ptokax`, `Ynhub`, `ADCH`, `Aquila`; преобразуют внешние аккаунтные файлы в внутренние структуры. Это импорт, не runtime API совместимости.
- `Hub-Update.lua` — команды/потоки обновления, fetch/version compare/file update. Имеет значительный filesystem/network side effect; не вызывать как extension API без разбора.
- `Hub-Start.lua`, `Hub-StartVars.lua`, `Hub-Set.lua`, `Hub-SetVars.lua` — bootstrap, состояние и декларации конфигурации; не публичные plugin services.
- `Hub-BandwidthManager.lua` — узкий bandwidth manager.

## Контракты протоколов

### Общий транспорт

`Hub-Threads.lua:739` dispatch-ит по установленному протоколу. NMDC сообщения разделяются `|`, ADC — newline; при отсутствии delimiter используется ограничение receive buffer (`Hub-Threads.lua:559–565`). Ошибки parser оборачиваются в `pcall`, после чего соединение может быть разорвано. В login flow client проходит состояния; NMDC state notes размещены в `protocols/Hub-NMDC.lua:29–34`. Конкретное значение `client`, `sid`, state и parse buffer связано с внутренними глобалами.

### NMDC (`protocols/Hub-NMDC.lua`)

- Entry points: `NMDC_DataArrival(client,sid,msg)` (строка 37), `NMDC_E(msg,invert)` (64), построение NickList/UserIP list (78, 98).
- Dispatch table `NMDC_Commands` начинается на строке 116. Изученные handlers: `$Supports`, `$BotINFO`, `$Kick`, `$Key`, `$ValidateNick`, `$MyPass`, `$Version`, `$MyINFO`, `$GetNickList`, `$GetINFO`, `$To:`, `$MCTo:`, `$ConnectToMe`, `$RevConnectToMe`, `$Search`, `$SR`, `$Quit`, `$UserIP`, `$OpForceMove` (строки 117–1143).
- Handlers проверяют framing/state и применяют `tDeflood`, `tCheck`, `tInfo`, `tUser`, `tSend`. Поведение зависит от advertised client supports; не всякое сообщение можно повторно отправить сырым текстом.

### ADC (`protocols/Hub-ADC.lua`)

- `ADC_Commands` (строка 309) включает `CSTA`, `DPSR`, `HGUI`, `HSTA`, `HSUP`, `DNAT`, `DSTA`, `DRCM`, `DCTM`, `BINF`, `BMSG`, `BSCH`, `FSCH`, `DRES`, `HMSG`, `DMSG`, `EMSG` (примерно строки 310–1180).
- `ADC_GuiCmds` (строка 128) — отдельная HGUI команды таблица: `GH`, `GV`, `HR`, `SV`, `RC`, `RD`, `PA`, `PC`, `PD`, `BA`, `BC`, `BD`, `SA`, `SC`, `SD`, `SL`, `SR`, `SS`, `SO`, `EX`, `XR` (строки 128–292). Наличие ряда пустых функций означает незавершённый GUI wire contract, не рабочую операцию.
- ADC parser обрабатывает SID/command fields и client states; поля пользователя нормализуются через `Hub-Info.lua`.

### Прочие protocol files

- `Hub-HTML.lua` содержит минимальные HTTP обработчики (`Malformed`, `GET`); не является REST API.
- `Hub-SECURE.lua` — небольшая secure transport часть; не отдельный публичный extension API.
- `protocols/Hub-ALL.lua` содержит protocol-independent facade и отправку NMDC/ADC. Его `Raw` поддерживает направления вроде `ALL`, `P_<protocol>` или SID (строка 803 и далее); прямой raw send требует protocol escaping/framing ответственности вызывающего.

## PtokaX API-файлы: важная оговорка

В FlexHub `api/Api-Ptokax-1-Set.lua` и `api/Api-Ptokax-1-Val.lua` — compatibility declarations and value maps, not a fully implemented PtokaX runtime. Важная граница: `core/Hub-SetVars.lua:134` содержит закомментированную запись `Hub-Api.lua` в `InternalFiles`; обычный startup не загружает этот loader. Сам `Hub-Api.lua` загружает оба compatibility-файла, но это не доказывает, что API доступен при штатном запуске. Большинство объявлений в `Api-Ptokax-1-Set.lua` — пустые функции; исключение, например, `Core.SendToAll` имеет тело. Заголовок `Readme.txt` называет поддержку PtokaX Lua API запланированной функцией.

`Api-Ptokax-1-Set.lua` содержит ожидаемые имена по доменам:

- `Core`: перечень методов для counts, user lookups, disconnect/redirect, send/PM и т. п.; это описание поверхности, не гарантия каждого метода. Методам `Core.GetUserData` сопоставлены ID 0–26 и типизированные карты/описания в `Api-Ptokax-1-Val.lua:701–735`.
- `SetMan`: `Save`, MOTD, bool/number/string settings, min/max share, hub slot ratio, OpChat, HubBot.
- `RegMan`: список/поиск/создание/изменение/удаление registration, bad-password reset.
- `BanMan`: чтение/поиск/удаление/очистка nick/IP/range permanent/temporary bans и методы создания permanent/temporary ban.
- `ProfMan`: add/remove/reorder/list/profile permissions.
- `TmrMan`: add/remove timers; комментарии указывают интервал в миллисекундах.
- `UDPDbg`, `Script`, `ScriptMan`: UDP register/send, script identity/list/order/start/restart/stop, restart/refresh.
- GeoIP helpers для country code/name.

См. точные декларации: `Api-Ptokax-1-Set.lua:25–652`. В Lua-таблицах присутствуют повторные ключи, в частности `TmrMan.AddTimer` и GeoIP `GetCountryName`; при создании таблицы более позднее значение заменяет раннее, это не overload dispatch. Комментарии описывают предполагаемые варианты, не подтверждая их одновременную реализацию.

`Api-Ptokax-1-Val.lua` содержит не только `tApiVal.GetInfo(self,sid)` (строка 29), который собирает таблицу полей online user, но и карты permission и ID/описаний для bool/number/string settings и user data (примерно строки 186–735). Это value/schema-данные для совместимого API, а не реализация всего API. Loader `core/Hub-Api.lua` также не подключён к обычному startup. Наличие этих файлов не доказывает runtime-совместимость FlexHub с PtokaX.

## Script API / plugin-like extension

`core/Hub-Api.lua` (не путать с API PtokaX выше) определяет глобальные `scriptloader`, `listdir`, `StartScripts`, `TestApi`:

- `scriptloader(scriptname)` создает environment через `setfenv`; `cage` экспортирует большую часть стандартных Lua библиотек, включая `io`, `os`, `debug`, `package`, `require`, `dofile`, `loadfile`, `loadstring` (`Hub-Api.lua:29–79`). Комментированные строки `User = User` и `Core = Core` не включают такие services в sandbox (`60–63`).
- `listdir` собирает Lua файлы (`82–92`); `StartScripts` загружает `./scripts/`, вызывает chunk и сохраняет environments (`94–118`).
- `TestApi` вызывает `ToArrival`/`SearchArrival` в загруженных envs (`120–129`); `scripts/inform.lua` — пример script file.

Это не безопасный sandbox: большинство мощных стандартных библиотек оставлено доступным; `loadfile` выполняет chunk без явного whitelist-пути, вызов скриптовых callbacks сделан с placeholder-параметрами, а startup loader не предоставляет нормализованный API объектов/событий. Текущие имена callback'ов нельзя считать стабильным публичным контрактом без проверки мест вызова в runtime.

## Сериализация, конфигурация и persistence

Настройки хранятся в таблицах и сохраняются `tFuncs:SaveSettings`, сериализуются helpers `GetSerialized`, `GetTable`, `Save_Serialize`, `Save_File`, `Build_SerialTable` в `Hub-Funcs.lua`; менеджер настроек проверяет/создает файлы через `CheckSettingFile`. Обновления выполняются частично через `Set.UpdateSettings` в Initialize. Формат persistence связан с Lua table serialization и глобальными таблицами; schema migration/versioning не следует предполагать.

Аккаунты, bans, profiles и settings используют разные структуры и свои save paths. Проверять каждый файл и recovery path отдельно, особенно при поврежденном serialized input. Не открывать и не исполнять неизвестный файл конфигурации как доверенный code.

## Ошибки, права и безопасность

- Command handler имеет отдельные `allowed` и `cmd` callback; авторизацию надо проверять на каждой операции, не только при отображении команды.
- Большая часть интерфейсов принимает SID или client record и возвращает комбинации `boolean`, message, changed client/value. Точные return values — локальный контракт конкретной функции, общей схемы исключений/Result нет.
- Error containment реализован разными способами: `pcall` в отдельных thread/manager boundaries, `OnError` и логирование; это не гарантия атомарного rollback состояния.
- User-supplied nick/message/command/profile/settings могут попасть в protocol encoding, шаблоны, команды и serialized persistence. Код использует разные escaping layers (NMDC, ADC, HTML/XML); нельзя заменять их одним универсальным escape.
- Аккаунтный `sPassword` открытый (см. выше); не использовать этот storage для новых credentials.
- `RunCmd`, `RunScript`, `LoadChunk`, `dofile`, `loadfile` и updater/network helpers имеют code execution, shell или filesystem/network side effect. Для внешнего управления это high-risk surface.
- Работа со статусами threads, timers, client records и mutexes важна для корректности; эти internals не thread-safe API по умолчанию.

## Краткий индекс исходников по доменам

- **Bootstrap/runtime:** `FlexHub.lua`, `core/Hub-Start.lua`, `core/Hub-StartVars.lua`, `core/Hub-Threads.lua`, `core/Hub-Timers.lua`.
- **Wire protocols:** `protocols/Hub-NMDC.lua`, `protocols/Hub-ADC.lua`, `protocols/Hub-ALL.lua`, `core/Hub-Info.lua`, `protocols/Hub-SECURE.lua`, `protocols/Hub-HTML.lua`.
- **Business services:** `core/Hub-Cmds.lua`, `Hub-SetCmds.lua`, `Hub-Set.lua`, `Hub-SetManager.lua`, `Hub-ProfileManager.lua`, `Hub-AccountManager.lua`, `Hub-Ban.lua`, `Hub-Check.lua`, `Hub-Deflood.lua`, `Hub-Redirect.lua`.
- **Utilities/integration:** `core/Hub-Funcs.lua`, `Hub-Escape.lua`, `Hub-Import.lua`, `Hub-Api.lua`, `Hub-Update.lua`, `Hub-BandwidthManager.lua`.
- **GUI:** `core/Hub-Gui.lua`, `Hub-GuiFunc.lua`.
- **Example extension:** `scripts/inform.lua`.
- **Vendored runtime/network libraries:** `lib/modules/{http,ltn12,mime,socket,url}.lua`, `lib/webnet77.lua`; это зависимости, не FlexHub application API.

## Лицензия и границы использования

`License.txt` содержит GNU AGPL v3 (или, по выбору, более позднюю версию). Этот файл документирует архитектуру и API-смыслы, а не копирует implementation code. Перед копированием кода или создания производного кода следует проверить условия AGPL, notices и обязательства при распространении/предоставлении сервиса. Внешние библиотеки в `lib/` могут иметь свои лицензии; не выводить их лицензию только из FlexHub license.

## Как читать этот API

1. Сначала подтвердить фактическое место вызова символа и версию checkout; таблица-объявление сама по себе может содержать незаконченный handler.
2. Для protocol handler различать wire message, parser state и business service; не вызывать handler напрямую без корректного client/SID/buffer context.
3. Для settings/profile/account/ban проверить сначала validation, permission и persistence, затем side effect и возвращаемые значения.
4. Считать пустые функции, закомментированный код и TODO неподдерживаемыми возможностями.
5. При переносе строить новый узкий контракт с адаптером и тестами; не переносить глобальные таблицы, открытые пароли или небезопасный script sandbox.
