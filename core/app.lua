local EventBus = require("core.event_bus")
local Modules = require("core.module_manager")
local Router = require("core.command_router")
local Profiles = require("core.profiles")
local Scheduler = require("core.scheduler")
local Settings = require("core.settings")
local nmdc = require("core.nmdc")

local App = {}
App.__index = App

local function getnick(user)
    if type(user) == "table" then return user.nick or user.sNick or "" end
    return tostring(user or "")
end

function App.new(options)
    options = options or {}
    local bus = EventBus.new()
    local profiles = Profiles.new(options.profiles, options.assignments)
    local router = Router.new({ prefix = options.prefix or "!" })
    local settings = Settings.new(options.settings)
    local scheduler = Scheduler.new()
    local adapter = options.adapter
    local context = {
        bus = bus, profiles = profiles, router = router, settings = settings,
        scheduler = scheduler, adapter = adapter, options = options,
        now = function() return scheduler.now end
    }
    context.send_public = function(text, from) return adapter:send_public(text, from) end
    context.send_private = function(from, nick, text) return adapter:send_private(from, nick, text) end
    local app = setmetatable({ bus = bus, modules = Modules.new(context), router = router,
        profiles = profiles, scheduler = scheduler, settings = settings, adapter = adapter,
        context = context }, App)
    if adapter then app.callbacks = adapter:bind(bus) end
    local command_priority = options.command_priority or 10
    for _, event in ipairs({ "chat", "private_message" }) do
        bus:on(event, "core.command_router." .. event, function(payload)
            local frame = nmdc.parse(payload.raw or "")
            if not frame then return true end
            local text = payload.text
            if not text then
                if event == "chat" then text = frame.raw:match("^<[^>]+>%s*(.*)$")
                else text = frame.raw:match("^%$To:%s+%S+%s+From:%s+%S+%s+%$<[^>]+>%s*(.-)$") end
                if text then text = text:gsub("|$", "") end
            end
            if not text then return true end
            local channel = event == "chat" and "public" or "private"
            local actor = getnick(payload)
            local command_context = profiles:context(actor, { adapter = adapter, app = app })
            local matched = router:dispatch(command_context, text, channel)
            if matched then return false end
            return true
        end, command_priority)
    end
    return app
end

function App:load_plugin(name, factory)
    return self.modules:load(name, factory)
end

function App:load_base_plugins()
    local names = { "profiles", "antiflood", "rooms", "help", "moderation" }
    for _, name in ipairs(names) do
        local ok, err = self:load_plugin(name, require("plugins." .. name))
        if not ok then return nil, name .. ": " .. tostring(err) end
    end
    return true
end

function App:receive(event, user, raw)
    local frame, err = nmdc.parse(raw)
    if not frame then return false, err end
    local payload = type(user) == "table" and user or { nick = getnick(user) }
    payload.raw = raw
    payload.command = frame.command
    payload.platform = self.adapter and self.adapter.platform or "mock"
    local result = self.bus:emit(event, payload)
    return not result.cancelled, result
end

return App
