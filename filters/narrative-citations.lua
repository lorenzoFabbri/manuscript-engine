--[[
  narrative-citations.lua
  -----------------------
  Stop the build on an in-text citation under a numeric style.

  `@key applied the idea` asks for the author's name in the sentence. An
  author-date style prints "Dickerman et al. (2020) applied the idea", but a
  numeric style's citation layout holds no names, so citeproc prints the number
  alone: "(2) applied the idea", a sentence with no subject, in the document a
  journal receives. Naming the author in the text is the author's job, in the
  form the journal uses, so this filter does not render names itself: it says
  where each such citation is and how to write it.

  The driver adds it, ahead of the citation filters, only when the style's CSL
  file declares citation-format="numeric", and passes the style's name as
  engine-numeric-style. Cross-references are resolved before it runs, so every
  citation left is a work in the bibliography.
]]

local style = "the citation style"
local keys, seen = {}, {}

local function lines_of(key)
  local lines = {}
  local name = PANDOC_STATE.input_files[1]
  local file = name and io.open(name, "r")
  if not file then return lines end
  local n = 0
  for line in file:lines() do
    n = n + 1
    -- A bracketed citation is not in-text, so brackets are dropped before the
    -- search, and a key ends at anything that cannot continue it. As in
    -- pandoc, punctuation continues a key only when a letter, digit or
    -- underscore follows it, so `@smith2020.` at the end of a sentence is
    -- the key smith2020.
    line = line:gsub("%b[]", "")
    local at = line:find("@" .. key, 1, true)
    while at do
      local after = line:sub(at + #key + 1, at + #key + 2)
      if not (after:match("^[%w_]") or after:match("^[:.#$%%&+?<>~/-][%w_]")) then
        table.insert(lines, n)
        break
      end
      at = line:find("@" .. key, at + 1, true)
    end
  end
  file:close()
  return lines
end

function Pandoc(doc)
  if doc.meta["engine-numeric-style"] ~= nil then
    style = pandoc.utils.stringify(doc.meta["engine-numeric-style"])
  end

  doc:walk({
    Cite = function(cite)
      for _, citation in ipairs(cite.citations) do
        if citation.mode == "AuthorInText" and not seen[citation.id] then
          seen[citation.id] = true
          table.insert(keys, citation.id)
        end
      end
    end,
  })
  if #keys == 0 then return nil end

  local name = PANDOC_STATE.input_files[1] or "the manuscript"
  for _, key in ipairs(keys) do
    local lines = lines_of(key)
    local where = #lines == 0 and "" or
      ((#lines == 1 and "line " or "lines ") .. table.concat(lines, ", ") .. ": ")
    io.stderr:write("[citations] ERROR " .. name .. ", " .. where .. "@" .. key ..
      " is an in-text citation, which " .. style .. " prints as its number alone\n")
  end
  io.stderr:write("[citations]        Write the author's name before a bracketed citation," ..
    " as in Dickerman et al. [@key],\n")
  io.stderr:write("[citations]        or bracket the key, [@key], where the sentence needs" ..
    " only the number.\n")
  -- os.exit rather than error(), which would follow the message with a Lua
  -- stack traceback that tells the author nothing.
  io.stderr:write("[citations]        " .. #keys .. " in-text citation" .. (#keys == 1 and "" or "s") ..
    " would print without an author; the build stops rather than write \"(2) applied\"\n")
  os.exit(5, true)
end
