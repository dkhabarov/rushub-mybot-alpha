# mybot-alpha v2: NMDC-перенос

## Исследовательский контракт

Охват — исключительно NMDC. ADC, окна/формы GUI и перенос соответствующих команд намеренно исключены. Исходные checkout для исследования: RusHub `master` `442ce9c`, PtokaX `main` `8a1fbbf`, Ekzekutor `master` `cf878f8`, FlexHub `main` `7f5de1c`. Сверять цитаты по указанным upstream checkout в `/output/dc-hub-research/repos/`; номера строк относятся к этим снимкам и могут сдвинуться.

## Проверка среды

Проверено в среде разработки: `lua5.1`, `lua5.3`, `busted`, `luacheck` присутствуют; `lua5.4` нет. Тестовый проект — чистый Lua 5.1 синтаксис, поддерживаемый также Lua 5.3; импортировать бинарные Lua API хаба в тестах не требуется.

## Матрица NMDC Lua callbacks и поведения

| Событие / NMDC | RusHub callback | PtokaX callback | Нормализованное событие v2 |
|---|---|---|---|
| `$Key` | `OnKey(user, sData)` | `KeyArrival(user, sData)` | `key` |
| `$ValidateNick` | `OnValidateNick(user, sData)` | `ValidateNickArrival(user, sData)` | `validate_nick` |
| `$MyINFO` | `OnMyINFO(user, sData)` | `MyINFOArrival(user, sData)` | `myinfo` |
| main chat `<nick> text` | `OnChat(user, sData)` | `ChatArrival(user, sData)` | `chat` |
| `$To:` PM | `OnTo(user, sData)` | `ToArrival(user, sData)` | `private_message` |
| `$Search` | `OnSearch(user, sData)` | `SearchArrival(user, sData)` | `search` |
| `$SR` | `OnSR(user, sData)` | `SRArrival(user, sData)` | `search_result` |
| `$ConnectToMe` | `OnConnectToMe(user, sData)` | `ConnectToMeArrival(user, sData)` | `connect_to_me` |
| `$RevConnectToMe` | `OnRevConnectToMe(user, sData)` | `RevConnectToMeArrival(user, sData)` | `rev_connect_to_me` |
| user login / disconnect | `OnUserEnter`, `OnUserExit`; low-level connect/disconnect hooks also exist | `UserConnected`, `RegConnected`, `OpConnected`; `UserDisconnected`, `RegDisconnected`, `OpDisconnected` (`LuaScriptManager.cpp:946,1055`) | `user_enter`, `user_exit` |
| timers | `Core.AddTimer(id, interval_ms, callback_name)` | `TmrMan.AddTimer(milliseconds, callback)`; callback may be function or name (checked `LuaTmrManLib.cpp:37-85`) | `timer` via adapter |

**Cancellation is platform-specific and now explicitly normalized in adapters.** RusHub calls script callbacks in `LuaPlugin::callAll` and blocks when Lua return maps to numeric result `1` (`rushub/lua_plugin/src/LuaPlugin.cpp:427-466`; callback dispatches `:732-784`). PtokaX's `DataArrival` treats boolean `true` as “do not process data by hub core” (`PtokaX/PtokaX/core/LuaScriptManager.cpp:848-900`). Internal bus convention: callback returns `false` to stop later handlers; adapter translates to platform stop result. False/non-boolean callback returns continue. Preserve this distinction in any further adapter API work.

### Outbound actions / server-owned policies

- RusHub: `Core.SendToUser`, `Core.SendToAll`, `Core.SendToProfile` (`rushub/lua_plugin/src/api.cpp:180,322,377`; registrations `LuaInterpreter.cpp:111-116`); disconnect by nick/UID and IP (`api.cpp:831,864`); timer (`api.cpp:1212`).
- `send_private(from, nick, text)` constructs the full NMDC `$To:` frame because `Core.SendToUser` takes recipient and raw data; it does not invent a private-message overload.
- PtokaX: exact exports are `Core.SendToNick`, `Core.SendToAll`, `Core.SendToProfile`, `Core.SendPmToNick` (`PtokaX/PtokaX/core/LuaCoreLib.cpp:1932-2001,2072-2107,2186-2218`). `SendToNick(nick, data)` and `SendToAll(data)` take exactly two/one args; `SendPmToNick(to, from, data)` builds NMDC `$To:` (`:2186-2218`). `TmrMan.AddTimer(milliseconds, callback)` accepts a string or function (`LuaTmrManLib.cpp:37-85,238-251`). `BanMan.BanNick(nick, reason, by)` and `TempBanNick(nick, minutes, reason, by)` (`LuaBanManLib.cpp:1354-1417,1540-1610,1763-1770`) are actual exports; Ekzekutor’s own `BanMan` wrapper is not the native API.
- RusHub source's Lua interface is explicitly Lua 5.1 (`rushub/lua_plugin/src/lua/lua.h:19-21`). This source snapshot does not register native `Core.BanUser`; Ekzekutor requires separate `Ban.lua` and calls `Ban.BanUser` (`Ekzekutor/Ekzekutor/rushub.lua:4-5,248-260`; implementation `RusHub scripts required by Ekzekutor/en/libs/Ban.lua:19`). Never treat bot-local `Ban.BanUser` as a Core method.
- Profile IDs are not portable authorization semantics. v2 uses named profiles + explicit permissions, with translation only inside each adapter. Legacy numeric IDs remain adapter configuration, not plug-in logic.
- Lua 5.1 lacks some 5.3/5.4 APIs (`table.unpack`, integer subtype, `utf8`, `//`, `goto`); shared code sticks to 5.1 grammar and standard library. `lua5.1` and `lua5.3` syntax checks are part of `make check`; 5.4 remains optional/unverified.

### RusHub

- `lua_plugin/src/LuaPlugin.h:60-76` defines separate event-list flags for key, nick validation, MyINFO, chat, PM, CTM, RCTM, search, SR. `LuaPlugin.cpp:732-784` calls handlers with user object plus raw command string.
- Event ordering is the hub's script load/list cache order; no source evidence of a plugin priority API. v2 priority is therefore new core behavior, not a claimed RusHub feature.
- Existing adapter wrappers translate to the actual `SendToUser(nick,data,...)` and `SendToAll(data,...)` signatures; see implementation and tests for exact framed PM and profile-ID validation.

### PtokaX

- Exact callback names and arrival order are declared in `LuaScriptManager.cpp:848-852`. Callback receives user table and raw command (`:863-869`). Boolean `true` blocks (`:880-900`); nonboolean/false continues.
- Profile capability vocabulary is explicit and extensive: e.g. Ban/Kick, flood exemptions for chat, PM, search, CTM/RCTM/SR, and profile administration (`LuaScript.cpp:449-467`). These are host enforcement features, not automatically safe to duplicate in plugin policy.
- Multiple callback forms in source are protocol command filters and lifecycle hooks; don't map ADC-specific callbacks.

### Ekzekutor (primary reference: `Ekzekutor/Ekzekutor/rushub.lua`)

- Adapter starts timers and wraps `Core.SendToUser`, `SendToAll`, `SendToProfile`, `GetUsers`, `GetUser`, `Disconnect`, settings, config, and shared global values (`rushub.lua:32-35,58-113,132-149,166-265`). It exposes parsed hooks `OnChat`, `OnTo`, `OnUserEnter`, `OnUserExit`, `OnTimer`, `OnSearch`, `OnMyINFO`, `OnConnectToMe`, `OnRevConnectToMe`, `OnUserConnected` (`:268-417`).
- The adapter delegates policy through `VH_OnParsedMsg*`/command callbacks and translates hub user fields; this split (protocol adapter + bot policy/plugins) is the correct fusion seam. It also contains legacy parsing assumptions and external library dependency (`Ban.lua`).
- Plugin manager keeps distinct hook registries for commands and timer callbacks (`Ekzekutor.lua:161-168,419-426`), loads per-hub adapter directories and plugin files (`:365-410,435-492`). Anti-advertising and chat-room plugins have separate RusHub/PtokaX implementation directories (`Ekzekutor/PLUGINS/Antireklama.AntiAD/{rushub,ptokax04}` and `Komnaty.Rooms/...`). Their useful behavior should be ported at policy level, not by copying hub-specific globals.

### FlexHub

- NMDC parser/serialization is isolated in `FlexHub/protocols/Hub-NMDC.lua` (`NMDC_DataArrival` begins line 37); protocol-specific behavior should stay out of generic plugin code.
- Profile management has a dedicated module with protected-profile checks and account/profile updates (`core/Hub-ProfileManager.lua:25+`); profile permissions are exposed and updated through API functions (`api/Api-Ptokax-1-Set.lua:548-560`). This is strong precedent for policy centralized in core.
- Timers and ban management are standalone modules (`core/Hub-Timers.lua`, `core/Hub-Ban.lua`). FlexHub's size and host coupling argue against copying its broad global API wholesale. Evidence found for prioritization in pattern checks does not prove a general event-hook priority bus; v2 adds one deliberately.

## Fusion decisions

| Concern | Adopt | Improve in v2 |
|---|---|---|
| NMDC callbacks | Shared event vocabulary from RusHub/PtokaX and Ekzekutor's explicit protocol adapter seam | Separate raw bytes/frame parsing from semantic events; strict size/command framing checks; no ADC path |
| Hooks | Ekzekutor modular handler registry + FlexHub modular core | stable priority order, duplicate detection, safe error isolation, cancellation contract |
| Access control | FlexHub profile manager + native PtokaX permission concepts | named RBAC permissions and fail-closed checks, independent of host numeric profile IDs |
| Anti-abuse | Ekzekutor AntiAD / rooms / timer plugins and PtokaX flood categories | bounded per-user sliding windows, protocol validation before plugin dispatch, deterministic fake clock tests |
| Runtime | current mybot loader + Ekzekutor plugin directories | module lifecycle with rollback-aware reload, explicit start/stop, injected services |
| Testing | none of the reference bots provides this repository's cross-host mock suite | mock hub and same scenario vectors run against adapters + Lua 5.1/5.3 |

## Cautions / unverified areas

- This is a source review, not live integration against running hubs. Validate every outbound API signature on the exact deployed RusHub/PtokaX build before production.
- PtokaX callback/API differences must be checked; checked-in PtokaX source exposes `Core`/`TmrMan`/`BanMan` namespaces. Ekzekutor `ptokax04.lua` is a compatibility wrapper, not the native method signature.
- MyINFO parsing and search passive/active rules are not implemented as full protocol validators yet; this matrix marks event surface only.
- Current branch code must use explicit support checks where an operation is not available in a host API. In particular ban APIs are plug-in/native-manager specific.
