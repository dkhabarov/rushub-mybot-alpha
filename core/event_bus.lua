local EventBus = {}
EventBus.__index = EventBus

function EventBus.new()
    return setmetatable({ handlers = {}, sequence = 0 }, EventBus)
end

function EventBus:on(event, id, callback, priority)
    assert(type(event) == "string" and event ~= "", "event must be a non-empty string")
    assert(type(id) == "string" and id ~= "", "handler id must be a non-empty string")
    assert(type(callback) == "function", "callback must be a function")
    local list = self.handlers[event] or {}
    self.handlers[event] = list
    for _, handler in ipairs(list) do
        assert(handler.id ~= id, "duplicate handler id for event")
    end
    self.sequence = self.sequence + 1
    list[#list + 1] = { id = id, callback = callback, priority = tonumber(priority) or 0, sequence = self.sequence }
    table.sort(list, function(a, b)
        if a.priority == b.priority then return a.sequence < b.sequence end
        return a.priority > b.priority
    end)
    return true
end

function EventBus:off(event, id)
    local list = self.handlers[event]
    if not list then return false end
    for index, handler in ipairs(list) do
        if handler.id == id then
            table.remove(list, index)
            if #list == 0 then self.handlers[event] = nil end
            return true
        end
    end
    return false
end

function EventBus:emit(event, payload)
    local list = self.handlers[event]
    if not list then return { cancelled = false, results = {} } end
    local snapshot, results = {}, {}
    for i, handler in ipairs(list) do snapshot[i] = handler end
    for _, handler in ipairs(snapshot) do
        local ok, result = pcall(handler.callback, payload, event)
        results[#results + 1] = { id = handler.id, ok = ok, value = result }
        if ok and result == false then
            return { cancelled = true, by = handler.id, results = results }
        end
    end
    return { cancelled = false, results = results }
end

return EventBus
