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
  path, which the driver sets to the folder main.md is in. An absolute path
  stops the build: Typst reads one from the top of the document's folder, so
  the PDF cannot show the image, and a co-author's machine has no file there.

  An image given by an address, `https://…`, stops the build too. Pandoc
  would download it while writing the DOCX, and a build reaches nothing
  beyond the machine. A `data:` URI carries its image inside the manuscript
  and is left alone.
]]

local missing, remote, absolute, seen = {}, {}, {}, {}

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
      if seen[img.src] then return nil end
      seen[img.src] = true
      local scheme = img.src:match("^(%a[%w+.-]*):")
      if scheme and scheme:lower() == "data" then return nil end
      if scheme and #scheme > 1 then
        table.insert(remote, img.src)
      elseif pandoc.path.is_absolute(decoded(img.src)) then
        table.insert(absolute, img.src)
      elseif not found(img.src) then
        table.insert(missing, img.src)
      end
    end,
  })
  if #missing == 0 and #remote == 0 and #absolute == 0 then return nil end

  local name = PANDOC_STATE.input_files[1] or "the manuscript"
  local function report(src, what)
    local lines = lines_of(src)
    local where = #lines == 0 and "" or
      ((#lines == 1 and "line " or "lines ") .. table.concat(lines, ", ") .. ": ")
    io.stderr:write("[images] ERROR " .. name .. ", " .. where .. what .. "\n")
  end
  for _, src in ipairs(missing) do report(src, "no file at " .. src) end
  for _, src in ipairs(remote) do
    report(src, src .. " is an address, which the build would have to download")
  end
  for _, src in ipairs(absolute) do
    report(src, src .. " is an absolute path, which the PDF cannot read and a co-author's machine does not have")
  end
  if #missing > 0 then
    io.stderr:write("[images]        A path is read from the folder main.md is in. Correct it, or add the file;" ..
      " the build stops rather than print a caption with no picture.\n")
  end
  if #remote > 0 then
    io.stderr:write("[images]        A build reaches nothing beyond this machine. Save the image in the" ..
      " document's folder, in figures/, and give its path.\n")
  end
  if #absolute > 0 then
    io.stderr:write("[images]        Keep the image in the document's folder, in figures/, and give its path" ..
      " from the folder main.md is in, such as figures/flow.png.\n")
  end
  os.exit(5, true)
end
