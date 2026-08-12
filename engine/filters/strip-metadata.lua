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
]]

local KEEP = {
  title = true,
  ["short-title"] = true,
  subtitle = true,
  author = true,
  keywords = true,
  abstract = true,
  subject = true,
  description = true,
  category = true,
  date = true,
  lang = true,
}

function Meta(meta)
  local kept = {}
  for key, value in pairs(meta) do
    if KEEP[key] or key:match('^ZOTERO_PREF_%d+$') then
      kept[key] = value
    end
  end
  return kept
end
