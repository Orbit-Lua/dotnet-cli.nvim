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
