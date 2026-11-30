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
  main DOCX build alone; without it the filter does nothing.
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

function Pandoc(doc)
  local out = doc.meta["engine-numbering-out"]
  if out == nil then return nil end

  local rows = {}
  local function record(label, printed)
    if label and printed then table.insert(rows, label .. "\t" .. printed .. "\n") end
  end

  doc:walk({
    traverse = "topdown",
    Figure = function(el) record(label_of(el), caption_label(el.caption.long)) end,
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

  local file = assert(io.open(pandoc.utils.stringify(out), "w"))
  file:write(table.concat(rows))
  file:close()
  return nil
end
