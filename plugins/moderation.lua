return function(context)
    local router = context.router
    local adapter = context.adapter
    local options = context.options or {}
    local warnings = {}
    local plugin = {}
    function plugin:start()
        router:register("warn", { permission = "moderation.warn", run = function(_, arguments)
            local nick, reason = arguments:match("^(%S+)%s*(.*)$")
            if not nick or nick == "" then return false, "nick required" end
            warnings[nick] = warnings[nick] or {}
            warnings[nick][#warnings[nick] + 1] = { reason = reason, at = context.now and context.now() or 0 }
            if adapter.send_private then adapter:send_private(options.bot_name or "mybot", nick, "Warning: " .. reason) end
            return true, #warnings[nick]
        end })
        router:register("ban", { permission = "moderation.ban", run = function(_, arguments)
            local nick, reason = arguments:match("^(%S+)%s*(.*)$")
            if not nick or nick == "" then return false, "nick required" end
            if not adapter.ban then return false, "ban API unavailable" end
            return adapter:ban(nick, reason, options.default_ban_minutes or 60)
        end })
    end
    function plugin:stop()
        router:unregister("warn")
        router:unregister("ban")
    end
    function plugin:get_warnings(nick)
        local result = {}
        for i, warning in ipairs(warnings[nick] or {}) do result[i] = warning end
        return result
    end
    return plugin
end
