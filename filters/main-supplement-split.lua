--[[
  main-supplement-split.lua
  -------------------------
  Keep one half of the manuscript. Everything from the heading with id
  `sec:supp` onwards is supplementary material; everything before it is the
  main text.

      --metadata=include-supplement:false → the main text
      --metadata=include-main:false       → the supplement

  Runs last, so that numbering, cross-references and citations have already
  seen the whole document and a reference from one half into the other
  resolves in both passes.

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

        if block.t == "Div" then
            local inner = keep(block.content, state)
            if #inner > 0 then
                block.content = inner
                kept:insert(block)
            end
        else
            local wanted = state.in_supplement and include_supplement
                or (not state.in_supplement and include_main)
            if wanted then kept:insert(block) end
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
