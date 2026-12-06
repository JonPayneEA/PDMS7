# 7_postprocessing: plan for 0.76.0

The last step of `catchment-layout-design.md`: the AR error correction as a module,
`postprocess_site("My_River")`, with its settings in `postproc.yml`. The design note says what
the module does; this plan settles what it leaves open.

## Where things stand

- reach.postproc 0.12.2 has every method the design names: `calculate_model_error()`,
  `align_forecast_series()`, `default_ar_parameters()`, `default_family_ar_parameters()`,
  `fit_ar_from_events()`, `assess()`, `assessment_table()`, `roots()`, `fixed_lead_ar()`,
  `score_lead_times()`, `single_origin_ar_update()`, `feh_time_to_peak()` and
  `et_ar_configuration()`. It imports S7, data.table and ggplot2.
- Its default sets and `assess()`'s criteria are in model steps, set for 15-minute steps:
  the longest decay allowed is 240 steps (60 hours), the shortest useful 8 steps (2 hours).
  The EA 2024 default's coefficients describe a 15-minute model. pdmS7's own
  `ar_from_response_time()` says the default family is stable at hourly steps only for a
  principal decay of at least about 4.9 hours.
- Most PDMs run at 15 minutes, as IMFS does; hourly runs, such as the CAMELS-GB trials, are
  for testing.
- pdmS7 does not list reach.rate in `DESCRIPTION`, so CI never installs it and the rating's
  end-to-end tests are skipped there.
- `3_checks` writes the floods it found (`tables/events.csv`, with `use`); `4_calibration`
  holds the candidate; `pdm_response_time()` gives the candidate's time to peak.

## Decisions

1. **How reach.postproc is brought in.** *Recommended:* in Suggests, with
   `Remotes: JonPayneEA/reach.postproc`, so CI installs it and runs the module's tests. The
   module stops, naming the install line, when it is missing. The alternative is reach.rate's
   way, undeclared, which leaves the module untested in CI.
2. **The time step.** Most PDMs run at 15 minutes, as IMFS does, so 15 minutes is the normal
   case: the EA 2024 default, the default family and `assess()`'s criteria apply as
   reach.postproc sets them. *Recommended* for a calibration at another step, such as the
   hourly CAMELS-GB trials: the module still runs, with `assess()`'s criteria converted from
   hours (60 hours at most, 2 hours at least), the EA 2024 default shown for reference and
   never recommended, a default-family set that is unstable at that step dropped with the
   reason, and a warning in the hand-off that the coefficients are for testing only and must be
   worked out again at 15 minutes before they go live.
3. **The floods.** *Recommended:* the floods `3_checks` kept (`use` true). Those in the
   calibration window fit the AR; those in the validation window score it. The module reads
   `3_checks`' hand-off as well as `4_calibration`'s, so a change to either marks it out of
   date. Steps the calibration left out (the mask) are left out of the errors; a flood with a
   masked step is dropped from the fit, as the fit needs complete events.
4. **The candidate sets.** *Recommended:*
   - the EA 2024 default;
   - the default family, its principal decay from `pdm_response_time()` at the median flood
     peak, checked against `feh_time_to_peak()` when `postproc.yml` gives the descriptors;
   - fitted from the floods, AR(3), weighted by variance.

   ET-AR waits for a later release. reach.postproc marks it untested and not deployable, so
   it could never be recommended, and showing it adds a trigger's settings to a first module.
5. **The recommendation.** *Recommended:* of the sets that pass `assess()`, the one with the
   lowest mean absolute error over the validation floods at the key lead time (2 hours by
   default). A set within 2% of it that is simpler wins: the default family over the fitted.
   None is recommended if none beats no updating at the key lead time. The rule, its numbers
   and the runners-up go in the report. It is a recommendation for sign-off, never adopted on
   its own.
6. **The plots.** *Recommended:* drawn by pdmS7 in base graphics from reach.postproc's
   tables, as every other module draws its plots, each with a note under it:
   - the roots of each set;
   - the error against lead time, with and without updating, over the whole record and over
     the floods;
   - the three largest validation floods updated from one origin.

   reach.postproc's own ggplot2 plots would need ggplot2 and would not match.
7. **`postproc.yml`.** *Recommended keys:* `lead_times_h` (1 to 6), `key_lead_h` (2),
   `candidates` (`default`, `family`, `fitted`), `order` (3), and `feh:` (`propwet`,
   `dplbar`, `dpsbar`, `urbext`; optional). `new_catchment()` writes it, and
   `read_postproc_settings()` reads it as the other readers do, refusing unknown keys.
8. **Release.** *Recommended:* 0.76.0 for the module, as staged below.
   `catchment_status()` lists `7_postprocessing`.
   `calibrate_site.R` does not call it, as the forecasting team runs it apart, so the pipeline
   needs no PR.

## The analyses beyond the recommendation

Agreed on 2026-12-06. Each is a table or a plot in `7_postprocessing`, marked in the report
and the hand-off as one of three kinds:

- **candidate**: a set that may be recommended;
- **diagnostic**: evidence about the error or the sets, never a set to deploy;
- **proof of concept**: a method IMFS cannot run today, shown so its value can be judged. Its
  section of the report is headed "Proof of concept: not for operational use", its tables are
  named `poc_*.csv`, and the hand-off records it under `proof_of_concept:` with
  `operational: false`. It is never recommended.

| Item | What | Kind | Where the method lives | Release |
|---|---|---|---|---|
| 1 | AR against ARMA: an ARMA set fitted from the floods and scored at each lead time | candidate | reach.postproc 0.13.0: `fit_arma_from_events()`, `fixed_lead_arma()`, an MA invertibility check | 0.77.0 |
| 2 | What each root contributes at each lead time | diagnostic | reach.postproc: `decompose_ar()`, `response_components()` | 0.76.0 |
| 3 | Time-jumped AR | left out: not operational | | |
| 4 | Event-triggered AR, rainfall trigger | proof of concept | reach.postproc: `et_ar_configuration()`, `forecast_et_ar()` | 0.76.0 |
| 5 | How often the update meets the lower limit, and in which floods | diagnostic | reach.postproc: `apply_ar_update()` | 0.76.0 |
| 6 | The site's sets against the published default family | diagnostic | reach.postproc: `standard_family_ar_table()` | 0.76.0 |
| 7 | The error's structure: autocorrelation and partial autocorrelation, whole record, floods, rising limbs and recessions | diagnostic | pdmS7, `stats::acf()` and `stats::pacf()` | 0.76.0 |
| 8 | What the update leaves: the updated error's autocorrelation and a Ljung-Box test | diagnostic | pdmS7, `stats::Box.test()` | 0.76.0 |
| 9 | Additive against proportional error: the same sets on Box-Cox transformed flows | diagnostic until FEWS is confirmed, then candidate | pdmS7's `boxcox_flow()` supplies the transformed series to reach.postproc | 0.77.0 |
| 10 | Sets fitted to rising limbs and recessions apart, and by season | proof of concept | reach.postproc: `fit_ar_from_events()` on each regime | 0.76.0 |
| 11 | The fitted set year by year: does it hold still? | diagnostic | reach.postproc: `fit_ar_from_events()` a year at a time | 0.77.0 |
| 12 | Timing against size: each flood's peak timing error against the gain from updating | diagnostic | pdmS7: `event_scores()` | 0.76.0 |
| 13 | Warnings with updating: hits, misses and false alarms at each lead time | diagnostic | pdmS7: `hindcast_scores()`'s crossings | 0.77.0 |
| 14 | The band the AR's innovations give, and how often it covers the flow | diagnostic | pdmS7 | 0.77.0 |
| 15 | The updates under rain errors, as `input_uncertainty()` perturbs them | diagnostic | pdmS7 | 0.77.0 |
| 16 | How much correction each calibration candidate needs | diagnostic | pdmS7, over `4_calibration`'s runs | 0.77.0 |

### Releases

1. **pdmS7 0.76.0:** the module, the recommendation from the three candidate sets, items 2,
   5, 6, 7, 8 and 12, and the proofs of concept 4 and 10.
2. **reach.postproc 0.13.0:** fitting an ARMA set from the floods, scoring it at fixed lead
   times, and checking its MA part is invertible. Its own PR, with tests against hand
   calculations.
3. **pdmS7 0.77.0:** items 1, 9, 11, 13, 14, 15 and 16. `postproc.yml` gains the thresholds
   for item 13 then.

Item 1, settled on 2026-12-06: IMFS (FEWS) takes MA terms, so an ARMA set fitted to the
floods is a candidate in 0.77.0, judged by the same rule as the AR sets. Within 2%, an AR set
counts as simpler than an ARMA set.

Item 1, MA terms, settled on 2026-12-06: the module takes it that IMFS runs a fixed ARMA set,
as the user has it, though the FEWS pages leave it unclear (below). Before an ARMA set goes
live, the `parameters` block with `type` ma rows is entered as FEWS takes it.

Item 9, open: FEWS may take a Box-Cox transformation of the flow before the error model. Until
that is confirmed, the transformed sets are scored as a diagnostic; once it is, they become
candidates, with the transformation's lambda and offset recorded in the hand-off beside the
coefficients, as FEWS would need them.

### What the Delft-FEWS documentation says (read 2026-12-06)

From "08 Error Correction Module (ARMA)" (publicwiki.deltares.nl, page 8683839, version 32,
April 2023) and "AR Module Background information" (page 8683548, version 17, May 2019):

- **Two methods.** `autoOrderMethod` fits an AR model, its order chosen automatically up to
  `order_ar` or fixed when `orderSelection` is false. `fixedOrderMethod` takes `order_ar` and
  `order_ma` with a `correctionModel` of none, ARMA, systematic, ARMA plus systematic, and
  either ARMA with a log transformation; its page says "The moving average model is not
  operational yet."
- **MA terms.** `autoOrderMethod` also has `order_ma`, with a rule for trying AR and MA orders
  together. The background page lists `Order_MA: 0`. So the pages leave it unclear whether a
  fixed ARMA set runs in FEWS; the user's word is that IMFS takes MA terms. To confirm against
  an IMFS configuration: a `parameters` block with `type` ma rows.
- **Fixed coefficients.** By default FEWS estimates the set at each run from the historic
  period (Burg's method, order by CIC, after Broersen's ARMASA). `parameters` fixes them: one
  `parameter` a coefficient, with `type` (ar), `order` and the value. The example is AR(3):
  1.844, -1.142, 0.27249, with `orderSelection` false.
- **Box-Cox.** `autoOrderMethod` takes `boxcoxTransformation` (true or false) and `lambda`
  (0 is the natural log; 0 to 0.5 "often used"). No offset is documented. The pages say the
  residuals are transformed, yet a residual can be negative, which a Box-Cox transformation
  cannot take unless lambda is 1; whether FEWS transforms the flows and then takes the
  residual needs checking against FEWS itself. `fixedOrderMethod` offers only the log.
- **Other options.** `subtractMean` (the background page recommends it); `minResult` and
  `maxResult`, the limits on the updated flow (this module's `lower_limit`); `minObserved`
  and `maxObserved`, which drop observed values outside them; `interpolationOptions` for gaps
  in the observed flow; `ignoreDoubtful`.

Consequences for 0.77.0: the Box-Cox sets record `lambda` and no offset, and leave out steps
where the flow is 0 when lambda is 0; the hand-off writes the recommended set as FEWS'
`parameters` block; and `subtractMean` is tried as a diagnostic.

## Order of work

1. `read_postproc_settings()`, the template, `new_catchment()` writing it.
2. `postprocess_site()`: the errors, the sets, the assessment, the scores, the
   recommendation, the plots, the report and the hand-off; `.modules` gains the seventh.
3. Tests, without the calibration's runtime where possible: the settings; the criteria
   converted at 15 and 60 minutes, checked by hand; the recommendation rule on hand-built
   scores; the module end to end on the practice catchment, skipped without reach.postproc.
4. NEWS, the design note, the tour's where next, the settings article's key table.

## As built

- `postproc.yml` groups its keys as `scoring` (`lead_times_h`, `key_lead_h`, `lower_limit`),
  `sets` (`candidates`, `order`), `feh` and `proof_of_concept` (`et_ar`, `et_ar_window_h`,
  `et_ar_trigger_mm`, `regime_sets`). `lower_limit` (0 m3/s) is for item 5. The group is
  `sets`, not `candidates`, as a group may not share a name with one of its keys.
- The scores at fixed lead times are pdmS7's (`.pp_fixed_lead()`): `fixed_lead_ar()` took 69
  seconds a set for a year at 15 minutes, too slow for six or more sets. The correction is
  linear in the errors it starts from, so pdmS7 applies the weights to the whole series at
  once. A test holds it equal to `fixed_lead_ar()`.
- The Ljung-Box statistic (item 8) is worked from the autocorrelation with missing steps
  passed over, as the masked errors have gaps; `stats::Box.test()` takes none. On a series
  with none, a test holds the two equal.
- The published family (item 6) is compared at 15 minutes always: at an hourly step its
  3-hour set is unstable. At another step only the decays compare.
- When no set is recommended, the single floods, the timing (item 12) and event-triggered AR
  (item 4) use the best set that passes, else the best of all, and the report says which.
- Event-triggered AR forecasts from an origin each hour on every validation flood's rising
  limb, with the rain as it fell: a perfect rain forecast, which flatters it.

### As built in 0.77.0

- The ARMA set is held as its AR part, which the roots, the checks, the root contributions and
  the plots take, with its MA coefficients beside it. It passes only if its AR part passes
  `assess()` and its MA part is invertible. Its scores come from pdmS7's own
  `.pp_fixed_lead_arma()`, which a test holds equal to `fixed_lead_arma()`.
- The proofs of concept forecast with AR sets, so when the ARMA set is the one judged they
  compare against the best AR set.
- Box-Cox (item 9) and the mean subtracted are tried on every set. The fixed sets (default,
  family) keep their coefficients; the fitted and ARMA sets are fitted again to the transformed
  or centred errors. The mean is the calibration window's, where FEWS takes each run's
  historic period.
- The year-by-year sets (item 11) use every complete flood in the record, by water year.
- The warnings (item 13) are scored over the validation window with `pdm_threshold_scores()`.
  Where a set cannot update, for a missing error, the flow is left as simulated.
- The band (item 14) is the update plus and minus the normal quantile times sigma times the
  root of the summed squared impulse weights; sigma is the root mean square of each set's
  one-step innovations in the calibration window. It is as wide in a flood as out of one.
- The calibration runs (item 16) are the latest 30 that hold a model, each run with the set
  judged held fixed, as IMFS would apply one set to whichever model goes live.

## What does not change

Every other module and the calibration. pdmS7's `fit_error_updater()`, `error_updater()` and
`ar_from_response_time()` stay, for the hindcast and forecast-updating articles.
