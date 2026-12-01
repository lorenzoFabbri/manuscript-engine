--[[
  coauthor-comments.lua
  ---------------------
  Turn a note to a co-author into something that reads as a note in whatever
  is built. A note is the span's own text,

      [check the 2024 wave]{.coauthor-comment author="AL" date="2026-08-12"}

  or, given as `note`, a note about the manuscript's text the span holds:

      [the 2024 wave]{.coauthor-comment author="AL" note="check the codebook"}

  In a DOCX each note becomes a Word comment carrying the author and date the
  note gives, anchored where the note stands, or over the text the span holds,
  so co-authors reply to it in Word's own thread. A note that survived into
  the PDF looking like ordinary prose would be read as a claim by whoever is
  reviewing it, so there it is highlighted bracketed text, after the text the
  span holds, which is highlighted too.

  The note's own text is stringified, as it always was: a citation in it would
  otherwise reach citeproc and the reference list. The text a span holds is the
  manuscript's, and keeps its emphasis, maths and citations.
]]

local next_id = 0

-- Word reads w:date as an xsd:dateTime, which a bare date is not, so a date
-- is given midnight UTC. Any other form cannot be a w:date and is kept at the
-- end of the comment's text instead.
local function word_date(date)
  if date:match("^%d%d%d%d%-%d%d%-%d%d$") then return date .. "T00:00:00Z" end
  if date:match("^%d%d%d%d%-%d%d%-%d%dT%d%d:%d%d") then return date end
  return nil
end

local function docx_comment(author, date, text, anchored)
  local id = tostring(next_id)
  next_id = next_id + 1
  local attributes = { id = id, author = author or "" }
  local when = word_date(date)
  if when then
    attributes.date = when
  elseif date ~= "" then
    text = text .. " (" .. date .. ")"
  end
  local result = pandoc.Inlines({
    pandoc.Span(pandoc.Inlines(text), pandoc.Attr("", { "comment-start" }, attributes)),
  })
  result:extend(anchored)
  result:insert(pandoc.Span({}, pandoc.Attr("", { "comment-end" }, { id = id })))
  return result
end

function Span(el)
  if not el.classes:includes("coauthor-comment") then return nil end

  local author = el.attributes["author"]
  local date = el.attributes["date"] or ""
  local note = el.attributes["note"]
  local anchored = note and el.content or pandoc.Inlines({})
  local text = note or pandoc.utils.stringify(el.content)

  if FORMAT:match("docx") then
    return docx_comment(author, date, text, anchored)
  end

  -- A note without a date has nothing to put in parentheses, and one without
  -- an author is still marked as a note by the question mark.
  local annotation = string.format("[%s: %s%s]", author or "?", text,
    date ~= "" and (" (" .. date .. ")") or "")
  local result = pandoc.Inlines({})

  if FORMAT:match("typst") then
    if note then
      result:insert(pandoc.RawInline("typst", "#highlight(fill: yellow)["))
      result:extend(anchored)
      result:insert(pandoc.RawInline("typst", "]"))
      result:insert(pandoc.Space())
    end
    -- A string literal rather than markup, so nothing in the note is read as
    -- Typst syntax. Enumerating active characters cannot be got right: `@key`
    -- becomes a reference to a label that is not in the document and fails the
    -- build outright, and a note containing both `*` and `_` fails as an
    -- unclosed delimiter. Only the quote and the backslash need escaping here.
    result:insert(pandoc.RawInline("typst",
      '#highlight(fill: yellow)[#text("' ..
        annotation:gsub('([\\"])', '\\%1') .. '")]'
    ))
    return result
  end

  result:extend(anchored)
  if note then result:insert(pandoc.Space()) end
  result:insert(pandoc.Strong({ pandoc.Str(annotation) }))
  return result
end
