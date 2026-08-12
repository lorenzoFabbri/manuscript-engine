--[[
  main-supplement-split.lua
  ------------------------
  Controls which sections appear in the output based on the supplement
  boundary marker: a heading with id="sec:supp".

  Authoring convention:
      # Supplementary Material {#sec:supp}
      Supplementary content here...

  Everything before that heading is main manuscript; everything from
  the heading onwards is supplementary material.

  Control via metadata (passed on the pandoc command line):
    --metadata=include-supplement:false → output main manuscript only
    --metadata=include-main:false       → output supplementary material only

  This filter must run LAST in the pipeline so that all other filters
  (numbering, cross-references, citations) see the full document.
]]

local in_supp = false
local include_supplement = true
local include_main = true

function Meta(meta)
  if meta["include-supplement"] ~= nil then
    include_supplement = meta["include-supplement"]
  end
  if meta["include-main"] ~= nil then
    include_main = meta["include-main"]
  end
  return meta
end

function Header(el)
  if el.identifier == "sec:supp" then
    in_supp = true
  end
  if in_supp and not include_supplement then return {} end
  if (not in_supp) and not include_main then return {} end
  return el
end

function Block(el)
  if in_supp and not include_supplement then return {} end
  if (not in_supp) and not include_main then return {} end
  return el
end

return {{Meta = Meta}, {Header = Header, Block = Block}}
