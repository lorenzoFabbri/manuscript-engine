--[[
  typed-numbers.lua
  -----------------
  Find a figure or table number typed into the prose, such as "Table 3",
  "Figure S2" or "Tables 2 and 3", where a cross-reference would keep the
  number right when the item moves.

  Runs before crossref-preprocess, while every cross-reference in the source
  is still a citation, `@tbl:x`: text that reads "Table 3" now was typed by
  the author. Code, raw blocks, maths and citations are skipped, and so is
  the metadata, which is not main.md's prose. A typed number is not always a
  mistake, "Table 2 of Smith et al." is another paper's table, so nothing is
  reported here. Each occurrence is recorded in the metadata, as
  `engine-typed-numbers`, and numbering.lua, which runs after pandoc-crossref
  and knows which label each number belongs to, warns about each with the
  label to write.
]]

local WORDS = {
  table = "tbl", tables = "tbl",
  figure = "fig", figures = "fig", ["fig."] = "fig", ["figs."] = "fig",
}

local NBSP = "\u{a0}"

--- The kind of item a word names, "tbl" or "fig", or nil.
local function kind_of(word)
  return WORDS[word:lower()]
end

--- The item number at the start of a string, "3" or "S2", or nil.
local function number_at(text)
  return text:match("^(S?%d+)")
end

-- Pandoc's Markdown reader keeps no source positions, so a typed number is
-- found by searching main.md for the phrase as read, its words separated by
-- any run of spaces.
local source = nil
local function lines_of(phrase)
  if source == nil then
    source = {}
    local name = PANDOC_STATE.input_files[1]
    local file = name and io.open(name, "r")
    if file then
      for line in file:lines() do table.insert(source, line) end
      file:close()
    end
  end
  local lines = {}
  local words = {}
  for w in phrase:gmatch("%S+") do table.insert(words, (w:gsub("%p", "%%%0"))) end
  -- Markdown writes a non-breaking space as a backslash before a space.
  local pattern = table.concat(words, "\\?[%s" .. NBSP .. "]+") .. "%f[^%w]"
  for n, line in ipairs(source) do
    if line:find(pattern) then table.insert(lines, n) end
  end
  return lines
end

local found = {}

--- Read a run of inlines for typed numbers: a word naming tables or figures,
--- then a number, then further numbers joined by commas, "and" or "to".
local function scan(inlines)
  local i = 1
  while i <= #inlines do
    local el = inlines[i]
    local word, numbers, j = nil, {}, i + 1
    if el.t == "Str" then
      local head, tail = el.text:match("^(%a+%.?)" .. NBSP .. "(.*)$")
      if head and kind_of(head) and number_at(tail) then
        word, numbers[1] = head, number_at(tail)
      elseif kind_of(el.text) and inlines[i + 1] and inlines[i + 1].t == "Space"
          and inlines[i + 2] and inlines[i + 2].t == "Str" and number_at(inlines[i + 2].text) then
        word, numbers[1], j = el.text, number_at(inlines[i + 2].text), i + 3
      end
    end
    if word then
      -- "Tables 2 and 3", "Figures 1, 2 and 4", "Tables 2 to 4".
      while inlines[j] and inlines[j].t == "Space" and inlines[j + 1] and inlines[j + 1].t == "Str" do
        local joiner = inlines[j + 1].text
        if (joiner == "and" or joiner == "to") and inlines[j + 2] and inlines[j + 2].t == "Space"
            and inlines[j + 3] and inlines[j + 3].t == "Str" and number_at(inlines[j + 3].text) then
          local last = number_at(inlines[j + 3].text)
          -- "Tables 2 to 4" names Table 3 as well.
          local p1, from = numbers[#numbers]:match("^(S?)(%d+)$")
          local p2, to = last:match("^(S?)(%d+)$")
          if joiner == "to" and p1 == p2 then
            for n = tonumber(from) + 1, tonumber(to) - 1 do table.insert(numbers, p1 .. n) end
          end
          table.insert(numbers, last)
          j = j + 4
        elseif number_at(joiner) and inlines[j - 1] and inlines[j - 1].t == "Str"
            and inlines[j - 1].text:match(",$") then
          table.insert(numbers, number_at(joiner))
          j = j + 2
        else
          break
        end
      end
      local phrase = pandoc.utils.stringify(pandoc.Inlines({ table.unpack(inlines, i, j - 1) }))
        :gsub(NBSP, " "):gsub("%p+$", "")
      table.insert(found, { phrase = phrase, kind = kind_of(word), numbers = numbers,
        lines = lines_of(phrase) })
      i = j
    else
      i = i + 1
    end
  end
end

-- Code, maths and raw content are not prose, and a citation's text is the
-- source of a cross-reference or a citation; none is searched. Only a run of
-- words and spaces is read, so one of them between a word and a number
-- breaks the match too.
local function skip() return nil, false end

function Pandoc(doc)
  pandoc.Pandoc(doc.blocks):walk({
    traverse = "topdown",
    CodeBlock = skip,
    RawBlock = skip,
    Code = skip,
    RawInline = skip,
    Math = skip,
    Cite = skip,
    Inlines = function(inlines)
      scan(inlines)
      return nil
    end,
  })
  if #found == 0 then return nil end

  local recorded = {}
  for _, f in ipairs(found) do
    table.insert(recorded, pandoc.MetaMap({
      phrase = pandoc.MetaString(f.phrase),
      kind = pandoc.MetaString(f.kind),
      numbers = pandoc.MetaString(table.concat(f.numbers, ",")),
      lines = pandoc.MetaString(table.concat(f.lines, ",")),
    }))
  end
  doc.meta["engine-typed-numbers"] = pandoc.MetaList(recorded)
  return doc
end
