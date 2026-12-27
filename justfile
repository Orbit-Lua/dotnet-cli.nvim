set shell := ["sh", "-cu"]
set windows-shell := ["cmd.exe", "/d", "/c"]

lua_paths := "lua plugin tests docs/demo"

all: fmt-check lint test

fmt-check:
    stylua --check {{ lua_paths }} --config-path=.stylua.toml

lint:
    luacheck {{ lua_paths }} --globals vim

test:
    nvim --headless --clean -i NONE -l tests/run.lua

test-spec spec:
    nvim --headless --clean -i NONE -l tests/run.lua "{{ spec }}"

test-integration:
    nvim --headless --clean -i NONE -l tests/run.lua tests/integration

test-debug:
    nvim --headless --noplugin -i NONE -u tests/minimal_init.lua -l tests/native_debug.lua
