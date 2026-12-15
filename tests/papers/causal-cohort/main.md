::: {.style-abstract}
**Background.** Ambient particulate matter is an established respiratory carcinogen, but its relationship with urothelial malignancy is less well characterised, and existing studies rarely address time-varying confounding by residential mobility.

**Methods.** We followed 84,213 adults enrolled in a population-based cohort between 1998 and 2019, linking annual residential addresses to modelled concentrations of particulate matter under 2.5 micrometres in diameter. Incident bladder cancer was ascertained through regional cancer registries. We estimated hazard ratios using marginal structural Cox models with stabilised inverse-probability-of-treatment weights.

**Results.** Over 1.13 million person-years we observed 1,204 incident cases. Each 5 microgram per cubic metre increment was associated with a hazard ratio of 1.18 (95% confidence interval 1.04 to 1.34). The association persisted after restriction to never-smokers.

**Conclusions.** Long-term particulate exposure was associated with a modestly elevated rate of incident bladder cancer, with the association robust to the sensitivity analyses undertaken.
:::

# Introduction {.checklist-strobe-2}

Bladder cancer is the tenth most common malignancy worldwide, and its aetiology is dominated by tobacco smoking and occupational exposure to aromatic amines [@lovelace1843]. Environmental determinants beyond these two have received comparatively little attention, in part because the latency between exposure and diagnosis frustrates study designs that observe participants for only a few years [@babbage1864; @hopper1952].

Ambient particulate matter is a plausible candidate. Particles below 2.5 micrometres reach the systemic circulation, and their constituents include polycyclic aromatic hydrocarbons whose metabolites are excreted renally and stored in the bladder [@turing1950]. Two cohort studies have reported positive associations, though both were limited by a single baseline exposure assessment [@noether1918; @curie1903].

::: {.checklist-strobe-3}
The present analysis addresses three limitations of that literature: exposure was reconstructed annually rather than once, residential mobility was treated as a time-varying confounder affected by prior exposure, and the analysis was pre-registered.
:::

# Methods {.checklist-strobe-4}

## Study population and design

The cohort recruited adults aged 40 to 69 years registered with participating primary-care practices. Participants were followed from enrolment until the earliest of a bladder cancer diagnosis, death, emigration, or the administrative censoring date. Enrolment and follow-up are summarised in @fig:flow.

![Participant flow from invitation to analysis.](figures/flow.png){#fig:flow}

Baseline characteristics of the analytic sample appear in @tbl:baseline, and the assumed causal structure is given in @fig:dag.

::: {#tbl:baseline}
Baseline characteristics of the analytic sample, overall and by quartile of baseline exposure.
:::

![Directed acyclic graph for the assumed causal structure, including the time-varying confounder affected by prior exposure.](figures/dag.tif){#fig:dag}

## Exposure assessment

Annual mean concentrations were assigned to each participant's residential address using a land-use regression model with satellite-derived aerosol optical depth as a predictor. The model was validated against a network of 128 monitoring stations, with cross-validated agreement shown in @fig:calibration.

![Cross-validated agreement between modelled and measured concentrations.](figures/calibration.pdf){#fig:calibration}

Where a participant moved, exposure was recomputed from the date of the move, so that the exposure history reflected residential mobility rather than assuming a fixed address.

## Outcome ascertainment {.checklist-strobe-8}

Incident cases were identified from regional cancer registries using morphology and topography codes, restricted to primary urothelial carcinoma of the bladder. Registry linkage was performed on a pseudonymised identifier derived from the national health number.

## Statistical analysis {.checklist-strobe-12}

We fitted marginal structural Cox proportional-hazards models with stabilised inverse-probability-of-treatment weights, estimated separately for each annual interval. Covariate balance after weighting is shown in @fig:balance, and the distribution of stabilised weights in @fig:exposure.

![Standardised mean differences before and after weighting.](figures/balance.png){#fig:balance}

![Distribution of stabilised inverse-probability weights across follow-up.](figures/exposure.png){#fig:exposure}

The primary estimand was the hazard ratio per 5 microgram per cubic metre increment, contrasting a hypothetical intervention that held exposure at each participant's observed level against one that reduced it uniformly. Positivity was assessed by inspecting the weight distribution and by restricting to regions of covariate overlap.

# Results

Of 84,213 participants enrolled, 79,401 contributed at least one year of follow-up, yielding 1,131,822 person-years and 1,204 incident cases. Crude and adjusted associations are given in @tbl:effects, with fully adjusted estimates in @tbl:adjusted.

::: {.landscape}
::: {#tbl:effects}
Crude and minimally adjusted associations between annual mean exposure and incident bladder cancer.
:::
:::

::: {#tbl:adjusted}
Fully adjusted hazard ratios from the marginal structural model, per 5 microgram per cubic metre increment.
:::

Each 5 microgram per cubic metre increment was associated with a hazard ratio of 1.18 (95% confidence interval 1.04 to 1.34). Restriction to never-smokers gave 1.15 (0.97 to 1.36), and the subgroup analyses are reported in @tbl:subgroups.

::: {#tbl:subgroups}
Associations within strata of smoking status, sex and occupational exposure.
:::

Sensitivity analyses appear in @tbl:sensitivity-supp, and the quantitative bias analysis for unmeasured confounding is shown in @fig:sensitivity.

# Discussion {.checklist-strobe-18}

::: {.style-discussion}
We observed a modest positive association between long-term particulate exposure and incident bladder cancer, robust to restriction to never-smokers and to the bias analyses undertaken. The magnitude is consistent with the two prior cohorts, both of which reported point estimates between 1.1 and 1.3 [@noether1918; @curie1903].
:::

Three features distinguish this analysis. Exposure was reconstructed annually, which matters because a single baseline assessment misclassifies anyone who moves. Residential mobility was handled as a time-varying confounder affected by prior exposure, which conventional regression cannot address without inducing collider bias. Finally, the analysis followed a pre-registered plan.

The limitations are equally clear. Modelled exposure carries measurement error that is likely Berkson-like, occupational histories were self-reported at a single time point, and the cohort is not representative of the wider population.

# References {.unnumbered}

::: {#refs}
:::

# Acknowledgements {.unnumbered}

We thank the participating practices. This section exists after the reference list, so that the split filter has to keep `::: {#refs}` where the manuscript puts it rather than letting the bibliography fall to the end of the document.

# Supplementary Material {#sec:supp}

## Supplementary methods

The weight model included age, sex, smoking status, occupational exposure, area-level deprivation and prior residential mobility, each entered as a restricted cubic spline where continuous [@vaughan1961], with the truncation thresholds of the main analysis [@curie1903].

## Supplementary tables

::: {.landscape}
::: {#tbl:sensitivity-supp}
Sensitivity of the primary estimate to alternative exposure lags and weight truncation thresholds.
:::
:::

## Supplementary figures

![Quantitative bias analysis for an unmeasured confounder across plausible bias parameters, as in earlier work [@curie1903].](figures/sensitivity.png){#fig:sensitivity}
