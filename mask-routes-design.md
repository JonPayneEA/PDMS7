# The mask and the peak tolerance in every route: design

Status: agreed 2026-11-29, with the three recommendations taken. It extends
`calibration-mask-design.md` (agreed 2026-11-28, built in 0.58.0) to the routes that design
named but did not reach.

## The problem

The mask and the peak tolerance reach one route: `calibrate_pdm()`, and through it
`pdm_stages()`, `calibrate_staged()` and `calibrate_project()`. Four routes still score every
flow at face value:

| Route | What it does now | Where it runs |
|---|---|---|
| `calibrate_pdm_multi()`, `log_pareto_calibration()` | the project route stops if the data carry a mask or tolerance; the bare function takes neither | by hand, the app's Front tab |
| `calibrate_bayes()` | scores every observed flow | `calibrate_site.R`, effort thorough |
| `split_sample_test()`, `parameter_drift()` | calibrate through `calibrate_pdm()` but are handed neither; score every flow | `calibrate_site.R`, `plan$stress` |
| `calibrate_batch()` | registers the data with neither, and has no `choices` | batch runs |

The site script is the case that matters. It calibrates with the mask, then runs the stress
tests and the Bayesian calibration on the unmasked flow. Their results come from flow the
calibration has already called wrong. The report sets them side by side as if they judged the
same model on the same data.

## The rule

One rule, as in the first design. Every route scores what `calibrate_pdm()` scores:

- the model runs on every step, so its stores carry through masked spans;
- events are found on the whole record;
- masked steps are left out of every score;
- an event whose peak is masked is dropped whole;
- with a band, the simulation is replaced by `tolerate(sim, observed, band)` before scoring.

Each route takes `mask` and `band` as `calibrate_pdm()` does: a logical vector, `TRUE` to
score, and a data frame of `lower` and `upper` from `peak_band()`. A project route reads both
from the data card with `.card_scoring()`, so the user never passes them twice.

The routes differ only where a route's own maths needs it, as follows.

## 1. Pareto: `calibrate_pdm_multi()` and `log_pareto_calibration()`

The objectives are those of `calibrate_pdm()`, so the rule applies unchanged:

- the whole-record losses are scored on the observed flow with masked steps set to missing;
- the event losses take the mask through `.event_terms()`, which already accepts it;
- the threshold loss scores masked flow as missing, as `calibrate_pdm()` does;
- the band is applied to the simulation before any loss.

`log_pareto_calibration()` drops its refusal and reads the card. The Pareto stage in
`calibrate_staged()` drops its refusal too, and takes the coarse mask and band through
`.coarse_mask()` and `.coarse_band()` as the other stages do.

`pareto_validate()` scores the front on its check period twice, masked and raw, as the first
design asks of the validation score. The front is read on the masked score; the raw one is kept
beside it. `pareto_band()` only runs the front, so it is unchanged.

## 2. Bayesian: `calibrate_bayes()`

**The mask applies; the peak tolerance does not.**

The mask is simple. Masked steps leave the likelihood. One correction comes with it.
`.boxcox_ar1_loglik()` drops missing residuals and then treats what is left as one unbroken
series, so the AR(1) term links the last step before a gap to the first step after it. That is
wrong already, for any record with gaps, and a mask makes gaps common. The fix restarts the
AR(1) at every gap: each run of consecutive scored steps contributes its own innovations, and
its first step adds nothing to the AR(1) term. This changes the results for any record with
gaps, so it gets a regression test of its own: two runs separated by a gap whose lag-one
product would otherwise enter the estimate of `rho`.

The dead band has no place in a likelihood. Inside the band the residual becomes exactly zero.
The likelihood then reads a perfect fit, the estimated error variance falls, and the posterior
narrows at the very flows the rating knows least. That is the reverse of the truth. The right
treatment is to carry the band as observation error: each step's variance becomes the model
error plus the rating's error at that flow. With the AR(1) term that is no longer a simple
likelihood, and it is a piece of work in its own right.

So `calibrate_bayes()` takes `mask` and refuses `band`. The site script passes the mask. With
a peak tolerance in force it also says, in the report, that the parameter band is for the
rated flow, not the true flow. The variance route goes in `future-directions.md`.

## 3. Stress tests: `split_sample_test()` and `parameter_drift()`

Both take `mask` and `band` explicitly and pass them to every `calibrate_pdm()` call. Each
calibration is fitted to its own years by setting the other years' flow to missing, as now, so
the mask needs no cutting.

Their scores (NSE, Box-Cox NSE, volume error) are worked out twice, masked (with the band) and
raw, in a new column `scoring`. The masked rows answer the test's own question, whether the
calibration holds from dry years to wet. The raw rows let a run be compared with one made
before 0.64.0. The parameters, and so the drift plot, do not change with the scoring.

## 4. Batch: `calibrate_batch()`

`basin.yml` gains the keys `site.yml` already has, read by the same code:

```yaml
mask_periods: []          # [{from, to, reason}]
mask_quality: []          # flow quality codes to mask, such as [Suspect, Estimated]
forecast_use: stage       # stage, hydrodynamic_rated or hydrodynamic_own
peak_tolerance: auto      # auto, 0, or a factor of the rating's band
peak_tolerance_cap: 0.5
rating_band: null         # a CSV of q, lower and upper, in the basin folder
rain_comparison: null     # a compare_rain.R output folder, for its mask, band and factor
rainfall_factor: null     # fixed, auto, or a range such as [1.0, 1.5]
choices: manual           # auto takes every automatic choice a key left unset
```

Each basin's mask, band and decisions are registered with its data, so every stage scores
alike and `review_batch()` lists what each basin chose. A key left out keeps today's
behaviour: no mask, no tolerance, `rainfall_factor` fixed at 1. A batch written before 0.64.0
runs exactly as it did.

The shared code is the part of `read_site_settings()` that resolves these keys. It moves into
one internal function, `.scoring_settings()`, which both `read_site_settings()` and
`.basin_meta()` call. A basin with none of the keys registers no mask, tolerance or decisions
at all. `calibrate_site.R`'s block that builds the mask and the decisions moves
into an exported helper, `scoring_inputs()`, so the script and the batch build them the same
way.

## What does not change

- The mask never removes a flow for being high.
- `calibrate_pdm()`'s scores are unchanged.
- A run with no mask and no tolerance gives the same result as before in every route. The one
  exception is the Bayesian AR(1) fix, which corrects records with gaps.

## Tests

The expected values come from hand calculation:

- **Pareto:** a front fitted with a mask that removes a synthetic spike scores as the front
  fitted to the record without the spike. A band wide enough to hold every simulated flow
  gives zero error losses.
- **Bayesian:**
  - two residual runs with a known lag-one product across the gap give the `rho` of the runs
    alone;
  - masked steps give the same likelihood as the record with those steps deleted and the gap
    restarted;
  - a `band` is refused.
- **Stress tests:** with no mask and no band, the masked and raw rows are equal. A mask over
  one year changes that year's masked score only.
- **Batch:**
  - a basin with `mask_periods` registers that mask, and the calibration's `masked_steps`
    equals the period's steps after the warm-up;
  - a basin without the new keys gives the same parameters as on 0.63.0, seed for seed;
  - `choices: auto` with a `rain_comparison` takes its rainfall factor, and records the
    decision.

## Order of work

There are three pull requests, each with its own tests:

1. **0.64.0:** Pareto and the stress tests, as they share `calibrate_pdm()`'s objectives. The
   site script passes the mask and band to the stress tests.
2. **0.65.0:** Bayesian: the mask, the AR(1) fix and the refusal of the band; the site script
   passes the mask.
3. **0.66.0:** the batch: `.scoring_settings()`, `scoring_inputs()` and the `basin.yml` keys.
   The pipeline's copies of the scripts follow each one.

## Decisions wanted

1. **Bayesian and the band:** refuse it now and record the variance route as future work
   (recommended), or build the variance route now.
2. **Stress tests:** score both masked and raw (recommended), or masked only.
3. **Batch:** the full set of `site.yml` keys (recommended), or the mask and tolerance alone,
   with no `rain_comparison` or `choices`.
