> Archived research migrated from the wiki. Review dates, proposals and implementation-status statements below describe the original research period, not current app behavior. See [the research index](README.md) and [current hydration model](https://github.com/franksedivy/watered-ios/wiki/Hydration-Model). Source references and research content are retained; navigation links have been updated.

# Drink Hydration Evidence

> **7 November 2026 decision update:** [Coffee estimate decisions](https://github.com/franksedivy/watered-ios/wiki/Decision-Log#keep-fixed-hydration-contributions-and-adopt-reviewed-coffee-caffeine-defaults) records the approved fixed hydration percentages, regular/decaf caffeine defaults, per-drink shot defaults and saved-history policy. The current seed has 11 drinks. Earlier recipe calculations and pending coffee sign-offs below are historical research context, not dynamic shot-based hydration rules. The decision record takes precedence for those 11 drinks; other proposals remain unapproved. Implementation merged in [PR #146](https://github.com/franksedivy/watered-ios/pull/146) on 7 November 2026; this is not release evidence. Repository documentation owns current implementation details.

**Reviewed:** 12 October 2026. **Status:** research for joint review, not approved catalogue values.

## Findings

The manufacturer search does not produce a defensible table of universal hydration percentages. It does produce useful recipes, ingredients, dilution instructions, caffeine/ABV information and, for some electrolyte products, human hydration studies.

The distinction matters: **water in a drink, fluid retained during an experiment, and credit towards an app goal are different quantities.** Averaging them would create precision rather than evidence.

- Plain water remains the appropriate 100% reference for Watered's accounting. That does not mean every millilitre remains in the body.
- Coffee and tea studies do not support applying a blanket caffeine penalty at the tested intakes. Preparation and caffeine dose still matter. [E2, E3, E4, E11]
- Milk, soy and protein-containing drinks cannot reasonably be classified as poor hydrators simply because they contain solids. Several controlled studies found useful fluid retention. [E6, E7, E8]
- Some electrolyte products have product-specific evidence. Neither faster absorption nor better short-term retention means a bottle contains extra water. [E9, E10]
- Alcohol needs its own policy. Manufacturer ABV is usable composition data; an ABV-based hydration penalty is a separate, unvalidated modelling choice. [E13; [alcohol review](Alcohol-And-Hydration.md)]
- No reviewed evidence establishes the supplied My Water percentages as general physiological coefficients. This does not prove every percentage is wrong; it means their derivation remains unverified.

The [manufacturer appendix](Drink-Manufacturer-Audit.md) covers all **69 supplied drink labels plus plain cow's milk and goat's milk, added on 17 October 2026: 71 entries in total**, with two producer/brand examples or explicitly qualified adjacent examples per entry. Product examples are not independent clinical studies. The appendix retains the supplied competitor values for comparison, not endorsement; no competitor values were supplied for the two added milks. The cited cow's milk studies do not establish goat-specific hydration results.

## What Was Researched

This is a structured scoping review, not an exhaustive systematic review or meta-analysis.

The search covered official producer websites, product/recipe pages and nutrition guides, plus primary human studies located through PubMed, journal sites and university repositories. Queries combined drink names and variants with hydration, rehydration, fluid retention, beverage hydration index, ingredients and preparation. Related studies were followed where a broad category concealed important differences, particularly milk/soy, protein, caffeine and electrolytes.

Official product extracts were reviewed for the listed examples. Selected pages and full papers were opened for closer inspection. Some sites returned only indexed extracts, empty pages or access errors; those limits are recorded below and in the appendix. No manufacturer was contacted, no laboratory testing was performed, and the absence of a result here is not proof that no study exists.

Geography and recipe are part of the evidence. UK, US and other regional pages are identified where relevant; they are not assumed to describe the same product. Brand examples were selected for accessible official information, not to represent sales-weighted market averages. Related brands and industry-sponsored research must not be counted as independent confirmation.

## Four Different Measures

| Measure | What it tells us | What it does not tell us |
| --- | --- | --- |
| Logged liquid volume | How much prepared drink was consumed. | Absorbed or retained water, nutritional quality or intoxication. |
| Water content | Water present in a defined product, usually by mass or volume. | Its net physiological effect or an alcohol penalty. |
| Hydration outcome | Fluid balance, urine output, absorption or other markers under a stated protocol. | A permanent, context-free percentage for every serving and person. |
| App contribution | An explicit rule used to credit or debit a goal. | A direct measurement of someone's hydration status. |

The original beverage hydration index divides urine output after water by urine output after the comparison beverage, with additional water-content-corrected analyses. A BHI of 1.5 is **not** 150% water content or permission to count 330 ml as 495 ml of consumed water. [E1]

Likewise, a retention percentage over two or four hours includes the experimental context. Urine contains water already in the body, not just water from the last drink. Failure to detect a statistical difference is not proof of exact equivalence.

For composition, `g water / 100 g product` is not automatically `ml water / 100 ml drink`. Density and preparation must be accounted for. Do not estimate water by subtracting rounded label carbohydrates, fat and protein from 100; alcohol, minerals, other constituents and labelling tolerances make that unreliable.

## Primary Human Evidence

These entries report findings, not proposed app multipliers. Where only an abstract was accessible, the funding and methods assessment remains incomplete.

### E1. Broad Beverage Comparison

[Maughan et al., 2016](https://pubmed.ncbi.nlm.nih.gov/26702122/); [full paper, Table 2](https://citrusbr.com/wp-content/uploads/2021/03/2016-Maughan-OJ-vs-other-beverages-hydration-potential.pdf).

Seventy-two hydrated, fasted men consumed 1 L over 30 minutes; each tested water and three other beverages. Four-hour urine output was lower with milk and oral rehydration solution; several other tested drinks did not differ significantly from water. These are acute, product-specific comparisons, not daily contribution rules. The paper discloses European Hydration Institute relationships.

Selected **label-derived water-content figures reported in that study**, not retention percentages:

| Tested product | Reported water content |
| --- | ---: |
| Still / sparkling water | 100% / 100% |
| Coca-Cola / Diet Coke | 89% / 100% |
| Powerade / Dioralyte | 96% / 97% |
| Orange juice / lager | 89% / 94% |
| Black coffee / black tea | 99% / 100% |
| Whole / skimmed milk | 88% / 91% |

These historical formulations are composition anchors, not averages of today's manufacturers or a validated substitute for Watered's contribution rules.

### E2. Coffee

[Killer et al., 2014, full paper](https://journals.plos.org/plosone/article?id=10.1371/journal.pone.0084154).

Fifty male habitual coffee drinkers compared four 200 ml coffees daily, supplying 4 mg/kg caffeine, with water in a crossover design. The study found no significant difference in total body water or the principal hydration measures. It was funded by the Institute for Scientific Information on Coffee. This supports coffee contributing fluid under the tested conditions, not a precise coefficient for espresso, cold brew, decaf or a milk-based recipe.

### E3. Black Tea With Milk

[Ruxton and Hart, 2011](https://pubmed.ncbi.nlm.nih.gov/21450118/).

Twenty-one men were included, with nineteen completing all conditions. Four or six 240 ml teas, each prepared with 20 ml semi-skimmed milk, were compared with water. No significant differences in the measured blood or urine outcomes were found. This is relevant to ordinary tea with a little milk, not evidence that a sweetened bubble milk tea has an identical result. Abstract reviewed; funding assessment incomplete.

### E4. Green Tea

[2023 randomized crossover study](https://pubmed.ncbi.nlm.nih.gov/37594507/).

Following approximately 1% body-mass dehydration, participants replaced the lost fluid with water, green tea or caffeine-matched water. At two hours, mean retention was 52.2%, 51.0% and 47.9%, respectively, without a significant difference. The water control itself retained about half the replacement volume in this protocol: that is why 51% cannot become a universal green-tea contribution. Abstract reviewed; funding assessment incomplete.

### E5. Coconut Water

[Kalman et al., 2012](https://pubmed.ncbi.nlm.nih.gov/22257640/); [additional 2017 trial](https://pubmed.ncbi.nlm.nih.gov/27768399/).

The 2012 crossover study in twelve exercise-trained men compared water, coconut-water products and a sports drink after exercise-induced dehydration. It did not establish coconut water as consistently superior; gastrointestinal tolerance differed. The later small exercise study also did not establish a performance advantage over water. Neither validates an 85% daily contribution. Indexed abstracts reviewed; full-text access was inconsistent and sponsorship assessment is incomplete.

### E6. Soy And Skimmed Milk At Rest

[Peden et al., 2024, full paper](https://pmc.ncbi.nlm.nih.gov/articles/PMC11467101/).

Ten healthy men consumed enough skimmed milk or sweetened soy drink to provide 1,000 ml of water. Total urine mass over follow-up was 986 +/- 254 g and 950 +/- 248 g, respectively, without a significant difference. This was a comparison of **matched water intake**, not equal servings of every plant milk. The authors disclose several previous/current industry relationships. It does not establish coefficients for almond, rice or oat drinks.

### E7. Milk, Soy, Meal Supplement And Sports Drink After Exercise

[Desbrow et al., 2014](https://pubmed.ncbi.nlm.nih.gov/25315686/).

Fifteen men lost approximately 2% body mass, then consumed 150% of that loss as a test beverage. Four-hour retained beverage fractions were 65.1% for Sustagen Sport, 46.9% for soy milk, 40.0% for cow's milk and 16.6% for Powerade, with substantial variability. Those numbers belong to a specific over-replacement protocol, not ordinary daily servings. They illustrate how misleading a universal percentage would be. Abstract reviewed; funding assessment incomplete.

### E8. Protein In A Rehydration Drink

[James et al., 2011](https://pubmed.ncbi.nlm.nih.gov/20875186/).

Eight men replaced 150% of exercise-related fluid loss. An energy/electrolyte-matched carbohydrate-plus-milk-protein drink retained 55 +/- 12%, versus 43 +/- 15% for carbohydrate alone over the study. This is evidence against assuming that protein inherently makes a drink a poor hydrator. It does not establish a coefficient for every commercial protein shake. Abstract reviewed; funding assessment incomplete.

### E9. Nuun Electrolyte Tablets

[Pence and Bloomer, 2020](https://pubmed.ncbi.nlm.nih.gov/33023276/); [university record](https://digitalcommons.memphis.edu/facpubs/9904/).

Eighteen adults consumed 1 L of water or Nuun solutions at two concentrations while rested and hydrated. Fluid balance favoured Nuun over parts of the four-hour observation; doubling concentration did not establish an additional benefit. The paper acknowledges a sponsor and states that the sponsor had no role in execution or interpretation. The full publisher page was inaccessible during this review. Do not generalise this to every electrolyte formula or assign extra consumed-water volume.

### E10. Liquid I.V.

[Manufacturer clinical-research page](https://www.liquid-iv.com/pages/clinical-studies); [2025 research record, DOI 10.1016/j.cdnut.2025.106656](https://doi.org/10.1016/j.cdnut.2025.106656).

The manufacturer provides specific trial references rather than only ingredient claims. Its page separates absorption speed and longer fluid retention. However, supporting items include conference-style publications and a manuscript described as in preparation; the linked publisher article could not be fully inspected here. This is product-specific, commercially presented evidence, not an independently audited basis for an electrolyte-category multiplier. Its speed claims cannot be averaged with Nuun's BHI or fluid-balance outcomes.

### E11. Sugar, Sodium And Caffeine Are Not Simple Penalty Dials

[Maughan et al., 2018](https://pubmed.ncbi.nlm.nih.gov/29893590/).

Three cohorts of twelve men tested different concentrations of one constituent in 1 L drinks at rest. Higher sucrose or sodium concentrations improved measured short-term retention in parts of the comparison; caffeine from 0 to 400 mg/L did not significantly alter the measured fluid balance. This does not make sugary drinks a health recommendation. It does mean sugar content alone is not evidence for subtracting a fixed hydration percentage. Abstract reviewed; funding assessment incomplete.

### E12. Energy Drinks And Larger Caffeine Exposures

[Riesenhuber et al., 2006](https://pubmed.ncbi.nlm.nih.gov/16847703/).

In twelve men following twelve hours of fluid restriction, a 750 ml test exposure containing 240 mg caffeine increased urine output compared with the caffeine-free condition; taurine did not produce a significant independent effect. This differs materially from normal hydrated daily use and from E11. Caffeine dose, prior intake and conditions matter. It does not validate a blanket 40% energy-drink contribution. Indexed abstract reviewed; full-text/funding assessment incomplete.

### E13. Alcohol

[Polhuis et al., 2017](https://pubmed.ncbi.nlm.nih.gov/28657601/); [dedicated evidence review](Alcohol-And-Hydration.md).

The randomized study of moderate alcohol intake in older men found beverage-dependent, short-lived differences, not a universal linear water-loss factor. It was supported by The Beer Institute. The broader review records conflicting contexts and limitations. Manufacturer ABV can support calculating alcohol consumed; it cannot establish a beer, wine or spirits hydration percentage, impairment, or an exact supplementary-water requirement.

### E14. Sugarcane Juice

[Kalpana et al., 2013](https://pubmed.ncbi.nlm.nih.gov/24427476/).

A small cycling study compared sugarcane juice, a commercial sports drink and water. Its protocol used controlled carbohydrate concentrations and reported exercise/recovery outcomes. It is a relevant lead, but not validation of a 55% coefficient for undiluted bottled sugarcane juice. The indexed abstract was accessible; the full methods/results need a closer review before using quantitative findings.

### E15. Rooibos

[Utter et al., 2010](https://pubmed.ncbi.nlm.nih.gov/20397112/).

Collegiate wrestlers rehydrated for one hour after approximately 3% body-mass loss. Rooibos was not more effective than water in the reported comparison. This is narrow evidence for one infusion in an acute exercise setting, not a result for all herbal teas. Indexed abstract reviewed; full-text/funding assessment incomplete.

### E16. Broth And Soup

[Ray et al., 1998](https://pubmed.ncbi.nlm.nih.gov/9760324/).

Thirty adults, fifteen men and fifteen women, rehydrated after 2.5% body-mass loss. Two initial 175 ml servings of test drink or soup were followed by water. Sodium-containing broth/soup improved aspects of fluid retention and plasma-volume restoration. The result applies to that mixed rehydration protocol, not a 77% broth coefficient or an 80% miso coefficient. Abstract reviewed; full-text/funding assessment incomplete.

## Manufacturer Findings

The [drink-by-drink appendix](Drink-Manufacturer-Audit.md) is the source inventory. The most decision-relevant contrasts are:

| Producer information | Useful conclusion | Unsupported conversion |
| --- | --- | --- |
| [Nescafe health FAQ](https://www.nescafe.com/gb/faq/health-nutrition) says moderate coffee contributes to fluid intake. | A producer acknowledges coffee as a fluid source. | A universal 70%, 80% or 85% contribution for its recipes. |
| [Gatorade](https://www.gatorade.com/resources/how-gatorade-works-and-why-it-can-hydrate-better-than-water) discusses electrolytes and retention. | Relevant mechanisms and commercial claims to trace to trials. | Treating every Gatorade product as the same formulation. |
| [Liquid I.V.](https://www.liquid-iv.com/pages/clinical-studies) links product trials. | Investigate its actual formulations and endpoints. | Turning a speed comparison into an extra percentage of water. |
| [Bragg](https://www.bragg.com/products/organic-apple-cider-vinegar-enhanced-citrus-ginger) specifies a diluted serving. | Log the prepared beverage, not neat vinegar. | An 80% ACV hydration rule. |
| [Goodrays](https://www.goodrays.com/products/cbd-passionfruit-pomelo-330ml) lists CBD in a water-based recipe. | CBD dose and formulation differ between products. | CBD being responsible for a special hydration benefit or a guaranteed 100%. |
| [Heineken Original](https://www.heineken.com/us/en/our-beers/heineken-original) specifies 5% ABV. | An input for alcohol quantity. | Either a 50% hydration credit or a -60% penalty as measured physiology. |

## Can We Average The Results?

**Not into the requested universal hydration coefficients.** There are no sets of two or three comparable manufacturer-published daily-goal contribution percentages in this audit. The average for that metric is therefore **not estimable**, not zero.

A meaningful comparison must hold these constant:

1. Defined drink and preparation: finished serving, dilution, milk base, sugar variant, ABV and caffeine exposure.
2. Quantity being measured: water content, BHI, retained fraction, absorption speed or another outcome.
3. Units and denominator: by mass versus volume, per serving versus per litre, absolute versus relative effect.
4. Conditions: starting hydration, exercise, food, observation period and relevant population.
5. Source independence and uncertainty: repeated marketing of the same trial is one study, not several.

For example, the green-tea trial's 51% retained fraction cannot be averaged with a tea label's near-100% water content or an app's 90% credit. Likewise, a coconut-water composition figure cannot be averaged with an electrolyte manufacturer's faster-absorption claim.

Even comparable product composition data should first be shown as a range with the individual recipes. A two-brand convenience sample is not automatically a representative category mean. Pooling clinical studies would require extracted uncertainty and a proper synthesis, not a simple arithmetic average.

## Proposed Direction For Review

This does not reopen the agreed distinction between raw intake and estimated hydration contribution. It also does not silently replace Watered's existing alcohol behaviour.

| Drink group | Recommendation from this review |
| --- | --- |
| Plain still, mineral and sparkling water | Use the same 100% accounting reference. No identified basis for penalising ordinary mineral water merely because it contains minerals. |
| Unsweetened brewed coffee and tea | Avoid inventing different penalties from names alone. Existing near-full credit can remain a transparent product approximation; shot/caffeine data are separate. |
| Milk, plant drinks and mixed recipes | Define the prepared recipe first. Do not adopt competitor discounts as physiological facts. Composition can inform a future proxy only if we explicitly choose that model. |
| Juice, smoothies and sweetened soft drinks | Keep raw intake intact. The present 89% juice assumption is not evidence for all juices, and no reviewed study supports a universal 33% smoothie or 60% cola rule. |
| Electrolyte and sports drinks | Track their consumed volume normally; do not award more liquid than was consumed because a product claims superior hydration. Any contribution rule needs an explicit product rationale. |
| Wellness drinks | No extra credit or penalty for the wellness label, vitamins, CBD, ACV or greens without relevant evidence. |
| Alcohol | Retain the current implementation pending an explicit product decision, while documenting it as a heuristic. Do not describe negative credits as measured dehydration. Warning/supplement design stays separate. |
| Unresolved mixtures | Leave the estimate unknown rather than manufacture a precise percentage. |

**My preferred next step:** agree the common rule for water and simple brewed drinks, then choose documented generic recipes for mixed drinks. Review alcohol separately. That gives us useful, explainable catalogue values without pretending all 69 labels have individually validated coefficients.

If we keep conservative discounts for product reasons, call them **Watered estimates** and record the reasoning. They must not be presented as averages from manufacturers or clinically measured retention.

## Questions Before Approving Values

- What was the intended cappuccino benchmark? The supplied value was `7*%`; it has not been silently changed to 70% or 75%.
- Do My Water's negative alcohol percentages subtract from progress, increase the goal, or both? The reported beer example and the displayed percentage need to be reconciled before comparison.
- Which generic recipes represent iced coffee, Greek frappe, bubble tea, smoothie, protein shake, hot chocolate/cocoa and cocktails?
- Does the app show a composition-based proxy or a deliberately conservative contribution score for unsupported mixtures? Those are different product choices.
- How does any supplementary-water recommendation avoid counting the same assumed alcohol effect twice? Serving basis, daily cap, existing water intake and safety wording remain undecided.

Implementation and approval remain in [#102](https://github.com/franksedivy/watered-ios/issues/102). No catalogue values, calculation code, historical entries or HealthKit mappings were changed by this research.

## Evidence Gaps

- Most producers publish no usable physiological hydration percentage on the reviewed pages.
- The clinical literature samples a small subset of these recipes, frequently in small, male, healthy, resting or exercise-specific populations.
- Broad labels such as herbal tea, cocktail, smoothie and greens cannot be reduced to a single tested formulation.
- Manufacturer pages change; recipe identity, region, source and review date should accompany any later adopted estimate.
- Independent replication, complete sponsorship review and a formal risk-of-bias assessment are not complete for every study.
- This research does not establish personal fluid needs, medical hydration status, safe alcohol exposure or advice for people with prescribed fluid restrictions.

## Related Pages

- [Manufacturer audit](Drink-Manufacturer-Audit.md): each supplied label, official examples and recipe limitations.
- [Drink Types And Contributions](https://github.com/franksedivy/watered-ios/wiki/Drink-Types-And-Contributions): documented rules and catalogue definitions.
- [Alcohol And Hydration](Alcohol-And-Hydration.md): detailed alcohol evidence and provisional product direction.
- [Hydration Model](https://github.com/franksedivy/watered-ios/wiki/Hydration-Model): calculation responsibilities.
