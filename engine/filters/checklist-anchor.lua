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

--- Attach the anchor, unless doing so would take an identifier the rest of the
--- pipeline needs.
local function anchor(el)
  local tag = find_checklist_class(el.classes)
  if tag == nil then return nil end
  if is_reserved(el.identifier) then return nil end
  el.identifier = tag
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

  return pandoc.Div({ el }, pandoc.Attr(tag, {}, {}))
end
