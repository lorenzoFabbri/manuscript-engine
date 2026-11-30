::: {.style-abstract}
Un résumé court, avec des caractères accentués — é, à, ç, ü — et un peu de 日本語 pour vérifier l'encodage.
:::

# Introduction {.checklist-consort-6a}

An in-text citation reads @lovelace1843 and carries no brackets. A locator reads [@noether1918, p. 12], and a prefixed one reads [see @curie1903]. A mixed group pairs a cross-reference with a citation, and that citation appears nowhere else, so losing it is detectable: [@tbl:only; @kovalevskaya1889].

Inline maths such as $\beta_1 = 0.42$ sits in ordinary prose, and display maths stands alone:

$$
Y_{ij} = \beta_0 + \beta_1 X_{ij} + u_j + \varepsilon_{ij}
$$

A footnote hangs here.[^method] A link points at [the specification](https://example.org/spec), and inline code reads `lme4::lmer`.

[^method]: The footnote itself cites something [@curie1903] and contains *emphasis*.

[The outcomes were fixed before enrolment began]{.checklist-consort-6b}, and this paragraph answers a checklist item through a span at its start.

A block of code:

```r
fit <- lmer(y ~ x + (1 | group), data = d)
summary(fit)
```

::: {.style-body-text}
A div whose style name has two words, which becomes the Word style "Body Text".
:::

A note to a co-author with both attributes: [check this figure]{.coauthor-comment author="ÉdC" date="2026-08-12"}. And one with neither: [check this too]{.coauthor-comment}.

# Methods

See @tbl:only and @fig:plain.

::: {#tbl:only}
Une légende de tableau avec de l'*emphase*, du **gras**, des maths $\sigma^2$, et une citation [@noether1918, p. 7].
:::

![Une légende de figure avec *emphase* et maths $\alpha$.](figures/plain.png){#fig:plain}

An unlabelled figure, which the manuscript does not number:

![Une figure sans étiquette.](figures/unlabelled.png)

An image with no caption at all: ![](figures/decorative.png)

::: {.style-results}
Prose in a wrapper that also holds the supplement boundary.

# Supplementary Material {#sec:supp}

Supplementary prose inside the same wrapper.
:::

## Supplementary figures

![Une figure supplémentaire.](figures/decorative.png){#fig:supp-extra}

# References {.unnumbered}

::: {#refs}
:::
