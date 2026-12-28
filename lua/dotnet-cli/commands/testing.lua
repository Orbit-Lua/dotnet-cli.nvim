local common = require("dotnet-cli.commands.common")
local job = require("dotnet-cli.job")
local parsers = require("dotnet-cli.parsers")
local sdk = require("dotnet-cli.sdk")
local workspace = require("dotnet-cli.workspace")

local M = {}

local last_failed = {}
---@type table<string, DotnetCliTestCapabilities>
local capability_cache = {}

local function absolute(path)
  return vim.fs.normalize(vim.fn.fnamemodify(path, ":p"))
end

local function is_directory(path)
  return vim.fn.isdirectory(path) == 1
end

local function runner_from_global(path)
  local value = vim.env.DOTNET_TEST_RUNNER
  if value and value ~= "" then
    local normalized = value:lower()
    if normalized == "vstest" then
      return "vstest"
    elseif normalized == "microsoft.testing.platform" then
      return "mtp"
    end
  end

  local dir = is_directory(path) and absolute(path)
    or vim.fs.dirname(absolute(path))
  while dir and dir ~= "" do
    local file = vim.fs.joinpath(dir, "global.json")
    if vim.fn.filereadable(file) == 1 then
      local ok, data =
        pcall(vim.json.decode, table.concat(vim.fn.readfile(file), "\n"))
      if not ok then
        return nil, "Could not parse " .. file .. ": " .. tostring(data)
      end
      local configured = type(data) == "table"
          and type(data.test) == "table"
          and data.test.runner
        or nil
      if configured == nil or configured == "VSTest" then
        return "vstest"
      elseif
        type(configured) == "string"
        and configured:lower() == "microsoft.testing.platform"
      then
        return "mtp"
      end
      return nil,
        "Unsupported test runner in " .. file .. ": " .. tostring(configured)
    end
    local parent = vim.fs.dirname(dir)
    if parent == dir then
      break
    end
    dir = parent
  end
  return "vstest"
end

---@class DotnetCliTestOptions
---@field root? string workspace root
---@field runner? "vstest"|"mtp"
---@field sdk_major? integer
---@field configuration? string
---@field tfm? string
---@field filter? string FullyQualifiedName fragment for `selected`
---@field results_dir? string
---@field capabilities? DotnetCliTestCapabilities

---@class DotnetCliTestCapabilities
---@field runner "vstest"|"mtp"
---@field discover boolean
---@field filter boolean
---@field coverage boolean
---@field trx boolean

---Resolve the active test runner using the nearest global.json setting.
---@param root string
---@return "vstest"|"mtp"|nil runner
---@return string? error
M.runner = function(root)
  return runner_from_global(root or workspace.current().root)
end

---Return whether `dotnet test` itself runs Microsoft.Testing.Platform. It then
---takes the project as an option. SDK 9 and earlier run it through VSTest.
---@param runner? "vstest"|"mtp"
---@param major? number SDK major version
---@return boolean
local function is_native(runner, major)
  return runner == "mtp" and major ~= nil and major >= 10
end

---@param root string
---@return boolean
M.native = function(root)
  return is_native(M.runner(root), sdk.get_major(root))
end

local function resolve_runner(opts)
  if opts.runner then
    return opts.runner
  end
  return M.runner(opts.root)
end

---Add the arguments of a test operation. VSTest options go to `dotnet test`;
---Microsoft.Testing.Platform options go to the test application.
---@param cmd string[]
---@param mtp_args string[]
---@param runner string vstest|mtp
---@param mode string
---@param filter? string
local function mode_arguments(cmd, mtp_args, runner, mode, filter)
  local target = runner == "mtp" and mtp_args or cmd
  if mode == "discover" then
    target[#target + 1] = "--list-tests"
  elseif mode == "coverage" then
    target[#target + 1] = runner == "mtp" and "--coverage"
      or "--collect:XPlat Code Coverage"
  elseif mode == "selected" and filter then
    vim.list_extend(target, { "--filter", "FullyQualifiedName~" .. filter })
  end
end

---Add the result directory and the TRX report of a run.
---@param cmd string[]
---@param mtp_args string[]
---@param runner string vstest|mtp
---@param mode string
---@param opts DotnetCliTestOptions
local function result_arguments(cmd, mtp_args, runner, mode, opts)
  if not opts.results_dir then
    return
  end
  vim.list_extend(cmd, { "--results-directory", opts.results_dir })
  if mode == "discover" then
    return
  end
  if runner == "vstest" then
    -- A file name would let each target framework overwrite the last report.
    vim.list_extend(cmd, { "--logger", "trx;LogFilePrefix=results" })
  elseif runner == "mtp" and opts.capabilities and opts.capabilities.trx then
    mtp_args[#mtp_args + 1] = "--report-trx"
  end
end

---Build a `dotnet test` command for the selected runner and operation.
---@param project string
---@param mode string all|discover|selected|coverage
---@param opts? DotnetCliTestOptions
---@return string[] command
M.command = function(project, mode, opts)
  opts = opts or {}
  local root = opts.root or workspace.current().root
  local runner = resolve_runner(opts) or "vstest"
  local major = opts.sdk_major or sdk.get_major(root)
  local mtp_native = is_native(runner, major)
  local cmd = { "dotnet", "test" }
  if mtp_native then
    vim.list_extend(cmd, { "--project", project })
  else
    table.insert(cmd, project)
  end
  if opts.configuration then
    vim.list_extend(cmd, { "-c", opts.configuration })
  end
  if opts.tfm then
    vim.list_extend(cmd, { "-f", opts.tfm })
  end

  local mtp_args = {}
  mode_arguments(cmd, mtp_args, runner, mode, opts.filter)
  result_arguments(cmd, mtp_args, runner, mode, opts)
  if #mtp_args > 0 then
    if not mtp_native then
      table.insert(cmd, "--")
    end
    vim.list_extend(cmd, mtp_args)
  end
  return cmd
end

---Read runner features from `dotnet test --help`, cached per project.
---@param project string
---@param root string
---@param runner "vstest"|"mtp"
---@param major? integer
---@return DotnetCliTestCapabilities? capabilities
---@return string? err
local function help_capabilities(project, root, runner, major)
  local key = table.concat(
    { absolute(root), absolute(project), runner, tostring(major) },
    "\0"
  )
  local cached = capability_cache[key]
  if cached then
    local copy = vim.deepcopy(cached)
    return copy
  end
  local cmd = { "dotnet", "test" }
  if runner == "mtp" and major and major >= 10 then
    vim.list_extend(cmd, { "--project", project })
  else
    table.insert(cmd, project)
  end
  if runner == "mtp" and (not major or major < 10) then
    table.insert(cmd, "--")
  end
  table.insert(cmd, "--help")
  local lines, ok = job.run_sync(cmd, { cwd = root })
  if not ok then
    return nil,
      "Could not inspect test runner capabilities: " .. table.concat(
        lines,
        "\n"
      )
  end
  local help = table.concat(lines, "\n"):lower()
  local function supports(option)
    local offset = 1
    while true do
      local start = help:find(option, offset, true)
      if not start then
        return false
      end
      local next_char = help:sub(start + #option, start + #option)
      if next_char == "" or next_char:match("[%s=<%[]") then
        return true
      end
      offset = start + #option
    end
  end
  local capabilities = {
    runner = runner,
    discover = supports("--list-tests"),
    filter = supports("--filter"),
    coverage = supports("--coverage"),
    trx = supports("--report-trx"),
  }
  capability_cache[key] = vim.deepcopy(capabilities)
  return capabilities
end

---Return runner features advertised by this project's `dotnet test --help`.
---@param project string
---@param opts? DotnetCliTestOptions
---@return DotnetCliTestCapabilities? capabilities
---@return string? error
M.capabilities = function(project, opts)
  opts = opts or {}
  local root = opts.root or workspace.current().root
  local runner, runner_err =
    resolve_runner({ runner = opts.runner, root = root })
  if not runner then
    return nil, runner_err
  end
  local major = opts.sdk_major or sdk.get_major(root)
  if runner == "mtp" then
    if not major then
      return nil, "Could not detect the .NET SDK selected for this workspace"
    end
    if major < 10 then
      return nil, "The global.json MTP runner requires .NET SDK 10 or later"
    end
  end
  if runner == "vstest" then
    return {
      runner = runner,
      discover = true,
      filter = true,
      coverage = true,
      trx = true,
    }
  end
  return help_capabilities(project, root, runner, major)
end

---Forget cached runner capabilities (tests only).
M._reset_capabilities = function()
  capability_cache = {}
end

---Return a name part that sorts by time and is unique within one microsecond.
---@return string
local function timestamp()
  local seconds, microseconds = vim.uv.gettimeofday()
  return ("%sZ-%06d"):format(os.date("!%Y%m%dT%H%M%S", seconds), microseconds)
end

---Create the results directory of one test run.
---@param project string
---@return string
M.results_dir = function(project)
  local root = vim.fs.joinpath(vim.fn.stdpath("cache"), "dotnet-cli", "tests")
  local name = vim.fn.fnamemodify(project, ":t:r"):gsub("[^%w_.-]", "_")
  local path = vim.fs.joinpath(root, name .. "-" .. timestamp())
  vim.fn.mkdir(path, "p")
  return path
end

---Create the callback of one output stream. It joins a line that job chunks
---split, and keeps the lines of the other stream apart.
---@param output string[] receives the lines of both streams
---@return fun(id: integer, chunk: string[])
local function line_collector(output)
  local open
  return function(_, chunk)
    for index, text in ipairs(chunk) do
      if index > 1 or not open then
        open = #output + 1
        output[open] = ""
      end

      output[open] = output[open] .. text
    end
  end
end

-- Exit code of Microsoft.Testing.Platform when it found no test to run or list.
local MTP_ZERO_TESTS = 8

---Return whether the VSTest reports of a run count a test. A project that is no
---test project writes no report.
---@param directory string
---@return boolean
local function reports_tests(directory)
  for name in vim.fs.dir(directory) do
    if name:find("%.trx$") then
      local lines = vim.fn.readfile(vim.fs.joinpath(directory, name))
      local total = table.concat(lines, "\n"):match('<Counters%s+total="(%d+)"')
      if (tonumber(total) or 0) > 0 then
        return true
      end
    end
  end
  return false
end

---Return whether a VSTest list names a test. The .NET CLI translates its
---messages, but it always indents a test name by four spaces.
---@param output string[]
---@return boolean
local function lists_tests(output)
  for _, line in ipairs(output) do
    if line:find("^    %S") then
      return true
    end
  end
  return false
end

---Return whether a finished run or list had no tests. VSTest then exits with 0.
---@param runner "vstest"|"mtp"
---@param mode string
---@param code integer
---@param directory string
---@param output string[]
---@return boolean
local function had_no_tests(runner, mode, code, directory, output)
  if runner == "mtp" then
    return code == MTP_ZERO_TESTS
  end
  if code ~= 0 then
    return false
  end

  if mode == "discover" then
    return not lists_tests(output)
  end
  return not reports_tests(directory)
end

---Return the result line of a finished run or list without tests.
---@param runner "vstest"|"mtp"
---@param mode string
---@param code integer
---@param directory string results directory of the run
---@param output string[]
---@return string?
M.no_tests_line = function(runner, mode, code, directory, output)
  if had_no_tests(runner, mode, code, directory, output) then
    return "  No tests " .. (mode == "discover" and "found" or "ran")
  end
end

local function run_test(ctx, project, mode, filter)
  local selected = workspace.current()
  local capabilities, err = M.capabilities(project, { root = selected.root })
  if not capabilities then
    ctx:append(err)
    return
  end
  local required = mode == "discover" and "discover"
    or mode == "coverage" and "coverage"
    or mode == "selected" and "filter"
  if required and not capabilities[required] then
    local help_name = capabilities.runner == "mtp"
        and "the test project’s MTP extensions"
      or "the selected test runner"
    ctx:append(
      "This project does not advertise "
        .. required
        .. " support in "
        .. help_name
    )
    return
  end

  local out_dir = M.results_dir(project)
  local output = {}
  local empty = false
  local cmd = M.command(project, mode, {
    root = selected.root,
    configuration = selected.configuration,
    tfm = selected.tfm,
    filter = filter,
    results_dir = out_dir,
    capabilities = capabilities,
    runner = capabilities.runner,
  })
  common.run(ctx, cmd, {
    cwd = selected.root,
    on_stdout = line_collector(output),
    on_stderr = line_collector(output),
    failure = function(code)
      local line =
        M.no_tests_line(capabilities.runner, mode, code, out_dir, output)
      empty = line ~= nil
      return line
    end,
    on_exit = function(code)
      vim.schedule(function()
        local locations = parsers.stack_locations(output)
        if #locations > 0 then
          vim.fn.setqflist({}, "r", {
            title = "Dotnet test failures",
            items = locations,
          })
          ctx:append("Source locations added to quickfix")
        end
        ctx:append("Test artifacts: " .. out_dir)
        if mode == "selected" then
          last_failed[project] = code ~= 0 and not empty and filter or nil
        end
      end)
    end,
  })
end

M.spec = {
  name = "Test Explorer",
  icon = " ",
  desc = "discover, run, rerun and collect coverage",
  action = function(ctx)
    ctx:select({
      { name = "Run All", _raw = "all" },
      { name = "Discover Tests", _raw = "discover" },
      { name = "Run Selected Name", _raw = "selected" },
      { name = "Rerun Last Failed Name", _raw = "failed" },
      { name = "Collect Coverage", _raw = "coverage" },
    }, {
      title = "Test Action",
      on_select = function(item, child)
        common.project(child, function(project, c)
          local mode = item._raw
          if mode == "selected" then
            common.input("Fully qualified test name: ", function(name)
              run_test(c, project, "selected", name)
            end)
          elseif mode == "failed" then
            if last_failed[project] then
              run_test(c, project, "selected", last_failed[project])
            else
              c:append("No failed selected test recorded for this project")
            end
          else
            run_test(c, project, mode)
          end
        end)
      end,
    })
  end,
}

return M
