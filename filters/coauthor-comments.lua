--[[
  coauthor-comments.lua
  ---------------------
  Turn a note to a co-author into something that reads as a note in whatever
  is built:

      [check the 2024 wave]{.coauthor-comment author="AL" date="2026-08-12"}

  Runs for every format. A note that survived into the PDF looking like
  ordinary prose would be read as a claim by whoever is reviewing it, so each
  format gets a rendering that is unmistakably an annotation: a highlighted run
  in DOCX, and highlighted bracketed text in Typst.
]]

local function xmlescape(str)
  return string.gsub(str, '[<>&"]', {
    ['&'] = '&amp;',
    ['<'] = '&lt;',
    ['>'] = '&gt;',
    ['"'] = '&quot;'
  })
end

function Span(el)
  if not el.classes:includes("coauthor-comment") then return el end

  local author = el.attributes["author"] or "?"
  local date = el.attributes["date"] or ""
  local text = pandoc.utils.stringify(el.content)
  local annotation = string.format("[%s: %s (%s)]", author, text, date)

  if FORMAT:match("docx") then
    return pandoc.RawInline("openxml",
      '<w:r><w:rPr><w:highlight w:val="yellow"/></w:rPr>' ..
      '<w:t xml:space="preserve">' .. xmlescape(annotation) .. '</w:t></w:r>'
    )
  end

  if FORMAT:match("typst") then
    -- A string literal rather than markup, so nothing in the note is read as
    -- Typst syntax. Enumerating active characters cannot be got right: `@key`
    -- becomes a reference to a label that is not in the document and fails the
    -- build outright, and a note containing both `*` and `_` fails as an
    -- unclosed delimiter. Only the quote and the backslash need escaping here.
    return pandoc.RawInline("typst",
      '#highlight(fill: yellow)[#text("' ..
        annotation:gsub('([\\"])', '\\%1') .. '")]'
    )
  end

  return pandoc.Strong({ pandoc.Str(annotation) })
end
