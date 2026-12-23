LUA ?= lua
LUA51 ?= lua5.1
LUA53 ?= lua5.3
BUSTED ?= busted
LUACHECK ?= luacheck
LUA_FILES := $(shell find core adapters plugins tests -type f -name '*.lua')

.PHONY: lint test test-lua51 test-lua53 check
lint:
	$(LUACHECK) core adapters plugins tests --config .luacheckrc

test:
	$(BUSTED) --pattern='test_.*%.lua' tests

test-lua51:
	@if command -v $(LUA51) >/dev/null 2>&1; then $(BUSTED) --lua=$$(command -v $(LUA51)) --pattern='test_.*%.lua' tests; else echo 'Lua 5.1 unavailable; skipping'; fi

test-lua53:
	@if command -v $(LUA53) >/dev/null 2>&1 && $(LUA53) -e 'require("busted.runner")' >/dev/null 2>&1; then $(BUSTED) --lua=$$(command -v $(LUA53)) --pattern='test_.*%.lua' tests; elif command -v $(LUA53) >/dev/null 2>&1; then echo 'Lua 5.3 present; Busted 5.3 dependencies unavailable, syntax-check only'; find core adapters plugins tests -type f -name '*.lua' -print0 | xargs -0 -n1 luac5.3 -p; else echo 'Lua 5.3 unavailable; skipping'; fi

check: lint test
