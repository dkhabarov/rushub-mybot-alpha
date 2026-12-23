return function(context)
    local router = context.router
    local profiles = context.profiles
    local plugin = {}
    function plugin:start()
        router:register("setprofile", {
            permission = "profiles.manage",
            run = function(_, arguments)
                local nick, profile = arguments:match("^(%S+)%s+(%S+)$")
                if not nick or not profiles:set_profile(nick, profile) then return false, "invalid nick or profile" end
                return true, "profile updated"
            end
        })
    end
    function plugin:stop()
        router:unregister("setprofile")
    end
    return plugin
end
