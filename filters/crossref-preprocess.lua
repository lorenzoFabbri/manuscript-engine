--[[
crossref-preprocess.lua — numbering that pandoc-crossref does not do

Runs BEFORE pandoc-crossref, and handles the two cases it leaves alone.

1. Tables. A table placeholder is a caption-only div,
   `::: {#tbl:label} Caption :::`, standing in for a table produced elsewhere
   and dropped into tables/. pandoc-crossref numbers real tables only and emits
   ¿tbl:label? for these. Left to it, a table written in the manuscript,
   `: Caption {#tbl:label}`, would be numbered in a sequence of its own and
   share "Table 1" with the first placeholder, so every table is numbered
   here, in one sequence in document order, and the labels of real tables are
   cleared so pandoc-crossref does not number them again.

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

--- Number a table, placeholder or real, if its identifier makes it one.
local function number_table(identifier, in_supp)
    if not (identifier and identifier:match("^tbl:")) then return end
    if in_supp then
        supp_tbl_count = supp_tbl_count + 1
        items[identifier] = { kind = "tbl", num = supp_tbl_count }
    else
        main_tbl_count = main_tbl_count + 1
        items[identifier] = { kind = "main_tbl", num = main_tbl_count }
    end
end

--- Walk the document in order, numbering tables and supplementary items.
local function catalog(doc)
    local in_supp = false

    doc:walk({
        Header = function(el)
            if el.identifier == "sec:supp" then in_supp = true end
        end,

        Div = function(el) number_table(el.identifier, in_supp) end,

        Table = function(el) number_table(el.identifier, in_supp) end,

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

--- The text a reference to a numbered item resolves to. `[-@tbl:x]` asks
--- pandoc-crossref for the number alone, and gets it here too.
local function reference_for(info, mode)
    local num = (info.kind == "main_tbl" and "" or "S") .. info.num
    if mode == "SuppressAuthor" then return num end
    return (info.kind == "fig" and "Figure " or "Table ") .. num
end

-- pandoc-crossref reads `@Tbl:x` as `@tbl:x` with its prefix capitalised. The
-- prefixes here are capitalised already, so both forms print the same.
local CAPITALISED = { Fig = true, Tbl = true, Sec = true, Eq = true, Lst = true }

--- The label a reference names, whichever of pandoc-crossref's forms it takes.
local function label_of(id)
    local prefix, rest = id:match("^(%u%l+)(:.*)$")
    if prefix and CAPITALISED[prefix] then return prefix:lower() .. rest end
    return id
end

local function transform(doc)
    return doc:walk({
        Div = function(el)
            local info = el.identifier and items[el.identifier]
            if not info then return nil end
            el.content = prefix_caption(el.content, label_for(info))
            return el
        end,

        Table = function(el)
            local info = el.identifier and items[el.identifier]
            if not info then return nil end
            el.caption.long = prefix_caption(el.caption.long, label_for(info))
            -- Cleared so pandoc-crossref does not number it a second time.
            el.attributes["data-orig-id"] = el.identifier
            el.identifier = ""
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

        -- Only the references this filter numbers are resolved here. A group
        -- may also hold real citations, and a reference may carry a prefix or
        -- a locator; anything not resolved is handed on untouched, because a
        -- citation dropped here would vanish from the text and from the
        -- bibliography at once.
        --
        -- A group of two or more section references is split into single
        -- references, each still left to pandoc-crossref, which prints a
        -- section's title. Given the group whole, it would collapse three
        -- consecutive sections into a range of titles.
        Cite = function(el)
            local sections = 0
            for _, citation in ipairs(el.citations) do
                if label_of(citation.id):match("^sec:") then sections = sections + 1 end
            end

            -- Runs in the author's order: consecutive resolved references
            -- form one run, joined as a list, and consecutive citations
            -- handed on form one Cite. Runs are separated by semicolons.
            local runs, any = {}, false
            for _, citation in ipairs(el.citations) do
                local label = label_of(citation.id)
                local resolved = items[label] ~= nil
                    or (sections > 1 and label:match("^sec:") ~= nil)
                any = any or resolved
                local last = runs[#runs]
                if last and last.resolved == resolved then
                    table.insert(last.citations, citation)
                else
                    table.insert(runs, { resolved = resolved, citations = { citation } })
                end
            end
            if not any then return nil end

            local out = pandoc.Inlines({})
            for r, run in ipairs(runs) do
                if r > 1 then
                    out:insert(pandoc.Str(";"))
                    out:insert(pandoc.Space())
                end
                if not run.resolved then
                    out:insert(pandoc.Cite({}, run.citations))
                else
                    for i, citation in ipairs(run.citations) do
                        if i > 1 then
                            out:insert(pandoc.Str(i == #run.citations and " and" or ","))
                            out:insert(pandoc.Space())
                        end
                        local info = items[label_of(citation.id)]
                        if info then
                            for _, inline in ipairs(citation.prefix or {}) do out:insert(inline) end
                            if #(citation.prefix or {}) > 0 then out:insert(pandoc.Space()) end
                            out:insert(pandoc.Str(reference_for(info, citation.mode)))
                            for _, inline in ipairs(citation.suffix or {}) do out:insert(inline) end
                        else
                            out:insert(pandoc.Cite({}, { citation }))
                        end
                    end
                end
            end
            return out
        end,
    })
end

function Pandoc(doc)
    catalog(doc)
    return transform(doc)
end
