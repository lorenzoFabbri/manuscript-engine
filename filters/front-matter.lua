--[[
  front-matter.lua
  ----------------
  Head the abstract a manuscript writes as a `::: {.style-abstract}` div, as
  the abstract given in paper.yml is headed.

  The DOCX writer heads an abstract given in paper.yml with `abstract-title`,
  or with the word for "Abstract" in the document's `lang`, in Word's
  "Abstract Title" style, and the Typst theme prints the same heading. An
  abstract written in main.md is a div of the manuscript's text, which
  neither writer heads, so the heading is written here: in the DOCX as a
  paragraph in "Abstract Title", in the PDF as a bold line, as the theme
  sets the other. It is a paragraph rather than a heading, so it takes no
  section number, joins no table of contents and is not a section a
  cross-reference could name. A heading the author wrote directly before the
  div is taken as the abstract's own, and none is added; nor is one over an
  empty div.
]]

-- The heading for the abstract: abstract-title from paper.yml, or the word
-- pandoc's writers print for the document's language. Pandoc keeps those
-- words in its translations and gives them to a writer's template, never to
-- a filter, so the Typst writer is asked for the word with a template of
-- that variable alone.
local function abstract_title(meta)
  local title = meta["abstract-title"]
  if title ~= nil and pandoc.utils.stringify(title) ~= "" then
    if pandoc.utils.type(title) == "Inlines" then return pandoc.Inlines(title) end
    return pandoc.Inlines({ pandoc.Str(pandoc.utils.stringify(title)) })
  end
  local probe = pandoc.Pandoc({}, {
    lang = meta.lang,
    abstract = pandoc.MetaBlocks({ pandoc.Plain({ pandoc.Str("x") }) }),
  })
  local word = pandoc.write(probe, "typst", {
    template = pandoc.template.compile("$abstract-title$"),
  })
  word = word:gsub("^%s+", ""):gsub("%s+$", "")
  return pandoc.Inlines({ pandoc.Str(word ~= "" and word or "Abstract") })
end

local function heading(title)
  if FORMAT:match("docx") then
    return pandoc.Div({ pandoc.Para(title) },
      pandoc.Attr("", {}, { ["custom-style"] = "Abstract Title" }))
  end
  return pandoc.Para({ pandoc.Strong(title) })
end

-- An empty div is an abstract not written yet, as in a paper just cloned,
-- and is no more headed than an empty abstract in paper.yml is.
local function is_abstract(block)
  return block.t == "Div" and block.classes:includes("style-abstract")
    and #block.content > 0
end

function Pandoc(doc)
  local title = abstract_title(doc.meta)
  return doc:walk({
    Blocks = function(blocks)
      local out = pandoc.Blocks({})
      for _, block in ipairs(blocks) do
        if is_abstract(block) and (#out == 0 or out[#out].t ~= "Header") then
          out:insert(heading(title))
        end
        out:insert(block)
      end
      return out
    end,
  })
end
