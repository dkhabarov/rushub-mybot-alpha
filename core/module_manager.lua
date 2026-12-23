local ModuleManager = {}
ModuleManager.__index = ModuleManager

function ModuleManager.new(context)
    return setmetatable({ context = context or {}, modules = {} }, ModuleManager)
end

function ModuleManager:load(name, factory)
    assert(type(name) == "string" and name ~= "", "module name required")
    assert(type(factory) == "function", "module factory must be a function")
    assert(not self.modules[name], "module already loaded")
    local ok, instance = pcall(factory, self.context)
    if not ok then return nil, instance end
    if type(instance) ~= "table" then return nil, "module factory must return a table" end
    if instance.start then
        local started, err = pcall(instance.start, instance, self.context)
        if not started then
            if instance.stop then pcall(instance.stop, instance, self.context) end
            return nil, err
        end
    end
    self.modules[name] = { instance = instance, factory = factory }
    return true
end

function ModuleManager:unload(name)
    local entry = self.modules[name]
    if not entry then return false end
    self.modules[name] = nil
    if entry.instance.stop then
        local ok, err = pcall(entry.instance.stop, entry.instance, self.context)
        if not ok then return nil, err end
    end
    return true
end

function ModuleManager:reload(name, replacement_factory)
    local entry = self.modules[name]
    if not entry then return nil, "module is not loaded" end
    local factory = replacement_factory or entry.factory
    local ok, replacement = pcall(factory, self.context)
    if not ok then return nil, replacement end
    if type(replacement) ~= "table" then return nil, "module factory must return a table" end
    if entry.instance.stop then
        local stopped, err = pcall(entry.instance.stop, entry.instance, self.context)
        if not stopped then return nil, err end
    end
    if replacement.start then
        local started, err = pcall(replacement.start, replacement, self.context)
        if not started then
            if replacement.stop then pcall(replacement.stop, replacement, self.context) end
            if entry.instance.start then pcall(entry.instance.start, entry.instance, self.context) end
            return nil, err
        end
    end
    self.modules[name] = { instance = replacement, factory = factory }
    return true
end

function ModuleManager:get(name)
    local entry = self.modules[name]
    return entry and entry.instance or nil
end

return ModuleManager
