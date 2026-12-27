local state = require("comet.state")

describe("manager output colors", function()
  local cwd, root
  before_each(function()
    cwd, root = vim.fn.getcwd(), vim.fn.tempname()
    vim.fn.mkdir(root, "p")
    vim.fn.chdir(root)
    require("dotnet-cli").open()
  end)

  after_each(function()
    require("comet.ui.window").close()
    vim.fn.chdir(cwd)
    require("dotnet-cli.workspace").reset()
    vim.fn.delete(root, "rf")
  end)

  it("colors the results of the .NET tools", function()
    local expected = {
      ["Build succeeded in 1.2s"] = "DiagnosticOk",
      ["Build FAILED."] = "DiagnosticError",
      ["  Restored /src/App.csproj (in 90 ms)."] = "DiagnosticOk",
      ["Passed!  - Failed:     0, Passed:     2"] = "DiagnosticOk",
      ["Test run summary: Failed!"] = "DiagnosticError",
      ["  No tests ran"] = "DiagnosticWarn",
    }
    local lines = vim.tbl_keys(expected)
    require("comet.context").make("Build"):write(lines)

    local S = state.get()
    local marks = vim.api.nvim_buf_get_extmarks(
      S.output_buf,
      S.out_ns,
      0,
      -1,
      { details = true }
    )
    local colors = {}
    for _, mark in ipairs(marks) do
      colors[lines[mark[2] + 1]] = mark[4].line_hl_group
    end

    assert.are.same(expected, colors)
  end)
end)

describe("manager pages", function()
  local action = require("comet.action")
  local job = require("dotnet-cli.job")
  local root
  local saved = {}

  -- Output that opens the pages which list what a .NET command reports.
  local reports = {
    ["dotnet new list"] = {
      "Template Name  Short Name  Language",
      "-------------  ----------  --------",
      "Console App    console     [C#]",
    },
    ["dotnet nuget list source"] = {
      "Registered Sources:",
      "  1.  nuget.org [Enabled]",
      "      https://api.nuget.org/v3/index.json",
    },
    ["dotnet --list-sdks"] = { "10.0.404 [/usr/share/dotnet/sdk]" },
    ["dotnet --version"] = { "10.0.404" },
  }

  before_each(function()
    root = vim.fn.tempname()
    vim.fn.mkdir(root .. "/Properties", "p")
    vim.fn.writefile({ "<Project />" }, root .. "/App.csproj")
    vim.fn.writefile({ "<Project />" }, root .. "/Other.csproj")
    vim.fn.writefile({}, root .. "/App.sln")
    vim.fn.writefile({}, root .. "/Other.sln")
    vim.fn.writefile({
      '{"profiles":{"Dev":{"commandName":"Project"}}}',
    }, root .. "/Properties/launchSettings.json")
    saved = {
      cwd = vim.fn.getcwd(),
      jobstart = vim.fn.jobstart,
      system = vim.fn.system,
      systemlist = vim.fn.systemlist,
      run_sync = job.run_sync,
      get = require("dotnet-cli.msbuild").get,
      input = vim.ui.input,
      select = vim.ui.select,
    }
    vim.fn.chdir(root)
    -- No entry may start a process.
    vim.fn.jobstart = function()
      return 7
    end
    vim.fn.system = function()
      return ""
    end
    vim.fn.systemlist = function()
      return {}
    end
    job.run_sync = function(cmd)
      local text = type(cmd) == "table" and table.concat(cmd, " ") or cmd
      if text:match("^dotnet sln .* list$") then
        return { "Project(s)", "----------", "App.csproj" }, true
      end
      return reports[text] or {}, true
    end
    require("dotnet-cli.msbuild").get = function()
      return { TargetFrameworks = "net9.0;net10.0" }
    end
    vim.ui.input, vim.ui.select = function() end, function() end
    local workspace = require("dotnet-cli.workspace")
    workspace.reset()
    workspace.activate(root)
    workspace.select_project(root .. "/App.csproj", { root = root })
    state.persisted_states, state.running_tasks = {}, {}
    require("dotnet-cli").open()
  end)

  after_each(function()
    if state.is_open() then
      require("comet.ui.window").close()
    end
    vim.fn.jobstart, vim.fn.system = saved.jobstart, saved.system
    vim.fn.systemlist, job.run_sync = saved.systemlist, saved.run_sync
    require("dotnet-cli.msbuild").get = saved.get
    vim.ui.input, vim.ui.select = saved.input, saved.select
    vim.fn.chdir(saved.cwd)
    require("dotnet-cli.workspace").reset()
    state.running_tasks = {}
    vim.fn.delete(root, "rf")
    vim.fn.delete(vim.fn.stdpath("state") .. "/dotnet-cli", "rf")
  end)

  ---@param item CometItem|string
  ---@return string
  local function item_name(item)
    return type(item) == "table" and item.name or item --[[@as string]]
  end

  ---Check each row of the visible list, then the pages that its rows open.
  ---@param path string titles that lead to this page
  ---@param pages string[] receives the path of each page
  ---@param faults string[]
  local function visit(path, pages, faults)
    pages[#pages + 1] = path
    local column
    local items = vim.deepcopy(state.current_items())
    local rows = vim.api.nvim_buf_get_lines(state.get().list_buf, 0, -1, false)
    for index, item in ipairs(items) do
      local name = item_name(item)
      local start = rows[index]:find(name, 1, true) or 1
      local before = rows[index]:sub(1, start - 1)
      local width = vim.fn.strdisplaywidth(before)
      column = column or width
      -- Every icon is outside ASCII.
      if not before:find("[\128-\255]") or width ~= column then
        faults[#faults + 1] = path .. " > " .. name
      end
    end

    local depth = #state.get().sub_stack
    for index, item in ipairs(items) do
      action.move_to_top()
      action.move(index - 1)
      action.run_selected()
      vim.wait(200, function()
        local first = state.current_items()[1]
        return not (first and item_name(first):find("^Scanning"))
      end, 5)
      assert(state.is_open(), "closed by " .. path .. " > " .. item_name(item))
      if #state.get().sub_stack > depth and depth < 4 then
        visit(path .. " > " .. item_name(item), pages, faults)
      end
      while #state.get().sub_stack > depth do
        action.handle_esc()
      end
      state.running_tasks = {}
    end
  end

  it("gives each entry a visible icon and aligns the names", function()
    local pages, faults = {}, {}
    visit("Manager", pages, faults)
    assert.is_true(vim.tbl_contains(pages, "Manager > Workspace"))
    assert.are.same({}, faults)
  end)
end)
