--[[
crossref-preprocess.lua — pre-crossref handling for tables and supplementary items

Runs BEFORE pandoc-crossref. Two responsibilities:

1. Table div placeholders (::: {#tbl:label} Caption :::).
   pandoc-crossref does not handle Div-based table refs, so this filter
   intercepts @tbl: Cite elements and replaces them with "Table N" text.
   Main tables get sequential numbers; supplementary tables get "Table SN".

2. Supplementary figure/table numbering and cross-references.
   Items after the heading with id="sec:supp" are supplementary. Their
   @fig:X / @tbl:X references must say "Figure SN" / "Table SN", not
   whatever pandoc-crossref would assign. This filter:
   - Converts @fig: and @tbl: Cite elements for supplementary items to
     plain text BEFORE pandoc-crossref sees them
   - Strips supplementary figure identifiers so pandoc-crossref skips them
   - Adds "Figure SN." / "Table SN." captions to supplementary items

Replaces the former table-docx-refs.lua, supp-numbering.lua, and
resolve-supp-refs.lua.
]]

local main_tbl_count = 0
local supp_fig_count = 0
local supp_tbl_count = 0
local supp_items = {}  -- id → { type = "fig"|"tbl", num = N }

-- Pass 1: catalog all items, numbering main tables and supplementary items.
local function catalog(doc)
    local in_supp = false

    for _, block in ipairs(doc.blocks) do
        if block.t == "Header" and block.identifier == "sec:supp" then
            in_supp = true
        end

        if block.t == "Div" and block.identifier and block.identifier:match("^tbl:") then
            if in_supp then
                supp_tbl_count = supp_tbl_count + 1
                supp_items[block.identifier] = { type = "tbl", num = supp_tbl_count }
            else
                main_tbl_count = main_tbl_count + 1
                supp_items[block.identifier] = { type = "main_tbl", num = main_tbl_count }
            end
        end

        if block.t == "Figure" and block.identifier and block.identifier:match("^fig:") then
            if in_supp then
                supp_fig_count = supp_fig_count + 1
                supp_items[block.identifier] = { type = "fig", num = supp_fig_count }
            end
        end
    end
end

-- Pass 2: transform the document.
local function transform(doc)
    local in_supp = false
    local new_blocks = {}

    for _, block in ipairs(doc.blocks) do
        if block.t == "Header" and block.identifier == "sec:supp" then
            in_supp = true
        end

        -- Table div placeholders: add "Table N." or "Table SN." caption
        if block.t == "Div" and block.identifier and supp_items[block.identifier] then
            local info = supp_items[block.identifier]
            local caption_text = pandoc.utils.stringify(block.content)
            local label

            if info.type == "main_tbl" then
                label = "Table " .. info.num .. "."
            else
                label = "Table S" .. info.num .. "."
            end

            block.content = {
                pandoc.Para({
                    pandoc.Strong({ pandoc.Str(label) }),
                    pandoc.Space(),
                    pandoc.Str(caption_text)
                })
            }
        end

        -- Supplementary figures: rename caption and strip identifier so
        -- pandoc-crossref does not number them as main-body figures.
        if block.t == "Figure" and block.identifier and supp_items[block.identifier] then
            local info = supp_items[block.identifier]
            local old_text = pandoc.utils.stringify(block.caption.long)
            local new_caption = {
                pandoc.Strong(pandoc.Str("Figure S" .. info.num .. ".")),
                pandoc.Space(),
                pandoc.Str(old_text)
            }
            block.caption.long = { pandoc.Para(new_caption) }

            -- Update Image alt text (DOCX renderers read this)
            block.content = block.content:walk({
                Image = function(img)
                    img.caption = new_caption
                    return img
                end
            })

            -- Clear the fig: identifier so pandoc-crossref skips this figure.
            -- Store original id in a data attribute for downstream filters.
            block.attributes["data-orig-id"] = block.identifier
            block.identifier = ""
        end

        -- Replace @fig: and @tbl: Cite elements pointing to supplementary
        -- or div-table items with plain text. This runs on all inlines in
        -- the block (including those in main-body paragraphs that reference
        -- supplementary items).
        block = pandoc.walk_block(block, {
            Cite = function(el)
                local parts = {}
                local any_matched = false
                for _, citation in ipairs(el.citations) do
                    local id = citation.id
                    local info = supp_items[id]
                    if info then
                        any_matched = true
                        if info.type == "fig" then
                            table.insert(parts, "Figure S" .. info.num)
                        elseif info.type == "tbl" then
                            table.insert(parts, "Table S" .. info.num)
                        elseif info.type == "main_tbl" then
                            table.insert(parts, "Table " .. info.num)
                        end
                    end
                end
                if not any_matched then
                    return el
                end
                if #parts == 1 then
                    return pandoc.Str(parts[1])
                elseif #parts == 2 then
                    return pandoc.Str(parts[1] .. " and " .. parts[2])
                else
                    local last = table.remove(parts)
                    return pandoc.Str(table.concat(parts, ", ") .. ", and " .. last)
                end
            end
        })

        table.insert(new_blocks, block)
    end

    doc.blocks = new_blocks
    return doc
end

function Pandoc(doc)
    catalog(doc)
    return transform(doc)
end
