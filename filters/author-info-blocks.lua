--[[
affiliation-blocks – generate title components

Copyright © 2017–2021 Albert Krewinkel

Permission to use, copy, modify, and/or distribute this software for any purpose
with or without fee is hereby granted, provided that the above copyright notice
and this permission notice appear in all copies.

THE SOFTWARE IS PROVIDED "AS IS" AND THE AUTHOR DISCLAIMS ALL WARRANTIES WITH
REGARD TO THIS SOFTWARE INCLUDING ALL IMPLIED WARRANTIES OF MERCHANTABILITY AND
FITNESS. IN NO EVENT SHALL THE AUTHOR BE LIABLE FOR ANY SPECIAL, DIRECT,
INDIRECT, OR CONSEQUENTIAL DAMAGES OR ANY DAMAGES WHATSOEVER RESULTING FROM LOSS
OF USE, DATA OR PROFITS, WHETHER IN AN ACTION OF CONTRACT, NEGLIGENCE OR OTHER
TORTIOUS ACTION, ARISING OUT OF OR IN CONNECTION WITH THE USE OR PERFORMANCE OF
THIS SOFTWARE.
]] local List = require 'pandoc.List'
local utils = require 'pandoc.utils'
local stringify = utils.stringify

local default_marks
local default_marks = {
    corresponding_author = FORMAT == 'latex' and
        {pandoc.RawInline('latex', '*')} or {pandoc.Str '✉'},
    equal_contributor = FORMAT == 'latex' and
        {pandoc.RawInline('latex', '$\\dagger{}$')} or {pandoc.Str '*'}
}

local function intercalate(lists, elem)
    local result = List:new{}
    for i = 1, (#lists - 1) do
        result:extend(lists[i])
        result:extend(elem)
    end
    if #lists > 0 then result:extend(lists[#lists]) end
    return result
end

--- Whether a value from paper.yml carries anything.
--
-- An absent key is nil, but a key written `email: ""` arrives as empty Inlines,
-- which is truthy. Unguarded, that renders `Correspondence: <>` and an ORCID
-- line linking to https://orcid.org/ with no iD, into the submitted manuscript.
local function present(value)
    return value ~= nil and pandoc.utils.stringify(value) ~= ''
end

--- Check whether the given author is a corresponding author
local function is_corresponding_author(author)
    return author.correspondence and present(author.email)
end

--- Create inlines for a single author (includes all author notes)
local function author_inline_generator(get_mark)
    return function(author)
        local author_marks = List:new{}
        if author.equal_contributor then
            author_marks[#author_marks + 1] = get_mark 'equal_contributor'
        end
        local idx_str
        for _, idx in ipairs(author.institute) do
            if type(idx) ~= 'table' then
                idx_str = tostring(idx)
            else
                idx_str = stringify(idx)
            end
            author_marks[#author_marks + 1] = {pandoc.Str(idx_str)}
        end
        if is_corresponding_author(author) then
            author_marks[#author_marks + 1] = get_mark 'corresponding_author'
        end
        local res = List.clone(author.name)
        local marks = intercalate(author_marks, {pandoc.Str ','})
        if FORMAT == 'docx' then
            -- The DOCX writer fills the document's Author property from the
            -- same metadata as the byline, as plain text, so a Superscript
            -- would put "Jane Doe1,2" in Word's Author field. Raw OpenXML is
            -- left out of that text and still sets the marks in the byline.
            local text = stringify(marks)
            if text ~= '' then
                text = text:gsub('&', '&amp;'):gsub('<', '&lt;'):gsub('>', '&gt;')
                res[#res + 1] = pandoc.RawInline('openxml',
                    '<w:r><w:rPr><w:vertAlign w:val="superscript"/></w:rPr>' ..
                    '<w:t xml:space="preserve">' .. text .. '</w:t></w:r>')
            end
        else
            res[#res + 1] = pandoc.Superscript(marks)
        end
        return res
    end
end

local function is_equal_contributor(author) return author.equal_contributor end

--- Create equal contributors note.
local function create_equal_contributors_block(authors, mark)
    local has_equal_contribs = List:new(authors):find_if(is_equal_contributor)
    if not has_equal_contribs then return nil end
    local contributors = {
        pandoc.Superscript(mark 'equal_contributor'), pandoc.Space(),
        pandoc.Str 'These authors contributed equally to this work.'
    }
    return List:new{pandoc.Para(contributors)}
end

--- Generate a block list all affiliations, marked with arabic numbers.
local function create_affiliations_blocks(affiliations)
    -- An institute without a name yet, as in a paper just cloned, gets no
    -- line; the others keep their numbers, so each mark still matches.
    local affil_lines = List:new{}
    for i, affil in ipairs(affiliations or {}) do
        if present(affil.name) then
            affil_lines:insert(List:new{
                pandoc.Superscript {pandoc.Str(tostring(i))}, pandoc.Space()
            } .. affil.name)
        end
    end
    if #affil_lines == 0 then return nil end
    return {pandoc.Para(intercalate(affil_lines, {pandoc.LineBreak()}))}
end

-- Drop each author's mark for an institute that has no name, so no byline
-- points at a line that is not there.
local function drop_unnamed_institutes(authors, affiliations)
    local named = {}
    for i, affil in ipairs(affiliations or {}) do
        named[i] = present(affil.name)
    end
    for _, author in ipairs(authors) do
        local kept = List:new{}
        for _, idx in ipairs(author.institute or {}) do
            local n = tonumber(type(idx) == 'table' and stringify(idx) or idx)
            if n == nil or named[n] then kept:insert(idx) end
        end
        author.institute = kept
    end
end

--- Generate a block element containing the correspondence information
local function create_correspondence_blocks(authors, mark)
    local corresponding_authors = List:new{}
    for _, author in ipairs(authors) do
        if is_corresponding_author(author) then
            local mailto = 'mailto:' .. pandoc.utils.stringify(author.email)
            local author_with_mail = List:new(author.name ..
                                                  List:new{
                    pandoc.Space(), pandoc.Str '<'
                } .. author.email .. List:new{pandoc.Str '>'})
            local link = pandoc.Link(author_with_mail, mailto)
            table.insert(corresponding_authors, {link})
        end
    end
    if #corresponding_authors == 0 then return nil end
    local correspondence = List:new{
        pandoc.Superscript(mark 'corresponding_author'), pandoc.Space(),
        pandoc.Str 'Correspondence:', pandoc.Space()
    }
    local sep = List:new{pandoc.Str ',', pandoc.Space()}
    return {
        pandoc.Para(correspondence .. intercalate(corresponding_authors, sep))
    }
end

--- Canonicalise an ORCID iD to its https://orcid.org/ form.
-- Accepts a bare identifier or an already-qualified URL, so paper.yml can be
-- written either way.
local function orcid_parts(orcid)
    local id = stringify(orcid):gsub('^%s*', ''):gsub('%s*$', '')
    id = id:gsub('^https?://orcid%.org/', '')
    return id, 'https://orcid.org/' .. id
end

--- Generate a block element listing author ORCID iDs.
-- Every journal collects these at submission; rendering them keeps paper.yml
-- the single place an iD is ever written down.
local function create_orcid_blocks(authors)
    local entries = List:new{}
    for _, author in ipairs(authors) do
        if present(author.orcid) then
            local id, url = orcid_parts(author.orcid)
            local entry = List.clone(author.name)
            entry:extend(List:new{
                pandoc.Space(), pandoc.Link({pandoc.Str(id)}, url)
            })
            entries[#entries + 1] = entry
        end
    end
    if #entries == 0 then return nil end
    local label = List:new{pandoc.Str 'ORCID:', pandoc.Space()}
    local sep = List:new{pandoc.Str ';', pandoc.Space()}
    return {pandoc.Para(label .. intercalate(entries, sep))}
end

--- Generate a list of inlines containing all authors.
local function create_authors_inlines(authors, mark)
    local inlines_generator = author_inline_generator(mark)
    local inlines = List:new(authors):map(inlines_generator)
    local and_str = List:new{pandoc.Space(), pandoc.Str 'and', pandoc.Space()}

    local last_author = inlines[#inlines]
    inlines[#inlines] = nil
    local result = intercalate(inlines, {pandoc.Str ',', pandoc.Space()})
    -- The serial comma belongs to a list of three or more: "A and B", but
    -- "A, B, and C".
    if #authors > 2 then result:extend(List:new{pandoc.Str ","}) end
    if #authors > 1 then result:extend(and_str) end
    result:extend(last_author)
    return result
end

return {
    {
        Pandoc = function(doc)
            local meta = doc.meta
            local body = List:new{}

            -- A document with no authors is a valid document: a fixture, a
            -- fragment, a draft before the byline is settled. There is simply
            -- no title block to build.
            if not meta.author or #meta.author == 0 then return doc end

            local mark = function(mark_name)
                return default_marks[mark_name]
            end

            drop_unnamed_institutes(doc.meta.author, doc.meta.institute)

            body:extend(
                create_equal_contributors_block(doc.meta.author, mark) or {})
            body:extend(create_affiliations_blocks(doc.meta.institute) or {})
            body:extend(create_correspondence_blocks(doc.meta.author, mark) or
                            {})
            body:extend(create_orcid_blocks(doc.meta.author) or {})

            -- The byline's marks point into these blocks, and a DOCX build
            -- writes the byline into the supplement too, so they are wrapped
            -- in a div that main-supplement-split keeps in both documents.
            -- Only for DOCX: the PDF holds both halves in one file, and Typst
            -- would set the div as a block of its own.
            if FORMAT == 'docx' and #body > 0 then
                body = List:new{pandoc.Div(body, pandoc.Attr('', {'byline'}))}
            end
            body:extend(doc.blocks)

            -- Overwrite authors with formatted values. We use a single, formatted
            -- string for most formats. LaTeX output, however, looks nicer if we
            -- provide a authors as a list.
            meta.author = FORMAT:match 'latex' and
                              pandoc.MetaList(doc.meta.author):map(
                                  author_inline_generator(mark)) or
                              pandoc.MetaInlines(
                                  create_authors_inlines(doc.meta.author, mark))
            -- Institute info is carried by the affiliations block.
            meta.institute = nil

            return pandoc.Pandoc(body, meta)
        end
    }
}
