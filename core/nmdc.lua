local M = {}
local separators = { ["|"] = true, ["\n"] = true, ["\r"] = true }
local accepted = {
    ["$Key"] = true, ["$ValidateNick"] = true, ["$MyINFO"] = true,
    ["$Search"] = true, ["$SR"] = true, ["$ConnectToMe"] = true,
    ["$RevConnectToMe"] = true, ["$Supports"] = true, ["$Version"] = true,
    ["$GetNickList"] = true, ["$MyPass"] = true, ["$Quit"] = true,
    ["$Hello"] = true, ["$Lock"] = true, ["$ValidateDenide"] = true,
    ["$BadPass"] = true, ["$GetINFO"] = true, ["$UserCommand"] = true,
    ["$ForceMove"] = true, ["$OpForceMove"] = true, ["$Kick"] = true
}

function M.parse(raw)
    if type(raw) ~= "string" or raw == "" then return nil, "empty frame" end
    if #raw > 8192 then return nil, "frame too large" end
    for i = 1, #raw do
        local byte = raw:sub(i, i)
        if separators[byte] then
            raw = raw:sub(1, i - 1)
            break
        end
    end
    if raw == "" then return nil, "empty command" end
    if raw:sub(1, 1) == "<" then
        local nick, text = raw:match("^<([^<>|]+)>%s+(.+)$")
        if not nick or not text then return nil, "malformed chat frame" end
        return { command = "<chat>", raw = raw, nick = nick, text = text }
    end
    local command = raw:match("^(%$[%a]+)")
    if command == "$To" then
        if not raw:match("^%$To:%s+%S+%s+From:%s+%S+%s+%$<[^<>]+>%s+.+$") then
            return nil, "malformed private-message frame"
        end
        return { command = "$To:", raw = raw }
    end
    if not command or not accepted[command] then return nil, "unsupported NMDC command" end
    if raw:find("[%z\1-\8\11\12\14-\31]") then return nil, "control byte in command" end
    return { command = command, raw = raw }
end

return M
