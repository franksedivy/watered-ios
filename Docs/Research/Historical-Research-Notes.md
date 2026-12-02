> Archived research migrated from the wiki. Review dates, proposals and implementation-status statements below describe the original research period, not current app behavior. See [the research index](README.md) and [current hydration model](https://github.com/franksedivy/watered-ios/wiki/Hydration-Model). Source references and research content are retained; navigation links have been updated.

> **7 November 2026 decision update:** [Coffee estimate decisions](https://github.com/franksedivy/watered-ios/wiki/Decision-Log#keep-fixed-hydration-contributions-and-adopt-reviewed-coffee-caffeine-defaults) records the approved fixed hydration percentages, regular/decaf caffeine defaults, per-drink shot defaults and saved-history policy. The current seed has 11 drinks. Earlier recipe calculations and pending coffee sign-offs below are historical research context, not dynamic shot-based hydration rules. The decision record takes precedence for those 11 drinks; other proposals remain unapproved. Implementation merged in [PR #146](https://github.com/franksedivy/watered-ios/pull/146) on 7 November 2026; this is not release evidence. Repository documentation owns current implementation details.

This page captures research and assumptions used to inform Watered's hydration model.
These notes are used for product and model decisions. They are not medical advice.

> **Alcohol evidence and product update, 11 October 2026:** See [Research: Alcohol And Hydration](Alcohol-And-Hydration.md) for the expanded evidence review and provisional product direction. The alcohol formula and recommendations below record the earlier working approach, not a validated individual water-loss estimate. The review identifies a gram-versus-millilitre discrepancy in the source literature. A separate warning and supplementary water recommendation are now provisionally agreed, using approximately 350 ml alongside a typical alcoholic drink as a starting candidate for review. Main-goal contribution, serving definitions, accumulation and safety limits remain open. No application calculation has been changed by this documentation update.

## Purpose
Watered needs to estimate how different drinks contribute toward a hydration target.

The app deliberately separates:
- raw liquid consumed
- estimated hydration contribution
- unknown hydration contribution
- negative hydration impact

This lets the app say that a user drank `1 L` of liquid while still calculating a different contribution toward the hydration target.

## Current App Assumptions
These assumptions are intentionally practical rather than medically precise. They give the app a clear, testable starting point while leaving room for future refinement as more research and product decisions are added.

| Drink Type | Current Rule | Current Assumption |
| --- | --- | --- |
| Water | Ratio | 100% hydration contribution |
| Tea | Ratio | 99% hydration contribution |
| Coffee | Ratio | 99% hydration contribution |
| Juice | Ratio | 89% hydration contribution |
| Beer | Alcohol formula | 5% default ABV |
| Cider | Alcohol formula | 5% default ABV |
| Wine | Alcohol formula | 13% default ABV |
| Spirits | Alcohol formula | 40% default ABV |
| Other | Unknown | Watered does not guess |

Alcoholic drinks do not use a simple water-content ratio. They use the first-pass alcohol formula described later on this page:

`hydration contribution = drink volume - ((drink volume multiplied by ABV fraction) multiplied by 10)`

This means alcoholic drinks can have positive, zero, or negative hydration contribution depending on drink volume and alcohol strength.

Examples:

- Beer and cider usually remain positive but reduced.
- Wine usually becomes low or negative with the current default ABV.
- Spirits are negative by default.
- Other remains unknown because Watered should not silently assume custom drinks are fully hydrating.

These assumptions are implemented in the model through `HydrationContributionRule`.

## Non-Alcoholic Drinks

### Water
Water contributes 100% toward the hydration target.
This is the baseline drink type.

### Tea
Tea is currently modelled as contributing around 99% toward hydration.
The working assumption is that brewed tea is mostly water, with a small percentage made up of extracted compounds such as caffeine, polyphenols, minerals, and flavour compounds.

### Coffee
Coffee is currently modelled as contributing around 99% toward hydration.
The working assumption is similar to tea: brewed coffee is mostly water, with a small percentage made up of dissolved coffee compounds.
Caffeine may have a mild diuretic effect in some contexts, but normal coffee consumption is still generally treated as hydrating enough for Watered's first model.

### Juice
Juice is currently modelled as contributing around 89% toward hydration.
The working assumption is that typical fruit or vegetable juices are mostly water, but not fully equivalent to plain water by volume because they also contain sugars, acids, flavour compounds, and plant solids.

This means:
- `1 L` of juice still counts as `1 L` of raw liquid consumed.
- The estimated hydration contribution is lower than `1 L`.

Example:
- drink volume: `1000 ml`
- juice contribution ratio: `0.89`
- estimated hydration contribution: `890 ml`

### Other
`Other` is intentionally unknown.
Watered should not silently assume that a custom or uncategorised drink contributes 100% toward hydration.

In the model:
- unknown hydration contribution is represented as `nil`
- unknown does not mean zero
- unknown does not mean negative

## Alcohol And Hydration
Status: research note for ticket `#17`.
Alcohol needs special treatment because it may not fit the simple water-content ratio model used for non-alcoholic drinks.

### Core Finding
Alcohol can increase urine output because ethanol can suppress vasopressin, also known as antidiuretic hormone or ADH.
ADH normally helps the kidneys conserve water. When alcohol suppresses that response, the body may produce more dilute urine.
However, the hydration effect of an alcoholic drink depends on both:
- the amount of fluid in the drink
- the amount and concentration of alcohol in the drink

This means low-strength, high-volume drinks such as beer may still produce a net fluid gain, while stronger drinks such as wine and spirits may contribute little or negatively to hydration.

## Alcohol Research Questions

### What evidence supports alcohol reducing hydration through increased urine output?

Evidence supports an acute diuretic effect from alcohol.

Eisenhofer and Johnson studied ethanol, vasopressin, and water balance in humans. Their findings support the idea that ethanol can inhibit vasopressin release and affect free water clearance.

Epstein's review of alcohol and kidney function also describes alcohol's diuretic effect and links it to acute inhibition of ADH or vasopressin.

A later randomized crossover trial in elderly men found that wine and spirits caused a short-term increase in urine output compared with non-alcoholic equivalents or water, while beer did not significantly differ from non-alcoholic beer.

### Is the “1 ml alcohol causes 10 ml water loss” model good enough for a first app model?

Probably yes as a simple first-pass heuristic, but only if clearly documented as an estimate.

Benelam and Wyness use this model in their hydration review to illustrate alcoholic drink effects on water balance:

- estimated water loss = alcohol volume multiplied by 10
- net hydration contribution = drink volume minus estimated water loss

This is useful for Watered because it is:

- simple
- testable
- explainable
- capable of producing positive, zero, or negative hydration contribution

But it should not be presented as precise physiology. Later evidence suggests alcohol's diuretic effect can be temporary, context-dependent, and weaker for low-strength drinks.

### Should beer and cider usually remain net positive?

Yes, for a first model.

Beer is low-strength compared with wine or spirits and contains a large amount of water. The simple Benelam-style model keeps typical beer net positive.

Example using 5% ABV beer:

- drink volume: `330 ml`
- alcohol volume: `330 ml multiplied by 0.05 = 16.5 ml alcohol`
- estimated water loss: `16.5 ml multiplied by 10 = 165 ml`
- estimated hydration contribution: `330 ml minus 165 ml = 165 ml`

Cider can probably follow the same initial treatment as beer when ABV is similar, although cider-specific hydration evidence should be treated as inferred rather than directly established.

### Should wine be low contribution, neutral, or negative?

For the first model, wine should probably be slightly negative.

Example using 13% ABV wine:

- drink volume: `175 ml`
- alcohol volume: `175 ml multiplied by 0.13 = 22.75 ml alcohol`
- estimated water loss: `22.75 ml multiplied by 10 = 227.5 ml`
- estimated hydration contribution: `175 ml minus 227.5 ml = -52.5 ml`

This aligns with the idea that wine is more concentrated than beer and may produce a short-term diuretic effect.

### Should spirits be negative by default?

Yes.

Spirits have high alcohol concentration and low fluid volume, so they should be negative by default in the first model.

Example using 40% ABV spirits:

- drink volume: `25 ml`
- alcohol volume: `25 ml multiplied by 0.40 = 10 ml alcohol`
- estimated water loss: `10 ml multiplied by 10 = 100 ml`
- estimated hydration contribution: `25 ml minus 100 ml = -75 ml`

Mixed drinks should be handled separately later because the mixer may contribute meaningful fluid.

## First Alcohol Model Recommendation

Alcohol should not be represented with the same simple water-content ratio concept used for non-alcoholic drinks.

Watered should support hydration contribution as a value that can be:

- positive
- zero
- negative
- unknown

Suggested first defaults:

| Drink Type | Assumed ABV | First Model Hydration Impact |
| --- | ---: | --- |
| Beer | 5% | Positive but reduced |
| Cider | 5% | Positive but reduced |
| Wine | 13% | Slightly negative |
| Spirits | 40% | Negative |

Possible first formula:

`hydration contribution = drink volume - ((drink volume multiplied by ABV fraction) multiplied by 10)`

This keeps the model simple while allowing alcohol to increase remaining hydration when appropriate.

## Implemented Modelling Approach

The earlier `waterContentRatio` design has been replaced by `HydrationContributionRule`: `ratio(Double)`, `alcohol(defaultABV: Double)`, and `unknown`. This is the current implementation, not a proposed refactor.

The model can return positive, zero, negative, or unknown contribution. Watered therefore does not assume every logged drink moves the user closer to the hydration target. Implementing these rules does not validate their scientific accuracy; the assumptions above still require evidence review as the catalogue expands.

## Resolved Alcohol Modelling Questions

- Should beer and cider share one calculation path?
> **Yes, for now.** Beer and cider share the same first-pass alcohol calculation because both are lower-strength, higher-volume alcoholic drinks in the current model. Initial default is 5% ABV
> This is a modelling simplification. Cider-specific hydration evidence should still be treated as inferred rather than directly established.

- Should wine always be negative, or should serving size and ABV drive the result entirely?
> **No.** Wine should not be hard-coded as negative. It should use the same alcohol formula as other alcoholic drinks.
With the current default of 13% ABV, normal servings are likely to produce a negative hydration contribution. However, lighter wines could become neutral or positive later once Watered supports custom ABV.

- Should spirits be modelled alone first, with mixed drinks later?
> **Yes.** Spirits use the same alcohol formula, but their high alcohol concentration means they are negative by default with the current 40% ABV assumption.

- Should users eventually be able to customise ABV?
> **Yes, but not yet.** Custom ABV is out of scope for the first alcohol model. It should be revisited once Watered has a proper add-drink flow.

- Should Watered show alcohol assumptions in the app, or only in documentation?
> For now, alcohol assumptions live in the Wiki and tests. Later, Watered should expose them through product UI, probably in educational content, a Learn view, or alcohol-related summaries. Longer term, Watered may also support weekly alcohol consumption summaries or - alcohol-free streaks and challenges

## Implementation And Follow-Up Status

- Hydration impact percentages and the positive, reduced, negative, and unknown/secondary presentation styles are implemented. See [Drink Types And Contributions](https://github.com/franksedivy/watered-ios/wiki/Hydration-Model#hydration-goal-credit); style names are not medical classifications.
- `DrinkType` remains a fixed nine-case enum in 0.4. Replacing it with a data-driven catalogue is planned under [#99](https://github.com/franksedivy/watered-ios/issues/99), with contract and historical-rule decisions in #100 and contribution evidence review in #102.
- Overhydration guidance remains research under [#40](https://github.com/franksedivy/watered-ios/issues/40), not an implemented warning feature.
- Custom ABV, custom drinks, and user-facing explanations of alcohol assumptions remain future work. Completing the basic Add Drink flow did not implement them.

## Open Questions
- How should the UI communicate negative hydration contribution without sounding judgemental?
- Should alcohol affect hydration progress immediately, or should the app eventually model timing?
- How should mixed alcoholic drinks be represented when the mixer may contribute meaningful fluid?
- How should the provisionally agreed alcohol warning and supplementary water recommendation be implemented, including serving definitions, accumulation limits and credit for water already logged? See [Research: Alcohol And Hydration](Alcohol-And-Hydration.md).
- How should electrolyte drinks or oral rehydration drinks be modelled if they may support hydration differently from plain water?
- When custom drinks are added, how much should users be allowed to customise hydration contribution assumptions?


## Sources

- [Benelam and Wyness, Hydration and health: a review](https://onlinelibrary.wiley.com/doi/abs/10.1111/j.1467-3010.2009.01795.x)
- [Eisenhofer and Johnson, Effect of ethanol ingestion on plasma vasopressin and water balance in humans](https://pubmed.ncbi.nlm.nih.gov/7081477/)
- [Epstein, Alcohol's Impact on Kidney Function](https://pmc.ncbi.nlm.nih.gov/articles/PMC6826793/)
- [The Diuretic Action of Weak and Strong Alcoholic Beverages in Elderly Men](https://pmc.ncbi.nlm.nih.gov/articles/PMC5537780/)
- [Oral Rehydration Beverages for Treating Exercise-Associated Dehydration](https://pmc.ncbi.nlm.nih.gov/articles/PMC11789751/)
