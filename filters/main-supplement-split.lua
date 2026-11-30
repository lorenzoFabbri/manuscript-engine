--[[
  main-supplement-split.lua
  -------------------------
  Keep one half of the manuscript. Everything from the heading with id
  `sec:supp` onwards is supplementary material; everything before it is the
  main text.

      --metadata=include-supplement:false → the main text
      --metadata=include-main:false       → the supplement

  Runs last of the filters in pipeline.yml, so that numbering and
  cross-references have already seen the whole document and a reference from
  one half into the other resolves in both passes. Citations are rendered
  after it, by citeproc or zotero.lua, so each document's reference list holds
  the works cited in the half it keeps.

  Blocks are visited from the top down, in document order, and a div is kept
  when anything inside it is kept. Walking bottom-up would let a heading
  inside a div decide the fate of the div itself, and a wrapper holding both
  the last of the main text and the supplement boundary would then disappear
  from both documents at once.
]]

local include_supplement = true
local include_main = true

local function keep(blocks, state)
    local kept = pandoc.Blocks({})

    for _, block in ipairs(blocks) do
        if block.t == "Header" and block.identifier == "sec:supp" then
            state.in_supplement = true
        end

        local wanted = state.in_supplement and include_supplement
            or (not state.in_supplement and include_main)

        if block.t == "Div" and block.classes:includes("byline") then
            -- The affiliations, correspondence and ORCID lines that
            -- author-info-blocks wrote. Both documents carry the byline
            -- whose marks point into them, so both keep them.
            kept:insert(block)
        elseif block.t == "Div" then
            local was_empty = #block.content == 0
            local inner = keep(block.content, state)
            if #inner > 0 then
                block.content = inner
                kept:insert(block)
            elseif was_empty and block.identifier ~= "" and wanted then
                -- A div emptied here belonged to the half being dropped. A div
                -- the author wrote empty is a placeholder something else fills:
                -- `::: {#refs}` is where citeproc puts the bibliography, and
                -- citeproc runs after this filter, so it is still empty now.
                -- Dropping it sends the reference list to the end of the
                -- document. It belongs to whichever half it sits in, like any
                -- other block.
                kept:insert(block)
            end
        elseif wanted then
            kept:insert(block)
        end
    end

    return kept
end

function Pandoc(doc)
    if doc.meta["include-supplement"] ~= nil then
        include_supplement = doc.meta["include-supplement"]
    end
    if doc.meta["include-main"] ~= nil then
        include_main = doc.meta["include-main"]
    end

    doc.blocks = keep(doc.blocks, { in_supplement = false })
    return doc
end
