--[[
manuscript-stats.lua — measure the manuscript, for the submission packager

Writes a JSON summary to the path given in the `stats_out` metadata key:

  { "abstract_words": N,
    "main_text_words": N,
    "references": ["key", …],
    "figures": [{"src": "figures/flow.png", "panels": ["figures/flow.png"],
                 "supplement": false, "labelled": true}, …],
    "images":  [{"src": "img/logo.png", "supplement": false, "metadata": false}, …],
    "tables":  [{"id": "baseline", "supplement": false, "inline": false}, …],
    "notes":   [{"author": "AL", "text": "check the 2024 wave", "metadata": false}, …],
    "supplement": false }

A figure's `panels` are its images in order, one for an ordinary figure and
several for a panel figure: a div labelled {#fig:…} holding images, which
pandoc-crossref numbers as one figure and letters a, b, … within it. `src`
is its first image.

Tables are listed in the one sequence the manuscript numbers them in: a
placeholder div, whose file the packager copies, and a table written in the
manuscript, marked inline, which the packager counts but has no file to copy.
`images` lists the images set in the text rather than as a figure, in
main.md or, marked `metadata`, in paper.yml, which the manuscript does not
number and the packager does not copy. `supplement` says
whether the manuscript has a supplement, a heading labelled {#sec:supp} with
something after it, and with it whether the driver wrote a supplementary
DOCX. `notes` lists the
notes to a co-author still in the manuscript, in document order, those in
paper.yml marked `metadata`, so the packager can refuse to send them.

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
    tables = {},
    images = {},
    notes = {},
    supplement = false,
}

local seen_reference = {}

-- Whether a code point is a letter or a digit, in any script. Lua's %w reads
-- bytes, and in pandoc it takes every byte of a character outside ASCII for
-- one, so an em dash or a guillemet standing alone would count as a word.
-- Outside ASCII, what is not a letter or a digit is told by its block:
-- Latin-1's punctuation and signs, General Punctuation and the symbol blocks
-- after it, CJK punctuation, and the small and fullwidth punctuation forms.
local function letter_or_digit(cp)
    if cp < 0x80 then return string.char(cp):match("%w") ~= nil end
    if cp == 0xAA or cp == 0xB5 or cp == 0xBA then return true end
    if cp < 0xC0 or cp == 0xD7 or cp == 0xF7 then return false end
    if (cp >= 0x2000 and cp <= 0x2BFF) or (cp >= 0x3000 and cp <= 0x303F)
        or (cp >= 0xFE10 and cp <= 0xFE6F) then
        return false
    end
    if cp >= 0xFF01 and cp <= 0xFF65 then
        -- Fullwidth forms: the letters and digits are words, the rest is not.
        return (cp >= 0xFF10 and cp <= 0xFF19) or (cp >= 0xFF21 and cp <= 0xFF3A)
            or (cp >= 0xFF41 and cp <= 0xFF5A)
    end
    return true
end

--- Whether a run of text is a word: it holds a letter or a digit.
local function is_word(text)
    for _, cp in utf8.codes(text) do
        if letter_or_digit(cp) then return true end
    end
    return false
end

-- pandoc-crossref labels share the Cite syntax but are not citations, in
-- either form: `@tbl:x`, or `@Tbl:x`, which capitalises the prefix it prints.
local function is_crossref(id)
    id = id:gsub("^%u", string.lower)
    return id:match("^fig:") or id:match("^tbl:") or id:match("^sec:")
        or id:match("^eq:") or id:match("^lst:")
end

--- Measure one block and everything inside it.
--
-- Walked rather than inspected, so a paragraph, a list, a blockquote, a table
-- and a definition list are all counted the same way and nothing has to know
-- which shapes hold inlines and which hold blocks.
local function measure_block(block, ctx)
    local words = 0
    -- Pandoc's Figure holds its caption twice: once as the Caption, once as the
    -- alt text of the Image inside it. Counting the walk as it stands charges a
    -- manuscript for every caption twice, and a paper under the journal's limit
    -- is refused. The alt text is blanked in a pass of its own, because inline
    -- traversal is bottom-up: an Image handler in the counting walk runs after
    -- the Str handler has already seen its words.
    local counted = pandoc.Blocks({ block }):walk({
        Image = function(img)
            img.caption = {}
            return img
        end,
    })
    -- An image outside a figure is not numbered, so the packager leaves it
    -- out; it is recorded so the author is told. Top-down, so a figure's own
    -- image is skipped with the figure.
    -- Inside a panel figure, an image set in a paragraph is a panel, as a
    -- figure is.
    counted:walk({
        traverse = "topdown",
        Figure = function() return nil, false end,
        Image = function(img)
            if ctx.panel then
                table.insert(ctx.panel.panels, img.src)
            else
                table.insert(stats.images,
                    { src = img.src, supplement = ctx.supplement, metadata = false })
            end
        end,
    })
    counted:walk({
        Str = function(s)
            -- Punctuation on its own is not a word.
            if is_word(s.text) then words = words + 1 end
        end,

        Cite = function(cite)
            if ctx.supplement then return end
            for _, c in ipairs(cite.citations) do
                if not is_crossref(c.id) and not seen_reference[c.id] then
                    seen_reference[c.id] = true
                    table.insert(stats.references, c.id)
                end
            end
        end,

        -- Only a labelled figure is one the manuscript numbers, so only those
        -- are packaged as Figure 1, Figure 2 …. An unlabelled one is reported
        -- so the author can see it was left out rather than renumbered around.
        Figure = function(fig)
            local src
            fig:walk({ Image = function(img) src = src or img.src end })
            if not src then return end
            if ctx.panel then
                table.insert(ctx.panel.panels, src)
                return
            end
            local labelled = fig.identifier ~= nil and fig.identifier:match("^fig:") ~= nil
            table.insert(stats.figures, {
                src = src,
                panels = { src },
                supplement = ctx.supplement,
                labelled = labelled,
            })
        end,
    })

    if ctx.references then return end
    if ctx.abstract then
        stats.abstract_words = stats.abstract_words + words
    elseif not ctx.supplement then
        stats.main_text_words = stats.main_text_words + words
    end
end

--- Walk blocks in document order, carrying which region we are in.
local function scan(blocks, ctx)
    for _, block in ipairs(blocks) do
        -- The supplement is there once anything follows its heading; a
        -- heading with nothing after it, as in a paper just cloned, gives
        -- the driver nothing to write a supplementary DOCX from.
        if ctx.supplement then stats.supplement = true end
        if block.t == "Header" and block.identifier == "sec:supp" then
            ctx.supplement = true
        end

        if block.t == "Div" then
            -- A table placeholder names the file that holds the table:
            -- {#tbl:baseline} is tables/baseline.docx.
            if block.identifier and block.identifier:match("^tbl:") then
                table.insert(stats.tables, {
                    id = block.identifier:gsub("^tbl:", ""),
                    supplement = ctx.supplement,
                    inline = false,
                })
            end

            -- A div labelled {#fig:…} is a panel figure: one figure, whose
            -- images are its panels.
            local panel
            if not ctx.panel and block.identifier and block.identifier:match("^fig:") then
                panel = { panels = {}, supplement = ctx.supplement, labelled = true }
            end

            local child = {
                supplement = ctx.supplement,
                abstract = ctx.abstract or block.classes:includes("style-abstract"),
                references = ctx.references or block.identifier == "refs",
                panel = ctx.panel or panel,
            }
            scan(block.content, child)
            if panel and #panel.panels > 0 then
                panel.src = panel.panels[1]
                table.insert(stats.figures, panel)
            end
            -- The supplement boundary is a property of the document, not of
            -- the div it happened to be declared inside.
            ctx.supplement = child.supplement
        else
            if block.t == "Table" and block.identifier:match("^tbl:") then
                table.insert(stats.tables, {
                    id = block.identifier:gsub("^tbl:", ""),
                    supplement = ctx.supplement,
                    inline = true,
                })
            end
            measure_block(block, ctx)
        end
    end
end

--- Record each note to a co-author in a run of the document.
local function record_notes(part, metadata)
    part:walk({
        Span = function(span)
            if not span.classes:includes("coauthor-comment") then return end
            table.insert(stats.notes, {
                author = span.attributes.author or "",
                -- A note given as `note` is about the text the span holds.
                text = span.attributes.note or pandoc.utils.stringify(span.content),
                metadata = metadata,
            })
        end,
    })
end

function Pandoc(doc)
    scan(doc.blocks, { supplement = false, abstract = false, references = false })
    record_notes(pandoc.Pandoc({}, doc.meta), true)
    -- An image in paper.yml, such as one in the abstract, is printed and
    -- never numbered, so it is left out like an image in the text.
    pandoc.Pandoc({}, doc.meta):walk({
        Image = function(img)
            table.insert(stats.images, { src = img.src, supplement = false, metadata = true })
        end,
    })
    record_notes(pandoc.Pandoc(doc.blocks), false)

    -- An abstract given as metadata rather than as a div still counts.
    if doc.meta.abstract and stats.abstract_words == 0 then
        pandoc.Blocks(doc.meta.abstract):walk({
            Str = function(s)
                if is_word(s.text) then
                    stats.abstract_words = stats.abstract_words + 1
                end
            end
        })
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
