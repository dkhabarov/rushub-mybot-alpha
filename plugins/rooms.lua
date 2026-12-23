return function(context)
    local router = context.router
    local adapter = context.adapter
    local rooms = {}
    local bot = (context.options and context.options.bot_name) or "mybot"
    local plugin = {}
    function plugin:start()
        router:register("join", { run = function(command_context, name)
            name = name:match("^(%S+)$")
            if not name or #name > 32 then return false, "invalid room name" end
            rooms[name] = rooms[name] or {}
            rooms[name][command_context.nick] = true
            return true, "joined"
        end })
        router:register("leave", { run = function(command_context, name)
            name = name:match("^(%S+)$")
            if not name or not rooms[name] then return false, "room not found" end
            rooms[name][command_context.nick] = nil
            return true, "left"
        end })
        router:register("room", { run = function(command_context, text)
            local name, message = text:match("^(%S+)%s+(.+)$")
            if not name or not rooms[name] or not rooms[name][command_context.nick] then return false, "join a room first" end
            for nick in pairs(rooms[name]) do
                if adapter.send_private then adapter:send_private(bot, nick, "[" .. name .. "] " .. message) end
            end
            return true, "sent"
        end })
    end
    function plugin:stop()
        router:unregister("join")
        router:unregister("leave")
        router:unregister("room")
        rooms = {}
    end
    return plugin
end
