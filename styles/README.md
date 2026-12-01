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

For a style that is not here, download it from the [Citation Style Language repository](https://github.com/citation-style-language/styles) or [zotero.org/styles](https://www.zotero.org/styles), add the `.csl` file to this directory in the engine repository and cut a release, then move the paper's pin to it and name the style in `paper.yml`. A file dropped into a paper's `engine/` checkout is not recorded by the pin and is missing from every fresh clone.

All four are licensed CC BY-SA 3.0 by their respective authors, as recorded in each file.

Nothing is fetched at build time. A style that is not on disk is a build that does not run, rather than a build whose output depends on what a server returned that day.

## Submission rules

`submission-rules/<journal>.yml` describes one journal: the filenames it wants and what it requires beyond the manuscript. Word and reference limits live in the paper's own `paper.yml`, not here. See `submission-rules/README.md` for the schema and how to add one.
