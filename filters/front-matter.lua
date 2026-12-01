--[[
  front-matter.lua
  ----------------
  Head the abstract a manuscript writes as a `::: {.style-abstract}` div, as
  the abstract given in paper.yml is headed, and print the keywords
  paper.yml lists after the abstract.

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

  Journals ask for the keywords on the title page, under the abstract, and
  the writers put paper.yml's `keywords` only into the document's
  properties. So a line "Keywords: a, b, c" closes the abstract: inside the
  first abstract div that holds anything, or at the end of the abstract
  given in paper.yml, so it takes the abstract's style in either writer.
  Without an abstract it opens the body, which author-info-blocks.lua, run
  after this filter, puts the byline above. An empty list prints nothing.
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

-- One keyword as inlines, keeping what the author wrote, such as a species
-- name in italics; a value YAML read as a number or a boolean, as text.
local function as_inlines(value)
  local kind = pandoc.utils.type(value)
  if kind == "Inlines" then return pandoc.Inlines(value) end
  if kind == "Blocks" then return pandoc.utils.blocks_to_inlines(value) end
  return pandoc.Inlines({ pandoc.Str(pandoc.utils.stringify(value)) })
end

-- The keywords line, or nil when paper.yml lists none. A single string is
-- one entry, printed as written.
local function keywords_line(meta)
  local value = meta.keywords
  if value == nil then return nil end
  local items = pandoc.utils.type(value) == "List" and value or { value }
  local line = pandoc.Inlines({ pandoc.Strong({ pandoc.Str("Keywords:") }) })
  local any = false
  for _, item in ipairs(items) do
    local inlines = as_inlines(item)
    if pandoc.utils.stringify(inlines) ~= "" then
      if any then line:insert(pandoc.Str(",")) end
      line:insert(pandoc.Space())
      line:extend(inlines)
      any = true
    end
  end
  return any and pandoc.Para(line) or nil
end

-- Adds the line at the end of the abstract given in paper.yml, if it holds
-- anything.
local function close_meta_abstract(meta, line)
  local abstract = meta.abstract
  if abstract == nil or pandoc.utils.stringify(abstract) == "" then return false end
  local kind = pandoc.utils.type(abstract)
  local blocks
  if kind == "Blocks" then
    blocks = pandoc.Blocks(abstract)
  else
    blocks = pandoc.Blocks({ pandoc.Para(as_inlines(abstract)) })
  end
  blocks:insert(line)
  meta.abstract = pandoc.MetaBlocks(blocks)
  return true
end

function Pandoc(doc)
  local title = abstract_title(doc.meta)
  local line = keywords_line(doc.meta)
  local placed = line == nil
  doc = doc:walk({
    traverse = "topdown",
    Div = function(div)
      if not placed and is_abstract(div) then
        div.content:insert(line)
        placed = true
        return div, false
      end
    end,
  })
  doc = doc:walk({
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
  if not placed and not close_meta_abstract(doc.meta, line) then
    doc.blocks:insert(1, line)
  end
  return doc
end
