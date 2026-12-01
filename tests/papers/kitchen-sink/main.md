::: {.style-abstract}
Un résumé court, avec des caractères accentués — é, à, ç, ü — et un peu de 日本語 pour vérifier l'encodage. Le risque relatif était de [primary.rr]{.result digits=2} (intervalle de confiance à 95 % [primary.ci_low]{.result digits=2} à [primary.ci_high]{.result digits=2}).
:::

# Introduction {.checklist-consort-6a}

A narrative citation names its author before the number, as Lovelace [@lovelace1843] did. A locator reads [@noether1918, p. 12], and a prefixed one reads [see @curie1903]. A mixed group pairs a cross-reference with a citation, and that citation appears nowhere else, so losing it is detectable: [@tbl:only; @kovalevskaya1889]. A group that opens with a citation keeps its order: [@curie1903; @tbl:only].

Inline maths such as $\beta_1 = 0.42$ sits in ordinary prose, and display maths stands alone:

$$
Y_{ij} = \beta_0 + \beta_1 X_{ij} + u_j + \varepsilon_{ij}
$$ {#eq:mixed}

Numbers come from the results file. The cohort held [cohort.n]{.result digits=0} people and [cohort.events]{.result digits=0} events, the log risk ratio was [primary.log_rr]{.result digits=3}, a value stored as an exact tie prints [rounding.tie]{.result digits=2} and one stored just below a tie prints [rounding.binary]{.result digits=2}, as R prints them, and a negative value that rounds to zero keeps its sign: [rounding.negative_zero]{.result digits=2}.

A footnote hangs here.[^method] A link points at [the specification](https://example.org/spec), and inline code reads `lme4::lmer`.

[^method]: The footnote itself cites something [@curie1903] and contains *emphasis* and a number to three places, [primary.rr]{.result digits=3}.

[The outcomes were fixed before enrolment began]{.checklist-consort-6b}, and this paragraph answers a checklist item through a span at its start.

A block of code:

```r
fit <- lmer(y ~ x + (1 | group), data = d)
summary(fit)
```

::: {.style-body-text}
A div whose style name has two words, which becomes the Word style "Body Text".
:::

A note to a co-author with both attributes: [check this figure]{.coauthor-comment author="ÉdC" date="2026-08-12"}. And one with neither: [check this too]{.coauthor-comment}. And one that quotes a number: [is [primary.rr]{.result digits=1} plausible?]{.coauthor-comment author="SK"}.

A note whose text holds a double quote and backslashes, which the PDF must print as written: [the \"per-protocol\" set is in C:\\new\\temp]{.coauthor-comment author="SK" date="2026-08-13"}.

# Methods {#sec:methods}

See @tbl:inline, @tbl:only and @fig:plain. The number alone reads Tables [-@tbl:inline] and [-@tbl:only], and a capitalised reference reads @Tbl:only. A group of three consecutive sections reads [@sec:methods; @sec:results; @sec:supp], a supplementary heading reads @sec:extra-figures, and a reference with a prefix reads [see @sec:methods].

A table written in the manuscript comes before the placeholder, and the two share one sequence:

| Paramètre | Valeur |
|---|---|
| Groupes | 12 |

: Un tableau écrit dans le manuscrit. {#tbl:inline}

::: {#tbl:only}
Une légende de tableau avec de l'*emphase*, du **gras**, des maths $\sigma^2$, et une citation [@noether1918, p. 7].
:::

![Une légende de figure avec *emphase* et maths $\alpha$, et la borne supérieure [primary.ci_high]{.result digits=3}.](figures/plain.png){#fig:plain}

An unlabelled figure, which the manuscript does not number:

![Une figure sans étiquette.](figures/unlabelled.png)

An image with no caption at all: ![](figures/decorative.png)

An image kept in a folder of its own, outside figures/: ![](img/outside.png)

# Results {#sec:results}

The findings would stand here.

::: {.style-results}
Prose in a wrapper that also holds the supplement boundary.

# Supplementary Material {#sec:supp}

Supplementary prose inside the same wrapper, with an E-value of [sensitivity.e_value]{.result digits=2}.
:::

## Supplementary figures {#sec:extra-figures}

![Une figure supplémentaire.](figures/decorative.png){#fig:supp-extra}

The number alone reads Figure [-@fig:supp-extra], and a capitalised reference reads @Fig:supp-extra.

A note can anchor over [the passage it is about, with *emphasis* and maths $x^2$]{.coauthor-comment author="Ada Lovelace" date="2026-09-01T10:30:00Z" note="tighten this passage"}, and a note may give a date in words: [check the wording]{.coauthor-comment author="SK" date="next week"}.

# References {.unnumbered}

::: {#refs}
:::
