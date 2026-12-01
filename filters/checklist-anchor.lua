--[[
  checklist-anchor.lua
  --------------------
  Give the blocks that answer a reporting-checklist item a stable anchor, so a
  filled-in checklist can cite a location in the manuscript that survives
  editing. Line numbers drift as prose changes; an attribute id does not.

  An author names the item with a `checklist-` class on a heading, a div, or a
  span at the start of a paragraph:

      # Introduction {.checklist-strobe-2}

      ::: {.checklist-prisma-23}
      Risk of bias in included studies...
      :::

  and the block comes out carrying the id `checklist-strobe-2`.

  Any instrument works — `checklist-consort-6a`, `checklist-arrive-10`,
  `checklist-strobe-mr-1` — because nothing here knows the list of standards.

  The `checklist-` prefix is required rather than inferred. A class like
  `col-md-6` or `column-2` has the same shape as `strobe-2`, and guessing would
  quietly attach an anchor to a layout class, or worse, replace an identifier
  the document depends on.

  Pandoc gives every heading an identifier derived from its text, and those
  drift as prose is edited, which is the whole reason this filter exists — so
  the anchor replaces one. What it will not replace is an identifier the rest
  of the pipeline resolves against: `sec:supp`, `tbl:…`, `fig:…`, `eq:…`,
  `lst:…`. Tag one of those and the anchor is skipped rather than breaking the
  document, and the build warns, naming the class, the label and the line, and
  how to anchor the block: wrap it in a div that carries the class.

  In a DOCX the anchor is a Word bookmark named after the class, which is what
  a checklist entry `#checklist-strobe-2` sends a reader to look up. From pandoc
  3.12 the DOCX writer starts every bookmark name with `_`, which hides it in
  Word, and replaces a name holding `-` or `:` with a hash, so the identifier
  alone no longer yields a bookmark a person can find. Under those writers the
  filter adds the named bookmark itself, as raw OpenXML. Earlier writers name
  the bookmark after the identifier verbatim, and a second one of the same name
  would be a duplicate.

  A class names one place. Word keeps only one of two bookmarks with the same
  name, so a class on two blocks would leave a checklist pointing at
  whichever Word kept; the build stops instead, naming the class and the
  lines that carry it.

  This filter only tags. Whether the checklist is complete, and whether the
  anchored text actually answers the item, are questions for a person.
]]

local CHECKLIST_CLASS = "^checklist%-.+"

local function find_checklist_class(classes)
  for _, cls in ipairs(classes) do
    if cls:match(CHECKLIST_CLASS) then
      return cls
    end
  end
  return nil
end

-- Identifiers the pipeline resolves against, which must survive untouched.
-- Listed rather than written as one pattern because Lua patterns have no
-- alternation, and a pattern that silently never matches would let the anchor
-- take an identifier the document depends on.
local RESERVED_PREFIXES = { "sec:", "tbl:", "fig:", "eq:", "lst:" }

local function is_reserved(identifier)
  if identifier == nil or identifier == "" then return false end
  for _, prefix in ipairs(RESERVED_PREFIXES) do
    if identifier:sub(1, #prefix) == prefix then return true end
  end
  return false
end

local WRITE_BOOKMARK = FORMAT == "docx" and PANDOC_VERSION >= { 3, 12 }

-- Word requires bookmark ids to be unique in the document. Pandoc numbers its
-- own upwards from single digits, one per identifier, so starting here keeps
-- the two series apart in any manuscript a person could write.
local next_bookmark_id = 1000000

--- Wrap a Header's inlines, or a Div's blocks, in a Word bookmark named `name`.
local function add_bookmark(el, name)
  if not WRITE_BOOKMARK then return end
  local id = tostring(next_bookmark_id)
  next_bookmark_id = next_bookmark_id + 1
  local start = '<w:bookmarkStart w:id="' .. id .. '" w:name="' .. name .. '"/>'
  local finish = '<w:bookmarkEnd w:id="' .. id .. '"/>'
  if el.t == "Header" then
    -- Inside the heading's paragraph, where pandoc puts its own, so Word's
    -- Go To lands on the heading.
    el.content:insert(1, pandoc.RawInline("openxml", start))
    el.content:insert(pandoc.RawInline("openxml", finish))
  else
    el.content:insert(1, pandoc.RawBlock("openxml", start))
    el.content:insert(pandoc.RawBlock("openxml", finish))
  end
end

-- Each class left without an anchor because its block's label is reserved,
-- with that label, in document order.
local skipped = {}

--- Attach the anchor, unless doing so would take an identifier the rest of the
--- pipeline needs.
local function anchor(el)
  local tag = find_checklist_class(el.classes)
  if tag == nil then return nil end
  if is_reserved(el.identifier) then
    table.insert(skipped, { class = tag, label = el.identifier })
    return nil
  end
  el.identifier = tag
  add_bookmark(el, tag)
  return el
end

--- The lines of the manuscript where a class is written, found by searching,
--- since pandoc's Markdown reader keeps no source positions.
local function lines_of(class)
  local lines = {}
  local name = PANDOC_STATE.input_files[1]
  local file = name and io.open(name, "r")
  if not file then return lines end
  local n = 0
  for line in file:lines() do
    n = n + 1
    local at = line:find("." .. class, 1, true)
    while at do
      if not line:sub(at + #class + 1, at + #class + 1):match("[%w_-]") then
        table.insert(lines, n)
        break
      end
      at = line:find("." .. class, at + 1, true)
    end
  end
  file:close()
  return lines
end

--- Stop the build when one checklist class tags two blocks.
local function check_unique(doc)
  local count, order = {}, {}
  local function note(class)
    if class == nil then return end
    if count[class] == nil then table.insert(order, class) end
    count[class] = (count[class] or 0) + 1
  end
  doc:walk({
    Header = function(el) note(find_checklist_class(el.classes)) end,
    Div = function(el) note(find_checklist_class(el.classes)) end,
    Para = function(el)
      local first = el.content[1]
      if first and first.t == "Span" then note(find_checklist_class(first.classes)) end
    end,
  })
  local twice = {}
  for _, class in ipairs(order) do
    if count[class] > 1 then table.insert(twice, class) end
  end
  if #twice == 0 then return nil end

  local name = PANDOC_STATE.input_files[1] or "the manuscript"
  for _, class in ipairs(twice) do
    local lines = lines_of(class)
    local where = #lines == 0 and "" or
      ((#lines == 1 and "line " or "lines ") .. table.concat(lines, ", ") .. ": ")
    io.stderr:write("[checklists] ERROR " .. name .. ", " .. where .. "." .. class .. " tags " ..
      count[class] .. " blocks, and Word keeps only one bookmark of a name\n")
  end
  io.stderr:write("[checklists]        Keep each class on the one block a checklist should send the reader to.\n")
  os.exit(5, true)
end

local function Para(el)
  -- A paragraph carries attributes through a bracketed span at its start,
  -- which is the only way to tag one in Markdown. The anchor is lifted onto a
  -- Div so it is a block-level target in every output format.
  if #el.content == 0 then return nil end
  local first = el.content[1]
  if first.t ~= "Span" then return nil end

  local tag = find_checklist_class(first.classes)
  if tag == nil then return nil end

  local div = pandoc.Div({ el }, pandoc.Attr(tag, {}, {}))
  add_bookmark(div, tag)
  return div
end

--- Warn about each class left without an anchor, once per build: the DOCX's
--- supplementary pass sees the same document as its main pass.
local function warn_skipped(doc)
  if doc.meta["include-main"] == false then return nil end
  local name = PANDOC_STATE.input_files[1] or "the manuscript"
  for _, item in ipairs(skipped) do
    local lines = lines_of(item.class)
    local where = #lines == 0 and "" or
      ((#lines == 1 and "line " or "lines ") .. table.concat(lines, ", ") .. ": ")
    io.stderr:write("[checklists] WARNING " .. name .. ", " .. where .. "." .. item.class ..
      " is on {#" .. item.label .. "}, a label cross-references need, so it gets no anchor;" ..
      " wrap the block in ::: {." .. item.class .. "} to anchor it\n")
  end
  return nil
end

return {
  { Pandoc = check_unique },
  {
    Header = function(el) return anchor(el) end,
    Div = function(el) return anchor(el) end,
    Para = Para,
  },
  { Pandoc = warn_skipped },
}
