^\*^ These authors contributed equally to this work.

^1^ Department of Analytical Engines, Example University\
^2^ Institute of Difference Engines\
^3^ Centre for Population Health, Example Institute

^✉^ Correspondence: [Ada Lovelace \<ada@example.org\>](mailto:ada@example.org)

ORCID: Ada Lovelace [0000-0002-1825-0097](https://orcid.org/0000-0002-1825-0097); Charles Babbage [0000-0001-9999-000X](https://orcid.org/0000-0001-9999-000X); Grace Hopper [0000-0003-9999-0000](https://orcid.org/0000-0003-9999-0000)

Abstract

**Background.** Ambient particulate matter is an established respiratory carcinogen, but its relationship with urothelial malignancy is less well characterised, and existing studies rarely address time-varying confounding by residential mobility.

**Methods.** We followed 84,213 adults enrolled in a population-based cohort between 1998 and 2019, linking annual residential addresses to modelled concentrations of particulate matter under 2.5 micrometres in diameter. Incident bladder cancer was ascertained through regional cancer registries. We estimated hazard ratios using marginal structural Cox models with stabilised inverse-probability-of-treatment weights.

**Results.** Over 1.13 million person-years we observed 1,204 incident cases. Each 5 microgram per cubic metre increment was associated with a hazard ratio of 1.18 (95% confidence interval 1.04 to 1.34). The association persisted after restriction to never-smokers.

**Conclusions.** Long-term particulate exposure was associated with a modestly elevated rate of incident bladder cancer, with the association robust to the sensitivity analyses undertaken.

**Keywords:** air pollution, bladder cancer, cohort study, causal inference

# Introduction

Bladder cancer is the tenth most common malignancy worldwide, and its aetiology is dominated by tobacco smoking and occupational exposure to aromatic amines (1). Environmental determinants beyond these two have received comparatively little attention, in part because the latency between exposure and diagnosis frustrates study designs that observe participants for only a few years (2,3).

Ambient particulate matter is a plausible candidate. Particles below 2.5 micrometres reach the systemic circulation, and their constituents include polycyclic aromatic hydrocarbons whose metabolites are excreted renally and stored in the bladder (4). Two cohort studies have reported positive associations, though both were limited by a single baseline exposure assessment (5,6).

The present analysis addresses three limitations of that literature: exposure was reconstructed annually rather than once, residential mobility was treated as a time-varying confounder affected by prior exposure, and the analysis was pre-registered.

# Methods

## Study population and design

The cohort recruited adults aged 40 to 69 years registered with participating primary-care practices. Participants were followed from enrolment until the earliest of a bladder cancer diagnosis, death, emigration, or the administrative censoring date. Enrolment and follow-up are summarised in Figure 1.

![**Figure 1.** Participant flow from invitation to analysis.](media/rId17.png){width="0.125in" height="0.1111111111111111in"}

Baseline characteristics of the analytic sample appear in Table 1, and the assumed causal structure is given in Figure 2.

  ---------------------------------------------------
  Measure                   Estimate
  ------------------------- -------------------------
  rowbaseline               8.56

  totalbaseline             904
  ---------------------------------------------------

  : **Table 1.** Baseline characteristics of the analytic sample, overall and by quartile of baseline exposure.

![**Figure 2.** Directed acyclic graph for the assumed causal structure, including the time-varying confounder affected by prior exposure.](media/rId21.png){width="9.722222222222222e-2in" height="8.333333333333333e-2in"}

## Exposure assessment

Annual mean concentrations were assigned to each participant's residential address using a land-use regression model with satellite-derived aerosol optical depth as a predictor. The model was validated against a network of 128 monitoring stations, with cross-validated agreement shown in Figure 3.

![**Figure 3.** Cross-validated agreement between modelled and measured concentrations.](media/rId25.png){width="8.333333333333333e-2in" height="6.944444444444445e-2in"}

Where a participant moved, exposure was recomputed from the date of the move, so that the exposure history reflected residential mobility rather than assuming a fixed address.

## Outcome ascertainment

Incident cases were identified from regional cancer registries using morphology and topography codes, restricted to primary urothelial carcinoma of the bladder. Registry linkage was performed on a pseudonymised identifier derived from the national health number.

## Statistical analysis

We fitted marginal structural Cox proportional-hazards models with stabilised inverse-probability-of-treatment weights, estimated separately for each annual interval. Covariate balance after weighting is shown in Figure 4, and the distribution of stabilised weights in Figure 5.

![**Figure 4.** Standardised mean differences before and after weighting.](media/rId30.png){width="6.944444444444445e-2in" height="5.555555555555555e-2in"}

![**Figure 5.** Distribution of stabilised inverse-probability weights across follow-up.](media/rId33.png){width="0.1111111111111111in" height="9.722222222222222e-2in"}

The primary estimand was the hazard ratio per 5 microgram per cubic metre increment, contrasting a hypothetical intervention that held exposure at each participant's observed level against one that reduced it uniformly. Positivity was assessed by inspecting the weight distribution and by restricting to regions of covariate overlap.

# Results

Of 84,213 participants enrolled, 79,401 contributed at least one year of follow-up, yielding 1,131,822 person-years and 1,204 incident cases. Crude and adjusted associations are given in Table 2, with fully adjusted estimates in Table 3.

  ---------------------------------------------------
  Measure                   Estimate
  ------------------------- -------------------------
  roweffects                7.49

  totaleffects              791
  ---------------------------------------------------

  : **Table 2.** Crude and minimally adjusted associations between annual mean exposure and incident bladder cancer.

  ---------------------------------------------------
  Measure                   Estimate
  ------------------------- -------------------------
  rowadjusted               8.56

  totaladjusted             904
  ---------------------------------------------------

  : **Table 3.** Fully adjusted hazard ratios from the marginal structural model, per 5 microgram per cubic metre increment.

Each 5 microgram per cubic metre increment was associated with a hazard ratio of 1.18 (95% confidence interval 1.04 to 1.34). Restriction to never-smokers gave 1.15 (0.97 to 1.36), and the subgroup analyses are reported in Table 4.

  ---------------------------------------------------
  Measure                   Estimate
  ------------------------- -------------------------
  rowsubgroups              9.63

  totalsubgroups            1017
  ---------------------------------------------------

  : **Table 4.** Associations within strata of smoking status, sex and occupational exposure.

Sensitivity analyses appear in Table S1, and the quantitative bias analysis for unmeasured confounding is shown in Figure S1.

# Discussion

We observed a modest positive association between long-term particulate exposure and incident bladder cancer, robust to restriction to never-smokers and to the bias analyses undertaken. The magnitude is consistent with the two prior cohorts, both of which reported point estimates between 1.1 and 1.3 (5,6).

Three features distinguish this analysis. Exposure was reconstructed annually, which matters because a single baseline assessment misclassifies anyone who moves. Residential mobility was handled as a time-varying confounder affected by prior exposure, which conventional regression cannot address without inducing collider bias. Finally, the analysis followed a pre-registered plan.

The limitations are equally clear. Modelled exposure carries measurement error that is likely Berkson-like, occupational histories were self-reported at a single time point, and the cohort is not representative of the wider population.

# References

1\. Lovelace AA. Notes by the translator on the analytical engine. Scientific Memoirs. 1843.

2\. Babbage C. Passages from the life of a philosopher. Longman. 1864.

3\. Hopper GM. The education of a computer. Proc ACM Natl Meet. 1952.

4\. Turing AM. Computing machinery and intelligence. Mind. 1950.

5\. Noether E. Invariante variationsprobleme. Nachr Ges Wiss Göttingen. 1918.

6\. Curie M. Recherches sur les substances radioactives. Ann Chim Phys. 1903.

# Acknowledgements

We thank the participating practices. This section exists after the reference list, so that the split filter has to keep `::: {#refs}` where the manuscript puts it rather than letting the bibliography fall to the end of the document.
