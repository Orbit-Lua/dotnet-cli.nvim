set shell := ["sh", "-cu"]
set windows-shell := ["cmd.exe", "/d", "/c"]

lua_paths := "lua plugin tests docs/demo"
format_paths := lua_paths + " .luacheckrc"

# Check formatting and lint, then run the core specs
all: fmt-check lint test

# Rewrite Lua formatting
fmt:
    stylua {{ format_paths }} --config-path=.stylua.toml

# Check formatting without rewriting
fmt-check:
    stylua --check {{ format_paths }} --config-path=.stylua.toml

# Run Luacheck
lint:
    luacheck {{ lua_paths }}

# Check the files that are not Lua, with tools that Nix pins
[unix]
check-files:
    scripts/check-files.sh

# Check the C# demo fixture with the formatter and the analyzers of the SDK
check-csharp:
    dotnet format docs/demo/fixture/Demo --verify-no-changes

# Format the files that are not Lua
[unix]
fmt-files:
    scripts/check-files.sh --fix
    dotnet format docs/demo/fixture/Demo

# Run the core specs
test:
    nvim --headless --clean -i NONE -l tests/run.lua

# Run one spec
test-spec spec:
    nvim --headless --clean -i NONE -l tests/run.lua "{{ spec }}"

# Run the specs that start real processes
test-integration:
    nvim --headless --clean -i NONE -l tests/run.lua tests/integration

# Build a .NET fixture and debug it with netcoredbg
test-debug:
    nvim --headless --noplugin -i NONE -u tests/minimal_init.lua -l tests/native_debug.lua
