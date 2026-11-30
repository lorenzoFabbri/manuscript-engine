--[[
  image-files.lua
  ---------------
  Stop the build on an image whose file is not there.

  Pandoc's DOCX writer replaces an image it cannot read with its description
  and only warns, so a figure whose file was renamed or never copied reaches
  the journal as a caption with no picture. Typst stops on the same image,
  naming a line of the intermediate .typ rather than of the manuscript. So
  every image in the document, a figure, an image set in the text or one
  nested in a div, is looked up here first, in every build, and each that is
  missing is named with its line in main.md.

  A path is read as pandoc reads it: relative to each folder of the resource
  path, which the driver sets to the folder main.md is in, or as written when
  it is absolute.
]]

local missing, seen = {}, {}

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

-- Pandoc's Markdown reader keeps no source positions, so the path is
-- searched for as written.
local function lines_of(src)
  local lines = {}
  local name = PANDOC_STATE.input_files[1]
  local file = name and io.open(name, "r")
  if not file then return lines end
  local n = 0
  for line in file:lines() do
    n = n + 1
    if line:find(src, 1, true) then table.insert(lines, n) end
  end
  file:close()
  return lines
end

function Pandoc(doc)
  doc:walk({
    Image = function(img)
      if img.src:match("^%a[%w+.-]*:") then return nil end
      if not seen[img.src] and not found(img.src) then
        seen[img.src] = true
        table.insert(missing, img.src)
      end
    end,
  })
  if #missing == 0 then return nil end

  local name = PANDOC_STATE.input_files[1] or "the manuscript"
  for _, src in ipairs(missing) do
    local lines = lines_of(src)
    local where = #lines == 0 and "" or
      ((#lines == 1 and "line " or "lines ") .. table.concat(lines, ", ") .. ": ")
    io.stderr:write("[images] ERROR " .. name .. ", " .. where .. "no file at " .. src .. "\n")
  end
  io.stderr:write("[images]        A path is read from the folder main.md is in. Correct it, or add the file;" ..
    " the build stops rather than print a caption with no picture.\n")
  os.exit(5, true)
end
