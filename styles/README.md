# styles/

Citation styles, and the per-journal rules that drive `make submit`.

## Citation styles

Four styles are committed here, so a fresh clone builds without a network fetch:

| File | Style | Typical use |
|---|---|---|
| `vancouver.csl` | National Library of Medicine (NLM)/Vancouver, Citing Medicine 2nd edition, citation-sequence | most medical and epidemiological journals |
| `ama.csl` | AMA Manual of Style, 11th edition | AMA journals, and much of oncology |
| `nature.csl` | Nature | Nature titles |
| `apa.csl` | APA 7th edition | author-date journals, social-science crossovers |

Select one in `paper.yml`:

```yaml
build:
  csl: vancouver
```

The name is the filename without the extension. Without `build.csl`, or with it empty, `make docx`, `make pdf`, `make docx-live` and `make submit` all cite in APA, from `apa.csl`.

For a style that is not here, download its `.csl` file from the [Citation Style Language repository](https://github.com/citation-style-language/styles) or [zotero.org/styles](https://www.zotero.org/styles) into the paper, commit it there, and give its path from the folder `paper.yml` is in:

```yaml
build:
  csl: styles/my-journal.csl
```

A value ending in `.csl` is read as such a path, in every build; any other value must be one of the four names above. A name the engine does not ship, or a path to a file that is not there, stops `make docx`, `make pdf`, `make docx-live` and `make submit` with exit 3, naming what `build.csl` gave and the four styles shipped here. `make docx-live` names a paper's own style to Zotero by the id its file declares, so install that file in Zotero as you would one of these. A file dropped into a paper's `engine/` checkout is not recorded by the pin and is missing from every fresh clone; a style kept in the paper is.

All four are licensed CC BY-SA 3.0 by their respective authors, as recorded in each file.

Nothing is fetched at build time. A style that is not on disk is a build that does not run, rather than a build whose output depends on what a server returned that day.

## Submission rules

`submission-rules/<journal>.yml` describes one journal: the filenames it wants and what it requires beyond the manuscript. Word and reference limits live in the paper's own `paper.yml`, not here. See `submission-rules/README.md` for the schema and how to add one.
