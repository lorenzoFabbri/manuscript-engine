--[[
  docx-styles.lua
  ---------------
  Map a div onto a Word paragraph style, so a reference-doc can restyle a whole
  section without the source knowing anything about Word:

      ::: {.style-abstract}      → the "Abstract" style
      ::: {.style-body-text}     → the "Body Text" style

  The class after `style-` is the style name in kebab case, so a Word style
  whose name contains spaces is reachable.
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
  return el
end
