--[[
  docx-tweaks.lua
  ---------------
  DOCX-only adjustments that cannot be expressed via pandoc's reference-doc
  style map alone:

    1. Co-author comments. An inline span with class `coauthor-comment`:

           [draft note text]{.coauthor-comment author="LF" date="2026-04-23"}

       becomes a highlighted OOXML run carrying the author and date, so
       annotations survive into the built DOCX and back out of Word.

    2. Style-map handling. A Div with class `style-<name>` is rewritten as a
       custom-style block so the DOCX reference-doc's paragraph style is
       applied. This is the author-level hook for "use the Title style here,
       use the Abstract style here" without authoring raw OOXML.

  Scope: AST-level, format-targeted (target: docx in pipeline.yml). No lexical
  audits, no cross-references, no citation rendering.

  Caption placement is not handled here. Pandoc 3 carries a table's caption as
  a first-class field and the DOCX writer honours it, so caption position is a
  property of the reference-doc's "Table Caption" style, not of the AST.
]]

local function xmlescape(str)
  return string.gsub(str, '[<>&"]', {
    ['&'] = '&amp;',
    ['<'] = '&lt;',
    ['>'] = '&gt;',
    ['"'] = '&quot;'
  })
end

-- ----------------------------------------------------------------------------
-- 1. Co-author comments.
--
-- A span with class `coauthor-comment` becomes a highlighted OOXML run
-- carrying the annotation, its author and its date. Highlighted text is used
-- rather than a w:commentReference triple because a comment reference is only
-- valid against a comments.xml part the reference-doc must already declare;
-- a highlighted run is valid in any DOCX and survives a Word round-trip.
-- ----------------------------------------------------------------------------

function Span(el)
  if not el.classes:includes("coauthor-comment") then return el end

  local author = el.attributes["author"] or "?"
  local date = el.attributes["date"] or ""
  local text = pandoc.utils.stringify(el.content)

  local annotation = string.format("[%s: %s (%s)]", author, text, date)
  return pandoc.RawInline("openxml",
    '<w:r><w:rPr><w:highlight w:val="yellow"/></w:rPr>' ..
    '<w:t xml:space="preserve">' .. xmlescape(annotation) .. '</w:t></w:r>'
  )
end

-- ----------------------------------------------------------------------------
-- 2. Style-map handling.
--
-- A Div with class `style-<name>` is rewritten with a custom-style attribute.
-- Pandoc's DOCX writer honours `custom-style` attrs on Divs and Spans.
-- ----------------------------------------------------------------------------

function Div(el)
  for _, cls in ipairs(el.classes) do
    if cls:sub(1, 6) == "style-" then
      local style_name = cls:sub(7)
      -- Capitalise first letter so "style-abstract" → "Abstract".
      style_name = style_name:sub(1, 1):upper() .. style_name:sub(2)
      el.attributes["custom-style"] = style_name
      return el
    end
  end
end
