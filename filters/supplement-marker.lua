--[[
  supplement-marker.lua
  ---------------------
  Stop the build on a heading that looks meant to start the supplement and
  does not.

  The supplement starts at the heading labelled exactly `{#sec:supp}`: the
  split, the S numbering and the place of the bibliography all look for that
  label and nothing else. A near miss builds without a word and puts the
  supplement in the main text, numbered as main figures and tables, so two
  shapes stop the build here, in every build:

  - a heading whose label starts with `sec:supp` but is not `sec:supp`, such
    as `{#sec:supplement}` or `{#sec:supp-methods}`;
  - a level-one heading whose text begins "Supplement" (Supplementary
    Material, Supplemental methods) with no `{#sec:supp}`, before the
    heading that has it. After that heading the supplement has started, and
    a level-one heading there is one of its sections.

  Each is named with its line in main.md and the label to write.
]]

local MARKER = "sec:supp"

local source = nil

local function source_lines()
  if source then return source end
  source = {}
  local name = PANDOC_STATE.input_files[1]
  local file = name and io.open(name, "r")
  if not file then return source end
  for line in file:lines() do table.insert(source, line) end
  file:close()
  return source
end

-- Pandoc's Markdown reader keeps no source positions, so a heading is found
-- by searching the manuscript: by its label as written, or, for a heading
-- whose label pandoc derived from its text, as an ATX heading of its level
-- whose text, with emphasis marks and attributes removed, is the heading's.
local function lines_of(header)
  local lines = {}
  local label = "#" .. header.identifier
  for n, line in ipairs(source_lines()) do
    local at = line:find(label, 1, true)
    if at and line:sub(at + #label, at + #label):match("^[%s}.]?$") then
      table.insert(lines, n)
    end
  end
  if #lines > 0 then return lines end
  local text = pandoc.utils.stringify(header.content):gsub("%s+", " ")
  for n, line in ipairs(source_lines()) do
    local hashes, rest = line:match("^(#+)%s+(.*)$")
    if hashes and #hashes == header.level then
      rest = rest:gsub("%s*{[^}]*}%s*$", ""):gsub("%s+#+%s*$", ""):gsub("[*_`]", ""):gsub("%s+", " ")
      if rest == text then table.insert(lines, n) end
    end
  end
  return lines
end

local problems = {}

local function problem(header, message)
  local lines = lines_of(header)
  local where = #lines == 0 and "" or
    ((#lines == 1 and "line " or "lines ") .. table.concat(lines, ", ") .. ": ")
  table.insert(problems, where .. message)
end

function Pandoc(doc)
  local started = false
  doc:walk({
    Header = function(header)
      local id = header.identifier
      if id == MARKER then
        started = true
      elseif id:sub(1, #MARKER) == MARKER then
        local rest = id:sub(#MARKER + 1)
        local other = rest:match("^[-_:](.+)$")
        problem(header, "{#" .. id .. "} is not the supplement's label, which is exactly {#" .. MARKER ..
          "}. Write {#" .. MARKER .. "} if the supplement starts here" ..
          (other and (", or a label that does not start with " .. MARKER .. ", such as {#sec:" .. other .. "}")
            or "") .. ".")
      elseif not started and header.level == 1
          and pandoc.utils.stringify(header.content):lower():match("^supplement") then
        problem(header, "\"" .. pandoc.utils.stringify(header.content) ..
          "\" has no {#" .. MARKER .. "}, so the supplement would be built as main text. Write # " ..
          pandoc.utils.stringify(header.content) .. " {#" .. MARKER .. "}.")
      end
    end,
  })
  if #problems == 0 then return nil end

  local name = PANDOC_STATE.input_files[1] or "the manuscript"
  for _, message in ipairs(problems) do
    io.stderr:write("[supplement] ERROR " .. name .. ", " .. message .. "\n")
  end
  os.exit(5, true)
end
