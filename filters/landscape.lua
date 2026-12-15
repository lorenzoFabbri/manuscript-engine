--[[
  landscape.lua
  -------------
  Set what a div of the class `landscape` holds on landscape pages:

      ::: {.landscape}
      | A | wide | table |
      |---|---|---|
      | … | … | … |

      : Its caption. {#tbl:wide}
      :::

  The pages before and after stay portrait, and the page numbers, headers and
  footers run on across them. The content inside is left as the author wrote
  it, so a caption, its label and its number are untouched, and so is a table
  that placement.lua set from tables/.

  DOCX: Word sets a page's size per section, and a section ends at a
  paragraph whose properties hold a w:sectPr describing the section it ends.
  So an empty paragraph before the div ends the portrait section above it,
  and one after the div ends the landscape section, whose page size is the
  reference document's with width and height swapped. The section after it
  takes the reference document's own properties, which pandoc writes at the
  end of the body. Each section copies the reference document's margins,
  footers, headers and line numbering, so they run on; a section other than
  the first drops what applies to a section's first page alone, a first-page
  header and a page number to restart from, so those apply to the document's
  first page of the document. The last section is the one pandoc writes from
  the reference document as it stands, so a reference document that gives
  the first page a header of its own, or restarts the page numbers, does so
  again on the first page after the last landscape pages. The driver's copy of the reference document,
  written by reference_layout.py, numbers footnotes on through every section
  and names a page size, A4 where the author's names none.

  PDF: the content goes inside Typst's `page(flipped: true)[…]`, which starts
  a new page, keeps every other setting the theme made with `set page`, and
  lets what it holds run over as many pages as it needs, so a table taller
  than a page still breaks across them.

  Typst allows a page only at the top level of the document, outside every
  block, and pandoc writes a div as a block. So a landscape div inside other
  divs is lifted out of them, each enclosing div being split around it; the
  part before keeps the div's label. A landscape div anywhere else, in a
  list, a block quote, a table, a figure or a note, or inside another
  landscape div, stops the build, as does one holding the heading that
  starts the supplement, which would leave half a section in each DOCX.

  Runs after placement.lua, so a table read from tables/ is inside the div,
  and before main-supplement-split.lua, which keeps or drops each break with
  the half it is in. A div that placement.lua has emptied, by moving its
  table to the end of the manuscript, is dropped rather than left as an empty
  landscape page.
]]

local CLASS = "landscape"
local OPEN_TYPST = "#page(flipped: true)["
local CLOSE_TYPST = "]"
local A4 = { w = "11906", h = "16838" }

-- The order WordprocessingML requires of a section's children; an element
-- the reference document lacks is inserted before the first that follows it.
local SECTPR_ORDER = {
  "headerReference", "footerReference", "footnotePr", "endnotePr", "type",
  "pgSz", "pgMar", "paperSrc", "pgBorders", "lnNumType", "pgNumType", "cols",
  "formProt", "vAlign", "noEndnote", "titlePg", "textDirection", "bidi",
  "rtlGutter", "docGrid", "printerSettings",
}

-- What an author calls each block that can hold a div but cannot hold a
-- page. A div reaches a paragraph only through a footnote.
local CONTAINERS = {
  BulletList = "list", OrderedList = "list", DefinitionList = "list",
  BlockQuote = "block quote", Table = "table", Figure = "figure",
  Para = "footnote", Plain = "footnote",
}

local function is_landscape(block)
  return block.t == "Div" and block.classes:includes(CLASS)
end

--- Stop the build, naming the line of the div where it can be found.
local function stop(lines, index, problem)
  local name = PANDOC_STATE.input_files[1] or "the manuscript"
  local where = lines[index] and (", line " .. lines[index]) or ""
  io.stderr:write("[landscape] ERROR " .. name .. where .. ": a ." .. CLASS ..
    " div " .. problem .. "\n")
  os.exit(5, true)
end

--- The lines of the manuscript that open a landscape div, in order, found
--- by searching, since pandoc's Markdown reader keeps no source positions.
local function fence_lines()
  local lines = {}
  local name = PANDOC_STATE.input_files[1]
  local file = name and io.open(name, "r")
  if not file then return lines end
  local n = 0
  for line in file:lines() do
    n = n + 1
    local rest = line:match("^%s*:::+%s*(.-)%s*$")
    if rest and (rest:match("^{.*%." .. CLASS .. "[%s}]") or rest == CLASS) then
      table.insert(lines, n)
    end
  end
  file:close()
  return lines
end

-- Reference document ----------------------------------------------------

--- The section properties at the end of the reference document's body,
--- which pandoc copies into the DOCX it writes.
local function reference_sectpr()
  local bytes
  local path = PANDOC_WRITER_OPTIONS and PANDOC_WRITER_OPTIONS.reference_doc
  local file = path and io.open(path, "rb")
  if file then
    bytes = file:read("a")
    file:close()
  else
    bytes = pandoc.pipe("pandoc", { "--print-default-data-file", "reference.docx" }, "")
  end
  local xml = ""
  for _, entry in ipairs(pandoc.zip.Archive(bytes).entries) do
    if entry.path == "word/document.xml" then xml = entry:contents() end
  end
  -- A tracked change to the section's properties holds a w:sectPr of its
  -- own, the properties before the change.
  xml = xml:gsub("<w:sectPrChange.-</w:sectPrChange>", ""):gsub("<w:sectPrChange[^>]-/>", "")
  local last, at = nil, 1
  while true do
    local s = xml:find("<w:sectPr[%s/>]", at)
    if not s then break end
    last, at = s, s + 1
  end
  if not last then return "<w:sectPr></w:sectPr>" end
  local empty = xml:match("^<w:sectPr[^>]-/>", last)
  if empty then return empty:gsub("%s*/>$", "></w:sectPr>") end
  local finish = xml:find("</w:sectPr>", last, true)
  return xml:sub(last, finish + #"</w:sectPr>" - 1)
end

local function without(sectpr, tag)
  return (sectpr:gsub("<w:" .. tag .. "[%s/>][^>]-/>", "")
    :gsub("<w:" .. tag .. "[%s>].-</w:" .. tag .. ">", ""))
end

local function has(sectpr, tag)
  return sectpr:find("<w:" .. tag .. "[%s/>]") ~= nil
end

--- Insert `child` where SECTPR_ORDER puts `tag`.
local function insert_child(sectpr, child, tag)
  local after = false
  for _, name in ipairs(SECTPR_ORDER) do
    if after then
      local at = sectpr:find("<w:" .. name .. "[%s/>]")
      if at then return sectpr:sub(1, at - 1) .. child .. sectpr:sub(at) end
    end
    if name == tag then after = true end
  end
  local finish = sectpr:find("</w:sectPr>", 1, true)
  return sectpr:sub(1, finish - 1) .. child .. sectpr:sub(finish)
end

--- A section that follows another: it starts on a new page, and neither
--- restarts the page numbers nor takes the first page's own header.
local function continuing(sectpr)
  sectpr = without(without(sectpr, "titlePg"), "type")
  return (sectpr:gsub("(<w:pgNumType[^>]-)%s+w:start=\"[^\"]*\"", "%1"))
end

--- The same section's properties with its page turned on its side.
local function turned(sectpr)
  local size = sectpr:match("<w:pgSz[^>]-/>") or ""
  local w = tonumber(size:match("w:w=\"(%d+)\"") or A4.w)
  local h = tonumber(size:match("w:h=\"(%d+)\"") or A4.h)
  local code = size:match("w:code=\"(%d+)\"")
  local page = string.format('<w:pgSz w:w="%d" w:h="%d" w:orient="landscape"%s/>',
    math.max(w, h), math.min(w, h), code and (' w:code="' .. code .. '"') or "")
  return insert_child(without(continuing(sectpr), "pgSz"), page, "pgSz")
end

--- An empty paragraph, a point high and without a line number, that ends a
--- section with the properties given.
local function section_break(sectpr)
  return pandoc.RawBlock("openxml",
    '<w:p><w:pPr><w:suppressLineNumbers/>' ..
    '<w:spacing w:before="0" w:after="0" w:line="20" w:lineRule="exact"/>' ..
    '<w:rPr><w:sz w:val="2"/></w:rPr>' .. sectpr .. '</w:pPr></w:p>')
end

-- The document -----------------------------------------------------------

--- Whether anything in the blocks is a landscape div, or the supplement's
--- heading.
local function holds(blocks, test)
  local found = false
  pandoc.Blocks(blocks):walk({
    Div = function(d) if test == "landscape" and is_landscape(d) then found = true end end,
    Header = function(h) if test == "supp" and h.identifier == "sec:supp" then found = true end end,
  })
  return found
end

--- What the div holds, without the div itself unless it carries a label,
--- another class or an attribute, which stay on a div inside the section.
local function inside(div)
  local classes = div.classes:filter(function(c) return c ~= CLASS end)
  if div.identifier == "" and #classes == 0 and #div.attributes == 0 then
    return pandoc.Blocks(div.content)
  end
  return pandoc.Blocks({ pandoc.Div(div.content, pandoc.Attr(div.identifier, classes, div.attributes)) })
end

function Pandoc(doc)
  local docx, typst = FORMAT:match("docx"), FORMAT:match("typst")
  local lines = fence_lines()
  local index = 0

  local keep = {
    main = doc.meta["include-main"] ~= false,
    supplement = doc.meta["include-supplement"] ~= false,
  }
  local sectpr = docx and reference_sectpr()
  local first_kept = true
  local half = "main"

  -- Visits the blocks in document order, as main-supplement-split.lua does,
  -- descending into divs only, so the half each div is in is the half the
  -- split puts it in.
  local function visit(blocks)
    local out = pandoc.Blocks({})
    for _, block in ipairs(blocks) do
      if block.t == "Header" and block.identifier == "sec:supp" then half = "supplement" end
      if is_landscape(block) then
        index = index + 1
        if holds(block.content, "landscape") then
          stop(lines, index, "holds another, and a page is turned once")
        end
        if holds(block.content, "supp") then
          stop(lines, index, "holds the heading {#sec:supp}, which has to start the " ..
            "supplement outside it, since the main text and the supplement are " ..
            "separate documents")
        end
        if #block.content > 0 then
          local content = inside(block)
          if docx then
            local opening = sectpr
            if not (first_kept and keep[half]) then opening = continuing(sectpr) end
            if keep[half] then first_kept = false end
            out:insert(section_break(opening))
            out:extend(content)
            out:insert(section_break(turned(sectpr)))
          elseif typst then
            out:insert(pandoc.RawBlock("typst", OPEN_TYPST))
            out:extend(content)
            out:insert(pandoc.RawBlock("typst", CLOSE_TYPST))
          else
            out:extend(content)
          end
        end
      elseif block.t == "Div" then
        local content = visit(block.content)
        local lifted = typst and content:find_if(function(b)
          return b.t == "RawBlock" and b.format == "typst" and b.text == OPEN_TYPST
        end)
        if not lifted then
          block.content = content
          out:insert(block)
        else
          -- Split the div around each page, which Typst allows only outside
          -- every block; the first part keeps the label.
          local part, attr, open = pandoc.Blocks({}), block.attr, false
          local function flush()
            if #part > 0 then
              out:insert(pandoc.Div(part, attr))
              attr = pandoc.Attr("", block.classes, block.attributes)
            end
            part = pandoc.Blocks({})
          end
          for _, inner in ipairs(content) do
            local raw = inner.t == "RawBlock" and inner.format == "typst"
            if raw and inner.text == OPEN_TYPST then
              flush()
              open = true
              out:insert(inner)
            elseif raw and inner.text == CLOSE_TYPST then
              open = false
              out:insert(inner)
            elseif open then
              out:insert(inner)
            else
              part:insert(inner)
            end
          end
          flush()
        end
      else
        if holds({ block }, "landscape") then
          index = index + 1
          local container = CONTAINERS[block.t] or "block"
          stop(lines, index, "sits inside a " .. container .. ", and only the body of " ..
            "the document or a div can turn a page; put the " .. container ..
            " inside the landscape div instead")
        end
        out:insert(block)
      end
    end
    return out
  end

  doc.blocks = visit(doc.blocks)
  return doc
end
