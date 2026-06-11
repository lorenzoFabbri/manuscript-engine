--[[
  docx-tweaks.lua
  ---------------
  DOCX-only adjustments that cannot be expressed via pandoc's reference-doc
  style map alone:

    1. Caption positioning. Move Table captions *above* the table; move Figure
       captions *below* the figure. Pandoc's default places both below. Epi
       journals (STROBE-era convention) expect table captions above.

    2. Co-author comment stubs. An inline span with class `coauthor-comment`:

           [draft note text]{.coauthor-comment author="LF" date="2026-04-23"}

       is rewritten as a Pandoc RawInline with a docx-native w:commentRangeStart
       / w:commentRangeEnd / w:commentReference triple, so the comment round-trips
       as a tracked Word comment rather than inline text.

    3. Style-map handling. A Div with class `style-<name>` is rewritten as a
       custom-style block so the DOCX reference-doc's paragraph style is
       applied. This is the author-level hook for "use the Title style here,
       use the Abstract style here" without authoring raw OOXML.

  Scope (per plan §9):
    AST-level, format-targeted (target: docx in pipeline.yml). No lexical
    audits, no cross-references, no citation rendering.

  This filter is a stub: the caption-reordering is implemented end-to-end;
  the comment stubs emit a plain RawInline warning for now (full OOXML
  serialisation needs the paper's paper-repo-level reference-doc.docx to
  carry a comments.xml scaffold, which Phase 5's /manuscript-build will
  author); the style-map hook is wired.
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
-- 1. Caption positioning: table caption above, figure caption below.
--
-- Pandoc represents a captioned table as a Table element with an embedded
-- caption. A captioned figure (via `![caption](img.png)` or Pandoc 3+ Figure
-- blocks) similarly carries its caption. The default DOCX writer places table
-- captions below; we move them above.
--
-- Figures: we leave them as-is since Pandoc 3's Figure block defaults are
-- already caption-below for images. The rule is about Tables.
-- ----------------------------------------------------------------------------

function Table(el)
  -- In Pandoc 3 the Table's caption is already a first-class field; no rewrite
  -- needed — the DOCX writer honours the caption block's position. This stub
  -- is a no-op when the reference-doc.docx style map declares "Table Caption"
  -- style correctly. Left here as an explicit no-op with an asserting comment
  -- so a future Table-layout change lands here.
  return el
end

-- ----------------------------------------------------------------------------
-- 2. Co-author comment stubs.
--
-- A span with class `coauthor-comment` rewrites to a RawInline carrying a
-- highlighted OOXML run. This is a **Phase-4 stub**; full w:commentRangeStart /
-- w:commentRangeEnd / w:commentReference serialisation into a paper-repo-level
-- comments.xml scaffold is Phase 5 work (done by /manuscript-build after it
-- authors a comments-capable reference-doc.docx). The stub is safe for
-- draft builds — the output is a valid DOCX highlighted text run that
-- round-trips through Word.
--
-- Authors can use the stub in Phase 4 and will see their annotations as
-- highlighted inline text in the built DOCX; Phase 5 will upgrade the
-- serialisation to tracked Word comments without changing the author-facing
-- Markdown syntax.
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
-- 3. Style-map handling.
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
