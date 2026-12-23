return function(context)
    local router = context.router
    local adapter = context.adapter
    local options = context.options or {}
    local plugin = {}
    function plugin:start()
        router:register("help", { run = function(command_context)
            local names = {}
            for name in pairs(router.commands) do names[#names + 1] = name end
            table.sort(names)
            local text = table.concat(names, ", ")
            if adapter.send_private then adapter:send_private(options.bot_name or "mybot", command_context.nick, text) end
            return true, text
        end })
    end
    function plugin:stop()
        router:unregister("help")
    end
    return plugin
end
