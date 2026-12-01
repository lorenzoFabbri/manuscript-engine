--[[
  numbering.lua
  -------------
  Record the number each cross-reference label printed, for build/numbering.tsv.

  A response to reviewers says "Figure 3 is now Figure 4", and the author
  needs to know which label each number belonged to in each build. This
  writes one line per labelled figure, table and equation, in document order,
  the label and what the document prints for it, separated by a tab:

      fig:balance	Figure 3
      tbl:sensitivity-supp	Table S1

  Two builds' files can then be compared line by line. A section label prints
  its heading's title rather than a number, and is not listed.

  Runs after pandoc-crossref, when every number is in place: in the bold label
  a caption opens with, which pandoc-crossref writes for a main figure and
  crossref-preprocess for a table or supplementary item, and in the tag of a
  numbered equation. crossref-preprocess clears the identifiers of the items
  it numbers and keeps each in a `data-orig-id` attribute, which is read
  here. The driver passes the file's path as `engine-numbering-out` to the
  main DOCX build alone.

  The same map of numbers to labels names the label for each number typed in
  the prose, which typed-numbers.lua recorded as `engine-typed-numbers`
  before the cross-references were resolved, and a warning says which label
  to write. It is given once per build: in the PDF, and in the main DOCX pass
  but not the supplementary one, which sees the same document.
]]

--- The bold label a caption opens with, "Figure 3", or nil.
local function caption_label(blocks)
  for _, block in ipairs(blocks) do
    if block.t == "Para" or block.t == "Plain" then
      local first = block.content[1]
      if first and first.t == "Strong" then
        return (pandoc.utils.stringify(first):gsub("%s+", " "):gsub("%.$", ""))
      end
      return nil
    end
  end
  return nil
end

local function label_of(el)
  local id = el.identifier ~= "" and el.identifier or el.attributes["data-orig-id"]
  if id and (id:match("^fig:") or id:match("^tbl:")) then return id end
  return nil
end

-- The label a typed number names, as "@tbl:x", or nil when no item of the
-- document prints that number.
local function suggestion(by_number, kind, numbers)
  local labels = {}
  for _, n in ipairs(numbers) do
    local label = by_number[(kind == "tbl" and "Table " or "Figure ") .. n]
    if label == nil then return nil end
    table.insert(labels, "@" .. label)
  end
  return table.concat(labels, " and ")
end

--- Warn about each number typed in the prose, which typed-numbers.lua found
--- before the cross-references were resolved, naming the label to write.
local function warn_typed(doc, by_number)
  local typed = doc.meta["engine-typed-numbers"]
  if typed == nil then return end
  local name = PANDOC_STATE.input_files[1] or "the manuscript"
  for _, item in ipairs(typed) do
    local phrase = pandoc.utils.stringify(item.phrase)
    local kind = pandoc.utils.stringify(item.kind)
    local numbers, lines = {}, pandoc.utils.stringify(item.lines)
    for n in pandoc.utils.stringify(item.numbers):gmatch("[^,]+") do table.insert(numbers, n) end
    local where = lines == "" and "" or
      ((lines:find(",") and "lines " or "line ") .. lines:gsub(",", ", ") .. ": ")
    local labels = suggestion(by_number, kind, numbers)
    local advice = labels and ("write " .. labels .. ", so the number follows the item if it moves")
      or ("if it means an item of this document, write its label, @" .. kind .. ":<label>")
    io.stderr:write("[references] WARNING " .. name .. ", " .. where .. "\"" .. phrase ..
      "\" is typed; " .. advice .. "\n")
  end
end

function Pandoc(doc)
  local out = doc.meta["engine-numbering-out"]
  -- The supplementary DOCX pass sees the whole document as the main pass
  -- does, and would repeat every warning.
  local warn = doc.meta["engine-typed-numbers"] ~= nil and doc.meta["include-main"] ~= false
  if out == nil and not warn then return nil end

  local rows, by_number = {}, {}
  local function record(label, printed)
    if label and printed then
      table.insert(rows, label .. "\t" .. printed .. "\n")
      by_number[printed] = by_number[printed] or label
    end
  end

  -- A panel figure holds its panels as figures whose captions are their
  -- letters alone, and a reference to a panel prints the figure's number
  -- followed by the letter, "Figure 2a".
  local function record_figure(el)
    local printed = caption_label(el.caption.long)
    record(label_of(el), printed)
    if not printed then return end
    for _, panel in ipairs(el.content) do
      if panel.t == "Figure" then
        local letter = pandoc.utils.stringify(panel.caption.long):match("^%(?(%w+)%)?$")
        record(label_of(panel), letter and (printed .. letter))
      end
    end
  end

  doc:walk({
    traverse = "topdown",
    Figure = record_figure,
    Table = function(el) record(label_of(el), caption_label(el.caption.long)) end,
    Div = function(el)
      if el.identifier:match("^tbl:") then record(el.identifier, caption_label(el.content)) end
    end,
    Span = function(el)
      if not el.identifier:match("^eq:") then return nil end
      local tag = pandoc.utils.stringify(el):match("%(([^()]+)%)}?%s*$")
      record(el.identifier, tag and ("Equation " .. tag))
    end,
  })

  if warn then warn_typed(doc, by_number) end
  if out ~= nil then
    local file = assert(io.open(pandoc.utils.stringify(out), "w"))
    file:write(table.concat(rows))
    file:close()
  end
  return nil
end
