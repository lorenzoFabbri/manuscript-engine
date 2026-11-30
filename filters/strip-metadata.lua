--[[
  strip-metadata.lua
  ------------------
  Keep only metadata that belongs to the document.

  Pandoc's DOCX writer turns every metadata key it does not recognise into a
  Word custom document property. paper.yml's `build:` block, pandoc-crossref's
  settings and the resolved path of the CSL file would all travel to the
  journal inside the file, so a submitted manuscript would carry the author's
  directory layout and the engine's internals.

  Runs last, after every filter that reads metadata.

  ZOTERO_PREF_1 is kept deliberately: it is a custom document property by
  design, and Zotero's word-processor plugin refuses to refresh citations
  without it.

  Kept besides the document's own metadata are the settings a writer or the
  Typst theme reads: abstract-title heads the abstract, and toc, toc-depth and
  toc-title ask for a table of contents, in both outputs. Dropping one would
  silently undo a setting the author wrote in paper.yml. The DOCX writer
  stores them as custom properties, which hold nothing but what the author
  wrote. header-includes is kept for the PDF only, since the DOCX writer
  ignores it and would store the raw Typst as a property.
]]

local KEEP = {
  title = true,
  ["short-title"] = true,
  subtitle = true,
  author = true,
  keywords = true,
  abstract = true,
  ["abstract-title"] = true,
  subject = true,
  description = true,
  category = true,
  date = true,
  lang = true,
  toc = true,
  ["toc-depth"] = true,
  ["toc-title"] = true,
}

if FORMAT ~= "docx" then KEEP["header-includes"] = true end

function Meta(meta)
  local kept = {}
  for key, value in pairs(meta) do
    if KEEP[key] or key:match('^ZOTERO_PREF_%d+$') then
      kept[key] = value
    end
  end
  return kept
end
