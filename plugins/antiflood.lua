return function(context)
    local bus = context.bus
    local options = context.options or {}
    local window = options.window or 10
    local limit = options.limit or 5
    local now = context.now or function() return 0 end
    local buckets = {}
    local plugin = {}
    function plugin:start()
        bus:on("chat", "antiflood.chat", function(event)
            if type(event) ~= "table" or type(event.nick) ~= "string" or type(event.text) ~= "string" then return true end
            local time = now()
            local bucket = buckets[event.nick]
            if not bucket or time - bucket.started >= window then
                buckets[event.nick] = { started = time, count = 1 }
                return true
            end
            bucket.count = bucket.count + 1
            if bucket.count > limit then
                if context.on_flood then pcall(context.on_flood, event.nick, event) end
                return false
            end
            return true
        end, options.priority or 100)
    end
    function plugin:stop()
        bus:off("chat", "antiflood.chat")
        buckets = {}
    end
    return plugin
end
