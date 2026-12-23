package.path = "./?.lua;./?/init.lua;" .. package.path
local NMDC = require("core.nmdc")
local App = require("core.app")
local Bus = require("core.event_bus")
describe("NMDC mock hub pipeline", function()
    it("parses command boundaries and rejects overlong/malformed frames", function()
        assert.are.equal("$Search", NMDC.parse("$Search abc|ignored").command)
        assert.are.equal("<chat>", NMDC.parse("<alice> hi|ignored").command)
        assert.are.equal("$To:", NMDC.parse("$To: bob From: alice $<alice> !help|ignored").command)
        assert.is_nil(NMDC.parse("$Unknown malformed|"))
        assert.is_nil(NMDC.parse("<invalid chat|"))
        assert.is_nil(NMDC.parse("$To: malformed|"))
        assert.is_nil(NMDC.parse(string.rep("x", 8193)))
        assert.is_nil(NMDC.parse("not NMDC"))
    end)
    it("runs shared callback flow under both hub adapters", function()
        for _, module in ipairs({ "adapters.rushub", "adapters.ptokax" }) do
            local adapter
            if module == "adapters.rushub" then
                adapter = require(module).new({})
            else
                adapter = require(module).new({ Core = {} })
            end
            local app = App.new({ adapter = adapter, profiles = { guest = { permissions = {} }, admin = { permissions = { ["*"] = true } } }, assignments = { alice = "admin" } })
            app.router:register("ping", { run = function() return "pong" end })
            local payload = { nick = "alice", raw = "<alice> !ping" }
            local result = app.bus:emit("chat", payload)
            assert.is_true(result.cancelled)
        end
    end)
    it("maps callback cancellation to the platform stop convention", function()
        local bus = Bus.new()
        bus:on("chat", "cancel", function() return false end)
        for _, module in ipairs({ "adapters.rushub", "adapters.ptokax" }) do
            local adapter = require(module).new({})
            local callbacks = adapter:bind(bus)
            local fn = callbacks.OnChat or callbacks.ChatArrival
            assert.is_true(fn({ sNick = "a", nick = "a" }, "<a> hi"))
        end
    end)
end)
