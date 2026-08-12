--[[
manuscript-stats.lua — measure the manuscript, for the submission packager

Writes a JSON summary to the path given in the `stats_out` metadata key:

  { "abstract_words": N,
    "main_text_words": N,
    "references": ["key", …],
    "figures": [{"src": "figures/flow.png", "supplement": false}, …] }

Measured from the parsed document rather than from the Markdown source, so a
cross-reference label cannot be counted as a citation and a figure's position
comes from the manuscript rather than from its filename.

What a journal counts as the main text excludes the abstract, the reference
list and the supplement, so those are excluded here.
]]

local stats = {
    abstract_words = 0,
    main_text_words = 0,
    references = {},
    figures = {},
}

local seen_reference = {}

-- pandoc-crossref labels share the Cite syntax but are not citations.
local function is_crossref(id)
    return id:match("^fig:") or id:match("^tbl:") or id:match("^sec:")
        or id:match("^eq:") or id:match("^lst:")
end

local function count_words(inlines)
    local n = 0
    pandoc.Inlines(inlines):walk({
        Str = function(s)
            -- Punctuation on its own is not a word.
            if s.text:match("%w") then n = n + 1 end
        end
    })
    return n
end

--- Walk blocks in document order, carrying which region we are in.
local function scan(blocks, ctx)
    for _, block in ipairs(blocks) do
        if block.t == "Header" and block.identifier == "sec:supp" then
            ctx.supplement = true
        end

        if block.t == "Div" then
            local child = {
                supplement = ctx.supplement,
                abstract = ctx.abstract or block.classes:includes("style-abstract"),
                references = ctx.references or block.identifier == "refs",
            }
            scan(block.content, child)
            -- The supplement boundary is a property of the document, not of
            -- the div it happened to be declared inside.
            ctx.supplement = child.supplement

        elseif block.t == "Figure" then
            local src
            block:walk({ Image = function(img) src = src or img.src end })
            if src then
                table.insert(stats.figures, { src = src, supplement = ctx.supplement })
            end

        elseif block.content then
            if not ctx.references then
                local words = count_words(block.content)
                if ctx.abstract then
                    stats.abstract_words = stats.abstract_words + words
                elseif not ctx.supplement then
                    stats.main_text_words = stats.main_text_words + words
                end

                if not ctx.supplement then
                    pandoc.Blocks({ block }):walk({
                        Cite = function(cite)
                            for _, c in ipairs(cite.citations) do
                                if not is_crossref(c.id) and not seen_reference[c.id] then
                                    seen_reference[c.id] = true
                                    table.insert(stats.references, c.id)
                                end
                            end
                        end
                    })
                end
            end
        end
    end
end

function Pandoc(doc)
    scan(doc.blocks, { supplement = false, abstract = false, references = false })

    if doc.meta.abstract and stats.abstract_words == 0 then
        stats.abstract_words = count_words(pandoc.utils.blocks_to_inlines(
            pandoc.Blocks(doc.meta.abstract)))
    end

    local out = doc.meta.stats_out and pandoc.utils.stringify(doc.meta.stats_out)
    if out and out ~= "" then
        local handle = io.open(out, "w")
        if handle then
            handle:write(pandoc.json.encode(stats))
            handle:close()
        end
    end
    return doc
end
