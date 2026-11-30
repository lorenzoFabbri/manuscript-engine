--[[
  citeproc-parts.lua
  ------------------
  Render the PDF's citations as the two DOCX files render theirs: the main
  text and the supplement each numbered from 1, each with its own reference
  list.

  The DOCX build splits the manuscript before citeproc runs, so each file's
  citations are numbered within it and its reference list holds the works it
  cites. The PDF holds both halves in one document, and citeproc run over the
  whole of it would carry the main text's numbering into the supplement and
  put the supplement's works in the main text's list. So the driver adds this
  filter in place of --citeproc for the PDF: it cuts the document where
  main-supplement-split cuts it, runs citeproc on each half, and joins the
  halves again. A document without a supplement is processed whole.

  The supplement's list goes where citeproc puts it in the supplementary DOCX,
  at the end, since the supplement has no `{#refs}` div of its own.
]]

local MARKER = "sec:supp"

local function has_marker(blocks)
  local found = false
  pandoc.Blocks(blocks):walk({
    Header = function(h) found = found or h.identifier == MARKER end,
  })
  return found
end

-- One half of the blocks, cut at the marker as main-supplement-split cuts
-- them: from the top down, a div kept in whichever halves hold any of its
-- content, and a div the author wrote empty, such as `{#refs}`, kept in the
-- half it sits in. Divs are copied, since both halves are cut from one tree.
local function half(blocks, supplement, state)
  local kept = pandoc.Blocks({})
  for _, block in ipairs(blocks) do
    if block.t == "Header" and block.identifier == MARKER then
      state.in_supplement = true
    end
    local wanted = state.in_supplement == supplement
    if block.t == "Div" then
      local inner = half(block.content, supplement, state)
      if #inner > 0 or (#block.content == 0 and block.identifier ~= "" and wanted) then
        local copy = block:clone()
        copy.content = inner
        kept:insert(copy)
      end
    elseif wanted then
      kept:insert(block)
    end
  end
  return kept
end

-- citeproc fills each citation's text and leaves it a citation. The Typst
-- writer would write that as a Typst citation, @key, which Typst cannot
-- resolve without a bibliography of its own, as it writes every citation
-- when --citeproc is not given; so each is replaced by the text citeproc
-- wrote for it.
local function rendered(doc)
  return pandoc.utils.citeproc(doc):walk({
    Cite = function(cite) return cite.content end,
  })
end

function Pandoc(doc)
  if not has_marker(doc.blocks) then return rendered(doc) end
  local main = rendered(pandoc.Pandoc(half(doc.blocks, false, { in_supplement = false }), doc.meta))
  local supplement = rendered(pandoc.Pandoc(half(doc.blocks, true, { in_supplement = false }), doc.meta))
  main.blocks:extend(supplement.blocks)
  return main
end
