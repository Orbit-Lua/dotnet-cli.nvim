-- Run tests/native_debug.lua in its own process group, then end that group.
-- A failed launch can leave the fixture program without a parent. The program
-- stays in this group, so the caller's processes are never signaled.
local uv = vim.uv
local command = { vim.v.progpath, "--headless", "--noplugin", "-i", "NONE" }
vim.list_extend(
  command,
  { "-u", "tests/minimal_init.lua", "-l", "tests/native_debug.lua" }
)

local function forward(stream)
  return function(_, data)
    if data then
      stream:write(data)
    end
  end
end

-- Neovim deletes this directory when it exits, also when the test cannot.
local temp = vim.fn.tempname()
vim.fn.mkdir(temp, "p")
local unix = vim.fn.has("win32") == 0
local test = vim.system(command, {
  detach = unix, -- The test leads a new process group.
  env = unix and { TMPDIR = temp } or nil,
  stdout = forward(io.stdout),
  stderr = forward(io.stderr),
})

local function end_group()
  if unix then
    uv.kill(-test.pid, "sigkill")
  end
end

if unix then
  for _, name in ipairs({ "sigint", "sigterm", "sighup" }) do
    uv.new_signal():start(name, end_group)
  end
end

local result = test:wait()
end_group()
os.exit(result.signal ~= 0 and 128 + result.signal or result.code)
