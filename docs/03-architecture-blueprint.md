# mybot-alpha v2: архитектура и план интеграции

## Цели и границы

- Один набор Lua plugins для NMDC-only RusHub и PtokaX.
- Развести transport callbacks, нормализованные события, командную политику, RBAC и effects.
- Защитить host callback loop от ошибок пользовательских плагинов; детерминированно проверять порядок и блокировку.
- Совместимый синтаксис Lua 5.1; проверка и запуск на 5.1/5.3, если оба доступны.
- Не включать ADC, GUI, windows/forms, host server stack или неподтверждённые runtime API.

## Слои и дерево

```text
mybot-alpha/
├── adapters/
│   ├── rushub.lua          # OnChat -> semantic event, Core actions
│   └── ptokax.lua          # ChatArrival -> same event, native stop return
├── core/
│   ├── app.lua             # composition root and mock-hub entry point
│   ├── event_bus.lua       # stable priority handlers, cancellation, pcall
│   ├── command_router.lua  # !cmd, channel and permission checks
│   ├── profiles.lua        # named permissions independent of host IDs
│   ├── module_manager.lua  # load/start/stop/reload lifecycle
│   ├── scheduler.lua       # deterministic local timers for tests
│   ├── settings.lua        # validated in-memory settings boundary
│   └── nmdc.lua            # bounded NMDC frame guard (not full parser)
├── plugins/
│   ├── profiles.lua        # authorized profile assignment command
│   ├── antiflood.lua       # bounded chat-rate defense
│   ├── rooms.lua           # membership and private-message delivery
│   ├── help.lua            # registered command catalog
│   └── moderation.lua      # warnings and host-mediated ban action
├── tests/
│   ├── test_event_bus.lua
│   ├── test_module_manager.lua
│   ├── test_command_router.lua
│   ├── test_scheduler_settings.lua
│   ├── test_nmdc_mock_hub.lua
│   └── test_plugins.lua
├── docs/                   # source-grounded research and design
├── Makefile
├── .luacheckrc
└── README.md
```

Current adapters are tested boundaries but require a deployment shim: the project test code can't assign native callback globals to a real hub from plain `require` without the host's script loader. Expose `Adapter:callbacks()` / `Adapter:bind(bus)` to a thin platform entry script and register only the callback names supported by that exact host build.

## Contracts

### Internal event payload

```lua
{
  nick = "user nick",      -- internal canonical property
  raw = "<nick> text|",    -- exact host input (not yet a fully parsed command AST)
  platform = "rushub",     -- rushub | ptokax | mock
  command = "<chat>"       -- protocol classifier, if available
}
```

Adapter may receive host user object (`sNick`, `iProfile`, `sIP`, etc.) and must normalize only fields validated for that product/version. Plugins should consume `nick`, `raw`, capabilities and context services; don't leak opaque user userdata across the shared contract.

### Event bus

`bus:on(event, unique_id, callback, priority)` uses descending numeric priority and stable FIFO tie order. Callback errors are isolated and returned in event result records. `false` means stop subsequent handlers and mark cancelled. Adapter translates cancellation to native contract (RusHub numeric block value via Lua return coercion; PtokaX boolean `true`). `off` is idempotent and exact by id. Do not equate errors with block by default: that would allow a faulty optional plugin to suppress all user traffic.

### Plugin lifecycle

```lua
return function(context)
  local plugin = {}
  function plugin:start() ... end
  function plugin:stop() ... end
  return plugin
end
```

`context` holds explicit `bus`, `router`, `profiles`, `settings`, `scheduler`, `adapter`, `options` and `now`. On reload: construct candidate; stop current; start candidate; if candidate start fails, restore previous instance and keep the module record; report error. Plugins remove their exact handler IDs/commands in `stop`. Any state that must survive reload belongs in explicit store, not module upvalues.

### Router / RBAC

Commands register with `{ permission, channels, run }`. Authorization is checked before invoking `run`; missing permission and missing profiles fail closed. Example:

```lua
router:register("ban", {
  permission = "moderation.ban",
  channels = { private = true },
  run = function(context, args)
    return context.adapter:ban(args.nick, args.reason, args.minutes)
  end
})
```

Use granular permissions such as `profiles.manage`, `moderation.warn`, `moderation.ban`; never hardcode RusHub/PtokaX profile numbers in shared plugin logic.

### Adapter capabilities and side effects

Adapters own outbound framing, send-to-user/all/profile, user lookup, disconnect, timer and ban service invocation. Any action missing in target runtime returns `(false, reason)`; do not silently substitute `AddRegUser` or mutate unrelated profile state to imitate ban. Ban implementation must use the exact installed host/ban-manager API.

## NMDC lifecycle

1. Host parses network socket input and invokes a native callback.
2. Adapter preserves raw command; adds canonical nick/platform. It knows callback-level stop semantics.
3. Frame guard rejects empty, oversized and invalid-prefix input from further script processing.
4. Emit semantic event on ordered event bus. Anti-abuse/security handlers run before general commands.
5. Router detects `!command` in main chat and `$To:` PM content; enforces origin channel and RBAC.
6. Plugin uses adapter capability for side effects; no direct host globals in policy.
7. Bus cancellation maps to host stop result. Otherwise allow host's own processing.
8. Timers are converted to `timer` events and can be advanced with fake clock in tests.

Required event mappings: `$Key`, `$ValidateNick`, `$MyINFO`, chat, `$To:`, `$Search`, `$SR`, `$ConnectToMe`, `$RevConnectToMe`, user enter/exit, timer. This initial code has vocabulary/mapping for each, but only a bounded frame guard and not complete syntax/state validation for all frames. Do not deploy as a security replacement for host NMDC parser.

## Example config (caller-owned)

```lua
return {
  platform = "rushub", -- or "ptokax"; entry shim picks adapter
  prefix = "!",
  bot_name = "MyBot",
  antiflood = { window_seconds = 10, max_messages = 5 },
  default_ban_minutes = 60,
  profiles = {
    guest = { permissions = {} },
    operator = { permissions = {
      ["moderation.warn"] = true,
      ["moderation.ban"] = true,
      ["profiles.manage"] = false
    }},
    owner = { permissions = { ["*"] = true }}
  },
  assignments = { -- map nick -> profile; source may be host account API
    -- Alice = "owner"
  }
}
```

Never place credentials/secrets in the config committed to source control. Persistent profile/config storage must be implemented through an injected backend after verifying host capabilities; current Settings is an in-memory validated store.

## Compatibility and operational notes

- RusHub source's embedded Lua ABI is 5.1. Shared code must keep 5.1-compatible syntax/stdlib.
- PtokaX callback names are arrival-suffixed and returns `true` to block; RusHub callback names are `On*` and script callback `true` maps to block result 1. Check actual `LuaInterpreter::callFunc` conversions before changing event contract.
- PtokaX bans typically use version-matched ban manager; RusHub `Ban.BanUser` in Ekzekutor is external helper, not native `Core` function.
- Start with read-only adapter smoke tests on a staging hub. Enable moderation actions only after verifying API arity, duration units, nickname/IP behavior and persistence.
- Tests use deterministic mock services; they prove internal contract but cannot claim live-server integration.

## Migration plan from current alpha

1. Keep the existing `mybot.lua` loader and current commands intact while v2 modules remain isolated.
2. Add thin `rushub`/`ptokax` entry shims that export callback functions from adapter; use platform-specific files only for host invocation names.
3. Port one command/plugin at a time behind v2 router, first help and read-only; duplicate existing command names only after choosing one canonical implementation.
4. Port anti-advertising detection into rule data and common event handlers; test chat, PM, MyINFO, search separately. Add only deterministic configurable rules, no host-specific kill logic.
5. Port rooms with explicit lifecycle cleanup on logout/reload and opt-in private fanout. Test spoofed/unjoined sender.
6. Move profile/ban operations through verified adapter capabilities; add audit log before moderation enablement.
7. Test on both live host versions in staging; compare callback return convention and sent raw frames. Only then change deployment default.
8. Retire legacy loader/plugins only in a separately reviewed migration. No mass rename/move in this work.

## Acceptance criteria

- `make lint` clean.
- `make test` all deterministic Busted tests pass.
- Lua 5.1 and 5.3 syntax/test targets pass when installed.
- Mock-hub command vectors cover public chat and private messages, malformed/oversize frame, cancellation, RBAC, anti-flood, both adapters, plugin lifecycle/hot reload.
- No ADC or GUI APIs, callbacks, config, or files are introduced.
- Target host adapter APIs verified on actual RusHub and PtokaX releases before production rollout.
