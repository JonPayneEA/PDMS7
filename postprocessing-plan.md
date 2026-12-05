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
- Most of the team's calibrations are hourly; IMFS runs at 15 minutes.
- pdmS7 does not list reach.rate in `DESCRIPTION`, so CI never installs it and the rating's
  end-to-end tests are skipped there.
- `3_checks` writes the floods it found (`tables/events.csv`, with `use`); `4_calibration`
  holds the candidate; `pdm_response_time()` gives the candidate's time to peak.

## Decisions

1. **How reach.postproc is brought in.** *Recommended:* in Suggests, with
   `Remotes: JonPayneEA/reach.postproc`, so CI installs it and runs the module's tests. The
   module stops, naming the install line, when it is missing. The alternative is reach.rate's
   way, undeclared, which leaves the module untested in CI.
2. **The time step.** *Recommended:* the module works at the calibration's step, and converts
   `assess()`'s criteria from hours, so a set is judged on the same decay times at any step
   (60 hours at most, 2 hours at least). At a step other than 15 minutes:
   - the EA 2024 default is shown for reference and never recommended, as its coefficients
     mean a different decay at another step;
   - a default-family set that is unstable at the step is dropped, with the reason;
   - the hand-off records the step and warns that IMFS runs at 15 minutes, so the
     coefficients must be worked out again at 15 minutes before they go live.

   The alternative, refusing any step but 15 minutes, would shut out most calibrations.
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
8. **Release.** *Recommended:* one PR, 0.76.0. `catchment_status()` lists `7_postprocessing`.
   `calibrate_site.R` does not call it, as the forecasting team runs it apart, so the pipeline
   needs no PR.

## Order of work

1. `read_postproc_settings()`, the template, `new_catchment()` writing it.
2. `postprocess_site()`: the errors, the sets, the assessment, the scores, the
   recommendation, the plots, the report and the hand-off; `.modules` gains the seventh.
3. Tests, without the calibration's runtime where possible: the settings; the criteria
   converted at 15 and 60 minutes, checked by hand; the recommendation rule on hand-built
   scores; the module end to end on the practice catchment, skipped without reach.postproc.
4. NEWS, the design note, the tour's where next, the settings article's key table.

## What does not change

Every other module and the calibration. pdmS7's `fit_error_updater()`, `error_updater()` and
`ar_from_response_time()` stay, for the hindcast and forecast-updating articles.
