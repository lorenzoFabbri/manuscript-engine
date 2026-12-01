# Sommaire {#sommaire .TOC-Heading}

^\*^ These authors contributed equally to this work.

^1^ Institut de Mathématiques, Université d'Exemple\
^2^ Институт математики

^✉^ Correspondence: [Émilie du Châtelet \<emilie@example.org\>](mailto:emilie@example.org)

ORCID: Émilie du Châtelet [0000-0002-1825-0097](https://orcid.org/0000-0002-1825-0097); Sofia Kovalevskaya [0000-0001-9999-000X](https://orcid.org/0000-0001-9999-000X); Ada Lovelace [0000-0003-9999-0000](https://orcid.org/0000-0003-9999-0000)

Résumé

Un résumé court, avec des caractères accentués --- é, à, ç, ü --- et un peu de 日本語 pour vérifier l'encodage. Le risque relatif était de 0.87 (intervalle de confiance à 95 % 0.80 à 0.95).

**Keywords:** modèles mixtes, estimation

# Introduction

A narrative citation names its author before the number, as Lovelace (1) did. A locator reads (2), and a prefixed one reads (see 3). A mixed group pairs a cross-reference with a citation, and that citation appears nowhere else, so losing it is detectable: Table 2; (4). A group that opens with a citation keeps its order: (3); Table 2.

Inline maths such as $\beta_{1} = 0.42$ sits in ordinary prose, and display maths stands alone:

$$Y_{ij} = \beta_{0} + \beta_{1}X_{ij} + u_{j} + \varepsilon_{ij}\quad\quad(1)$$

Numbers come from the results file. The cohort held 1 234 567 people and 4 318 events, the log risk ratio was −0.138, a value stored as an exact tie prints 0.12 and one stored just below a tie prints 2.67, as R prints them, and a negative value that rounds to zero keeps its sign: −0.00.

A footnote hangs here.[^1] A link points at [the specification](https://example.org/spec), and inline code reads `lme4::lmer`.

The outcomes were fixed before enrolment began, and this paragraph answers a checklist item through a span at its start.

A block of code:

    fit <- lmer(y ~ x + (1 | group), data = d)
    summary(fit)

A div whose style name has two words, which becomes the Word style "Body Text".

A note to a co-author with both attributes: . And one with neither: . And one that quotes a number: .

A note whose text holds a double quote and backslashes, which the PDF must print as written: .

# Methods

See Table 1, Table 2 and Figure 1. The number alone reads Tables 1 and 2, and a capitalised reference reads Table 2. A group of three consecutive sections reads Methods, Results and Supplementary Material, a supplementary heading reads Supplementary figures, and a reference with a prefix reads see Methods.

A table written in the manuscript comes before the placeholder, and the two share one sequence:

  -------------------------------------------------------------
  Paramètre                      Valeur
  ------------------------------ ------------------------------
  Groupes                        12

  -------------------------------------------------------------

  : **Table 1.** Un tableau écrit dans le manuscrit.

  ---------------------------------------------------
  Measure                   Estimate
  ------------------------- -------------------------
  rowonly                   4.28

  totalonly                 452
  ---------------------------------------------------

  : **Table 2.** Une légende de tableau avec de l'*emphase*, du **gras**, des maths $\sigma^{2}$, et une citation (2).

![**Figure 1.** Une légende de figure avec *emphase* et maths $\alpha$, et la borne supérieure 0.954.](media/rId20.png){width="0.16666666666666666in" height="0.1527777777777778in"}

An unlabelled figure, which the manuscript does not number:

![Une figure sans étiquette.](media/rId23.png){width="0.18055555555555555in" height="0.16666666666666666in"}

An image with no caption at all: ![](media/rId26.png){width="0.1527777777777778in" height="0.1388888888888889in"}

An image kept in a folder of its own, outside figures/: ![](media/rId29.png){width="0.18055555555555555in" height="0.125in"}

# Results

The findings would stand here.

Prose in a wrapper that also holds the supplement boundary.

1\. Lovelace AA. Notes by the translator on the analytical engine. Scientific Memoirs. 1843.

2\. Noether E. Invariante Variationsprobleme. Nachrichten der Gesellschaft der Wissenschaften. 1918.

3\. Curie M. Recherches sur les substances radioactives. Annales de Chimie et de Physique. 1903.

4\. Germain S. Sur le problème de la rotation d'un corps solide. Acta Mathematica. 1889.

[^1]: The footnote itself cites something (3) and contains *emphasis* and a number to three places, 0.871.
