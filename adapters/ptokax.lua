local Adapter = {}
Adapter.__index = Adapter

local function api_function(api, name)
    if api and type(api[name]) == "function" then return api[name] end
    if api and api.Core and type(api.Core[name]) == "function" then return api.Core[name] end
    if type(_G[name]) == "function" then return _G[name] end
    return nil
end

local function call(api, name, ...)
    local fn = api_function(api, name)
    if type(fn) ~= "function" then return false, "PtokaX API missing " .. name end
    return pcall(fn, ...)
end

local function get_namespace(api, name)
    if api and api[name] then return api[name] end
    if api and api.Core and api.Core[name] then return api.Core[name] end
    if _G[name] then return _G[name] end
    return nil
end

function Adapter.new(api)
    assert(type(api) == "table", "PtokaX API table required")
    return setmetatable({ api = api, platform = "ptokax" }, Adapter)
end

function Adapter:send_public(text)
    local ok, a, b = call(self.api, "SendToAll", text)
    return ok and a ~= false, ok and b or a
end

function Adapter:send_private(from, nick, text)
    local fn = api_function(self.api, "SendPmToNick")
    if type(fn) == "function" then
        local ok, a, b = pcall(fn, nick, from, text)
        return ok and a ~= false, ok and b or a
    end
    local data = "$To: " .. nick .. " From: " .. from .. " $<" .. from .. "> " .. text
    local ok, a, b = call(self.api, "SendToNick", nick, data)
    return ok and a ~= false, ok and b or a
end

function Adapter:send_profile(profile, text)
    local numeric = tonumber(profile)
    if not numeric then return false, "PtokaX profile ids are numeric; configure a name mapping" end
    local ok, a, b = call(self.api, "SendToProfile", numeric, text)
    return ok and a ~= false, ok and b or a
end

function Adapter:get_user(nick)
    local ok, user = call(self.api, "GetUser", nick)
    if not ok then return nil end
    return user
end

function Adapter:disconnect(user)
    local ok, a, b = call(self.api, "Disconnect", user)
    return ok and a ~= false, ok and b or a
end

function Adapter:ban(nick, reason, minutes)
    local message, by = tostring(reason or ""), "mybot"
    local ban_manager = get_namespace(self.api, "BanMan") or get_namespace(self.api, "Banman")
    if not ban_manager then return false, "PtokaX BanMan API unavailable" end
    if minutes == -1 then
        local ok, result = pcall(ban_manager.BanNick, nick, message, by)
        return ok and result == true, ok and nil or result
    end
    local duration = tonumber(minutes or 0)
    if not duration or duration < 0 then return false, "invalid ban duration" end
    if type(ban_manager.TempBanNick) ~= "function" then return false, "PtokaX BanMan.TempBanNick unavailable" end
    local ok, result = pcall(ban_manager.TempBanNick, nick, duration, message, by)
    return ok and result == true, ok and nil or result
end

function Adapter:add_timer(milliseconds, callback)
    local timer_api = get_namespace(self.api, "TmrMan") or get_namespace(self.api, "Tmrman")
    if not timer_api or type(timer_api.AddTimer) ~= "function" then return false, "PtokaX TmrMan.AddTimer unavailable" end
    local ok, timer_id = pcall(timer_api.AddTimer, milliseconds, callback)
    return ok and timer_id ~= nil, ok and timer_id or timer_id
end

local mapping = {
    KeyArrival = "key",
    ValidateNickArrival = "validate_nick",
    MyINFOArrival = "myinfo",
    ChatArrival = "chat",
    ToArrival = "private_message",
    SearchArrival = "search",
    SRArrival = "search_result",
    ConnectToMeArrival = "connect_to_me",
    RevConnectToMeArrival = "rev_connect_to_me"
}

local function public_payload(user, raw, platform)
    local nick = type(user) == "table" and (user.sNick or user.nick) or tostring(user or "")
    return { user = user, nick = nick, raw = raw, platform = platform }
end

function Adapter:callbacks()
    local callbacks = {}
    for callback_name, event in pairs(mapping) do
        callbacks[callback_name] = function(user, raw)
            if not self.bus then return nil end
            local result = self.bus:emit(event, public_payload(user, raw, self.platform))
            return result.cancelled and true or false
        end
    end
    callbacks.UserConnected = function(user)
        if self.bus then self.bus:emit("user_enter", public_payload(user, nil, self.platform)) end
    end
    callbacks.UserDisconnected = function(user)
        if self.bus then self.bus:emit("user_exit", public_payload(user, nil, self.platform)) end
    end
    callbacks.RegConnected = callbacks.UserConnected
    callbacks.OpConnected = callbacks.UserConnected
    callbacks.RegDisconnected = callbacks.UserDisconnected
    callbacks.OpDisconnected = callbacks.UserDisconnected
    callbacks.OnTimer = function(id)
        if not self.bus then return false end
        local result = self.bus:emit("timer", { id = id, platform = self.platform })
        return result.cancelled and true or false
    end
    return callbacks
end

function Adapter:bind(bus)
    self.bus = bus
    return self:callbacks()
end

return Adapter
