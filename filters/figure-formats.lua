--[[
  figure-formats.lua
  ------------------
  Show a figure supplied as PDF, EPS or TIFF through the PNG beside it.

  A journal may ask for a figure as EPS, PDF or TIFF, and the author keeps
  that file as the figure. Word may not display a PDF or an EPS, and Typst
  reads neither an EPS nor a TIFF, so the copies co-authors read would show
  nothing or the PDF would not build. When figures/<name>.png sits beside
  figures/<name>.<pdf|eps|tif|tiff>, the DOCX and the PDF show the PNG; the
  packager still sends the journal the format it asks for.

  Without a PNG beside it, the figure is warned about, naming the PNG to add,
  once per build. The DOCX keeps the original, which Word may still display.
  The PDF keeps a PDF, which Typst reads, and prints a line naming the PNG in
  place of an EPS or a TIFF, which Typst would stop on as an unknown image
  format.

  A path is read as image-files.lua reads it, which has already stopped the
  build on a file that is not there.
]]

local FORMATS = { pdf = true, eps = true, tif = true, tiff = true }
-- What Typst cannot read at all, so it never reaches it.
local UNREADABLE_BY_TYPST = { eps = true, tif = true, tiff = true }

local function decoded(src)
  return (src:gsub("%%(%x%x)", function(hex) return string.char(tonumber(hex, 16)) end))
end

local function exists(path)
  local file = io.open(path, "rb")
  if file then file:close() end
  return file ~= nil
end

local function found(src)
  local path = decoded(src)
  if pandoc.path.is_absolute(path) then return exists(path) end
  for _, dir in ipairs(PANDOC_STATE.resource_path) do
    if exists(pandoc.path.join({ dir, path })) then return true end
  end
  return false
end

local function line_of(src)
  local name = PANDOC_STATE.input_files[1]
  local file = name and io.open(name, "r")
  if not file then return "" end
  local n, lines = 0, {}
  for line in file:lines() do
    n = n + 1
    if line:find(src, 1, true) or line:find(decoded(src), 1, true) then
      table.insert(lines, n)
    end
  end
  file:close()
  if #lines == 0 then return "" end
  return (#lines == 1 and "line " or "lines ") .. table.concat(lines, ", ") .. ": "
end

local without_png, warned = {}, {}

function Image(img)
  local stem, ext = img.src:match("^(.*)%.(%a+)$")
  if not stem or not FORMATS[ext:lower()] then return nil end
  local png = stem .. ".png"
  if found(png) then
    img.src = png
    return img
  end
  if not warned[img.src] then
    warned[img.src] = true
    table.insert(without_png, { src = img.src, png = png })
  end
  if FORMAT:match("typst") and UNREADABLE_BY_TYPST[ext:lower()] then
    return pandoc.Emph({ pandoc.Str("[" .. decoded(img.src) .. " needs " ..
      decoded(png) .. " beside it to be shown here]") })
  end
  return nil
end

-- The DOCX is built in two passes over the whole document; the second keeps
-- the supplement alone and says nothing the first has said.
function Pandoc(doc)
  if doc.meta["include-main"] == false then return nil end
  local name = PANDOC_STATE.input_files[1] or "the manuscript"
  for _, item in ipairs(without_png) do
    io.stderr:write("[images] WARNING " .. name .. ", " .. line_of(item.src) ..
      decoded(item.src) .. " has no " .. decoded(item.png) .. " beside it; add one," ..
      " since Word may not display a PDF or an EPS and the PDF cannot show an EPS or a TIFF\n")
  end
  return nil
end
