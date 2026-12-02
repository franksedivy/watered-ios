> Archived research migrated from the wiki. Review dates, proposals and implementation-status statements below describe the original research period, not current app behavior. See [the research index](README.md) and [current hydration model](https://github.com/franksedivy/watered-ios/wiki/Hydration-Model). Source references and research content are retained; navigation links have been updated.

> **10 November 2026 Alcohol decision update (#99, #101, #102):** Alcoholic preparations give **0% hydration-goal credit** while their full volume counts as fluid intake. Supported non-alcoholic preparations give **95%**, covering up to **0.5% ABV** with exact ABV unknown. The eight entries, ABV presets, caffeine assumptions, evidence limits and preserved-history contract are owned by the [repository decision record](https://github.com/franksedivy/watered-ios/blob/0761c6cd7ab8c6d4342b7a5676e1c5826b611d04/Docs/Drink-Catalogue-Files.md#alcohol--approved-10-november-2026-99-101-102). Implementation is pushed on `feature/101-alcohol` at `0761c6c`; hosted unit CI is pending and no PR has been created. Earlier formula examples and unresolved goal-credit statements below are historical; saved estimates are not recalculated. Separate supplementary-water guidance and HealthKit mapping are outside this batch.

* **Review date:** 10 October 2026
* **Product follow-up:** 11 October 2026.
* **Status:** Evidence review with an agreed provisional product direction. Not a clinical guideline or a production-ready calculation specification.
* **Scope:** Alcohol, fluid balance, dehydration, rehydration and the implications for Watered.
* **Related pages:** [Research Notes](Historical-Research-Notes.md), [Drink Types And Contributions](https://github.com/franksedivy/watered-ios/wiki/Drink-Types-And-Contributions), [Hydration Model](https://github.com/franksedivy/watered-ios/wiki/Hydration-Model), [Local storage](https://github.com/franksedivy/watered-ios/wiki/Hydration-Data#local-storage).

This review investigates both sides of the product question: whether Watered should account for an alcohol-related hydration effect, and whether research supports expressing that effect as a precise deduction or additional water target. It does not assume that either a penalty or no penalty is the right answer.

No application rules, historical entries or HealthKit export behaviour were changed as part of this review. The 11 October follow-up selects a provisional alcohol-aware experience with a separate supplementary water recommendation. Its calculation and the alcoholic drink's contribution to the main goal remain unresolved.

## Contents

- [Summary](#summary)
- [Questions and method](#questions-and-method)
- [What the measurements mean](#what-the-measurements-mean)
- [Reviews and public-health guidance](#reviews-and-public-health-guidance)
- [Human study evidence](#human-study-evidence)
- [Why the results differ](#why-the-results-differ)
- [Audit of the existing formula](#audit-of-the-existing-formula)
- [Competitor behaviour](#competitor-behaviour)
- [Options for Watered](#options-for-watered)
- [Provisional product direction](#provisional-product-direction)
- [Safety and communication](#safety-and-communication)
- [Decisions and further work](#decisions-and-further-work)
- [Search record and limitations](#search-record-and-limitations)
- [Source register](#source-register)

## Summary

**Alcohol can affect water balance. The evidence does not establish a universal conversion from a logged alcoholic drink to an exact additional water requirement.** These are different conclusions, and neither should be used to erase the other. Controlled studies show acute diuresis in some conditions, smaller or undetected differences in others, and changes over time. [S13][s13] [S17][s17] [S19][s19] [S25][s25] [S26][s26]

The existing formula has a traceable published basis, not merely app-industry folklore. However, there is a material unit discrepancy: Benelam and Wyness describe a loss per **millilitre of ethanol**, whereas Stookey and EFSA describe a loss per **gram of ethanol**. Those are not interchangeable. Neither version is established here as a validated, individual, per-drink prescription. [S05][s05] [S08][s08] [S09][s09]

### Findings at a glance

Confidence below is this review's qualitative judgement about the specific claim, not a formal GRADE assessment. Where a published review uses GRADE, that is identified separately.

| Question | Finding | Confidence and limitation |
| --- | --- | --- |
| Can alcohol increase urine output? | Yes, particularly in the early hours in several controlled experiments. | Reasonably well supported as a physiological effect; magnitude is context-dependent. [S14][s14] [S15][s15] [S19][s19] |
| Does every alcoholic drink cause a net water deficit? | Not demonstrated. Drink fluid, starting hydration and the observation period matter. | Evidence rejects a simple universal statement, not the possibility of dehydration. [S16][s16] [S17][s17] [S25][s25] |
| Is there an established ABV or dose below which dehydration cannot occur? | No reliable general threshold was identified. | The UKHSA review could not establish the minimum amount needed to cause dehydration. [S01][s01] |
| Does research validate a fixed millilitre penalty for each beer? | Not for general daily consumer use. | Older heuristics exist; prospective validation of a Watered-like daily algorithm was not found. [S05][s05] [S08][s08] [S09][s09] |
| Is beer an evidence-backed rehydration recommendation? | Evidence is insufficient to recommend it for this purpose. | The focused exercise review rates relevant evidence as very low certainty. [S02][s02] |
| Does drinking water cancel alcohol's effects or reliably prevent a hangover? | No. Hydration is only one part of the picture. | Public-health guidance and hangover research do not support that promise. [S28][s28] [S29][s29] [S30][s30] |
| Can Watered show something useful without inventing a water debt? | Yes: estimated alcohol consumed, fluid logged and appropriately qualified context. | A product inference, not a clinical trial finding. A separate alcohol display does not settle hydration credit policy. |

**Research recommendation:** make alcohol visible as its own exposure measure; subject any numeric hydration adjustment to a separate evidence and safety decision. Do not describe either the existing formula or a replacement as measured dehydration. The provisional product direction agreed on 11 October is recorded below and does not change this evidence assessment.

## Questions And Method

### Questions

1. What happens to urine output, fluid retention and hydration after alcohol?
2. How do dose, strength, fluid volume, initial hydration, food, exercise, heat and time change the result?
3. Where did the familiar ten-to-one water-loss rule originate, and what units does it use?
4. Do public-health bodies recommend a calculable replacement quantity?
5. What is known about water, hangovers and alcohol-related harm?
6. What can responsibly become an app calculation, label or interaction?

### Approach

This is an AI-assisted, single-reviewer **structured scoping review**, not a registered systematic review. It combines web-indexed searches of PubMed/PMC, journal and university repositories, official health publications, and reference chasing. It includes human experiments, systematic and narrative reviews, physiological reference material and public-health guidance. Primary articles were preferred when resolving numerical claims.

The search extended to material available on 10 October 2026, including 2024-2026 publications. Older work was retained because contemporary recommendations still cite it. Search dates inside a review are distinguished from its publication date: a new publication can summarise substantially older evidence.

Animal studies, supplement marketing, general claims about wine's health benefits and app marketing were not used to set hydration coefficients. Clinical disease and case reports were considered for safety boundaries, not extrapolated into normal drinking calculations.

No independent duplicate screening, statistical meta-analysis, author correspondence or full retraction audit was performed. Coverage cannot honestly be described as every bulletin or journal. Retrieval restrictions and sources not fully inspected are recorded below.

## What The Measurements Mean

The app should not collapse the following into one number:

| Term | Meaning | What it does not establish |
| --- | --- | --- |
| Beverage volume | Liquid consumed and logged. | The volume of water retained in the body. |
| Water content | Water in the drink, estimated from composition. | Net hydration after renal and other losses. |
| Ethanol exposure | Alcohol consumed, estimated from volume and ABV. | Blood alcohol concentration, impairment or remaining alcohol in the body. |
| Diuresis | Increased urine production. | A complete body-water deficit, unless all relevant inputs and losses are considered. |
| Fluid retention | In these trials, often drink intake minus subsequent urine output. | A permanent percentage of a drink that counts toward a daily target. |
| Net fluid balance | Inputs minus the losses counted by a particular protocol. | A universally comparable measure if studies count different losses or start from different baselines. |
| Hydration status | A physiological state assessed using context and multiple measures. | Something established by a drink log alone. |
| Goal progress | Watered's calculation against a chosen target. | A diagnosis that the user is adequately hydrated or safe. |

The distinction between volume and hydration assessment is consistent with the multidisciplinary dehydration consensus. Wijnen's trial illustrates how protocol-defined fluid retention and net fluid balance differ. [S39][s39] [S23][s23]

An increased urine volume compared with a control is also different from an absolute loss of more water than was consumed. Conversely, a positive fluid balance does not make an alcoholic beverage healthy. These are separate endpoints. [S19][s19] [S25][s25] [S33][s33]

### Mechanism, without oversimplifying it

Vasopressin, also called antidiuretic hormone, helps conserve water. Alcohol can interfere with this regulation, but the response is not a constant suppression that continues proportionally with every drink. Human hormone studies show changing responses during intoxication and later recovery; nausea and other physiological stimuli complicate the relationship. [S12][s12] [S13][s13]

Early increased excretion can be followed by an antidiuretic phase. A modern copeptin study, using a marker associated with vasopressin secretion, also found time-dependent changes. This argues against modelling an early laboratory effect as a permanent, mechanically accumulating loss. It does not prove that later compensation fully protects every user. [S15][s15] [S26][s26]

## Reviews And Public-Health Guidance

### Evidence syntheses

| Source | What it contributes | Important qualification |
| --- | --- | --- |
| **UKHSA, published 2025** [S01][s01] | Rapid review specifically asking how much alcohol causes dehydration; 14 included studies. Did not establish a reliable minimum amount or general dose-to-dehydration relationship. | Search ended 28 July 2023; prepared in 2023. Small, heterogeneous studies and limited appraisal. This does not mean no studies ever varied alcohol dose. |
| **Exercise rehydration systematic review, 2025 journal issue** [S02][s02] | Three beer trials, 38 participants; evidence insufficient to recommend beer for rehydration. Relevant outcomes rated very low certainty. | Search ended 1 June 2022. Restricted exercise question, not a daily-life alcohol calculator. The linked ILCOR evidence review overlaps, rather than providing independent replication. [S38][s38] |
| **Got Beer?, 2021** [S03][s03] | Review of 16 beer-and-exercise studies. Discusses lower-strength beer, accompanying non-alcoholic fluid and sodium as modifiers of retention. | Broader exercise scope. Findings about particular strengths and volumes are not a universal safe-ABV boundary or a recommendation to use alcohol for hydration. |
| **Morris and colleagues, 2024** [S04][s04] | Heat-stress scoping review: eight studies, 93 participants, all male. Hydration effects were inconsistent; the highest-dose experiment showed clearer adverse markers. | Search to October 2023. Short, controlled exposures provide limited evidence for prolonged heatwaves, vulnerable people or real-world behaviour. |
| **Ruggiero and colleagues, 2026** [S41][s41] | Eight-study review of beer/wine alongside physical activity; includes adverse acute rehydration and recovery findings. | Search limited to 2000-2025 and broader metabolic/endocrine questions. Not a new direct validation of an alcohol-water coefficient; its broad conclusions should be checked against the individual hydration experiments. |

These reviews repeatedly draw on the same small experiments. Five reviews mentioning a study do not turn that study into five independent observations.

### Reference documents and health guidance

| Source | Relevant position | Implication for Watered |
| --- | --- | --- |
| **EFSA water reference values, 2010** [S05][s05] | Discusses time-dependent effects and an older estimate of 10 ml additional urine per gram of alcohol, with qualifications. | Authoritative historical discussion, not a validated per-drink app prescription. |
| **WHO, Nutrients in Drinking Water, 2005** [S06][s06] | Its water-requirements discussion repeats an alcohol correction assumption and its limitations, including compensation over time. | A chapter discussing intake estimation is not a WHO recommendation to prescribe a fixed glass of water per alcoholic drink. |
| **US Institute of Medicine, 2005** [S07][s07] | Discusses transient diuresis, subsequent regulation and the influence of prior hydration. | Useful physiological context, not an individually validated daily water-debt formula. |
| **NIAAA, Hangovers** [S30][s30] | Describes mild dehydration among several contributors to hangover symptoms, alongside other physiological effects. | Do not reduce hangovers to a missing-water calculation or promise prevention through completing a target. |
| **NHS, cutting down** [S31][s31] | Advises water before drinking and alternating alcoholic drinks with water or non-alcoholic drinks. | Supports practical, non-numeric guidance. It does not supply a physiological offset coefficient. |
| **CDC/NIOSH, heat recommendations** [S32][s32] | Advises avoiding alcohol in occupational heat-stress prevention. | Retain heat-related caution; a narrow neutral laboratory result does not replace prevention guidance. |
| **WHO, Alcohol, 2024** [S33][s33] | Alcohol has risks beyond dehydration; no consumption pattern is risk-free. | A positive hydration contribution must not be presented as health approval. |
| **NATA fluid replacement statement, 2017** [S34][s34] | Addresses individual fluid needs and risks from both insufficient and excessive replacement. | Avoid open-ended instructions to force extra water to clear an app debt. |

EFSA's cited discussion refers to habitual alcohol intake of at least 50 g/day when considering intake corrections, alongside a separate high-caffeine condition. That is **not** a safe-drinking threshold, an instruction to ignore lower doses, or a validated trigger for Watered. EFSA's reference intake also includes water from food, not only logged beverages. [S05][s05]

The 2025 occupational-medicine forum article is useful additional discussion of conflicting hydration advice, but it is an opinion piece, not official CDC policy merely because a copy is hosted in CDC's repository. The older Canadian heat brief is explicitly archived and should not be presented as current guidance. [S42][s42] [S45][s45]

## Human Study Evidence

The following is an evidence map, not a pooled effect estimate. Crossover experiments compare participants with themselves; that is a legitimate design. Main limitations are small samples, narrow populations, variable protocols, uncertain generalisability and, in some cases, limited blinding or reporting.

**Access key:** F = relevant full-text sections inspected; A = original abstract inspected; I = indexed full-text excerpts inspected, with incomplete direct retrieval; L = historical lead identified but original results not independently extracted. A/I entries should be checked against complete papers before supporting a production coefficient.

### Mechanistic and resting studies

| Study | Design and exposure | Finding and interpretation | Access |
| --- | --- | --- | --- |
| **Eggleton, 1942** [S10][s10] | Historical human alcohol-diuresis experiments, repeatedly cited as the basis for later estimates. | Original scanned results were not successfully re-extracted in this review. Later publications differ in how they express the rule. Do not treat a secondary citation as independent verification of the original methods or a universal coefficient. | L |
| **Rubini, Kleeman and Lamdin, 1955** [S11][s11] | Early work on alcohol, water and electrolyte excretion. | Important mechanistic citation trail. Full numerical results were not retrieved here; no new quantitative conclusion is drawn from this paper. | L |
| **Linkola and colleagues, 1978** [S12][s12] | Seven healthy men studied during intoxication and hangover. | Vasopressin increased in several participants during intoxication and later hangover; responses were particularly pronounced with nausea/vomiting. Hormone suppression alone did not explain the observed diuresis. Not a replacement-water trial. | A |
| **Eisenhofer and Johnson, 1982** [S13][s13] | Four subjects received 75 ml ethanol over 60 minutes; a separate small experiment examined osmotic regulation. | Vasopressin initially fell and later rose despite continuing alcohol absorption; water clearance changed with it. Supports a time-dependent mechanism, not a constant water loss per drink. | A |
| **Jones, 1990** [S14][s14] | Healthy fasting men received different doses, 0.51, 0.68 or 0.85 g/kg; urine followed for 7-8 hours. | Urine production peaked early and varied considerably, then returned toward ordinary rates while alcohol remained measurable. A dose-varied experiment exists, but it does not establish a daily hydration-target correction. | A |
| **Taivainen and colleagues, 1995** [S15][s15] | Eight healthy men; 1.2 g/kg evening alcohol versus a matched non-alcoholic condition, followed into the morning. | Early diuresis was followed by later antidiuresis and altered responses to a water load. Timing matters; the high-dose experimental protocol is not consumer drinking advice. | A |
| **Bendtsen and Jones, 1999** [S40][s40] | Seven volunteers; 1 L beer containing 44 g ethanol, followed later by 500 or 1,000 ml water. | Investigated urinary ethanol, creatinine and osmolality. Urine production varied with both alcohol phase and later water intake. Helpful for understanding measurements, not a controlled validation of a fixed replacement requirement. | A |
| **Polhuis and colleagues, 2017** [S25][s25] | Older men; diet-controlled crossover comparing beer, wine and spirits, each supplying 30 g ethanol, with their volume-matched non-alcoholic counterparts. | Wine and spirits produced small early differences in urine output; beer did not. Differences were not evident in 24-hour urine totals. The drink volumes differed between beverage types: this is not an equal-volume comparison of beer, wine and spirits. | A/I |
| **Sailer and colleagues, 2020** [S26][s26] | Ten healthy men; beer, beer with additional water or stock, and water-control interventions; sodium-water regulation followed for 12 hours. | More urine with alcohol and later changes in copeptin, sodium and urine concentration. The primary early copeptin comparison was not significant. Supports physiological complexity; it does not establish that drinking water is useless. | I |

### Exercise, beer and fluid replacement

| Study | Design and exposure | Finding and interpretation | Access |
| --- | --- | --- | --- |
| **Shirreffs and Maughan, 1997** [S16][s16] | Six men after approximately 2% exercise-related body-mass loss; about 2.2 L, replacing 150% of loss, at 0%, 1%, 2% or 4% alcohol. | Total six-hour urine output did not differ significantly across conditions; blood/plasma-volume restoration was slower with 4%. Different physiological endpoints give different answers. This is not proof of a universal 2% or 4% threshold. | A; sample detail cross-checked against S23 |
| **Hobson and Maughan, 2010** [S17][s17] | Twelve men; 1 L of 0% or 4% beer, tested when normally hydrated and after induced hypohydration. | Four-hour urine output was 1,279 versus 1,121 ml in the normally hydrated conditions: 158 ml more with alcohol. In hypohydration, 261 versus 174 ml: an 87 ml difference that did not reach conventional significance, p=0.057. Starting state strongly changes the response. | A |
| **Desbrow and colleagues, 2013** [S18][s18] | Seven men after about 2% loss; 150% replacement with lower/full-strength beer, with or without sodium. | Lower-alcohol beer with added sodium performed better than full-strength comparisons. There was no plain-water or alcohol-free control, so this cannot isolate an alcohol-only penalty. Large replacement volumes limit everyday applicability. | A |
| **Flores-Salamanca and Aragon-Vargas, 2014** [S19][s19] | Eleven men after exercise in heat and about 2% loss; approximately 1.6 L water, low-alcohol beer or 4.6% beer. | Three-hour urine output was 1,218 ml with regular beer versus 774 ml with water, a 444 ml difference, p=0.043. Balance was also impaired after alcohol. A clear counterexample to saying beer always behaves like water, but not a universal per-bottle coefficient. | A |
| **Jimenez-Pavon and colleagues, 2015** [S20][s20] | Sixteen active men after running in heat; up to 660 ml of 4.5% beer **followed by water**, versus water alone. | No significant differences in the measured hydration outcomes during the short recovery period. The intervention is beer plus additional water, not beer as the only replacement fluid. | I |
| **Desbrow and colleagues, 2015** [S21][s21] | Twelve men after about 2% loss; 150% replacement, comparing 2.3% and 3.5% formulations with different sodium additions. | The lower-alcohol, higher-sodium formulation improved retention relative to the other formulations; none fully restored balance by the final assessment. This does not make ordinary beer an electrolyte treatment. | A/I |
| **Maughan and colleagues, 2016** [S22][s22] | Beverage Hydration Index trial: 72 normally hydrated, fasting men; each tested water and three of 12 other beverages, 1 L over 30 minutes. | Lager did not produce significantly different four-hour urine output from water. Not every participant tested every beverage. A relative short-term retention index is not a percentage to assign to a daily hydration goal. | A |
| **Wijnen and colleagues, 2016** [S23][s23] | Eleven men after about 1% loss; around 736 ml of 0%, 2% or 5% beer, water or sports drink; five-hour follow-up. | The 5% beer produced more urine than sports drink at one hour; final cumulative urine and net fluid balance did not significantly differ across conditions. All conditions incompletely restored losses. Limited power and a small exposure restrict conclusions. | F |
| **Castro-Sepulveda and colleagues, 2016** [S24][s24] | Seven male soccer players; 700 ml beer, non-alcoholic beer or water before exercise. | Examined fluid and electrolyte responses. Its small sample and pre-exercise design do not establish a general alcohol hydration ratio or justify preferring beer to water. | A |
| **Marley and colleagues, 2024; online 2023** [S27][s27] | Eight men; 48 g alcohol consumed before prolonged cycling, compared with a non-alcoholic condition. | Urine production accelerated initially, but final cumulative urine did not differ; heart rate increased. Alcohol effects beyond water balance remain relevant even where the final urine comparison is neutral. | A/I |

### Hangover and additional water

| Study or review | Contribution | Limit |
| --- | --- | --- |
| **Mackus and colleagues, 2024** [S29][s29] | Reviews thirst, water consumption and hangover symptoms; argues that dehydration and hangover should not be treated as the same condition. | Much of the evidence is observational. Association, symptom reporting and absence of benefit do not establish that all symptoms are physiologically independent of hydration. Commercial relationships are disclosed. |
| **Imai and colleagues, 2026** [S28][s28] | Randomised crossover study in 13 Japanese men with a specified ALDH2 genotype; 1.3 g/kg alcohol with or without additional water during consumption. No demonstrated next-day hangover benefit from the extra-water intervention. | Both conditions also permitted later water. The study did not measure urine balance or hydration biomarkers. It cannot show that water fails to rehydrate. Small, selected sample; alcohol-industry employee involvement. |
| **Pittler and colleagues, BMJ, 2005** [S44][s44] | Systematic review of hangover prevention/treatment trials found no compelling basis for the tested remedies. | Older, broad remedy review, not a controlled test of a modern app's water recommendation. Included as background, not the sole basis for current conclusions. |

### Appraisal across studies

- **Population:** the core experiments overwhelmingly involve men, often healthy and active. One older-men trial does not fill the gaps for women, frailty, pregnancy, adolescents or illness.
- **Sample size:** many experiments contain 6-16 participants. A non-significant result may reflect an imprecise estimate, not equivalence.
- **Outcomes:** urine volume, body mass, sodium, osmolality, blood/plasma volume and symptoms are not interchangeable. A hydration claim should name the endpoint.
- **Time:** effects observed after one hour can differ from results at five or 24 hours. A fixed daily deduction has no explicit representation of this.
- **Controls:** alcohol-free beer, water, sports drinks and volume-matched versions answer different questions. Adding water or sodium changes the intervention.
- **Blinding:** beverage taste and effects can make allocation apparent. Wijnen explicitly reports that participants could identify their drinks. [S23][s23]
- **Independence:** Polhuis discloses three authors' Dutch Beer Institute employment. Consider potential conflicts alongside design, rather than automatically dismissing findings. [S25][s25]
- **Funding:** several hydration and beer publications have beverage-sector support or relationships. Benelam and Wyness acknowledge National Hydration Council support. The source register separates verified disclosures from those not checked. [S08][s08]
- **Reporting:** the extraction does not supply unreported confidence intervals or reconstruct crossover uncertainty from group standard deviations. A valid pooled estimate would require the relevant paired data and compatible endpoints.

## Why The Results Differ

### Dose, strength and volume are separate variables

At fixed beverage volume, increasing ABV also increases ethanol dose. At fixed ethanol dose, stronger drinks supply less accompanying liquid. A comparison changing both cannot establish that strength alone causes the result. This is particularly important when reading equal-ethanol beer/wine/spirits comparisons. [S25][s25]

The available studies span small servings to rapid intake of more than two litres, sometimes after exercise and deliberate fluid restriction. There is no sound basis for assuming every result scales linearly down to a 330 ml can or up to an entire evening. [S16][s16] [S18][s18] [S20][s20]

### The body responds to its starting condition

Kidneys excrete surplus water and conserve it when needed. The matched normally hydrated/hypohydrated experiment is particularly useful because the same nominal alcoholic drink produced different urine responses depending on starting state. A drink catalogue cannot know that state from the drink name alone. [S17][s17]

### Longer observation changes the question

Short-term diuresis, slower restoration after exercise and unchanged 24-hour urine can coexist. An early inconvenience or impairment should not be dismissed because the final total converges; nor should the early difference automatically be carried indefinitely as a debt. [S15][s15] [S16][s16] [S26][s26]

### Heat and sport need their own caution

The heat review found thin evidence, not a broad demonstration of safety. Its all-male, short-exposure experiments leave important real-world questions unresolved. Occupational prevention advice still discourages alcohol during heat exposure. [S04][s04] [S32][s32]

Exercise recovery studies should not be translated directly into ordinary sedentary drinking, and ordinary drinking studies should not become sports-rehydration advice. The 2021 exercise review and 2026 broader activity review also address outcomes beyond hydration; those outcomes must not be hidden by a single positive fluid number. [S03][s03] [S41][s41]

### What the evidence does not settle

It does not establish that all alcoholic fluid should count fully, that none should count, or that a particular deduction works for everyone. It also does not establish a compensatory daily-goal increase that prevents alcohol-related harm. These are unresolved product policies, not conclusions to manufacture by averaging incompatible experiments.

## Audit Of The Existing Formula

### Documented Watered rule

The existing wiki documents this first-pass calculation:

```text
estimated contribution = beverage volume - (beverage volume * ABV fraction * 10)
```

Here, volume is in millilitres and ABV is a fraction, so the expression effectively subtracts **10 ml per ml of ethanol**. This section audits the documented rule; it is not a verification of every current code path or catalogue entry.

### The citation trail

| Source | What it actually supplies | Evidential status |
| --- | --- | --- |
| Eggleton, 1942 [S10][s10] | Historical experimental origin repeatedly cited by later authors. | Original quantitative derivation still needs direct re-extraction. |
| Stookey, 1999 [S09][s09] | Assumes 10 ml loss per **gram** of alcohol in a reanalysis of dietary water-intake data. | Modelling assumption applied to survey data, not new validation of individual fluid loss. |
| WHO volume, 2005 [S06][s06] | Discusses that intake-correction approach and its assumptions. | Secondary reference discussion; not a universal replacement instruction. |
| Benelam and Wyness, 2010 [S08][s08] | Gives an illustrative table using 10 ml per **millilitre** of alcohol, producing positive and negative drink contributions. | Narrative review and worked heuristic. This matches the documented Watered arithmetic. |
| EFSA, 2010 [S05][s05] | Uses **grams**, with contextual qualifications. | Authoritative discussion, but does not validate the millilitre-based version or an app implementation. |

This is not enough to declare which author introduced an error: that requires the original experimental derivation. It is enough to identify a discrepancy that must be resolved before claiming a well-established numerical rule.

### Unit difference

Using ethanol density of approximately 0.789 g/ml, as used in Wijnen's methods: [S23][s23]

```text
ethanol volume = beverage volume * ABV fraction
ethanol mass = ethanol volume * 0.789

volume-based heuristic loss = ethanol volume * 10
mass-based heuristic loss = ethanol mass * 10
```

The volume-based calculation produces about **26.7% more estimated loss** than the gram-based calculation for the same drink. That difference is arithmetic, not evidence that either result measures the user's actual loss.

| Illustrative drink | Ethanol volume | Ethanol mass | Contribution using 10 ml/ml | Contribution using 10 ml/g |
| --- | ---: | ---: | ---: | ---: |
| 330 ml beer, 5% ABV | 16.50 ml | 13.02 g | 165.0 ml | 199.8 ml |
| 175 ml wine, 13% ABV | 22.75 ml | 17.95 g | -52.5 ml | -4.5 ml |
| 25 ml spirits, 40% ABV | 10.00 ml | 7.89 g | -75.0 ml | -53.9 ml |

**These are comparisons of formulas, not recommended replacement volumes or proposed new defaults.** Both examples start from gross beverage volume. A genuine composition estimate is a separate question; non-ethanol volume is not automatically pure water.

The formula's zero crossing is also purely mathematical. At 10% ABV the volume-based version reaches zero; with the density conversion the mass-based version reaches zero at about 12.7%. Neither point has been established here as a physiological threshold.

### Why changing units would not finish the problem

Fixing a unit mismatch is necessary if that rule is retained, but does not validate the model. It would still assume linearity across dose, time and hydration state; extrapolate between populations; and convert a urine-response estimate into daily goal advice. Those steps need their own justification.

A warning label cannot turn a poorly supported quantity into a clinically validated one. Equally, uncertainty about a coefficient is not a reason to conceal alcohol intake or state that alcohol has no hydration effect.

## Competitor Behaviour

The following is **user-reported behaviour from My Water**, not a replicated audit of its current code, settings or algorithm. The reported beer entry's ABV and the rationale behind its calculation have not been independently established. The product website is [My Water](https://mywaterapp.me).

| Logged drink | Reported hydration credit | Reported target change |
| --- | ---: | ---: |
| 500 ml water | 500 ml | None reported |
| 200 ml juice | 110 ml | None reported |
| 200 ml coffee | 160 ml | None reported |
| Another 200 ml coffee | 160 ml | None reported |
| 500 ml electrolyte drink | 450 ml | None reported |
| 330 ml beer | 0 ml | +198 ml |
| **Total** | **1,380 ml** | **+198 ml** |

Total beverage volume is 1,930 ml. With an illustrative starting goal of 2,000 ml, that accounting leaves 818 ml: `2,000 + 198 - 1,380`. This describes the reported product behaviour, not a measured water deficit.

The interaction clearly communicates that alcohol changes the day. That is a useful design observation. It does not demonstrate that the number 198 ml is clinically correct, that it applies to every beer, or that Watered should copy it.

### Avoid a hidden accounting error

For a model assigning beverage credit `W` and a hypothetical loss `L`, the following ledgers have the same effect on remaining goal:

```text
Reduced credit:       goal - (W - L)
Separate adjustment: (goal + L) - W
```

But giving zero credit **and** adding `L` produces a different result. It must not be described as merely moving the same deduction from one side of the interface to the other. Applying both reduced credit and a separate loss adjustment can also count the proposed effect twice.

This is a product-accounting observation. It does not validate `W`, `L`, or the competitor's rationale.

## Options For Watered

### A separate alcohol measure

Alcohol exposure can be estimated from logged volume and ABV without pretending to know the resulting water deficit:

```text
estimated ethanol consumed in grams = volume in ml * ABV fraction * 0.789
```

For **five 330 ml beers at an assumed 5% ABV**, that is 1,650 ml beverage volume, 82.5 ml ethanol and approximately **65.1 g alcohol**. This is intake, not alcohol remaining in the body, and not an estimate of blood alcohol concentration.

Local units can be derived separately: the UK unit represents 10 ml, approximately 8 g, of ethanol; a US standard drink represents 14 g. The example is 8.25 UK units or approximately 4.65 US standard drinks. These measures should be labelled, not treated as interchangeable counts of glasses. [S36][s36] [S37][s37]

Known volume and strength make exposure more directly estimable than physiological water loss. Uncertain serving sizes or assumed ABV must remain visible sources of uncertainty.

### Compare the product policies

| Option | Advantage | Disadvantage or unresolved requirement |
| --- | --- | --- |
| **Reduced hydration credit** | Fits the existing contribution model; one main progress calculation. | Hides the distinction between fluid consumed and estimated loss; a fixed coefficient can imply unjustified precision. Negative values can be confusing. |
| **Separate alcohol-related target adjustment** | Clearly shows that alcohol changes the day while preserving a fluid-intake record. | Still requires an evidence-backed magnitude. Can imply that completing extra water compensates for alcohol. Must avoid double counting and unchecked accumulation. |
| **Alcohol exposure plus contextual guidance, without numeric water debt** | Shows a meaningful effect on the interface using more directly estimable data; avoids presenting an unvalidated replacement requirement. | Does not answer the separate question of hydration credit. May feel less prescriptive than competing trackers; needs thoughtful explanation and design. |
| **Time- and context-dependent physiological model** | Could represent the research more faithfully in principle. | Requires inputs the app does not reliably know and validation not supplied by these studies. Considerable complexity and risk of false personalisation. Not justified merely by adding weather or body weight. |

The evidence alone does **not** select one of these policies. The subsequent product discussion selected a separate supplementary water recommendation for further development, with the conditions recorded below. This is a product choice, not a finding that a particular replacement dose has been validated.

### Proposed alcohol-aware day

Design considerations supporting the provisional direction; detailed implementation remains open:

- A known alcohol-containing entry reveals an alcohol section alongside the day's fluid/hydration and caffeine information.
- It displays estimated alcohol consumed, derived from the recorded serving and strength, rather than a vague penalty score.
- It offers restrained, sourced context. It does not celebrate alcohol as a way to complete a hydration target.
- Hydration contribution policy remains explicit and independently decided; adding the section does not silently make alcohol count at 100% or 0%.
- A day boundary is a reporting boundary, not evidence that alcohol has cleared. No midnight reset should imply sobriety or physiological recovery.
- Unknown ABV is not zero. Partially known totals should say so rather than silently undercounting.
- Deleting or correcting an entry updates the reported intake. Catalogue updates should not rewrite historical estimates automatically.

### Data and architecture implications

These are implications of the agreed immutable-history approach, not instructions to introduce a new model immediately:

| Data concern | Reason to preserve the distinction |
| --- | --- |
| Logged amount and timestamp | Describe what the user recorded, independently of later interpretation. |
| ABV and its provenance | Distinguish product-specific values, catalogue defaults, overrides and unknowns. |
| Estimated ethanol exposure | A reproducible quantity with explicit units; not a BAC estimate. |
| Composition-based water estimate | Separate from any modelled hydration effect or goal adjustment. |
| Rule/version used at logging | Prevent future research updates silently rewriting past contributions. |
| Optional adjustment and its basis | Keep an unmeasured heuristic distinguishable from logged or composition-derived data. |
| Goal history | Preserve the user's chosen goal separately from any future contextual adjustment. |

HealthKit needs its own semantic decision. Do not export a negative hydration contribution or an extra-water goal as if it were a consumed quantity. Existing separate water/caffeine export boundaries should remain explicit; this review does not approve a new alcohol export type or change the existing export policy.

## Provisional Product Direction

**Agreed on 11 October 2026. Documentation only; not implemented or clinically reviewed.** See also [Decision Log](https://github.com/franksedivy/watered-ios/wiki/Decision-Log).

### Agreed behaviour

- Preserve the user's base daily hydration goal. Alcohol does not rewrite the saved goal or its history.
- Logging alcohol reveals a visible warning and a separate **Suggested additional water** segment alongside ordinary daily progress.
- Use approximately **350 ml alongside a typical alcoholic drink** as the provisional starting recommendation. Further alcoholic drinks can increase the supplementary recommendation, but serving definitions, accumulation rules and limits are not yet agreed.
- Credit water already logged alongside the drinking period toward the recommendation. Do not require the user to drink the same amount again because the warning appeared later.
- Show estimated alcohol consumed separately from hydration progress. Do not present it as blood alcohol concentration, alcohol remaining in the body or current impairment.
- Keep the warning visible when the water goal is reached. Completing either target does not mean alcohol's effects have been cancelled.

The intended daily presentation remains one intake record, not duplicate drink entries. The exact allocation of progress between the main and supplementary segments still needs definition, including what qualifies as water logged alongside alcohol. Neither full hydration credit nor zero credit for beer or wine has been agreed.

### Basis for the starting quantity

| Source | Guidance | What it supports |
| --- | --- | --- |
| NHS, *Tips on cutting down on alcohol* | Alternate alcoholic drinks with water or other non-alcoholic drinks; no volume specified. | A practical alternating-drinks behaviour, not a numerical replacement formula. [S31][s31] |
| Cleveland Clinic, *Why Does Alcohol Dehydrate You?*, 15 May 2026 | A registered dietitian recommends 12 US fluid ounces of water after each alcoholic drink, approximately 355 ml. | A concrete glass-sized recommendation to support hydration and slow alcohol intake. It is clinician advice, not a controlled-trial estimate of fluid loss. [S46][s46] |

The **350 ml** candidate rounds the Cleveland Clinic advice for product exploration. It is not derived from the historic ten-to-one formula, an ABV threshold or a claim that one beer causes 350 ml of dehydration. Only the stated practical advice is being used here; this does not endorse every physiological generalisation in that article.

Neither source establishes that this water must be consumed **in addition to an already-completed daily goal**. Presenting a supplementary target is Watered's product interpretation and requires review. The evidence does not establish an unlimited linear rule per bottle, a dose per gram of ethanol or a universal safety cap.

### Warning and presentation

Proposed short warning, reflected in the design exploration:

> **Alcohol affects hydration**
> Alcohol can increase fluid loss. Alternate alcoholic drinks with water.

Supporting explanation:

> Drinking water does not reduce alcohol's intoxicating effects.

Use **Suggested additional water**, not **dehydration**, **water owed** or **alcohol compensated**. A logged or backdated drink does not establish that the user is currently under the influence. An extended bar must show the actual recommendation rather than an arbitrary fixed endpoint such as 125%.

### Decisions required before implementation or release

| Decision | Unresolved detail |
| --- | --- |
| Main-goal contribution | What beer, wine and other alcoholic drinks contribute, and what the main progress measure represents. Avoid applying the old alcohol deduction and a new compensatory target without an explicit rationale. |
| Typical serving | How volume, strength and mixed drinks affect the recommendation. A bottle is not a standard alcohol dose, and a log entry can contain multiple servings. |
| Accumulation and limits | How the recommendation grows, its time horizon and a clinically reviewed stopping rule. No unlimited catch-up requirement is approved. |
| Crediting water | Which logged drinks qualify, the time window, and how existing water advances the two segments without duplicate accounting. |
| Corrections and history | Behaviour for backdated, edited or deleted entries; policy versioning without silently recalculating historical contribution estimates. |
| Uncertain alcohol content | How assumed, unknown and trace ABV affect activation and presentation. |
| Safety review | Wording, pacing, medical exceptions and prescribed fluid restrictions. The app must not encourage forced or rapid drinking to complete a bar. |

Clinical review is required before shipping the numerical recommendation. The current approval is for the product direction and a starting quantity to evaluate, not for a personalised treatment or production calculation.

## Safety And Communication

### Do not imply that water neutralises alcohol

Water can be relevant to fluid intake without reversing intoxication, sleep disruption or the wider health risks of drinking. Hangover symptoms are not a reliable meter of a calculable water deficit. A completed Watered target must not mean that the alcohol has been offset. [S30][s30] [S33][s33]

The 2026 water-and-hangover trial is particularly easy to misread: its negative symptom result is not a finding that water has no hydration value. It did not measure that endpoint. [S28][s28]

### Do not create an unlimited catch-up instruction

An app that repeatedly increases a target can encourage unnecessary or rapid fluid intake. Excess water is not automatically harmless. Sports guidance recognises overhydration risk, and the beer-potomania literature describes severe hyponatraemia in a different, high-intake/low-solute clinical context. Case reports establish a possible hazard, not its incidence among ordinary beer drinkers. [S34][s34] [S35][s35]

No numeric safety cap, hourly drinking prescription, electrolyte dose or treatment recommendation is proposed here. Those would require a separate clinical review. The app should not override medical fluid restrictions.

### Language to review with a clinician

Possible direction:

> Alcohol logged today. This estimate tracks alcohol consumed, not alcohol remaining in your body. Water does not cancel alcohol's effects.

Avoid:

- "Drink this much and you will be rehydrated."
- "Your alcohol has been compensated for."
- "You are safe to drive."
- "Beer below 4% cannot dehydrate you."
- "Water prevents a hangover."
- "You are dehydrated" based only on an incomplete drink log.

People with alcohol dependence, kidney or liver disease, pregnancy, medication interactions or prescribed fluid restrictions are outside the evidential basis for a generic personalised replacement calculation. Watered should not provide a detoxification or treatment plan.

## Decisions And Further Work

### What this review changes in our understanding

1. The historical alcohol adjustment deserves investigation rather than being dismissed as invented.
2. The gram-versus-millilitre discrepancy is material and unresolved at the original-experiment level.
3. There is evidence of alcohol-related diuresis, but not a validated universal daily-goal penalty.
4. Neutral findings from small beer studies do not establish equivalence, safety or full hydration credit for every alcoholic drink.
5. Making alcohol exposure understandable without disguising model uncertainty remains important. The provisional product direction now combines this with a separately labelled water recommendation; its numerical policy still needs review.

### Decisions still needed

| Decision | Evidence or discussion needed before implementation |
| --- | --- |
| Keep, replace or retire the existing formula? | Direct review of its derivation and a recorded product/clinical decision. Do not silently change 10 ml/ml to 10 ml/g and call the problem solved. |
| What does the main progress ring represent? | Beverage volume, estimated dietary water, hydration contribution or a different explicitly named metric. |
| How should the supplementary recommendation work? | The separate-target direction and approximately 350 ml starting candidate are provisional. Define serving, time window, accumulation, limits and crediting before implementation; obtain clinical review before release. |
| How should the agreed warning and exposure display be presented? | Final interaction and accessibility details; test that users do not read goal completion as sobriety or compensation. |
| How are defaults and unknown ABV handled? | Catalogue provenance, overrides and partial-total presentation. |
| How does this interact with history and export? | Versioned estimates and explicit separation of consumed quantities from interpreted effects. |

### Focused follow-up research

1. Obtain and independently re-extract Eggleton's original tables and methods. Resolve which conditions, participants and units support the later ten-to-one claim.
2. Ask a suitably qualified renal physiologist or hydration researcher to review the proposed interpretation, ideally with no relevant beverage-industry conflict.
3. Ask specifically whether any validated equation predicts additional daily water need from ethanol dose, not merely short-term urine output.
4. Retrieve full papers for the A/I entries before making a numerical production rule. Review study registration, primary endpoints, uncertainty and funding systematically.
5. Check newer heat research, including the registered **Ethanol Consumption in the Heat** study. A registry was located, but completed results were not verified in this review. [S43][s43]
6. If a candidate model emerges, require validation in an independent dataset and relevant populations. Do not tune a coefficient until it resembles a competitor's output.
7. Test comprehension of the alcohol-aware UI: can users distinguish fluid intake, alcohol exposure, goal progress and actual physiological status?

### Questions for expert review

- Is a whole-day compensatory amount scientifically defensible for a general healthy adult, or should advice remain qualitative?
- What measurement and time horizon would validate a hydration contribution estimate?
- Can initial hydration, food and repeated drinking be represented without uncollectable inputs?
- Is uncertainty too wide for a useful individual number even if an average effect exists?
- What wording could unintentionally encourage alcohol consumption or excessive water replacement?
- What additional restrictions apply in heat, exercise recovery or medical fluid restriction?

## Search Record And Limitations

### Coverage

Searches were performed on 10 October 2026. Sources accessed included web-indexed PubMed and PMC records; journal pages from physiology, nutrition, sports medicine and alcohol research; university-hosted manuscripts; UKHSA, WHO, EFSA, NIAAA, NHS and CDC/NIOSH publications; ILCOR material; and a ClinicalTrials.gov record.

A focused follow-up on 11 October checked practical water-alongside-alcohol guidance, re-read the NHS advice and added the Cleveland Clinic recommendation as S46. This was not a repeat of the full literature search or validation of a supplementary daily target.

The literature trail includes Journal of Physiology, Journal of Clinical Investigation, American Journal of Physiology, Journal of Applied Physiology, Alcohol and Alcoholism, Alcohol, Alcoholism: Clinical and Experimental Research, Nutrients, Nutrition Bulletin, Frontiers in Nutrition, Journal of Athletic Training, International Journal of Sport Nutrition and Exercise Metabolism, Applied Physiology, Nutrition, and Metabolism, Environmental Health, Endocrines and BMJ. These were reached through targeted searches and citation chasing, not a cover-to-cover search of every issue.

### Search themes and representative queries

Queries included broad combinations and exact-title/DOI follow-ups. This is a reproducibility aid, not a complete search-engine export or a claim that every database was queried directly.

| Search family | Representative queries used or targeted terms | Purpose |
| --- | --- | --- |
| Overall evidence | `alcohol dehydration systematic review randomized trial 2025 2026 ethanol water balance`; alcohol hydration diuresis | Find reviews, recent studies and conflicting findings. |
| Historical calculation | Eggleton alcohol diuresis; `10 ml` alcohol gram; Stookey 1999; Benelam Wyness hydration | Trace the coefficient and distinguish its units. |
| Regulation over time | alcohol vasopressin copeptin; Eisenhofer Johnson; Taivainen; Linkola; Sailer | Investigate mechanism and later compensation. |
| Exercise and heat | beer rehydration exercise; alcohol heat stress systematic review; Shirreffs Maughan; Desbrow; Flores-Salamanca | Identify conditions producing larger or smaller effects. |
| Everyday beverage comparisons | Polhuis beer wine spirits; Maughan beverage hydration index | Separate beverage strength, dose and fluid volume. |
| Water and hangovers | alcohol hangover water randomised trial; Mackus 2024; Imai 2026 | Avoid confusing rehydration with symptom prevention. |
| Health guidance | UKHSA minimum alcohol dehydration; EFSA water; WHO water alcohol; NIAAA hangovers; NHS alcohol water; NIOSH heat | Compare research with public-health advice. |
| Safety and gaps | beer potomania systematic review; alcohol heat trial registry; dehydration consensus | Check overhydration and generalisability boundaries. |

### Limitations that matter

- This review did not directly search subscription Embase, Web of Science, Scopus or SPORTDiscus databases. Published reviews using them were examined, but their searches are not our searches.
- English-language accessible material dominates. Non-English and unindexed literature may be missed.
- Several PMC/publisher pages returned access challenges or retrieval errors. Abstracts, legitimate repository copies and indexed original-text excerpts were used where available, and access is disclosed.
- The original 1942 quantitative derivation remains unresolved. Secondary repetition is not counted as independent validation.
- There was no exhaustive search of unpublished datasets, conference abstracts, theses or all trial registries, and no author contact.
- The review has not been independently clinically peer-reviewed. Its qualitative confidence assessments should not be presented as formal GRADE ratings.
- No reliable pooled coefficient was calculated. Protocol differences and missing paired uncertainty make a simple average misleading.
- Funding disclosures were checked for selected influential sources, not comprehensively for every study. "Not checked" does not mean "no conflict".
- Publication and search dates differ. The 2025 exercise review's evidence search ends in 2022; UKHSA's ends in 2023. Later studies were sought separately rather than assuming those reviews cover 2026.
- Journal publication, institutional hosting and a DOI do not by themselves establish methodological quality. Findings were considered in relation to design and relevance.

The stopping point is an extensive, traceable evidence map with explicit unresolved questions, not a claim that no undiscovered study can change the conclusion.

## Source Register

Links identify original articles, official publications or their PubMed records. Access codes refer to material actually inspected for this review, not merely whether a paper is nominally open access. Indexed excerpts do not equal an independent full-paper extraction.

### Reviews, historical model and reference works

- **S01. UK Health Security Agency.** *Minimum amount of alcohol to cause dehydration: a rapid evidence summary*. Published 2025; prepared 2023, search to 28 July 2023. **F.** [Official report][s01].
- **S02.** *Oral Rehydration Beverages for Treating Exercise-Associated Dehydration: A Systematic Review, Part II. The Effectiveness of Alternatives to Carbohydrate-Electrolyte Drinks*. Journal of Athletic Training, 2025;60:55-69; online publication preceded the issue. DOI: 10.4085/1062-6050-0686.22. **I.** [Article][s02].
- **S03.** *Got Beer? A Systematic Review of Beer and Exercise*. 2021. PMID: 34284350. **A.** [PubMed][s03].
- **S04. Morris, Ravanelli and Chaseling.** *The effect of alcohol consumption on human physiological and perceptual responses to heat stress: a systematic scoping review*. Environmental Health, 2024. DOI: 10.1186/s12940-024-01113-y. **A/I.** [PubMed][s04].
- **S05. EFSA Panel on Dietetic Products, Nutrition, and Allergies.** *Scientific Opinion on Dietary Reference Values for water*. EFSA Journal, 2010;8(3):1459. Alcohol discussion: printed page 35, section 5.1.2.1. **F.** [Official journal PDF][s05].
- **S06. World Health Organization.** *Nutrients in Drinking Water*. 2005. Water-requirements chapter, including the discussion around printed page 31. **I.** [WHO publication][s06].
- **S07. Institute of Medicine.** *Dietary Reference Intakes for Water, Potassium, Sodium, Chloride, and Sulfate*. 2005, water chapter. **I.** [National Academies chapter][s07].
- **S08. Benelam and Wyness.** *Hydration and health: a review*. Nutrition Bulletin, 2010. DOI: 10.1111/j.1467-3010.2009.01795.x. **F.** National Hydration Council support acknowledged. [Journal article][s08].
- **S09. Stookey.** *The diuretic effects of alcohol and caffeine and total water intake misclassification*. European Journal of Epidemiology, 1999. DOI: 10.1023/A:1007559725607. **A.** [PubMed][s09].

### Primary physiology and beverage studies

- **S10. Eggleton.** *The diuretic action of alcohol in man*. Journal of Physiology, 1942. DOI: 10.1113/jphysiol.1942.sp003973. **L:** scanned original identified, numerical derivation not independently extracted. [Archive][s10].
- **S11. Rubini, Kleeman and Lamdin.** *Studies on alcohol diuresis. I. The effect of ethyl alcohol ingestion on water, electrolyte and acid-base metabolism*. Journal of Clinical Investigation, 1955;34:439-447. DOI: 10.1172/JCI103092. **L.** [Journal record][s11].
- **S12. Linkola and colleagues.** *Plasma vasopressin in ethanol intoxication and hangover*. Acta Physiologica Scandinavica, 1978;104:180-187. DOI: 10.1111/j.1748-1716.1978.tb06265.x. **A.** [Journal abstract][s12].
- **S13. Eisenhofer and Johnson.** *Effect of ethanol ingestion on plasma vasopressin and water balance in humans*. American Journal of Physiology, 1982. DOI: 10.1152/ajpregu.1982.242.5.R522. **A.** [PubMed][s13].
- **S14. Jones.** *Excretion of alcohol in urine and diuresis in healthy men in relation to their age, the dose administered and the time after drinking*. Forensic Science International, 1990. DOI: 10.1016/0379-0738(90)90177-Z. **A.** [PubMed][s14].
- **S15. Taivainen and colleagues.** *Role of plasma vasopressin in changes of water balance accompanying acute alcohol intoxication*. Alcoholism: Clinical and Experimental Research, 1995. DOI: 10.1111/j.1530-0277.1995.tb01579.x. **A.** [PubMed][s15].
- **S16. Shirreffs and Maughan.** *Restoration of fluid balance after exercise-induced dehydration: effects of alcohol consumption*. Journal of Applied Physiology, 1997. DOI: 10.1152/jappl.1997.83.4.1152. **A.** [PubMed][s16].
- **S17. Hobson and Maughan.** *Hydration status and the diuretic action of a small dose of alcohol*. Alcohol and Alcoholism, 2010. DOI: 10.1093/alcalc/agq029. **A.** [PubMed][s17].
- **S18. Desbrow and colleagues.** *Beer as a sports drink? Manipulating beer's ingredients to replace lost fluid*. International Journal of Sport Nutrition and Exercise Metabolism, 2013. DOI: 10.1123/ijsnem.23.6.593. **A.** [PubMed][s18].
- **S19. Flores-Salamanca and Aragon-Vargas.** *Postexercise rehydration with beer impairs fluid retention, reaction time, and balance*. Applied Physiology, Nutrition, and Metabolism, 2014. DOI: 10.1139/apnm-2013-0576. **A.** [PubMed][s19].
- **S20. Jimenez-Pavon and colleagues.** *Effects of a moderate intake of beer on markers of hydration after exercise in the heat: a crossover study*. Journal of the International Society of Sports Nutrition, 2015. DOI: 10.1186/s12970-015-0088-5. **I.** [University-hosted paper][s20].
- **S21. Desbrow and colleagues.** *Manipulations to the alcohol and sodium content of beer for postexercise rehydration*. International Journal of Sport Nutrition and Exercise Metabolism, 2015. DOI: 10.1123/ijsnem.2014-0064. **A/I.** [PubMed][s21].
- **S22. Maughan and colleagues.** *A randomized trial to assess the potential of different beverages to affect hydration status: development of a beverage hydration index*. American Journal of Clinical Nutrition, 2016. DOI: 10.3945/ajcn.115.114769. **A.** [PubMed][s22].
- **S23. Wijnen and colleagues.** *Post-Exercise Rehydration: Effect of Consumption of Beer with Varying Alcohol Content on Fluid Balance after Mild Dehydration*. Frontiers in Nutrition, 2016. DOI: 10.3389/fnut.2016.00045. **F.** European Hydration Institute and Dutch Beer Institute support disclosed. [Full text][s23].
- **S24. Castro-Sepulveda and colleagues.** *Effects of Beer, Non-Alcoholic Beer and Water Consumption before Exercise on Fluid and Electrolyte Homeostasis in Athletes*. Nutrients, 2016. DOI: 10.3390/nu8060345. **A.** [PubMed][s24].
- **S25. Polhuis and colleagues.** *The Diuretic Action of Weak and Strong Alcoholic Beverages in Elderly Men: A Randomized Diet-Controlled Crossover Trial*. Nutrients, 2017. DOI: 10.3390/nu9070660. **A/I.** Dutch Beer Institute employment and funding relationships disclosed. [PubMed and conflict statement][s25].
- **S26. Sailer and colleagues.** *Effects of alcohol consumption on copeptin levels and sodium-water homeostasis*. American Journal of Physiology - Renal Physiology, 2020. DOI: 10.1152/ajprenal.00458.2019. **I.** [Journal paper][s26].
- **S27. Marley and colleagues.** *Effect of a moderate alcohol dose on physiological responses during rest and prolonged cycling*. Alcohol and Alcoholism, 2024; online 2023. DOI: 10.1093/alcalc/agad079. **A/I.** [PubMed][s27].
- **S28. Imai and colleagues.** *Water intake during drinking does not alleviate hangover symptoms*. Frontiers in Pharmacology, 2026. DOI: 10.3389/fphar.2026.1852528. **F.** Alcohol-industry employee involvement disclosed; hydration balance was not an outcome. [Full text][s28].
- **S40. Bendtsen and Jones.** *Impact of water-induced diuresis on excretion profiles of ethanol, urinary creatinine, and urinary osmolality*. Journal of Analytical Toxicology, 1999. DOI: 10.1093/jat/23.7.565. **A.** [PubMed][s40].

### Hangover, safety, guidance and supplementary material

- **S29. Mackus and colleagues.** *Alcohol hangover versus dehydration revisited: The effect of drinking water to prevent or alleviate the alcohol hangover*. Alcohol, 2024;121:9-18. DOI: 10.1016/j.alcohol.2024.07.006. **A/I.** Commercial relationships disclosed. [PubMed][s29].
- **S30. NIAAA.** *Hangovers*. Official public-health information, accessed 10 October 2026. **F/I.** [Fact sheet][s30].
- **S31. NHS.** *Tips on cutting down on alcohol*. Reviewed 9 April 2026; full page read on 11 October 2026. **F.** [Guidance][s31].
- **S32. CDC/NIOSH.** *Workplace Recommendations: Heat Stress*. Accessed 10 October 2026. **I.** [Recommendations][s32].
- **S33. WHO.** *Alcohol*. Fact sheet, 28 June 2024. **I.** [Fact sheet][s33].
- **S34. McDermott and colleagues.** *National Athletic Trainers' Association Position Statement: Fluid Replacement for the Physically Active*. Journal of Athletic Training, 2017. DOI: 10.4085/1062-6050-52.9.02. **A/I.** [PubMed][s34].
- **S35.** *Potomania and Beer Potomania: A Systematic Review of Published Case Reports*. Nutrients, 2025. DOI: 10.3390/nu17122012. **A/I.** Case-report evidence, not population incidence. [PubMed][s35].
- **S36. NHS.** *Alcohol units*. Reviewed 27 August 2024; accessed 10 October 2026. **F.** [Definitions and calculation][s36].
- **S37. NIAAA.** *What's a standard drink?* Accessed 10 October 2026. **F.** [US definition][s37].
- **S38. ILCOR.** *Oral rehydration solutions for treating exertion-related dehydration*, FA-WAS-584 systematic review. **I.** Related evidence work, not an independent additional set of trials. [Evidence review][s38].
- **S39. Lacey and colleagues.** *A multidisciplinary consensus on dehydration: definitions, diagnostic methods and clinical implications*. Annals of Medicine, 2019. DOI: 10.1080/07853890.2019.1628352. **A/I.** [PubMed][s39].
- **S41. Ruggiero and colleagues.** *Effects of Beer and Wine Consumption on Metabolic and Endocrine Health Outcomes in Relation to Physical Activity: A Systematic Review*. Endocrines, 2026;7(2):24. DOI: 10.3390/endocrines7020024. **I:** abstract and methods inspected; no independent re-extraction of all included studies. [Article][s41].
- **S42. Greenberg, Forst and Klein.** Occupational Medicine Forum discussion of hydration and beverage advice. Journal of Occupational and Environmental Medicine, 2025. DOI: 10.1097/JOM.0000000000003470. **I.** Opinion, not an official CDC recommendation. [Repository record][s42].
- **S43. ClinicalTrials.gov.** *Ethanol Consumption in the Heat*, NCT06935045. **L:** registry identified; results not verified. [Registry][s43].
- **S44. Pittler and colleagues.** *Interventions for preventing or treating alcohol hangover: systematic review of randomised controlled trials*. BMJ, 2005;331:1515. **I.** [Review][s44].
- **S45. National Collaborating Centre for Environmental Health.** *Heat Advice: Alcohol and Caffeine*. 2010, archived evidence brief. **I.** Historical context only. [Archived brief][s45].
- **S46. Cleveland Clinic.** *Why Does Alcohol Dehydrate You?* 15 May 2026; registered dietitian Julia Zumpano quoted; full page read on 11 October 2026. **F.** Practical patient guidance, not a clinical trial or validation of an extra daily water target. [Article][s46].

[s01]: https://assets.publishing.service.gov.uk/media/6932d5954bedc0e76230414a/Minimum-amount-of-alcohol-to-cause-dehydration-rapid-evidence-summary.pdf
[s02]: https://pmc.ncbi.nlm.nih.gov/articles/PMC11789751/
[s03]: https://pubmed.ncbi.nlm.nih.gov/34284350/
[s04]: https://pubmed.ncbi.nlm.nih.gov/39267036/
[s05]: https://efsa.onlinelibrary.wiley.com/doi/pdf/10.2903/j.efsa.2010.1459
[s06]: https://www.who.int/publications/i/item/9241593989
[s07]: https://www.nationalacademies.org/read/10925/chapter/6
[s08]: https://onlinelibrary.wiley.com/doi/full/10.1111/j.1467-3010.2009.01795.x
[s09]: https://pubmed.ncbi.nlm.nih.gov/10204649/
[s10]: https://pmc.ncbi.nlm.nih.gov/articles/PMC1393383/
[s11]: https://www.jci.org/articles/view/103092
[s12]: https://onlinelibrary.wiley.com/doi/10.1111/j.1748-1716.1978.tb06265.x
[s13]: https://pubmed.ncbi.nlm.nih.gov/7081477/
[s14]: https://pubmed.ncbi.nlm.nih.gov/2361644/
[s15]: https://pubmed.ncbi.nlm.nih.gov/7573805/
[s16]: https://pubmed.ncbi.nlm.nih.gov/9338423/
[s17]: https://pubmed.ncbi.nlm.nih.gov/20497950/
[s18]: https://pubmed.ncbi.nlm.nih.gov/23690556/
[s19]: https://pubmed.ncbi.nlm.nih.gov/25041559/
[s20]: https://digibug.ugr.es/bitstream/handle/10481/36748/JimenezPavon_BeerHydration.pdf?sequence=1
[s21]: https://pubmed.ncbi.nlm.nih.gov/25588064/
[s22]: https://pubmed.ncbi.nlm.nih.gov/26702122/
[s23]: https://www.frontiersin.org/journals/nutrition/articles/10.3389/fnut.2016.00045/full
[s24]: https://pubmed.ncbi.nlm.nih.gov/27338452/
[s25]: https://pubmed.ncbi.nlm.nih.gov/28657601/
[s26]: https://journals.physiology.org/doi/10.1152/ajprenal.00458.2019
[s27]: https://pubmed.ncbi.nlm.nih.gov/37981293/
[s28]: https://www.frontiersin.org/journals/pharmacology/articles/10.3389/fphar.2026.1852528/full
[s29]: https://pubmed.ncbi.nlm.nih.gov/39069212/
[s30]: https://www.niaaa.nih.gov/publications/brochures-and-fact-sheets/hangovers
[s31]: https://www.nhs.uk/live-well/alcohol-advice/tips-on-cutting-down-alcohol/
[s32]: https://www.cdc.gov/niosh/heat-stress/recommendations/index.html
[s33]: https://www.who.int/news-room/fact-sheets/detail/alcohol
[s34]: https://pubmed.ncbi.nlm.nih.gov/28985128/
[s35]: https://pubmed.ncbi.nlm.nih.gov/40573123/
[s36]: https://www.nhs.uk/live-well/alcohol-advice/calculating-alcohol-units/
[s37]: https://rethinkingdrinking.niaaa.nih.gov/how-much-too-much/whats-standard-drink
[s38]: https://costr.ilcor.org/document/oral-rehydration-solutions-for-treating-exertion-related-dehydration-fa-was-584-systematic-review
[s39]: https://pubmed.ncbi.nlm.nih.gov/31204514/
[s40]: https://pubmed.ncbi.nlm.nih.gov/10595840/
[s41]: https://www.mdpi.com/2673-396X/7/2/24
[s42]: https://stacks.cdc.gov/view/cdc/261302
[s43]: https://clinicaltrials.gov/study/NCT06935045
[s44]: https://www.bmj.com/content/331/7531/1515
[s45]: https://ncceh.ca/resources/evidence-briefs/archived-heat-advice-alcohol-and-caffeine
[s46]: https://health.clevelandclinic.org/does-alcohol-dehydrate-you
