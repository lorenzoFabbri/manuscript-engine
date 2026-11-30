--[[
  placement.lua
  -------------
  Put each table where the manuscript declares it. A table placeholder,

      ::: {#tbl:baseline}
      Baseline characteristics.
      :::

  names its table, tables/baseline.docx, a Word table made in R. The table's
  content is read from that file and set after the caption, so the DOCX and
  the PDF a co-author reads show every table in place, under the caption the
  manuscript gives it. The caption is left as the author wrote it, numbered by
  crossref-preprocess.lua; the content follows it, wrapped in a div of the
  class `table-file`, so the caption keeps its own paragraph style and the
  table its own.

  A placeholder whose file is not there yet is warned about, naming the file
  to add, and printed as its caption alone: a draft carries placeholders
  before the analysis has made its tables. Any other file for a placeholder,
  such as tables/baseline.xlsx, stops the build with exit 5, naming the file,
  whether or not the Word file is there too: a table is a Word file, a
  spreadsheet's cells would reach neither the DOCX nor the PDF, and of two
  files for one table only the author knows which is current.

  A path is read as pandoc reads an image's: relative to each folder of the
  resource path, which the driver sets to the folder main.md is in. The
  warnings are given once per build, in the DOCX's main pass and in the PDF.
]]

local function exists(path)
  local file = io.open(path, "rb")
  if file then file:close() end
  return file ~= nil
end

local function read(path)
  local file = io.open(path, "rb")
  if not file then return nil end
  local bytes = file:read("a")
  file:close()
  return bytes
end

-- The folder of the resource path that holds tables/<name>, or nil.
local function located(name)
  for _, dir in ipairs(PANDOC_STATE.resource_path) do
    local path = pandoc.path.join({ dir, "tables", name })
    if exists(path) then return path end
  end
  return nil
end

-- Every other file tables/<id>.<ext>, a dotfile excepted, by name.
local function others(id)
  local found = {}
  for _, dir in ipairs(PANDOC_STATE.resource_path) do
    local folder = pandoc.path.join({ dir, "tables" })
    local ok, names = pcall(pandoc.system.list_directory, folder)
    if ok then
      for _, name in ipairs(names) do
        local stem, ext = name:match("^(.+)%.([^.]+)$")
        if stem == id and ext ~= "docx" and name:sub(1, 1) ~= "." then
          table.insert(found, "tables/" .. name)
        end
      end
    end
  end
  table.sort(found)
  return found
end

-- Pandoc's Markdown reader keeps no source positions, so the placeholder is
-- found by its label as written.
local function line_of(label)
  local name = PANDOC_STATE.input_files[1]
  local file = name and io.open(name, "r")
  if not file then return "" end
  local n, pattern = 0, "#" .. label:gsub("%p", "%%%0") .. "[%s}]"
  for line in file:lines() do
    n = n + 1
    if line:find(pattern) then
      file:close()
      return "line " .. n .. ": "
    end
  end
  file:close()
  return ""
end

local missing, wrong = {}, {}

local function fill(blocks)
  local out = pandoc.Blocks({})
  for _, block in ipairs(blocks) do
    out:insert(block)
    local id = block.t == "Div" and block.identifier:match("^tbl:(.+)$")
    if id then
      local path, found = located(id .. ".docx"), others(id)
      if #found > 0 then
        table.insert(wrong, { label = block.identifier, files = found, id = id })
      elseif path then
        local content = pandoc.read(read(path), "docx").blocks
        out:insert(pandoc.Div(content, pandoc.Attr("", { "table-file" })))
      else
        table.insert(missing, { label = block.identifier, id = id })
      end
    end
  end
  return out
end

function Pandoc(doc)
  doc = doc:walk({ Blocks = fill })

  local name = PANDOC_STATE.input_files[1] or "the manuscript"
  if #wrong > 0 then
    for _, item in ipairs(wrong) do
      local what = #item.files == 1 and " is not a Word file" or " are not Word files"
      io.stderr:write("[tables] ERROR " .. name .. ", " .. line_of(item.label) ..
        table.concat(item.files, " and ") .. what .. "; {#" .. item.label ..
        "} reads tables/" .. item.id .. ".docx alone\n")
    end
    io.stderr:write("[tables]        Save each table from R as a Word document under that name," ..
      " and keep any other file for it outside tables/.\n")
    os.exit(5, true)
  end

  -- The DOCX is built in two passes over the whole document; the second
  -- keeps the supplement alone and says nothing the first has said.
  local second_pass = doc.meta["include-main"] == false
  if not second_pass then
    for _, item in ipairs(missing) do
      io.stderr:write("[tables] WARNING " .. name .. ", " .. line_of(item.label) ..
        "{#" .. item.label .. "} has no tables/" .. item.id ..
        ".docx yet, so only its caption is printed\n")
    end
  end
  return doc
end
