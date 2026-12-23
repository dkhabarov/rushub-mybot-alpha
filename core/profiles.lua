local Profiles = {}
Profiles.__index = Profiles

function Profiles.new(definitions, assignments)
    return setmetatable({ definitions = definitions or {}, assignments = assignments or {} }, Profiles)
end

function Profiles:set_profile(nick, profile)
    if type(nick) ~= "string" or nick == "" or not self.definitions[profile] then return false end
    self.assignments[nick] = profile
    return true
end

function Profiles:get_profile(nick)
    return self.assignments[nick] or "guest"
end

function Profiles:has(nick, permission)
    local profile = self.definitions[self:get_profile(nick)]
    if not profile then return false end
    local permissions = profile.permissions or {}
    if permissions["*"] then return true end
    return permissions[permission] == true
end

function Profiles:context(nick, extra)
    local profiles = self
    local context = extra or {}
    context.nick = nick
    context.has_permission = function(_, permission)
        return profiles:has(nick, permission)
    end
    return context
end

return Profiles
