--[[
crossref-preprocess.lua — numbering that pandoc-crossref does not do

Runs BEFORE pandoc-crossref, and handles the two cases it leaves alone.

1. Table placeholders: a caption-only div, `::: {#tbl:label} Caption :::`,
   standing in for a table produced elsewhere and dropped into tables/.
   pandoc-crossref numbers real tables only and emits ¿tbl:label? for these,
   so their numbering and references are resolved here.

2. Supplementary items. Everything after the heading with id `sec:supp` is
   supplementary and numbered S1, S2, … separately from the main sequence.
   pandoc-crossref has no appendix numbering, so supplementary figures have
   their identifier cleared to keep them out of the main sequence, and
   references to them are resolved to text here.

Captions keep their inline structure: the label is prepended to what the
author wrote, so emphasis, maths and citations inside a caption survive to
citeproc. Numbering runs over the whole tree, so an item nested inside
another div is numbered like any other.
]]

local main_tbl_count = 0
local supp_fig_count = 0
local supp_tbl_count = 0
local items = {}  -- id → { kind = "fig"|"tbl"|"main_tbl", num = N }

--- Walk the document in order, numbering tables and supplementary items.
local function catalog(doc)
    local in_supp = false

    doc:walk({
        Header = function(el)
            if el.identifier == "sec:supp" then in_supp = true end
        end,

        Div = function(el)
            if el.identifier and el.identifier:match("^tbl:") then
                if in_supp then
                    supp_tbl_count = supp_tbl_count + 1
                    items[el.identifier] = { kind = "tbl", num = supp_tbl_count }
                else
                    main_tbl_count = main_tbl_count + 1
                    items[el.identifier] = { kind = "main_tbl", num = main_tbl_count }
                end
            end
        end,

        Figure = function(el)
            if in_supp and el.identifier and el.identifier:match("^fig:") then
                supp_fig_count = supp_fig_count + 1
                items[el.identifier] = { kind = "fig", num = supp_fig_count }
            end
        end,
    })
end

--- Prepend a bold label to a run of inlines, leaving the rest untouched.
local function prefix_inlines(inlines, label)
    local out = pandoc.Inlines({ pandoc.Strong({ pandoc.Str(label) }), pandoc.Space() })
    for _, inline in ipairs(inlines) do out:insert(inline) end
    return out
end

--- Prepend a bold label to the first paragraph of a caption.
local function prefix_caption(blocks, label)
    for i, block in ipairs(blocks) do
        if block.t == "Para" or block.t == "Plain" then
            block.content = prefix_inlines(block.content, label)
            blocks[i] = block
            return blocks
        end
    end
    table.insert(blocks, 1, pandoc.Para(prefix_inlines({}, label)))
    return blocks
end

local function label_for(info)
    if info.kind == "main_tbl" then return "Table " .. info.num .. "." end
    if info.kind == "tbl" then return "Table S" .. info.num .. "." end
    return "Figure S" .. info.num .. "."
end

--- The text a reference to a numbered item resolves to.
local function reference_for(info)
    if info.kind == "main_tbl" then return "Table " .. info.num end
    if info.kind == "tbl" then return "Table S" .. info.num end
    return "Figure S" .. info.num
end

local function transform(doc)
    return doc:walk({
        Div = function(el)
            local info = el.identifier and items[el.identifier]
            if not info then return nil end
            el.content = prefix_caption(el.content, label_for(info))
            return el
        end,

        Figure = function(el)
            local info = el.identifier and items[el.identifier]
            if not info then return nil end

            el.caption.long = prefix_caption(el.caption.long, label_for(info))

            -- DOCX readers show the image's alt text, so it carries the
            -- caption too. Only plain text survives that round trip, and a
            -- citation key is noise once rendered, so citations are dropped
            -- rather than stringified into it.
            local alt = pandoc.utils.stringify(
                pandoc.Pandoc(el.caption.long):walk({
                    Cite = function() return {} end
                }).blocks
            ):gsub("%s+", " "):gsub("%s+([.,;:])", "%1")
            el.content = el.content:walk({
                Image = function(img)
                    img.caption = pandoc.Inlines({ pandoc.Str(alt) })
                    return img
                end
            })

            -- Cleared so pandoc-crossref leaves it out of the main sequence.
            el.attributes["data-orig-id"] = el.identifier
            el.identifier = ""
            return el
        end,

        Cite = function(el)
            local parts = {}
            for _, citation in ipairs(el.citations) do
                local info = items[citation.id]
                if info then table.insert(parts, reference_for(info)) end
            end
            if #parts == 0 then return nil end
            if #parts == 1 then return pandoc.Str(parts[1]) end
            if #parts == 2 then return pandoc.Str(parts[1] .. " and " .. parts[2]) end
            local last = table.remove(parts)
            return pandoc.Str(table.concat(parts, ", ") .. ", and " .. last)
        end,
    })
end

function Pandoc(doc)
    catalog(doc)
    return transform(doc)
end
