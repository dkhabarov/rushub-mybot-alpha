local Adapter = {}
Adapter.__index = Adapter

local function api_function(core, name)
    if core and type(core[name]) == "function" then return core[name] end
    if _G.Core and type(_G.Core[name]) == "function" then return _G.Core[name] end
    return nil
end

local function api_namespace(core, name)
    if core and core[name] then return core[name] end
    if core and core.Core and core.Core[name] then return core.Core[name] end
    if _G[name] then return _G[name] end
    if _G.Core and _G.Core[name] then return _G.Core[name] end
    return nil
end

local function call(core, name, ...)
    local fn = api_function(core, name)
    if type(fn) ~= "function" then return false, "RusHub API missing " .. name end
    return pcall(fn, ...)
end

function Adapter.new(core, ban_manager)
    assert(type(core) == "table", "RusHub Core API required")
    return setmetatable({ core = core, ban_manager = ban_manager, platform = "rushub" }, Adapter)
end

function Adapter:send_public(text)
    local ok, a, b = call(self.core, "SendToAll", text)
    return ok and a ~= false, ok and b or a
end

function Adapter:send_private(from, nick, text)
    local data = "$To: " .. nick .. " From: " .. from .. " $<" .. from .. "> " .. text
    local ok, a, b = call(self.core, "SendToUser", nick, data)
    return ok and a ~= false, ok and b or a
end

function Adapter:send_profile(profile, text, from)
    local numeric = tonumber(profile)
    if not numeric then return false, "RusHub profile id must be numeric" end
    local ok, a, b = call(self.core, "SendToProfile", numeric, text, from)
    return ok and a ~= false, ok and b or a
end

function Adapter:get_user(nick)
    local ok, user = call(self.core, "GetUser", nick)
    if not ok then return nil end
    return user
end

function Adapter:disconnect(user)
    local ok, a, b = call(self.core, "Disconnect", user)
    return ok and a ~= false, ok and b or a
end

function Adapter:ban(nick, reason, minutes)
    local user = self:get_user(nick)
    if not user then return false, "user not online" end
    local ban_manager = self.ban_manager or api_namespace(self.core, "Ban")
    if not ban_manager or type(ban_manager.BanUser) ~= "function" then
        return false, "RusHub Ban.BanUser helper unavailable"
    end
    local duration = minutes == -1 and "full" or tostring(minutes or 0) .. "m"
    local ok, a, b = pcall(ban_manager.BanUser, user.sIP or nick, duration, "mybot", reason or "")
    if not ok or a ~= true then return false, ok and (b or "ban rejected") or a end
    self:disconnect(user)
    return true
end

function Adapter:add_timer(id, milliseconds, callback_name)
    return call(self.core, "AddTimer", id, milliseconds, callback_name)
end

function Adapter:callbacks()
    return {
        OnValidateNick = function(user, raw) return self:emit("validate_nick", user, raw) end,
        OnMyINFO = function(user, raw) return self:emit("myinfo", user, raw) end,
        OnChat = function(user, raw) return self:emit("chat", user, raw) end,
        OnTo = function(user, raw) return self:emit("private_message", user, raw) end,
        OnSearch = function(user, raw) return self:emit("search", user, raw) end,
        OnSR = function(user, raw) return self:emit("search_result", user, raw) end,
        OnConnectToMe = function(user, raw) return self:emit("connect_to_me", user, raw) end,
        OnRevConnectToMe = function(user, raw) return self:emit("rev_connect_to_me", user, raw) end,
        OnUserEnter = function(user) return self:emit("user_enter", user) end,
        OnUserExit = function(user) return self:emit("user_exit", user) end,
        OnTimer = function(id) return self:emit("timer", { id = id }) end
    }
end

function Adapter:emit(event, user, raw)
    if not self.bus then return false end
    local result = self.bus:emit(event, { nick = type(user) == "table" and (user.sNick or user.nick) or tostring(user or ""), raw = raw, platform = self.platform })
    return result.cancelled and true or false
end

function Adapter:bind(bus)
    self.bus = bus
    return self:callbacks()
end

return Adapter
