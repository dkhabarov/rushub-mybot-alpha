local Settings = {}
Settings.__index = Settings

function Settings.new(initial, validate)
    return setmetatable({ values = initial or {}, validate = validate }, Settings)
end

function Settings:get(key, default)
    local value = self.values[key]
    if value == nil then return default end
    return value
end

function Settings:set(key, value)
    if type(key) ~= "string" or key == "" then return false, "invalid key" end
    if self.validate then
        local ok, accepted, reason = pcall(self.validate, key, value)
        if not ok then return false, accepted end
        if accepted == false then return false, reason or "rejected by validator" end
    end
    self.values[key] = value
    return true
end

function Settings:snapshot()
    local result = {}
    for key, value in pairs(self.values) do result[key] = value end
    return result
end

return Settings
