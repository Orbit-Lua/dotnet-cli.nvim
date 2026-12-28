local job = require("dotnet-cli.job")
local sdk = require("dotnet-cli.sdk")
local testing = require("dotnet-cli.commands.testing")

---Run a test entry in a real manager page with a stubbed process.
---@param root string
---@param row? integer entry of Test Explorer, by default Run All; 0 runs Test
---@return table options options of the `jobstart` call
---@return string[] argv
local function run_all(root, row)
  local project = vim.fs.joinpath(root, "Tests.csproj")
  vim.fn.writefile({}, project)
  local workspace = require("dotnet-cli.workspace")
  workspace.reset()
  workspace.activate(root)
  workspace.select_project(project, { root = root })

  local jobstart, options, argv = vim.fn.jobstart, nil, nil
  vim.fn.jobstart = function(command, opts)
    options, argv = opts, command
    return 7
  end
  require("comet").open(
    { row == 0 and require("dotnet-cli.commands.test").spec or testing.spec },
    { session_id = "testing-spec:" .. root, insert_mode = false }
  )
  local action = require("comet.action")
  local ok, err = pcall(function()
    action.run_selected()
    if row ~= 0 then
      action.move((row or 1) - 1)
      action.run_selected()
    end
  end)
  vim.fn.jobstart = jobstart
  assert(ok, err)
  return assert(options, "no test process started"), argv
end

describe("testing command", function()
  local tmp
  local original_env
  local original_job
  local original_major

  before_each(function()
    tmp = vim.fn.tempname()
    vim.fn.mkdir(tmp, "p")
    original_env = vim.env.DOTNET_TEST_RUNNER
    original_job = job.run_sync
    original_major = sdk.get_major
    vim.env.DOTNET_TEST_RUNNER = nil
    sdk.get_major = function()
      return 10
    end
  end)

  after_each(function()
    vim.env.DOTNET_TEST_RUNNER = original_env
    job.run_sync = original_job
    sdk.get_major = original_major
    testing._reset_capabilities()
    vim.fn.delete(tmp, "rf")
  end)

  it("finds a source location that output chunks split", function()
    vim.fn.setqflist({}, "r")
    local options = run_all(tmp)
    options.on_stdout(7, { "  Failed Bad", "   at Sample.Bad() in /src/Te" })
    options.on_stderr(7, { "a message on the other stream", "" })
    options.on_stdout(7, { "sts.cs:li" })
    options.on_stdout(7, { "ne 42\r", "" })
    options.on_exit(7, 1, "exit")

    assert.is_true(vim.wait(1000, function()
      return #vim.fn.getqflist() > 0
    end))
    local entry = vim.fn.getqflist()[1]
    local file = vim.fn.bufname(entry.bufnr)
    assert.are.equal("Tests.cs", vim.fn.fnamemodify(file, ":t"))
    assert.are.equal(42, entry.lnum)
    require("comet.ui.window").close()
  end)

  ---@param argv string[]
  ---@return string
  local function results_directory(argv)
    for index, value in ipairs(argv) do
      if value == "--results-directory" then
        return argv[index + 1]
      end
    end
    error("no results directory")
  end

  it("gives each run a sortable results directory", function()
    local names = {}
    for index = 1, 3 do
      local _, argv = run_all(tmp)
      names[index] = vim.fs.basename(results_directory(argv))
      require("comet.ui.window").close()
      require("comet.state").running_tasks = {}
      assert.is_truthy(names[index]:match("^Tests%-%d+T%d+Z%-%d+$"))
    end
    assert.is_true(names[1] < names[2] and names[2] < names[3])
  end)

  -- The files and codes are those of SDK 10.0.404 and 11.0.101.
  local results = {
    {
      "a VSTest run of an empty project",
      trx = { 0 },
      expect = "No tests ran",
    },
    { "a VSTest run of another project", trx = {}, expect = "No tests ran" },
    {
      "a VSTest run with tests in one framework",
      trx = { 0, 2 },
      expect = "Completed successfully",
    },
    {
      "Test for an empty VSTest project",
      row = 0,
      trx = { 0 },
      expect = "No tests ran",
    },
    {
      "Test for a VSTest project with tests",
      row = 0,
      trx = { 2 },
      expect = "Completed successfully",
    },
    {
      "Test for an MTP project without tests",
      mtp = true,
      row = 0,
      code = 8,
      expect = "No tests ran",
    },
    {
      "a failed VSTest build",
      trx = {},
      code = 1,
      expect = "Failed  (exit code 1)",
    },
    {
      "a VSTest list of an empty project",
      row = 2,
      output = { "The following Tests are available:", "No test is available" },
      expect = "No tests found",
    },
    {
      "a VSTest list with tests",
      row = 2,
      output = { "The following Tests are available:", "    Sample.Good" },
      expect = "Completed successfully",
    },
    {
      "an MTP run without tests",
      mtp = true,
      code = 8,
      expect = "No tests ran",
    },
    {
      "an MTP list without tests",
      mtp = true,
      row = 2,
      code = 8,
      expect = "No tests found",
    },
    { "an MTP pass", mtp = true, expect = "Completed successfully" },
    {
      "a failed MTP run",
      mtp = true,
      code = 2,
      expect = "Failed  (exit code 2)",
    },
  }
  for _, case in ipairs(results) do
    it("reports " .. case[1], function()
      if case.mtp then
        vim.env.DOTNET_TEST_RUNNER = "Microsoft.Testing.Platform"
        job.run_sync = function()
          return { "--list-tests" }, true
        end
      end
      local options, argv = run_all(tmp, case.row)
      for index, total in ipairs(case.trx or {}) do
        vim.fn.writefile(
          { ('<Counters total="%d" executed="%d" />'):format(total, total) },
          ("%s/results_%d.trx"):format(results_directory(argv), index)
        )
      end
      options.on_stdout(7, vim.list_extend(case.output or {}, { "" }))
      options.on_exit(7, case.code or 0, "exit")

      local S = require("comet.state").get()
      local text = table.concat(
        vim.api.nvim_buf_get_lines(S.output_buf, 0, -1, false),
        "\n"
      )
      require("comet.ui.window").close()
      assert.is_truthy(text:find(case.expect, 1, true), text)
      if case.expect ~= "Completed successfully" then
        assert.is_nil(text:find("Completed successfully", 1, true))
      end
    end)
  end

  it("uses the nearest global.json runner setting", function()
    vim.fn.mkdir(vim.fs.joinpath(tmp, "src", "Tests"), "p")
    vim.fn.writefile(
      { vim.json.encode({ test = { runner = "Microsoft.Testing.Platform" } }) },
      vim.fs.joinpath(tmp, "global.json")
    )
    assert.are.equal(
      "mtp",
      testing.runner(vim.fs.joinpath(tmp, "src", "Tests"))
    )

    vim.fn.writefile(
      { vim.json.encode({ test = { runner = "VSTest" } }) },
      vim.fs.joinpath(tmp, "src", "global.json")
    )
    assert.are.equal(
      "vstest",
      testing.runner(vim.fs.joinpath(tmp, "src", "Tests"))
    )
  end)

  it("builds VSTest commands with framework filters and TRX output", function()
    local cmd = testing.command("Tests.csproj", "selected", {
      runner = "vstest",
      configuration = "Release",
      tfm = "net8.0",
      filter = "Tests.Sample.Run",
      results_dir = "results",
    })
    assert.are.same({
      "dotnet",
      "test",
      "Tests.csproj",
      "-c",
      "Release",
      "-f",
      "net8.0",
      "--filter",
      "FullyQualifiedName~Tests.Sample.Run",
      "--results-directory",
      "results",
      "--logger",
      "trx;LogFilePrefix=results",
    }, cmd)
  end)

  it(
    "uses native MTP options with SDK 10 and adds only advertised reports",
    function()
      local cmd = testing.command("Tests.csproj", "coverage", {
        runner = "mtp",
        sdk_major = 10,
        configuration = "Debug",
        results_dir = "results",
        capabilities = { trx = true },
      })
      assert.are.same({
        "dotnet",
        "test",
        "--project",
        "Tests.csproj",
        "-c",
        "Debug",
        "--results-directory",
        "results",
        "--coverage",
        "--report-trx",
      }, cmd)
    end
  )

  it("separates MTP arguments for SDK 9 bridge mode", function()
    local cmd = testing.command("Tests.csproj", "selected", {
      runner = "mtp",
      sdk_major = 9,
      filter = "Tests.Sample.Run",
    })
    assert.are.same({
      "dotnet",
      "test",
      "Tests.csproj",
      "--",
      "--filter",
      "FullyQualifiedName~Tests.Sample.Run",
    }, cmd)
  end)

  it("reports MTP capabilities from the project's help output", function()
    local calls = 0
    job.run_sync = function(cmd, opts)
      calls = calls + 1
      assert.are.equal(tmp, opts.cwd)
      assert.are.equal("--help", cmd[#cmd])
      return {
        "--list-tests",
        "--filter <EXPRESSION>",
        "--coverage",
        "--report-trx",
      },
        true
    end
    vim.fn.writefile(
      { vim.json.encode({ test = { runner = "Microsoft.Testing.Platform" } }) },
      vim.fs.joinpath(tmp, "global.json")
    )
    local caps = testing.capabilities("Tests.csproj", { root = tmp })
    assert.is_true(caps.discover)
    assert.is_true(caps.filter)
    assert.is_true(caps.coverage)
    assert.is_true(caps.trx)
    testing.capabilities("Tests.csproj", { root = tmp })
    assert.are.equal(1, calls)
  end)

  it("rejects MTP when the selected SDK is older than 10", function()
    sdk.get_major = function()
      return 9
    end
    vim.fn.writefile(
      { vim.json.encode({ test = { runner = "Microsoft.Testing.Platform" } }) },
      vim.fs.joinpath(tmp, "global.json")
    )
    local caps, err = testing.capabilities("Tests.csproj", { root = tmp })
    assert.is_nil(caps)
    assert.is_truthy(err:match("requires .NET SDK 10"))
  end)
end)
