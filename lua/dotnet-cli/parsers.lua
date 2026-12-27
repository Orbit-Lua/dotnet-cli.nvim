-- dotnet-cli.nvim parsers
-- Pure-function parsers for dotnet CLI output.

local M = {}

---Find the last byte of the escape sequence that starts at `start`.
---@param text string
---@param start integer index of the ESC byte
---@return integer? stop nil while the sequence is incomplete
local function sequence_end(text, start)
  local kind = text:sub(start + 1, start + 1)
  if kind == "" then
    return nil
  end
  if kind == "[" then
    local _, stop = text:find("^[0-?]*[ -/]*[@-~]", start + 2)
    if stop then
      return stop
    end
    if text:find("^[0-?]*[ -/]*$", start + 2) then
      return nil
    end
    return start + 1
  end
  if kind:find("[%]PX%^_]") then
    local position = start + 2
    while true do
      local stop = text:find("[\a\27]", position)
      if not stop then
        return nil
      end
      if text:sub(stop, stop) == "\a" then
        return stop
      end
      local next_byte = text:sub(stop + 1, stop + 1)
      if next_byte == "" then
        return nil
      end
      if next_byte == "\\" then
        return stop + 1
      end
      position = stop + 1
    end
  end
  local _, stop = text:find("^[ -/]*[0-~]", start + 1)
  if stop then
    return stop
  end
  if text:find("^[ -/]*$", start + 1) then
    return nil
  end
  return start
end

---Remove escape sequences from one line of terminal output.
---@param text string
---@return string output
---@return string? rest incomplete sequence at the end of `text`
---@return boolean stripped
local function strip_sequences(text)
  local parts, position, stripped = {}, 1, false
  while true do
    local start = text:find("\27", position, true)
    if not start then
      parts[#parts + 1] = text:sub(position)
      return table.concat(parts), nil, stripped
    end
    parts[#parts + 1] = text:sub(position, start - 1)
    stripped = true
    local stop = sequence_end(text, start)
    if not stop then
      return table.concat(parts), text:sub(start), true
    end
    position = stop + 1
  end
end

---Create a filter that removes terminal control sequences from PTY output.
---The filter keeps a sequence that a job chunk splits until the next chunk, and
---drops a line that held only control sequences. The last item of a chunk stays,
---because it tells if the line ended. An empty first item stays when it ends a
---line with text.
---@return fun(lines: string[]): string[]
M.terminal_filter = function()
  local pending, open = "", false
  return function(lines)
    local output = {}
    for index, line in ipairs(lines) do
      local text, rest, stripped = strip_sequences(pending .. line)
      local last = index == #lines
      local visible = text:gsub("\r", "") ~= ""
      if last or open or visible or not stripped then
        output[#output + 1] = text
      end

      pending = last and rest or ""
      open = last and (open or visible)
    end

    return output
  end
end

---Parse the tabular output of `dotnet new list` into template records.
---@param lines string[]
---@return {name: string, short_name: string}[]
M.templates = function(lines)
  local templates = {}
  local in_data = false
  for _, line in ipairs(lines) do
    if line:match("^%-%-%-%-") then
      in_data = true
    elseif in_data and line:match("%S") then
      local parts = vim.split(vim.trim(line), "%s%s+")
      if #parts >= 2 then
        table.insert(templates, {
          name = vim.trim(parts[1]),
          short_name = vim.trim(parts[2]),
        })
      end
    end
  end
  return templates
end

---Parse the output of `dotnet sln <sln> list` into project paths.
---@param lines string[]
---@return string[]
M.sln_projects = function(lines)
  local projects = {}
  local in_data = false
  for _, line in ipairs(lines) do
    local trimmed = vim.trim(line)
    if not in_data and trimmed:match("^%-+$") then
      in_data = true
    elseif in_data and trimmed ~= "" then
      table.insert(projects, trimmed)
    end
  end
  return projects
end

local NUGET_DISABLED =
  { Disabled = true, ["已停用"] = true, ["已禁用"] = true }

---Parse the output of `dotnet nuget list source` into source records.
---Output format:
---   Registered Sources:
---     1.  nuget.org [Enabled]
---         https://api.nuget.org/v3/index.json
---@param lines string[]
---@return {name: string, url: string, enabled: boolean}[]
M.nuget_sources = function(lines)
  local sources = {}
  local i = 1
  while i <= #lines do
    local name, status = lines[i]:match("^%s*%d+%.%s+(.-)%s+%[([^%]]+)%]")
    if name then
      local url = (lines[i + 1] or ""):match("^%s+(%S+)")
      table.insert(
        sources,
        { name = name, url = url or "", enabled = not NUGET_DISABLED[status] }
      )
      i = i + 2
    else
      i = i + 1
    end
  end
  return sources
end

---Parse `dotnet --list-sdks` output into version strings.
---Each line: "8.0.100 [/usr/share/dotnet/sdk]"
---@param lines string[]
---@return string[]
M.sdk_versions = function(lines)
  local versions = {}
  for _, line in ipairs(lines) do
    local ver = line:match("^(%S+)")
    if ver then
      table.insert(versions, ver)
    end
  end
  return versions
end

---Read the first number in process output as a PID.
---@param output? string
---@return integer?
M.first_pid = function(output)
  if type(output) ~= "string" then
    return nil
  end

  local match = string.match(output, "%d+")

  if match then
    return tonumber(match)
  end
  return nil
end

---Read compiler diagnostics from MSBuild output.
---@param lines string[]
---@return vim.quickfix.entry[]
M.diagnostics = function(lines)
  local result = {}
  for _, line in ipairs(lines) do
    local file, lnum, col, severity, code, message =
      line:match("^(.-)%((%d+),(%d+)%)%s*:%s*(%a+)%s+([%w%d]+)%s*:%s*(.-)%s*%[")
    if not file then
      file, lnum, col, severity, code, message =
        line:match("^(.-)%((%d+),(%d+)%)%s*:%s*(%a+)%s+([%w%d]+)%s*:%s*(.+)$")
    end
    severity = severity and string.lower(severity)
    if file and (severity == "error" or severity == "warning") then
      table.insert(result, {
        filename = file,
        lnum = tonumber(lnum),
        col = tonumber(col),
        type = severity == "error" and "E" or "W",
        text = code .. ": " .. message,
      })
    end
  end
  return result
end

---Extract source locations from .NET test stack traces.
---@param lines string[]
---@return vim.quickfix.entry[]
M.stack_locations = function(lines)
  local result = {}
  local seen = {}
  for _, line in ipairs(lines) do
    local file, lnum = line:match("%s+in%s+(.+):line%s+(%d+)")
    if file then
      file = vim.trim(file)
      lnum = tonumber(lnum)
      local key = file .. ":" .. lnum
      if not seen[key] then
        seen[key] = true
        table.insert(result, {
          filename = file,
          lnum = lnum,
          text = vim.trim(line),
        })
      end
    end
  end
  return result
end

---Find names after the VSTest discovery heading.
---@param lines string[]
---@return string[]
M.vstest_names = function(lines)
  local names = {}
  local in_list = false
  for _, line in ipairs(lines) do
    if line:lower():find("the following tests are available:", 1, true) then
      in_list = true
    elseif in_list then
      local name = vim.trim(line)
      if name == "" then
        if #names > 0 then
          break
        end
      elseif name:match("^Test Run ") or name:match("^Starting test") then
        break
      else
        table.insert(names, name)
      end
    end
  end
  return names
end

return M
