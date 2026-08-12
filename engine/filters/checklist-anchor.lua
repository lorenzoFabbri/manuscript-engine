--[[
  checklist-anchor.lua
  --------------------
  Give the blocks that answer a reporting-checklist item a stable anchor, so a
  filled-in checklist can cite a location in the manuscript that survives
  editing. Line numbers drift as prose changes; an attribute id does not.

  An author names the item with a class on a heading or a div:

      # Introduction {.strobe-2}

      ::: {.prisma-23}
      Risk of bias in included studies...
      :::

  and the block comes out carrying the id `checklist-strobe-2`, which the
  checklist in checklists/ can then point at.

  Any standard works: `strobe-2`, `consort-6a`, `prisma-23`, `tripod-27`,
  `arrive-10`, `remark-4`. A class counts as a checklist item when it reads as
  a name followed by an item number, so nothing has to be registered here
  first. Any other class is left alone.

  This filter only tags. Whether the checklist is complete, and whether the
  anchored text actually answers the item, are questions for a person.
]]

-- A checklist class is a standard's name followed by an item number:
-- strobe-2, record-6, prisma-23, tripod-27, consort-6a, strobe-mr-1. The
-- shape is what identifies it, not a list of standards, so an instrument this
-- filter has never heard of works the same as one it has.
--
-- Requiring the item to begin with a digit is what separates `strobe-2` from
-- an ordinary styling class like `style-abstract`.
local CHECKLIST_CLASS = "^([%a][%w+-]*)-(%d[%w]*)$"

local function find_checklist_class(classes)
  for _, cls in ipairs(classes) do
    if cls:match(CHECKLIST_CLASS) then
      return cls
    end
  end
  return nil
end

local function anchor_id_for(cls)
  -- cls is e.g. "strobe-1a"; anchor is "checklist-strobe-1a"
  return "checklist-" .. cls
end

-- Anchor precedence:
--   1. A checklist class on a Header/Div overrides the pandoc-auto-generated
--      identifier with a stable `checklist-<standard>-<item>` anchor. This is
--      deliberate — auto-ids (e.g., `introduction`) are not stable as prose
--      edits; the checklist anchor is the contract.
--   2. An identifier that *already* starts with `checklist-` is preserved.
--   3. Blocks without a checklist class are untouched.
function Header(el)
  local tag = find_checklist_class(el.classes)
  if tag ~= nil then
    if not (el.identifier and el.identifier:sub(1, 10) == "checklist-") then
      el.identifier = anchor_id_for(tag)
    end
    return el
  end
end

function Div(el)
  local tag = find_checklist_class(el.classes)
  if tag ~= nil then
    if not (el.identifier and el.identifier:sub(1, 10) == "checklist-") then
      el.identifier = anchor_id_for(tag)
    end
    return el
  end
end

function Para(el)
  -- Paragraphs carry attributes via bracketed-span wrappers in Markdown,
  -- which Pandoc parses as Span at the inline level. A tagged Span at the
  -- start of a Para propagates its anchor to the Para itself.
  if #el.content == 0 then return el end
  local first = el.content[1]
  if first.t ~= "Span" then return el end

  local tag = find_checklist_class(first.classes)
  if tag == nil then return el end

  -- Wrap the Para in a Div so the anchor is block-level (headings and Divs
  -- are the reliable anchor targets in all three output formats).
  local new_id = anchor_id_for(tag)
  local div_classes = { tag }
  return pandoc.Div({ el }, pandoc.Attr(new_id, div_classes, {}))
end
