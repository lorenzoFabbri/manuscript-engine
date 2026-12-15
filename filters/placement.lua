--[[
  placement.lua
  -------------
  Put each table and figure where the document being built wants it.

  A table placeholder,

      ::: {#tbl:baseline}
      Baseline characteristics.
      :::

  names its table, tables/baseline.docx, a Word table made in R. The table's
  content is read from that file and set after the caption, wrapped in a div
  of the class `table-file`, so the caption keeps its own paragraph style and
  the table its own. The caption is left as the author wrote it, numbered by
  crossref-preprocess.lua.

  The DOCX and the PDF a co-author reads show every table and every figure in
  place. The manuscript a journal receives may want them elsewhere, and
  `make submit` asks the driver for that form, which reaches this filter as
  engine-placement-tables and engine-placement-figures, each one of:

      inline    in place, as a co-author reads them
      end       tables at the end, after the references, each on a page of
                its own with its caption, a landscape page for a table in a
                .landscape div; for figures, the legends at the
                end, after any tables, and the images left to their files
      separate  the caption alone in place, the table left to its file; for
                figures, the legend alone in place, the image left to its file

  Each half of the document takes the form on its own: the main text's end
  is just before the supplement heading, and the supplement's tables follow
  the supplement's references. Where a half has no reference
  list, an empty {#refs} div is written before what is moved there, so the
  list citeproc writes still comes first. Only a figure with a {#fig:...}
  label is numbered and packaged, so an unlabelled figure stays where it is.
  A panel figure is one figure, whose legend is its caption.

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

local PAGE_BREAK = pandoc.RawBlock("openxml", '<w:p><w:r><w:br w:type="page"/></w:r></w:p>')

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
local tables_form, figures_form = "inline", "inline"

local function fill(blocks)
  local out = pandoc.Blocks({})
  for _, block in ipairs(blocks) do
    out:insert(block)
    local id = block.t == "Div" and block.identifier:match("^tbl:(.+)$")
    if id then
      local path, found = located(id .. ".docx"), others(id)
      if #found > 0 then
        table.insert(wrong, { label = block.identifier, files = found, id = id })
      elseif not path then
        table.insert(missing, { label = block.identifier, id = id })
      elseif tables_form ~= "separate" then
        local content = pandoc.read(read(path), "docx").blocks
        out:insert(pandoc.Div(content, pandoc.Attr("", { "table-file" })))
      end
    end
  end
  return out
end

-- The panels of each panel figure, by label. pandoc-crossref makes a panel
-- figure a figure holding its panels as figures of their own, lettered a,
-- b, …; the panel figure's caption is the legend, and its panels go with it.
local panels = {}

-- A figure the manuscript numbers: pandoc-crossref keeps a main figure's
-- label, and crossref-preprocess moves a supplementary one's aside. A panel
-- is not one.
local function label_of(figure)
  local id = figure.identifier ~= "" and figure.identifier
    or figure.attributes["data-orig-id"] or ""
  return id:match("^fig:") and not panels[id] and id or nil
end

local function find_panels(doc)
  doc:walk({
    Figure = function(figure)
      if not label_of(figure) then return end
      figure.content:walk({
        Figure = function(panel)
          local id = label_of(panel)
          if id then panels[id] = true end
        end,
      })
    end,
  })
end

-- A figure's legend is its caption as the author wrote it, numbered, in
-- Word's caption style for figures.
local function legend(figure)
  return pandoc.Div(figure.caption.long, pandoc.Attr("", {}, { ["custom-style"] = "Image Caption" }))
end

--- Arrange tables and figures in the forms asked for, in each half.
local function arrange(doc)
  if tables_form ~= "end" and figures_form == "inline" then return doc end
  find_panels(doc)

  -- Which half each item and each reference list is in, in document order.
  -- Header and the items are block elements, so one walk meets them in the
  -- order they are written, however deep a div holds them.
  local order, refs = {}, {}
  local half = "main"
  doc = doc:walk({
    Header = function(h)
      if h.identifier == "sec:supp" then half = "supplement" end
    end,
    Div = function(d)
      if d.identifier == "refs" then
        refs[half] = true
      elseif d.identifier:match("^tbl:") then
        table.insert(order, { label = d.identifier, half = half, kind = "table" })
      end
    end,
    Figure = function(f)
      local label = label_of(f)
      if label then table.insert(order, { label = label, half = half, kind = "figure" }) end
    end,
  })

  -- A table moved out of a landscape div is set on a landscape page at the
  -- end too, and landscape.lua drops the div it leaves empty.
  local landscape = {}
  doc:walk({
    Div = function(d)
      if d.classes:includes("landscape") then
        d.content:walk({
          Div = function(t)
            if t.identifier:match("^tbl:") then landscape[t.identifier] = true end
          end,
        })
      end
    end,
  })

  -- Take out what moves, keeping each table's caption with its content, and
  -- leave a separate figure's legend where the figure was.
  local moved = {}
  doc = doc:walk({
    Blocks = function(blocks)
      local out, i = pandoc.Blocks({}), 1
      while i <= #blocks do
        local block = blocks[i]
        if tables_form == "end" and block.t == "Div" and block.identifier:match("^tbl:") then
          local item = pandoc.Blocks({ block })
          local nxt = blocks[i + 1]
          if nxt and nxt.t == "Div" and nxt.classes:includes("table-file") then
            item:insert(nxt)
            i = i + 1
          end
          moved[block.identifier] = item
        elseif block.t == "Figure" and label_of(block) and figures_form ~= "inline" then
          if figures_form == "end" then
            moved[label_of(block)] = pandoc.Blocks({ legend(block) })
          else
            out:insert(legend(block))
          end
        else
          out:insert(block)
        end
        i = i + 1
      end
      return out
    end,
  })

  local function ending(which)
    local out = pandoc.Blocks({})
    if tables_form == "end" then
      for _, item in ipairs(order) do
        if item.half == which and item.kind == "table" and moved[item.label] then
          if landscape[item.label] then
            -- The section break before a landscape page starts a new page.
            out:insert(pandoc.Div(moved[item.label], pandoc.Attr("", { "landscape" })))
          else
            out:insert(PAGE_BREAK)
            out:extend(moved[item.label])
          end
        end
      end
    end
    if figures_form == "end" then
      local legends = pandoc.Blocks({})
      for _, item in ipairs(order) do
        if item.half == which and item.kind == "figure" and moved[item.label] then
          legends:extend(moved[item.label])
        end
      end
      if #legends > 0 then
        out:insert(PAGE_BREAK)
        out:extend(legends)
      end
    end
    return out
  end
  local endings = { main = ending("main"), supplement = ending("supplement") }

  -- At the end of each half, which is after its reference list: the main
  -- text's before the supplement heading, the supplement's at the end of
  -- the document. A half without a reference list gets an empty {#refs}
  -- div first, so citeproc's list does not follow what was moved.
  local function with_refs(which)
    local out = pandoc.Blocks({})
    if #endings[which] == 0 then return out end
    if not refs[which] then out:insert(pandoc.Div({}, pandoc.Attr("refs"))) end
    out:extend(endings[which])
    return out
  end
  local placed = false
  doc = doc:walk({
    Blocks = function(blocks)
      local out = pandoc.Blocks({})
      for _, block in ipairs(blocks) do
        if block.t == "Header" and block.identifier == "sec:supp" then
          out:extend(with_refs("main"))
          placed = true
        end
        out:insert(block)
      end
      return out
    end,
  })
  if not placed then doc.blocks:extend(with_refs("main")) end
  doc.blocks:extend(with_refs("supplement"))
  return doc
end

function Pandoc(doc)
  if FORMAT:match("docx") then
    for key, value in pairs({
      ["engine-placement-tables"] = "tables",
      ["engine-placement-figures"] = "figures",
    }) do
      local form = doc.meta[key] and pandoc.utils.stringify(doc.meta[key])
      if form and form ~= "" then
        if value == "tables" then tables_form = form else figures_form = form end
      end
    end
  end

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
  return arrange(doc)
end
