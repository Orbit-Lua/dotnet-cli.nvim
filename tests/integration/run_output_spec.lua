local job = require("dotnet-cli.job")
local workspace = require("dotnet-cli.workspace")

local PROJECT = [[
<Project Sdk="Microsoft.NET.Sdk">
  <PropertyGroup>
    <OutputType>Exe</OutputType>
    <TargetFramework>net10.0</TargetFramework>
  </PropertyGroup>
</Project>
]]

---A Comet context that collects each output line and the end of the run.
local function collector()
  local ctx = { lines = {} }
  function ctx:clear() end
  function ctx:append(line)
    table.insert(self.lines, line)
  end
  function ctx:write(lines)
    vim.list_extend(self.lines, lines)
  end
  function ctx:start_async_task() end
  function ctx:set_status() end
  function ctx:done()
    self.finished = "done"
  end
  function ctx:error()
    self.finished = "error"
  end
  return ctx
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

local function wait(ctx)
  assert.is_true(vim.wait(90000, function()
    return ctx.finished ~= nil
  end, 50))
  return table.concat(ctx.lines, "\n")
end

describe("Run action output", function()
  local cwd, root, run, restore
  before_each(function()
    assert.equals(1, vim.fn.executable("dotnet"), "dotnet is required")
    cwd, run = vim.fn.getcwd(), job.run
    restore = user_terminal_environment()
    root = vim.fs.normalize(vim.g.dotnet_test_root .. "/RunOutput")
    vim.fn.mkdir(root, "p")
    vim.fn.writefile(vim.split(PROJECT, "\n"), root .. "/RunOutput.csproj")
    vim.fn.writefile(
      {
        'System.Console.WriteLine("run " + "output " + args.Length);',
      },
      root .. "/Program.cs"
    )
    vim.fn.chdir(root)
    workspace.reset()
    workspace.select_project(root .. "/RunOutput.csproj", { root = root })
  end)
  after_each(function()
    job.run = run
    restore()
    vim.fn.chdir(cwd)
    workspace.reset()
  end)

  it("shows no terminal logger progress in its PTY", function()
    local argv
    job.run = function(cmd, ...)
      argv = cmd
      return run(cmd, ...)
    end
    local ctx = collector()
    require("dotnet-cli.commands.run").spec.action(ctx)
    local text = wait(ctx)
    assert.equals("done", ctx.finished, text)
    -- An SDK of the 1xx band passes `-tl:off` to the program.
    assert.is_truthy(text:find("run output 0", 1, true), text)
    for _, line in ipairs(ctx.lines) do
      assert.is_nil(vim.trim(line):match("^%(%d+%.%ds%)$"), text)
    end

    -- The same command line without a PTY shows the same program output.
    job.run = run
    local piped = collector()
    job.run(argv, piped, nil, { cwd = root })
    local piped_text = wait(piped)
    assert.equals("done", piped.finished, piped_text)
    assert.is_truthy(piped_text:find("run output", 1, true), piped_text)
  end)
end)
