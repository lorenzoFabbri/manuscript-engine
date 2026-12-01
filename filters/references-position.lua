--[[
  references-position.lua
  -----------------------
  Put the bibliography at the end of the main text when the manuscript does
  not say where it goes.

  `::: {#refs}` is where citeproc writes the reference list. Without one,
  citeproc appends the list to the end of whatever document it is given. In
  the main DOCX the supplement is already gone, so the list would close the
  main text; the PDF holds both halves, so there the list would follow the
  supplement, with no heading. This filter writes the heading and the div immediately before
  the supplement heading, or at the end of a document that has none, so both
  outputs place it alike. A manuscript with its own `{#refs}` div is left
  alone.

  Runs after pandoc-crossref, so a citation left in the document is a work in
  the bibliography, and only when there is one: a manuscript that cites
  nothing gets no empty References heading. The heading reads
  `reference-section-title` from paper.yml when that is set.
]]

function Pandoc(doc)
  local has_refs, cites = false, false
  doc:walk({
    Div = function(el)
      if el.identifier == "refs" then has_refs = true end
    end,
    Cite = function() cites = true end,
  })
  if has_refs or not cites then return nil end

  local title = "References"
  if doc.meta["reference-section-title"] ~= nil then
    title = pandoc.utils.stringify(doc.meta["reference-section-title"])
  end
  local refs = {
    pandoc.Header(1, title, pandoc.Attr("", { "unnumbered" })),
    pandoc.Div({}, pandoc.Attr("refs")),
  }

  -- The supplement heading is found at the top level or inside a div, as
  -- main-supplement-split finds it; the list goes into the same block list,
  -- just before it.
  local placed = false
  local function place(blocks)
    local out = pandoc.Blocks({})
    for _, block in ipairs(blocks) do
      if not placed and block.t == "Header" and block.identifier == "sec:supp" then
        out:extend(refs)
        placed = true
      elseif not placed and block.t == "Div" then
        block.content = place(block.content)
      end
      out:insert(block)
    end
    return out
  end

  doc.blocks = place(doc.blocks)
  if not placed then doc.blocks:extend(refs) end
  -- citeproc writes this setting as a heading over a list it places where
  -- no {#refs} div stands, as the supplement's is placed in the supplementary
  -- DOCX and in the PDF. The main text's list has its heading here, and the
  -- supplement's closes it without one, as it does without the setting.
  doc.meta["reference-section-title"] = nil
  return doc
end
