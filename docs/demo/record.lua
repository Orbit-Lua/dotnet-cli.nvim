-- Record the README GIF from a pushed commit, in a disposable session.
-- Usage: nvim -l docs/demo/record.lua [--out DIR] [--rehearse]
-- See README.md in this directory.
local uv = vim.uv
local DEMO = vim.fn.fnamemodify(debug.getinfo(1, "S").source:sub(2), ":p:h")
local REPO = vim.fs.dirname(vim.fs.dirname(DEMO))
local IMAGES = vim.fs.joinpath(REPO, "docs", "images")

-- The font comes from this nixpkgs revision. README.md takes the tools from it too.
local NIXPKGS = "github:NixOS/nixpkgs/9166c1c574e359658c018c4a8a852ded7e553a18"
local SDK_VERSION = "10.0.404"
local FONT = { family = "FiraCode Nerd Font", package = "nerd-fonts.fira-code" }
local COMET_URL = "https://github.com/Orbit-Lua/comet.nvim.git"
local ACCOUNT = "demo"
local HOME = "/home/" .. ACCOUNT
local HOST = "demo"
local PROJECT = HOME .. "/Demo"
local FIXTURE = { "Demo.csproj", "Program.cs" }
local GREETING = "Hello from dotnet-cli.nvim!"
local PROOF = "dotnet bin/Debug/net10.0/Demo.dll"
local COMMANDS = { "nvim Program.cs", PROOF }
local GIF = {
  name = "demo.gif",
  width = 1280,
  height = 720,
  seconds = 30,
  bytes = 2000000,
}
local ENTER = [[Type 'source "$DOTNET_DEMO_ENTER"']]
local GIF_FILTER = "fps=15,split[a][b];[a]palettegen=max_colors=256:stats_mode=full[p];"
  .. "[b][p]paletteuse=dither=none:diff_mode=rectangle"
local PACK = ".local/share/nvim/site/pack/demo/start/"

-- Each session shell has this prompt and writes one status line for each command.
-- Without HISTFILE unset, the first prompt repeats a command of an earlier shell.
-- luacheck: push ignore 631
local BASHRC = [[
PS1='$ '
unset HISTFILE
PROMPT_COMMAND='s=$?; printf "%s\t%s\n" "$s" "$(HISTTIMEFORMAT= history 1 | sed "s/^ *[0-9]* *//")" >>"$DOTNET_DEMO_STATUS"'
]]
-- luacheck: pop

---Stop the run. The caller removes the work directory and publishes nothing.
---@param message string
local function reject(message)
  error({ rejected = message }, 0)
end

---@param path string
---@return string
local function read(path)
  local file = assert(io.open(path, "rb"))
  local text = file:read("*a")
  file:close()
  return text
end

---@param path string
---@param text string
local function write(path, text)
  local file = assert(io.open(path, "wb"))
  file:write(text)
  file:close()
end

---Run one command and return its trimmed output.
---@param argv string[]
---@param opts? {cwd?: string, env?: table<string, string>, check?: boolean}
---@return string output
---@return integer code
local function run(argv, opts)
  opts = opts or {}
  local result =
    vim.system(argv, { cwd = opts.cwd, env = opts.env, text = true }):wait()
  if result.code ~= 0 and opts.check ~= false then
    io.stderr:write(result.stdout or "", result.stderr or "")
    reject(table.concat(argv, " ") .. " failed")
  end

  return vim.trim(result.stdout or ""), result.code
end

---The argv that runs a command inside the session of a work directory.
---@param root string
---@param argv string[]
---@return string[]
local function session_argv(root, argv)
  -- The PID namespace ends each .NET build server with the session. The network
  -- namespace has no interface but loopback.
  local enter = {
    "unshare",
    "--map-root-user",
    "--mount",
    "--uts",
    "--net",
    "--pid",
    "--fork",
    "--kill-child",
    "--mount-proc",
    "--",
  }
  -- A copy in the work directory: the transcript then names no path of the maintainer.
  local script = vim.fs.joinpath(root, "record.lua")
  vim.list_extend(
    enter,
    { uv.fs_realpath(vim.v.progpath), "-l", script, "--enter", root, "--" }
  )
  return vim.list_extend(enter, argv)
end

---Run one command inside the session.
---@param root string
---@param argv string[]
---@param check? boolean
---@return string output
---@return integer code
local function session(root, argv, check)
  return run(session_argv(root, argv), { check = check })
end

---The caller's PATH as the session sees it: resolved, and without the hidden home.
---@return string
local function session_path()
  local entries = {}
  for _, entry in ipairs(vim.split(vim.env.PATH or "", ":", { plain = true })) do
    local real = uv.fs_realpath(entry)
    if
      real
      and not vim.startswith(real, "/home/")
      and not vim.list_contains(entries, real)
    then
      entries[#entries + 1] = real
    end
  end

  return table.concat(entries, ":")
end

---Become the session, then run a command in it. This runs in new user, mount, UTS,
---network and PID namespaces: a private /tmp, an empty /home that holds only the
---account `demo`, and the host name `demo`. So no command of the session can read
---or show the maintainer's home, account or host name. Lua has no API for these
---calls; LuaJIT FFI has.
---@param root string
---@param argv string[]
local function enter(root, argv)
  local ffi = require("ffi")
  ffi.cdef([[
    int mount(const char *source, const char *target, const char *type,
              unsigned long flags, const void *data);
    int sethostname(const char *name, size_t length);
    int clearenv(void);
    int setenv(const char *name, const char *value, int overwrite);
    int chdir(const char *path);
    int execvp(const char *file, const char *const argv[]);
  ]])
  local bind = 4096 -- MS_BIND
  local environment = {
    HOME = HOME,
    USER = ACCOUNT,
    LOGNAME = ACCOUNT,
    SHELL = assert(
      uv.fs_realpath(vim.fn.exepath("bash")),
      "bash is not on PATH"
    ),
    PATH = session_path(),
    TERM = vim.env.TERM or "xterm-256color",
    COLORTERM = "truecolor",
    LANG = "C.UTF-8",
    DOTNET_DEMO_STATUS = vim.fs.joinpath(root, "status"),
  }
  assert(ffi.C.mount("tmpfs", "/tmp", "tmpfs", 0, nil) == 0, "cannot hide /tmp")
  assert(
    ffi.C.mount("tmpfs", "/home", "tmpfs", 0, nil) == 0,
    "cannot hide /home"
  )
  assert(uv.fs_mkdir(HOME, 493))
  assert(
    ffi.C.mount(vim.fs.joinpath(root, "home"), HOME, nil, bind, nil) == 0,
    "cannot bind"
  )
  assert(ffi.C.sethostname(HOST, #HOST) == 0, "cannot set the host name")
  assert(ffi.C.clearenv() == 0)
  for name, value in pairs(environment) do
    assert(ffi.C.setenv(name, value, 1) == 0)
  end

  assert(ffi.C.chdir(HOME) == 0)
  local list = ffi.new("const char *[?]", #argv + 1)
  for index, value in ipairs(argv) do
    list[index - 1] = value
  end

  ffi.C.execvp(argv[1], list)
  error("cannot run " .. argv[1])
end

---Reject a tape that types anything before its hidden line enters the session.
local function check_tape()
  local hidden = false
  for line in vim.gsplit(read(vim.fs.joinpath(DEMO, "demo.tape")), "\n") do
    if line == "Hide" or line == "Show" then
      hidden = line == "Hide"
    elseif vim.startswith(line, "Type") then
      if line ~= ENTER or not hidden then
        reject("demo.tape must enter the session first, hidden")
      end

      return
    end
  end

  reject("demo.tape never enters the session")
end

---The commit to record: a clean worktree whose HEAD is on origin/main.
---@param rehearse boolean
---@return string sha
local function source_commit(rehearse)
  if run({ "git", "-C", REPO, "status", "--porcelain" }) ~= "" then
    reject("The worktree is dirty; commit first")
  end

  local _, code = run(
    { "git", "-C", REPO, "merge-base", "--is-ancestor", "HEAD", "origin/main" },
    { check = false }
  )
  if code ~= 0 and not rehearse then
    reject("HEAD is not on origin/main; push the recorder first")
  end

  return (run({ "git", "-C", REPO, "rev-parse", "HEAD" }))
end

---Write a fontconfig file that knows only the pinned font. Return its path.
---@param root string
---@return string
local function pin_font(root)
  local store = run({
    "nix",
    "build",
    "--no-link",
    "--print-out-paths",
    NIXPKGS .. "#" .. FONT.package,
  })
  local config = vim.fs.joinpath(root, "fonts.conf")
  write(
    config,
    table.concat({
      '<?xml version="1.0"?>',
      '<!DOCTYPE fontconfig SYSTEM "urn:fontconfig:fonts.dtd">',
      "<fontconfig>",
      "  <dir>" .. store .. "/share/fonts</dir>",
      "  <cachedir>" .. vim.fs.joinpath(root, "fontcache") .. "</cachedir>",
      "</fontconfig>",
      "",
    }, "\n")
  )
  for _, style in ipairs({ "Regular", "Bold" }) do
    local file = run(
      { "fc-match", "--format", "%{file}", FONT.family .. ":style=" .. style },
      { env = { FONTCONFIG_FILE = config } }
    )
    if not vim.startswith(file, store .. "/") then
      reject(
        ("%s %s resolves to %s, outside the pinned font"):format(
          FONT.family,
          style,
          file
        )
      )
    end

    print(("fc-match %s:style=%s -> %s"):format(FONT.family, style, file))
  end

  return config
end

---The plugin checkouts in the session home.
---@param root string
---@return table<string, string>
local function checkouts(root)
  local pack = vim.fs.joinpath(root, "home", PACK)
  return {
    ["dotnet-cli.nvim"] = pack .. "dotnet-cli.nvim",
    ["comet.nvim"] = pack .. "comet.nvim",
  }
end

---Reject a plugin checkout with a change.
---@param root string
---@param moment string
local function require_clean_trees(root, moment)
  for name, path in pairs(checkouts(root)) do
    local status = run({ "git", "-C", path, "status", "--porcelain" })
    if status ~= "" then
      reject(("The %s checkout is dirty %s:\n%s"):format(name, moment, status))
    end
  end
end

---Reject a project that differs from the fixture. Before the tape, the project
---holds only the fixture files; after it, the build output too.
---@param root string
---@param fixture string
---@param before boolean
local function check_project(root, fixture, before)
  local project = vim.fs.joinpath(root, "home", vim.fs.basename(PROJECT))
  if before then
    local names = {}
    for name in vim.fs.dir(project) do
      names[#names + 1] = name
    end
    table.sort(names)
    if not vim.deep_equal(names, FIXTURE) then
      reject(
        "The project holds other files than the fixture: "
          .. table.concat(names, ", ")
      )
    end
  end

  for _, name in ipairs(FIXTURE) do
    local path = vim.fs.joinpath(project, name)
    if
      not uv.fs_stat(path)
      or read(path) ~= read(vim.fs.joinpath(fixture, name))
    then
      reject(
        ("The project gate rejects %s %s the tape"):format(
          name,
          before and "before" or "after"
        )
      )
    end
  end
end

---Create the session home: the two plugins as packages, a one-line init.lua and
---the fixture project. Return the fixture directory of the clone.
---@param root string
---@param sha string
---@return string
local function prepare(root, sha)
  local home = vim.fs.joinpath(root, "home")
  local plugins = checkouts(root)
  local clone, comet = plugins["dotnet-cli.nvim"], plugins["comet.nvim"]
  assert(vim.fn.mkdir(vim.fs.dirname(clone), "p") == 1)
  assert(vim.fn.mkdir(vim.fs.joinpath(home, ".config", "nvim"), "p") == 1)
  write(vim.fs.joinpath(home, ".bashrc"), BASHRC)
  write(
    vim.fs.joinpath(home, ".config", "nvim", "init.lua"),
    'require("dotnet-cli").setup()\n'
  )

  -- A local clone hard-links objects, which fails across file systems.
  run({ "git", "clone", "--quiet", "--no-hardlinks", REPO, clone })
  -- The remote holds a path of the maintainer.
  run({ "git", "-C", clone, "remote", "remove", "origin" })
  if run({ "git", "-C", clone, "rev-parse", "HEAD" }) ~= sha then
    reject("The plugin checkout is not at " .. sha)
  end

  -- The demo shows the comet.nvim revision that CI tests.
  local workflow =
    read(vim.fs.joinpath(clone, ".github", "workflows", "validate.yml"))
  local revision = workflow:match("\n%s*COMET_REVISION:%s*(%x+)%s*\n")
  if not revision or #revision ~= 40 then
    reject("validate.yml holds no full COMET_REVISION")
  end
  run({ "git", "init", "--quiet", comet })
  run({
    "git",
    "-C",
    comet,
    "fetch",
    "--quiet",
    "--depth",
    "1",
    COMET_URL,
    revision,
  })
  run({ "git", "-C", comet, "checkout", "--quiet", "FETCH_HEAD" })
  if run({ "git", "-C", comet, "rev-parse", "HEAD" }) ~= revision then
    reject("The comet.nvim checkout is not at " .. revision)
  end

  local fixture = vim.fs.joinpath(clone, "docs", "demo", "fixture", "Demo")
  if read(vim.fs.joinpath(fixture, "Program.cs")):find(GREETING, 1, true) then
    reject(
      "Program.cs holds the whole greeting, so a wait can match the source"
    )
  end
  local project = vim.fs.joinpath(home, vim.fs.basename(PROJECT))
  assert(vim.fn.mkdir(project, "p") == 1)
  for _, name in ipairs(FIXTURE) do
    assert(
      uv.fs_copyfile(
        vim.fs.joinpath(fixture, name),
        vim.fs.joinpath(project, name)
      )
    )
  end

  local tools = session(root, { "bash", "-c", "command -v nvim dotnet" }, false)
  local paths = vim.split(tools, "\n", { trimempty = true })
  if
    #paths ~= 2
    or not vim.iter(paths):all(function(path)
      return vim.startswith(path, "/nix/store/")
    end)
  then
    reject(
      "nvim and dotnet must come from /nix/store in the session: " .. tools
    )
  end
  local version = session(root, { "dotnet", "--version" })
  if version ~= SDK_VERSION then
    reject(
      ("The session has the .NET SDK %s, not %s"):format(version, SDK_VERSION)
    )
  end

  -- The first dotnet command of a home prints the first-use banner.
  session(root, { "dotnet", "help" })
  return fixture
end

---Run the tape in VHS. Return its GIF, reduced to its published form.
---@param root string
---@param fontconfig string
---@return string gif
local function render(root, fontconfig)
  local frames = vim.fs.joinpath(root, "demo.vhs.gif")
  local gif = vim.fs.joinpath(root, GIF.name)
  local path = vim.fs.joinpath(root, "demo.tape")
  write(
    path,
    ('Output "%s"\n%s'):format(frames, read(vim.fs.joinpath(DEMO, "demo.tape")))
  )
  local command = table.concat(
    vim.tbl_map(
      vim.fn.shellescape,
      session_argv(root, { "bash", "-c", "cd " .. PROJECT .. " && exec bash" })
    ),
    " "
  )
  local transcript = vim.fs.joinpath(root, "transcript")
  local script = "script --quiet --flush --append --command %s %s\n"
  write(
    vim.fs.joinpath(root, "enter.sh"),
    script:format(vim.fn.shellescape(command), vim.fn.shellescape(transcript))
  )
  local environment = {
    FONTCONFIG_FILE = fontconfig,
    DOTNET_DEMO_ENTER = vim.fs.joinpath(root, "enter.sh"),
  }
  run({ "vhs", "--quiet", path }, { cwd = root, env = environment })
  run({
    "ffmpeg",
    "-v",
    "error",
    "-y",
    "-i",
    frames,
    "-filter_complex",
    GIF_FILTER,
    gif,
  })
  return gif
end

---A transcript as text, without terminal controls.
---@param raw string
---@return string
local function clean(raw)
  raw = raw:gsub("\27%][^\7\27]*\7", ""):gsub("\27%][^\7\27]*\27\\", "")
  raw = raw:gsub("\27%[[0-?]*[ -/]*[@-~]", "")
  return (
    raw:gsub("\27[()][0-9A-Za-z]", ""):gsub("\27[=>78]", ""):gsub("%z", "")
  )
end

---Each maintainer identifier that a cleaned transcript holds.
---@param text string
---@param account string
---@param hostname string
---@return string[]
local function identifiers(text, account, hostname)
  local found = {}
  local lower = text:lower()
  local fixed = {
    "-dirty",
    "/home/" .. account,
    "c:\\users\\" .. account,
    account .. "@",
    "@" .. hostname,
  }
  for _, needle in ipairs(fixed) do
    if lower:find(needle:lower(), 1, true) then
      found[#found + 1] = needle
    end
  end

  for address in text:gmatch("[%w.+-]+@[%w-]+%.[%w.-]*%a%a") do
    if not vim.startswith(address, "git@") then
      found[#found + 1] = address
    end
  end

  return found
end

---Accept only the expected commands, each with status 0.
---@param status string
local function check_statuses(status)
  local ran = {}
  for line in vim.gsplit(status, "\n", { trimempty = true }) do
    local code, command = line:match("^(%d+)\t(.*)$")
    -- The first prompt of a shell writes a line without a command.
    if command ~= "" and command ~= "clear" then
      if code ~= "0" then
        reject(("`%s` ended with status %s"):format(command, code))
      end

      ran[#ran + 1] = command
    end
  end

  if not vim.deep_equal(ran, COMMANDS) then
    reject(
      "The recorded commands differ from the tape: " .. table.concat(ran, "; ")
    )
  end
end

---Reject a story that did not happen: no assembly, no saved selection, or no
---greeting from the assembly in the shell.
---@param root string
---@param text string the cleaned transcript
local function check_story(root, text)
  local home = vim.fs.joinpath(root, "home")
  local dll = vim.fs.joinpath(
    home,
    vim.fs.basename(PROJECT),
    "bin/Debug/net10.0/Demo.dll"
  )
  if not uv.fs_stat(dll) then
    reject("The story gate finds no Demo.dll")
  end

  local saved = vim.fs.joinpath(home, ".local/state/nvim/dotnet-cli/workspaces")
  local files = {}
  for name, kind in vim.fs.dir(saved) do
    if kind == "file" then
      files[#files + 1] = name
    end
  end
  if #files ~= 1 then
    reject(("The story gate finds %d saved selections, not 1"):format(#files))
  end
  local ok, record =
    pcall(vim.json.decode, read(vim.fs.joinpath(saved, files[1])))
  local selection = ok and type(record) == "table" and record.selection or {}
  if
    not ok
    or record.version ~= 1
    or record.root ~= PROJECT
    or selection.project ~= "Demo.csproj"
    or selection.configuration ~= "Debug"
  then
    reject(
      "The saved selection differs from the story: "
        .. read(vim.fs.joinpath(saved, files[1]))
    )
  end

  local last
  local from = 1
  while true do
    local start, finish = text:find(PROOF, from, true)
    if not start then
      break
    end
    last, from = finish, finish + 1
  end
  if not last or not text:find(GREETING, last, true) then
    reject("The transcript lacks the greeting after `" .. PROOF .. "`")
  end
end

---Reject the GIF outside its budget. Return its summary.
---@param path string
---@return string
local function check_budget(path)
  local entries = "stream=width,height:format=duration,size"
  local probe = run({
    "ffprobe",
    "-v",
    "error",
    "-show_entries",
    entries,
    "-of",
    "json",
    path,
  })
  local data = vim.json.decode(probe)
  local width, height = data.streams[1].width, data.streams[1].height
  local bytes = assert(uv.fs_stat(path)).size
  local seconds = tonumber(data.format.duration)
  local summary = ("%s: %dx%d, %d bytes, %.1f s"):format(
    GIF.name,
    width,
    height,
    bytes,
    seconds
  )
  if width ~= GIF.width or height ~= GIF.height then
    reject(("%s; expected %dx%d"):format(summary, GIF.width, GIF.height))
  end

  if bytes > GIF.bytes or seconds > GIF.seconds then
    reject(summary .. "; over its budget")
  end

  return summary
end

---Record the tape and run the gates. Return the GIF to publish.
---@param root string
---@param sha string
---@return string
local function record(root, sha)
  local fontconfig = pin_font(root)
  local fixture = prepare(root, sha)
  require_clean_trees(root, "before the tape")
  check_project(root, fixture, true)
  local gif = render(root, fontconfig)
  require_clean_trees(root, "after the tape")
  check_project(root, fixture, false)
  check_statuses(read(vim.fs.joinpath(root, "status")))
  local text = clean(read(vim.fs.joinpath(root, "transcript")))
  check_story(root, text)
  -- Each redraw of the MSBuild terminal logger ends in a time such as (0.1s).
  local progress = text:match("%(%d+%.%ds%)")
  if progress then
    reject("The transcript holds terminal logger progress: " .. progress)
  end
  if
    #identifiers(text, uv.os_get_passwd().username, uv.os_gethostname()) > 0
  then
    reject("A maintainer identifier reached the transcript")
  end

  print(check_budget(gif))
  return gif
end

---@param message string
local function usage(message)
  io.stderr:write(
    message,
    "\nusage: nvim -l docs/demo/record.lua [--out DIR] [--rehearse]\n"
  )
  os.exit(2)
end

local function main()
  local out, rehearse = nil, false
  local index = 1
  while arg[index] do
    if
      arg[index] == "--enter"
      and arg[index + 2] == "--"
      and arg[index + 3]
    then
      return enter(arg[index + 1], vim.list_slice(arg, index + 3))
    elseif arg[index] == "--out" and arg[index + 1] then
      out = vim.fs.normalize(vim.fn.fnamemodify(arg[index + 1], ":p"))
      index = index + 1
    elseif arg[index] == "--rehearse" then
      rehearse = true
    else
      usage("unknown argument: " .. arg[index])
    end

    index = index + 1
  end

  if rehearse and not out then
    usage("--rehearse needs --out")
  end

  local tools = {
    "git",
    "nix",
    "unshare",
    "script",
    "bash",
    "fc-match",
    "vhs",
    "ffmpeg",
    "ffprobe",
    "dotnet",
  }
  for _, tool in ipairs(tools) do
    if vim.fn.executable(tool) ~= 1 then
      usage(tool .. " is not on PATH")
    end
  end

  -- The session hides /home and /tmp, so the work directory must be elsewhere.
  local root = assert(uv.fs_mkdtemp("/var/tmp/dotnet-demo-XXXXXX"))
  local ok, result = xpcall(function()
    if not vim.startswith(uv.os_homedir(), "/home/") then
      reject("The home must be under /home")
    end

    local copy = vim.fs.joinpath(root, "record.lua")
    assert(uv.fs_copyfile(vim.fs.joinpath(DEMO, "record.lua"), copy))
    check_tape()
    local sha = source_commit(rehearse)
    local gif = record(root, sha)
    if not rehearse then
      -- Each other picture in docs/images goes away with the rest.
      for name, kind in vim.fs.dir(IMAGES) do
        local stale = kind == "file"
          and (name:match("%.gif$") or name:match("%.png$")) ~= nil
        if stale and name ~= GIF.name then
          assert(os.remove(vim.fs.joinpath(IMAGES, name)))
        end
      end
      assert(uv.fs_copyfile(gif, vim.fs.joinpath(IMAGES, GIF.name)))
    end

    return rehearse and ("Rehearsed commit %s; nothing published"):format(sha)
      or ("Recorded from commit %s. Inspect the frames before committing"):format(
        sha
      )
  end, function(failure)
    return type(failure) == "table" and failure.rejected
      or debug.traceback(failure)
  end)
  if out then
    assert(vim.fn.mkdir(out, "p") == 1)
    for name, kind in vim.fs.dir(root) do
      if kind == "file" then
        assert(
          uv.fs_copyfile(
            vim.fs.joinpath(root, name),
            vim.fs.joinpath(out, name)
          )
        )
      end
    end
  end

  vim.fn.delete(root, "rf")
  if not ok then
    io.stderr:write(result, "; nothing published\n")
    os.exit(1)
  end

  print(result)
end

main()
