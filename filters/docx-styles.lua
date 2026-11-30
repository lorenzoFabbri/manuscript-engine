--[[
  docx-styles.lua
  ---------------
  Map a div onto a Word paragraph style, so a reference-doc can restyle a whole
  section without the source knowing anything about Word:

      ::: {.style-abstract}      → the "Abstract" style
      ::: {.style-body-text}     → the "Body Text" style

  The class after `style-` is the style name in kebab case, so a Word style
  whose name contains spaces is reachable.

  It also gives a table placeholder the "Table Caption" style, puts a spacer
  paragraph between a table caption and a figure that follows it, and clears
  each figure's identifier; the comment above each part says why.
]]

local function style_name_from(class)
  local words = {}
  for word in class:sub(7):gmatch("[^-]+") do
    table.insert(words, word:sub(1, 1):upper() .. word:sub(2))
  end
  return table.concat(words, " ")
end

function Div(el)
  for _, cls in ipairs(el.classes) do
    if cls:sub(1, 6) == "style-" then
      el.attributes["custom-style"] = style_name_from(cls)
      return el
    end
  end
  -- A table placeholder is a caption and nothing else, so it takes Word's
  -- "Table Caption" style, as a figure's caption takes "Image Caption". Both
  -- are based on "Caption", so a reference-doc restyles the two together and
  -- Word can list tables as it lists figures.
  if el.identifier:match("^tbl:") and not el.attributes["custom-style"] then
    el.attributes["custom-style"] = "Table Caption"
  end
  return el
end

-- pandoc-crossref has numbered every figure by now, and nothing links to one,
-- so its identifier would only become a hidden bookmark, which the DOCX writer
-- puts between paragraphs. Word moves such a bookmark into the image's
-- paragraph when it saves, and pandoc's reader then reads the caption twice,
-- once as the image's and once as a paragraph of its own.
function Figure(el)
  el.identifier = ""
  return el
end

-- Pandoc's DOCX reader takes a caption paragraph that directly precedes an
-- image as that image's caption, so a table caption followed by a figure reads
-- back as the figure's caption and the figure's own is set loose; a co-author's
-- tracked changes, read with pandoc, would then be transcribed against the
-- wrong item. An empty paragraph one point high between the two keeps them
-- apart and is dropped on reading.
local SPACER ='<w:p><w:pPr><w:spacing w:before="0" w:after="0" ' ..
  'w:line="20" w:lineRule="exact"/></w:pPr></w:p>'

local function is_image(block)
  if block == nil then return false end
  if block.t == "Figure" then return true end
  return (block.t == "Para" or block.t == "Plain")
    and #block.content == 1 and block.content[1].t == "Image"
end

function Blocks(blocks)
  local out = pandoc.Blocks({})
  for i, block in ipairs(blocks) do
    out:insert(block)
    if block.t == "Div" and block.identifier:match("^tbl:")
      and is_image(blocks[i + 1]) then
      out:insert(pandoc.RawBlock("openxml", SPACER))
    end
  end
  return out
end
