--[[
  typst-opening-lists.lua
  -----------------------
  Start a list that opens a table cell, a footnote, a figure or a table's
  caption on a line of its own in the Typst the PDF is compiled from.

  Pandoc's Typst writer opens each of these with a bracket, `[`,
  `#footnote[`, `#figure([` or `caption: [`, and writes the first block on
  the bracket's line. A list item's wrapped lines must be indented past the
  item's marker, but pandoc indents them from the start of the line, so when
  the first block is a bullet, ordered or definition list, Typst reads a
  wrapped line, a nested item or a second paragraph as a paragraph after the
  item, and the PDF prints the item's text split in two. A Typst comment,
  `//`, put before the list ends the bracket's line, so the list starts on a
  line of its own at the indentation pandoc writes it with, and the comment
  prints nothing.

  A block quote or a div is written on the line after its bracket already,
  and a list after a paragraph starts on a line of its own, so neither is
  touched. Pandoc's DOCX writer has no such lines, so the filter runs for the
  PDF alone. It runs after placement.lua, so a table set from tables/ is
  treated as one written in the manuscript.
]]

local OPENS_LINE = {
  BulletList = true,
  OrderedList = true,
  DefinitionList = true,
}

local function own_line(blocks)
  if blocks[1] and OPENS_LINE[blocks[1].t] then
    blocks:insert(1, pandoc.RawBlock("typst", "//"))
  end
  return blocks
end

local function rows_own_line(rows)
  for _, row in ipairs(rows) do
    for _, cell in ipairs(row.cells) do
      cell.contents = own_line(cell.contents)
    end
  end
  return rows
end

return {
  {
    -- Every table, a table inside a cell too: the header rows, each body's
    -- header and body rows, and the footer rows. A cell spanning columns is
    -- written as table.cell(colspan: n)[...], on its bracket's line alike.
    Table = function(tbl)
      local head, foot, bodies = tbl.head, tbl.foot, tbl.bodies
      head.rows = rows_own_line(head.rows)
      foot.rows = rows_own_line(foot.rows)
      for _, body in ipairs(bodies) do
        body.head = rows_own_line(body.head)
        body.body = rows_own_line(body.body)
      end
      tbl.head, tbl.foot, tbl.bodies = head, foot, bodies
      tbl.caption.long = own_line(tbl.caption.long)
      return tbl
    end,

    -- A figure's caption is written on the line after `caption: [`, so only
    -- its content needs the comment.
    Figure = function(fig)
      fig.content = own_line(fig.content)
      return fig
    end,

    Note = function(note)
      note.content = own_line(note.content)
      return note
    end,
  },
}
