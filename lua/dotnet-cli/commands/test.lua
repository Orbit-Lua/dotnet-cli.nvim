-- dotnet-cli.nvim commands: Test
local testing = require("dotnet-cli.commands.testing")
local common = require("dotnet-cli.commands.common")
local workspace = require("dotnet-cli.workspace")

local M = {}

---@type CometCommand
M.spec = {
  name = "Test",
  icon = " ",
  icon_hl = "DiagnosticHint",
  desc = "dotnet test",
  action = function(ctx)
    common.project(ctx, function(f, c)
      local state = workspace.current()
      local runner = testing.runner(state.root) or "vstest"
      -- VSTest tells only in its report whether a test ran.
      local results = runner == "vstest" and testing.results_dir(f) or nil
      local command = testing.command(f, "all", {
        root = state.root,
        runner = runner,
        configuration = state.configuration,
        tfm = state.tfm,
        results_dir = results,
      })
      common.run(c, command, {
        failure = function(code)
          return testing.no_tests_line(runner, "all", code, results or "", {})
        end,
      })
    end)
  end,
}

return M
