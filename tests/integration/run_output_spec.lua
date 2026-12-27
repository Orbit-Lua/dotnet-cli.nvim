local comet = require("comet")
local job = require("dotnet-cli.job")
local state = require("comet.state")
local workspace = require("dotnet-cli.workspace")

local PROJECT = [[
<Project Sdk="Microsoft.NET.Sdk">
  <PropertyGroup>
    <OutputType>Exe</OutputType>
    <TargetFramework>net10.0</TargetFramework>
  </PropertyGroup>
</Project>
]]

---Open a palette and return the context of its only action.
---@param session_id string
---@return CometCtx
local function open_context(session_id)
  local context
  comet.open({
    {
      name = "Run",
      action = function(ctx)
        context = ctx
      end,
    },
  }, { session_id = session_id, insert_mode = false })
  require("comet.action").run_selected()
  return context
end

-- MSBuild turns its terminal logger off in CI and under coding agents, which
-- it detects through variables such as CI and CLAUDECODE. Start the action
-- with the environment of a user's terminal.
local KEEP = { "HOME", "PATH", "USER", "LANG", "TMPDIR" }
local function user_terminal_environment()
  local saved = vim.fn.environ()
  for name in pairs(saved) do
    if
      not vim.tbl_contains(KEEP, name)
      and not name:match("^XDG_")
      and not name:match("^DOTNET_")
    then
      vim.env[name] = nil
    end
  end
  vim.env.TERM = "xterm-256color"
  return function()
    for name in pairs(vim.fn.environ()) do
      vim.env[name] = nil
    end
    for name, value in pairs(saved) do
      vim.env[name] = value
    end
  end
end

---Wait for the end of the run.
---@param ctx CometCtx
---@return string status
---@return string[] lines lines of the output panel
local function wait(ctx)
  local status
  assert.is_true(vim.wait(90000, function()
    local task = state.running_tasks[ctx.page_id]
    status = task and task.status
    return status == "done" or status == "error"
  end, 50))
  return status, vim.api.nvim_buf_get_lines(ctx.target_buf, 0, -1, false)
end

describe("interactive run output", function()
  local cwd, root, run, restore
  before_each(function()
    assert.equals(1, vim.fn.executable("dotnet"), "dotnet is required")
    cwd, run = vim.fn.getcwd(), job.run
    restore = user_terminal_environment()
    root = vim.fs.normalize(vim.g.dotnet_test_root .. "/RunOutput")
    vim.fn.mkdir(root, "p")
    vim.fn.writefile(vim.split(PROJECT, "\n"), root .. "/RunOutput.csproj")
    vim.fn.writefile({
      'System.Console.WriteLine("run " + "output " + args.Length);',
    }, root .. "/Program.cs")
    vim.fn.chdir(root)
    workspace.reset()
    workspace.select_project(root .. "/RunOutput.csproj", { root = root })
  end)
  after_each(function()
    if state.is_open() then
      require("comet.ui.window").close()
    end
    job.run = run
    restore()
    vim.fn.chdir(cwd)
    workspace.reset()
  end)

  local actions = {
    ["Run"] = function(ctx)
      require("dotnet-cli.commands.run").spec.action(ctx)
    end,
    ["Command Line"] = function(ctx)
      require("dotnet-cli.command_line").submit(
        workspace.current(),
        "dotnet run",
        ctx
      )
    end,
  }
  for name, action in pairs(actions) do
    it(name .. " shows no terminal logger progress in its PTY", function()
      local argv
      job.run = function(cmd, ...)
        argv = cmd
        return run(cmd, ...)
      end
      local ctx = open_context("run-pty-" .. name)
      action(ctx)
      local status, lines = wait(ctx)
      local text = table.concat(lines, "\n")
      assert.equals("done", status, text)
      -- An SDK of the 1xx band passes `-tl:off` to the program.
      assert.is_true(vim.tbl_contains(lines, "run output 0"), text)
      for _, line in ipairs(lines) do
        assert.is_nil(vim.trim(line):match("^%(%d+%.%ds%)$"), text)
      end

      -- The same command line without a PTY shows the same program output.
      job.run = run
      local piped = open_context("run-pipe-" .. name)
      job.run(argv, piped, nil, { cwd = root })
      local piped_status, piped_lines = wait(piped)
      local piped_text = table.concat(piped_lines, "\n")
      assert.equals("done", piped_status, piped_text)
      assert.is_truthy(piped_text:find("run output", 1, true), piped_text)
    end)
  end
end)
