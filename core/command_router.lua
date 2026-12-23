local Router = {}
Router.__index = Router

function Router.new(options)
    options = options or {}
    return setmetatable({ prefix = options.prefix or "!", commands = {} }, Router)
end

function Router:register(name, spec)
    assert(type(name) == "string" and name:match("^[%w_-]+$"), "invalid command name")
    assert(type(spec) == "table" and type(spec.run) == "function", "command run handler required")
    assert(not self.commands[name:lower()], "command already registered")
    self.commands[name:lower()] = spec
    return true
end

function Router:unregister(name)
    local key = type(name) == "string" and name:lower() or ""
    if not self.commands[key] then return false end
    self.commands[key] = nil
    return true
end

function Router:dispatch(context, text, channel)
    if type(text) ~= "string" then return false, "invalid text" end
    if text:sub(1, #self.prefix) ~= self.prefix then return false, "not a command" end
    local name, args = text:sub(#self.prefix + 1):match("^(%S+)%s*(.-)%s*$")
    if not name then return false, "empty command" end
    local spec = self.commands[name:lower()]
    if not spec then return false, "unknown command" end
    if spec.channels and not spec.channels[channel] then return false, "wrong channel" end
    if spec.permission and not (context and context.has_permission and context:has_permission(spec.permission)) then
        return false, "permission denied"
    end
    local ok, result, detail = pcall(spec.run, context, args, channel)
    if not ok then return nil, result end
    if result == false then return false, detail end
    return true, result
end

return Router
