--[[
  fill-results.lua
  ----------------
  Write each number a study reports from the file its analysis exported, so the
  manuscript carries a pointer to the computation and never a copy of its
  output. The author writes the key, and how many decimal places to print:

      The risk ratio was [primary.rr]{.result digits=2}.

  `paper.yml` declares the file, relative to the folder it sits in:

      build:
        results-file: ../results/results.json
        results-big-mark: ","        # optional

  The driver reads both with yq and passes them as `engine-results-file`, an
  absolute path, and `engine-results-big-mark`. Command-line metadata reaches a
  filter as a plain string; read from paper.yml directly, a value is parsed as
  Markdown, which turns `--` in a path into an en dash and drops a mark that is
  only whitespace.

  The file is one JSON object of raw numbers, and a key is a dotted path into
  it: `primary.rr` is `{"primary": {"rr": 0.8714}}`. A name that itself holds a
  dot cannot be reached, so the analysis nests or uses underscores.

  Rounding is C's printf `%.<digits>f`, the same call behind R's
  `formatC(x, format = "f", digits = d)` and `sprintf("%.<d>f", x)`: the value
  stored in the double is rounded to the nearest decimal, so 2.675, stored as
  2.67499999…, prints 2.67, and 0.125, stored exactly, ties to the even 0.12.
  A table the analysis formats with either R function therefore prints the
  same digits as the text. R's `round()` does not always agree, and is not the
  reference. A negative value is written with the Unicode minus sign, U+2212,
  in every output; the sign of a value that rounds to zero is kept, as R keeps
  it. The big mark, when declared, groups the integer part in threes, as
  `formatC(big.mark = )` does.

  A pointer that resolves to nothing looks traced and is not, so every problem
  stops the build: a key the file does not hold, a missing or malformed
  `digits`, a value that is not a number, and result spans in a document that
  declares no file. Every problem in the document is reported before the build
  stops, each with the line of the manuscript it is on when the line can be
  found. The file is read only when the document holds a result span, so a
  document can declare it before the analysis has written it.

  Runs on the whole document, metadata included, before any filter that reads
  text: what follows sees the number exactly as if the author had typed it.
]]

local MINUS = "\u{2212}"

-- A key used in several places, or read by several passes, is one problem.
local problems, reported = {}, {}

local function problem(message, lines)
  if lines and #lines > 0 then
    local where = (#lines == 1 and "line " or "lines ") .. table.concat(lines, ", ")
    message = where .. ": " .. message
  end
  if reported[message] then return end
  reported[message] = true
  table.insert(problems, message)
end

-- Pandoc's Markdown reader keeps no source positions, so a span is located by
-- searching the manuscript for its key written as a result span. `keep`
-- narrows the hits to those whose attribute text shows the problem; when it
-- rules out every hit, all of them are reported rather than none.
local source_lines = nil

local function lines_of(key, keep)
  if source_lines == nil then
    source_lines = {}
    local path = PANDOC_STATE.input_files[1]
    local handle = path and io.open(path, "r")
    if handle then
      for line in handle:lines() do table.insert(source_lines, line) end
      handle:close()
    end
  end
  local all, kept = {}, {}
  local opening = "[" .. key .. "]{"
  for number, line in ipairs(source_lines) do
    local from = 1
    while true do
      local at = line:find(opening, from, true)
      if not at then break end
      local attributes = line:match("^%b{}", at + #opening - 1) or ""
      if attributes:find(".result", 1, true) then
        table.insert(all, number)
        if keep == nil or keep(attributes) then table.insert(kept, number) end
        break
      end
      from = at + 1
    end
  end
  return #kept > 0 and kept or all
end

local function describe(value)
  if value == pandoc.json.null then return "null" end
  if type(value) == "table" then
    return getmetatable(value) and "a list" or "an object"
  end
  if type(value) == "string" then return 'a string ("' .. value .. '")' end
  return "a " .. type(value)
end

local function members(object)
  local names = {}
  for name in pairs(object) do table.insert(names, name) end
  table.sort(names)
  if #names == 0 then return "it is empty" end
  if #names > 8 then
    return "it has " .. table.concat(names, ", ", 1, 8) .. " and " .. (#names - 8) .. " more"
  end
  return "it has " .. table.concat(names, ", ")
end

-- The results file, read once, on the first result span.
local config = { file = nil, mark = "" }
local results = nil
local unreadable = false
local undeclared = {}

local function load_results()
  if results ~= nil or unreadable then return results end
  local handle, err = io.open(config.file, "r")
  if not handle then
    problem("cannot read the results file " .. config.file .. " (" .. tostring(err) .. ")")
    unreadable = true
    return nil
  end
  local text = handle:read("a")
  handle:close()
  local decoded = pandoc.json.decode(text, false)
  if type(decoded) ~= "table" or getmetatable(decoded) then
    problem(config.file .. " is not a JSON object of results")
    unreadable = true
    return nil
  end
  results = decoded
  return results
end

local function resolve(key)
  local node, walked = results, {}
  for segment in (key .. "."):gmatch("([^.]*)%.") do
    if type(node) ~= "table" or getmetatable(node) or node == pandoc.json.null then
      local at = #walked > 0 and table.concat(walked, ".") or "the file"
      return nil, "resolves to nothing: " .. at .. " is " .. describe(node) ..
        ", so it has no member " .. segment
    end
    if node[segment] == nil then
      local at = #walked > 0 and table.concat(walked, ".") or "the top level"
      return nil, "resolves to nothing: " .. at .. " has no member " .. segment .. "; " .. members(node)
    end
    node = node[segment]
    table.insert(walked, segment)
  end
  return node
end

local function group(digits, mark)
  if mark == "" or #digits <= 3 then return digits end
  local head = #digits % 3
  if head == 0 then head = 3 end
  local parts = { digits:sub(1, head) }
  for i = head + 1, #digits, 3 do table.insert(parts, digits:sub(i, i + 2)) end
  return table.concat(parts, mark)
end

local function format(value, places)
  local printed = string.format("%." .. places .. "f", value)
  local sign, whole, rest = printed:match("^(%-?)(%d+)(.*)$")
  return (sign == "-" and MINUS or "") .. group(whole, config.mark) .. rest
end

local function fill(span)
  if not span.classes:includes("result") then return nil end
  local key = pandoc.utils.stringify(span.content)
  if key == "" then
    problem("a result span holds no key", lines_of(""))
    return pandoc.Str("")
  end

  local places = span.attributes["digits"]
  if places == nil then
    problem(key .. " has no digits; write [" .. key .. "]{.result digits=2} for two decimal places",
      lines_of(key, function(a) return not a:find("digits", 1, true) end))
    return pandoc.Str(key)
  end
  if not places:match("^%d+$") or tonumber(places) > 99 then
    problem(key .. ' has digits="' .. places .. '", which is not a whole number from 0 to 99',
      lines_of(key, function(a) return a:find(places, 1, true) ~= nil end))
    return pandoc.Str(key)
  end

  if config.file == nil then
    table.insert(undeclared, key)
    return pandoc.Str(key)
  end
  if load_results() == nil then return pandoc.Str(key) end

  local value, why = resolve(key)
  if why == nil and type(value) ~= "number" then
    why = "is " .. describe(value) .. ", not a number"
    if type(value) == "table" and getmetatable(value) and #value == 1 then
      why = why .. "; R writes a single number as a one-element list unless write_json() is given auto_unbox = TRUE"
    end
  end
  if why then
    problem(key .. " " .. why, lines_of(key))
    return pandoc.Str(key)
  end

  return pandoc.Str(format(value, places))
end

function Pandoc(doc)
  local file = doc.meta["engine-results-file"]
  if file ~= nil then config.file = pandoc.utils.stringify(file) end
  local mark = doc.meta["engine-results-big-mark"]
  if mark ~= nil then config.mark = pandoc.utils.stringify(mark) end

  doc = doc:walk({ Span = fill })

  if #undeclared > 0 then
    local seen, lines = {}, {}
    for _, key in ipairs(undeclared) do
      for _, line in ipairs(lines_of(key)) do
        if not seen[line] then seen[line] = true; table.insert(lines, line) end
      end
    end
    table.sort(lines)
    problem("the document holds " .. #undeclared .. " result span" .. (#undeclared == 1 and "" or "s") ..
      " (" .. undeclared[1] .. (#undeclared > 1 and ", …" or "") ..
      ") but paper.yml declares no build.results-file", lines)
  end

  if #problems > 0 then
    local name = PANDOC_STATE.input_files[1] or "the manuscript"
    for _, message in ipairs(problems) do
      io.stderr:write("[results] ERROR " .. name .. ", " .. message .. "\n")
    end
    -- os.exit rather than error(), which would follow the message with a
    -- Lua stack traceback that tells the author nothing.
    io.stderr:write("[results]        " .. #problems .. " result" .. (#problems == 1 and "" or "s") ..
      " could not be filled; the build stops rather than print a number it cannot trace\n")
    os.exit(5, true)
  end
  return doc
end
