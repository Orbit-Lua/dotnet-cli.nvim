local comet = require("comet")
local job = require("dotnet-cli.job")

---@class JobRun
---@field stdout fun(chunk: string[])
---@field stderr fun(chunk: string[])
---@field received string[][] chunks that the stdout callback received
---@field lines fun(): string[] lines of the output panel

---Open the manager with an empty output panel.
---@param session string
---@return CometCtx
local function open_panel(session)
  local context
  comet.open({
    {
      name = "Run",
      action = function(ctx)
        context = ctx
      end,
    },
  }, { session_id = session, insert_mode = false })
  require("comet.action").run_selected()
  context:clear()
  return context
end

---Start a job with a stubbed process that writes to a real output panel.
---@param interactive boolean
---@return JobRun
local function start(interactive)
  local context = open_panel("job-spec")
  local jobstart, options = vim.fn.jobstart, nil
  vim.fn.jobstart = function(_, opts)
    options = opts
    return 7
  end
  local received = {}
  local ok, err = pcall(job.start, {
    argv = { "dotnet", "run" },
    interactive = interactive,
    on_stdout = function(_, data)
      received[#received + 1] = data
    end,
  }, context)
  vim.fn.jobstart = jobstart
  assert(ok, err)

  return {
    stdout = function(chunk)
      options.on_stdout(7, chunk, "stdout")
    end,
    stderr = function(chunk)
      options.on_stderr(7, chunk, "stderr")
    end,
    received = received,
    lines = function()
      return vim.api.nvim_buf_get_lines(context.target_buf, 0, -1, false)
    end,
  }
end

describe("job output", function()
  after_each(function()
    if require("comet.state").is_open() then
      require("comet.ui.window").close()
    end
  end)

  it("removes control sequences from interactive output", function()
    local run = start(true)
    run.stdout({ "\27[?25l\27[2J\27[H中文測試\r", "\27[?25h\r", "" })
    assert.are.same({ "中文測試" }, run.lines())
    assert.are.same({ { "中文測試", "" } }, run.received)
  end)

  it("keeps the bytes of piped output", function()
    local run = start(false)
    run.stdout({ "\27[31mred\27[0m\r", "" })
    assert.are.same({ "\27[31mred\27[0m" }, run.lines())
  end)

  local cases = {
    ["joins an echoed line that chunks split"] = {
      { { "Name: " }, { "A" }, { "da\r", "" }, { "Hello Ada\r", "" } },
      { "Name: Ada", "Hello Ada" },
    },
    ["keeps a line end beside control sequences"] = {
      { { "Name: " }, { "\27[?25h", "Ada", "" } },
      { "Name: ", "Ada" },
    },
    ["ends a line before trailing control sequences"] = {
      { { "Ada", "\27[?25h" }, { "next", "" } },
      { "Ada", "next" },
    },
    ["adds no line for control sequences at the start of a line"] = {
      { { "Ada", "" }, { "\27[?25h", "next", "" } },
      { "Ada", "next" },
    },
    ["replaces progress text after a carriage return"] = {
      { { "10%\r" }, { "\27[K20%\r" }, { "done\r", "" } },
      { "done" },
    },
  }
  for name, case in pairs(cases) do
    it(name, function()
      local run = start(true)
      for _, chunk in ipairs(case[1]) do
        run.stdout(chunk)
      end

      assert.are.same(case[2], run.lines())
    end)
  end

  it("separates the result from the output with one empty line", function()
    for i, output in ipairs({ { "text", "" }, { "text", "", "" } }) do
      local context = open_panel("job-spec-" .. i)
      local jobstart, options = vim.fn.jobstart, nil
      vim.fn.jobstart = function(_, opts)
        options = opts
        return 7
      end
      local ok, err = pcall(job.run, { "dotnet", "build" }, context)
      vim.fn.jobstart = jobstart
      assert(ok, err)
      options.on_stdout(7, output, "stdout")
      options.on_exit(7, 0, "exit")
      assert.are.same(
        { "$ dotnet build", "text", "", "✓  Completed successfully" },
        vim.api.nvim_buf_get_lines(context.target_buf, 0, -1, false)
      )
      require("comet.ui.window").close()
    end
  end)

  it("does not continue a stdout line with stderr", function()
    local run = start(false)
    run.stdout({ "part" })
    run.stderr({ "warning", "" })
    run.stdout({ "rest", "" })
    assert.are.same({ "part", "warning", "rest" }, run.lines())
  end)
end)
