--[[
  checklist-anchor.lua
  --------------------
  Emit stable line-anchor attributes on headings and key paragraphs so that
  manuscript/checklists/<standard>.md can reference main.md by anchor rather
  than fragile line numbers.

  Recognised standards (per .claude/rules/reporting.md):
    STROBE, RECORD, PRISMA 2020, TRIPOD+AI.

  Convention. An author tags a heading or paragraph with a pandoc-attr class
  that names the checklist item:

      # Introduction {.strobe-2}

      ::: {.prisma-23}
      Risk of bias in included studies...
      :::

  This filter rewrites the AST so the Block carries a stable `id` of the form
  `checklist-<standard>-<item>`. Downstream (at /submit time) the checklist-
  verifier reads the produced DOCX/HTML/Typst output and confirms each item
  in manuscript/checklists/<standard>.md points at an existing anchor.

  Scope (per plan §9):
    AST-level tagging only. This filter does NOT check checklist completeness,
    does NOT match anchor text to item content, does NOT fail a build. All
    that is /submit's job. The filter exists to make the anchor *stable*
    across edits to the prose — line numbers drift; attribute IDs do not.

  Supported class prefixes (mirror reporting.md's track-to-standard map):
    strobe-    → STROBE 22 items (strobe-1a, strobe-1b, strobe-2 … strobe-22)
    record-    → RECORD extension (record-1, record-2 … record-13)
    prisma-    → PRISMA 2020 main + abstract (prisma-1 … prisma-27)
    tripod-    → TRIPOD+AI (tripod-1 … tripod-27)

  A class not in that prefix set is left untouched.

  This filter is a stub: it implements the tagging rule above and no more.
  Extending to PRISMA-NMA / PRISMA-DTA / PRISMA-harms is a new class prefix
  and an update to this filter, per `.claude/rules/reporting.md`.
]]

local RECOGNISED_PREFIXES = { "strobe-", "record-", "prisma-", "tripod-" }

local function find_checklist_class(classes)
  for _, cls in ipairs(classes) do
    for _, prefix in ipairs(RECOGNISED_PREFIXES) do
      if cls:sub(1, #prefix) == prefix then
        return cls
      end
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
