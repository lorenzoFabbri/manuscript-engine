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
  document.

  In a DOCX the anchor is a Word bookmark named after the class, which is what
  a checklist entry `#checklist-strobe-2` sends a reader to look up. From pandoc
  3.12 the DOCX writer starts every bookmark name with `_`, which hides it in
  Word, and replaces a name holding `-` or `:` with a hash, so the identifier
  alone no longer yields a bookmark a person can find. Under those writers the
  filter adds the named bookmark itself, as raw OpenXML. Earlier writers name
  the bookmark after the identifier verbatim, and a second one of the same name
  would be a duplicate.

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

--- Attach the anchor, unless doing so would take an identifier the rest of the
--- pipeline needs.
local function anchor(el)
  local tag = find_checklist_class(el.classes)
  if tag == nil then return nil end
  if is_reserved(el.identifier) then return nil end
  el.identifier = tag
  add_bookmark(el, tag)
  return el
end

function Header(el) return anchor(el) end

function Div(el) return anchor(el) end

function Para(el)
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
