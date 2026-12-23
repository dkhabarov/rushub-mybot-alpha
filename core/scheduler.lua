local Scheduler = {}
Scheduler.__index = Scheduler

function Scheduler.new()
    return setmetatable({ now = 0, next_id = 0, tasks = {} }, Scheduler)
end

function Scheduler:after(delay, callback, interval)
    assert(type(delay) == "number" and delay >= 0, "delay must be non-negative")
    assert(type(callback) == "function", "callback must be a function")
    if interval ~= nil then assert(type(interval) == "number" and interval > 0, "interval must be positive") end
    self.next_id = self.next_id + 1
    self.tasks[self.next_id] = { due = self.now + delay, callback = callback, interval = interval }
    return self.next_id
end

function Scheduler:cancel(id)
    if not self.tasks[id] then return false end
    self.tasks[id] = nil
    return true
end

function Scheduler:advance(delta)
    assert(type(delta) == "number" and delta >= 0, "delta must be non-negative")
    self.now = self.now + delta
    local due = {}
    for id, task in pairs(self.tasks) do
        if task.due <= self.now then due[#due + 1] = { id = id, task = task } end
    end
    table.sort(due, function(a,b) if a.task.due == b.task.due then return a.id < b.id end return a.task.due < b.task.due end)
    for _, item in ipairs(due) do
        local current = self.tasks[item.id]
        if current == item.task then
            local ok, keep = pcall(current.callback, self.now)
            if current.interval and ok and keep ~= false then current.due = current.due + current.interval
            else self.tasks[item.id] = nil end
        end
    end
    return #due
end

return Scheduler
