local publish = require("dotnet-cli.commands.publish")

describe("publish profile template", function()
  it("publishes a project to the folder of the profile", function()
    local root = vim.g.dotnet_test_root .. "/publish profile"
    vim.fn.mkdir(root, "p")
    local major = assert(require("dotnet-cli.sdk").get_major(), "no .NET SDK")
    vim.fn.writefile({
      '<Project Sdk="Microsoft.NET.Sdk"><PropertyGroup>',
      ("<TargetFramework>net%d.0</TargetFramework>"):format(major),
      "<OutputType>Exe</OutputType><UseAppHost>false</UseAppHost>",
      "</PropertyGroup></Project>",
    }, root .. "/App.csproj")
    vim.fn.writefile({ "return;" }, root .. "/Program.cs")
    publish.configure_profile(root, { append = function() end })

    local result = vim
      .system(publish.get_cmd(root .. "/App.csproj"), {
        cwd = root,
        env = { DOTNET_CLI_HOME = root .. "/cli" },
      })
      :wait(90000)
    assert.are.equal(0, result.code, result.stdout)
    assert.are.equal(1, vim.fn.filereadable(root .. "/bin/Publish/App.dll"))
    assert.are.equal(1, vim.fn.isdirectory(root .. "/bin/Publish/ClientApp"))
  end)
end)
