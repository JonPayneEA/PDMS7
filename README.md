# pdmS7: configurable PDM for Flode conventions <img src="man/figures/logo.png" align="right" height="139" alt="pdmS7 logo" />

pdmS7 is a probability-distributed rainfall-runoff model (Moore, 2007) built to calibrate
conceptual models fairly, record each calibration so it can be defended, and compare the result
with machine-learning models on equal terms. **New here?** Start with
[Where to start](https://jonpayneea.github.io/PDMS7/articles/reading-paths.html), which gives a
reading order for modellers, Stewards, Owners, forecasters and the LSTM team.

pdmS7 is **Tier 1 (experimental)** under the Flode governance tiers. Each pull request runs
the test suite on Ubuntu (`tests.yaml`). The full Flode checks, R CMD check with the articles
on Windows and Ubuntu plus lint and coverage, run by hand from the Actions tab
(`full-checks.yaml`). It remains a standalone package, with `reach.hydro` as its proposed Flode home.
Human maintainer attribution, independent review and catchment validation are
outstanding; this is not a declaration of operational approval.

The model implements Moore (2007), [doi:10.5194/hess-11-483-2007](https://doi.org/10.5194/hess-11-483-2007),
with all five Appendix A capacity distributions, three recharge schemes, six
routing choices, calibration, restartable states, and forecast updating.

## Install

R >= 4.3 is required. For users of the installable source archive:

```r
install.packages(c("S7", "data.table", "yaml", "logger"))
install.packages("pdmS7_0.4.0.tar.gz", repos = NULL, type = "source")
```

The package contains compiled code (the model core in C, with a thin C++ wrapper for R), so
installing from source needs a compiler: Rtools on Windows, the Xcode command line tools on macOS, or the usual build tools on Linux. The cpp11
package is needed at build time only.

For developers, extract the full project, open R in `pdmS7/`, and use
`renv::restore()`. The lockfile also records the testing and documentation tools.
Do not copy the previous machine's `renv/library` directory.

## Articles

The [package website](https://jonpayneea.github.io/PDMS7/) carries illustrated articles,
each built from a vignette in `vignettes/` with live examples and plots.

Getting started:

- [Where to start](https://jonpayneea.github.io/PDMS7/articles/reading-paths.html): a reading
  order for each role
- [Preparing your data](https://jonpayneea.github.io/PDMS7/articles/data-preparation.html):
  from EA sources, through reach.io, to model files, with a checklist
- [Your first model run](https://jonpayneea.github.io/PDMS7/articles/example-workflow.html):
  from your own data files to a scored, calibrated and saved model
- [Synthetic rivers: try everything on a known answer](https://jonpayneea.github.io/PDMS7/articles/synthetic-rivers.html):
  stochastic rain, a known model and a realistic gauge, with no data needed

How the model works:

- [How the PDM works](https://jonpayneea.github.io/PDMS7/articles/pdm-explained.html): the
  model in plain English, with pictures of it running and what each setting does
- [How the snow model works](https://jonpayneea.github.io/PDMS7/articles/snowpack-explained.html):
  a winter of the PACK snow model, rain on snow, and what each setting does
- [Model equations](https://jonpayneea.github.io/PDMS7/articles/model-equations.html): every
  equation, with Moore (2007) numbering and implementation notes

Model options:

- [Choosing model components](https://jonpayneea.github.io/PDMS7/articles/model-options.html):
  the five capacity distributions, three recharge rules, routing forms and the solver
- [Reading the response](https://jonpayneea.github.io/PDMS7/articles/reading-responses.html):
  a training guide to what each soil store, recharge rule and groundwater store does to the flow,
  and what to look for in a river's record
- [Using the groundwater extension](https://jonpayneea.github.io/PDMS7/articles/groundwater-extension.html):
  abstraction, losses below the gauge, springs and well levels: preparing the data, calibrating
  and checking
- [The two-zone PDM](https://jonpayneea.github.io/PDMS7/articles/two-zone-pdm.html):
  a small fast zone for catchments with a sharp spike, and how to tell whether it earns its place
- [Starting a run: cold, warm and hot](https://jonpayneea.github.io/PDMS7/articles/starting-states.html)

Calibration:

- [Calibrating a catchment from start to finish](https://jonpayneea.github.io/PDMS7/articles/calibration-journey.html):
  the whole journey in plain English, from the data to sign-off, with flow diagrams of each
  step and a small calibration run live
- [How automatic calibration works](https://jonpayneea.github.io/PDMS7/articles/auto-calibration.html):
  bounds and locked parameters, search scales, the three search methods, several starts and
  their cost, the objectives (weighted scores and the multi-objective trade-off), staged
  calibration, calibrating for floods, and how the candidate is chosen
- [How the model structure is chosen](https://jonpayneea.github.io/PDMS7/articles/choosing-structure.html):
  the recharge rule, soil store and groundwater store, one at a time, by a stated rule, then a
  full comparison carried through validation and a final test
- [Getting the floods right](https://jonpayneea.github.io/PDMS7/articles/floods.html):
  why a good score can hide bad floods; finding, checking and choosing the events, by share
  or by a flow such as half QMED; calibrating and inspecting them; the structure question
- [Tailoring calibration to the largest events in the app](https://jonpayneea.github.io/PDMS7/articles/app-events.html)
- [Checking the data and the events](https://jonpayneea.github.io/PDMS7/articles/checks.html):
  every check before and after calibrating, in the order to run them
- [Catchment rainfall from gauges and radar](https://jonpayneea.github.io/PDMS7/articles/rainfall.html):
  Thiessen polygons, multiquadric surfaces and conditional merging of gauges with radar
- [Scoring a simulation](https://jonpayneea.github.io/PDMS7/articles/scoring.html): NSE, KGE,
  flow-duration signatures, POD, FAR and CSI at warning thresholds, and thresholds from the
  record (QMED, Q1, Q5)
- [Comparing calibrations and PDM for PCs files](https://jonpayneea.github.io/PDMS7/articles/comparing-calibrations.html):
  reading and writing `*.inp` files, and setting two calibrations side by side
- [Larger floods: extrapolation and the rating](https://jonpayneea.github.io/PDMS7/articles/extrapolation.html):
  the wettest years held back, the spread of equally good fits, and flows above the highest
  gauging
- [Calibrating many catchments](https://jonpayneea.github.io/PDMS7/articles/many-catchments.html):
  a step-by-step guide to `calibrate_batch()`
- [Many catchments: what automatic calibration recovers, and what limits it](https://jonpayneea.github.io/PDMS7/articles/large-sample.html):
  30 synthetic catchments with known truths; which parameters a record pins down, the search
  or the record as the limit, and events scored across a batch

Records and review:

- [Calibration records](https://jonpayneea.github.io/PDMS7/articles/calibration-log.html):
  the audit trail from project start to sign-off, the report, tracing operational runs, and
  inside the logs: the folders, entries, checksum chain and run log
- [Reviewing a calibration: a Steward's guide](https://jonpayneea.github.io/PDMS7/articles/steward-guide.html):
  what to check in the report, warning signs, and what signing off means

Forecasting:

- [Forecast updating](https://jonpayneea.github.io/PDMS7/articles/forecast-updating.html):
  state correction and ARMA error prediction
- [AR and ARMA error correction, explained](https://jonpayneea.github.io/PDMS7/articles/ar-error-correction.html):
  what the coefficients mean, the EA 2024 default and its family, roots, sign conventions,
  fitting, and where the method stops working
- [Testing forecasts with hindcasts](https://jonpayneea.github.io/PDMS7/articles/hindcasts.html):
  the model's response time, IMFS-style AR post-processing, and skill against persistence at
  every lead time

Under the bonnet:

- [The C core: speed, equivalence and other languages](https://jonpayneea.github.io/PDMS7/articles/compiled-core.html)

Help:

- [Glossary](https://jonpayneea.github.io/PDMS7/articles/glossary.html): every term the
  articles use, in plain English
- [Troubleshooting](https://jonpayneea.github.io/PDMS7/articles/troubleshooting.html): common
  errors and what to do
- [Further reading](https://jonpayneea.github.io/PDMS7/articles/further-reading.html): the
  literature behind the model, the scores and the benchmark

The PACK implementation is in `R/pack_model.R`, `R/pack_step.R` and `R/sim_pack.R`, with
defaults in `inst/config/pack.yml`.

The source archive includes built HTML vignettes. After installation:

```r
browseVignettes("pdmS7")
vignette("pdm-explained", package = "pdmS7")
vignette("snowpack-explained", package = "pdmS7")
vignette("example-workflow", package = "pdmS7")
```

Editable R Markdown sources live in `vignettes/`. They explain the equations,
component functions, units and assumptions in plain English, with process diagrams
and executable examples. The workflow uses synthetic forcing and observations;
it demonstrates calibration, held-out validation and checkpoint restart, not
field performance. Rebuild with `R CMD build pdmS7` after restoring development
dependencies. No numerical APIs changed in this documentation release.

The full project download also provides standalone HTML readers in
`read-vignettes/`, with embedded figures and native MathML for modern browsers.
These readers work offline. The normal knitr-built package pages use the
markdown renderer's online KaTeX assets for maths display.

## Calibrating one site: the starter script

New to R or the PDM? Start here. A settings file says where the data are and which years to
use; a script does the rest and writes a plain-English summary of what it found.

```r
library(pdmS7)
new_site("My_River")       # a folder: site.yml, and data/ with a note on the files it needs
# Put the CSV files in My_River/data, fill in section 1 of My_River/site.yml, then:
settings <- read_site_settings("My_River/site.yml")  # reads and checks it
settings                                              # what will be run
source(system.file("scripts", "calibrate_site.R", package = "pdmS7"))
```

To practise first, `new_site("Practice", practice = TRUE)` makes a folder ready to run: six
years of made-up hourly data whose true model is known (`data/truth.csv`), with faults to
find: gauge error, a rating that reads low above the highest gauged flow, and a rain gauge
whose clock is an hour slow.

`read_site_settings()` reports every problem in the file at once. Any setting can be changed
in R before running, such as `settings$effort <- "quick"`. The script calls four functions,
each writing a module beside `site.yml`: `check_record()` (`3_checks`), `calibrate_site()`
(`4_calibration`), `diagnose_site()` (`5_diagnostics`) and `input_uncertainty()`
(`6_uncertainty`). Each can be run alone, and the script leaves their results in the session
(`checks`, `calibration`, `diagnostics`, `uncertainty`) to explore.

The first run checks the data and stops: the water balance year by year (runoff ratios,
losses against evaporation, the Budyko plot and the double-mass curve), and each flood's quick
flow against its rain. Once those look sound, set `stop_after_checks: false` and run it again
to calibrate and draw the diagnostic plots: warning thresholds and lead time, annual maxima,
seasons and recessions, and, given the CAMELS-GB bulk results, the site among similar
catchments. It then shows the band of flows that storm-by-storm rain errors allow. Read each
module's `report.html` (or `summary.md`): every plot has a note under it on what it shows and
what should worry you.

To calibrate by hand, set `calibration_mode: manual`: `calibrate_site()` registers the data
and stops, and `calibration_app("My_River")` opens the same project, logging each trial with
its reasoning. `both` runs the search first and leaves the candidate to refine in the app.
Propose the best run as the candidate, then run `calibrate_site()` again to validate it.

### Which rain series to use

How the rain comparison, its hand-off and the site calibration fit together, with the review
loop and what is planned, is drawn in [rain-to-calibration-flow.md](rain-to-calibration-flow.md).

`inst/scripts/compare_rain.R` builds catchment rainfall from the rain gauges several ways
(Thiessen weights, equal weights, multiquadric), sets every series against one flow record,
from the data alone, and ranks them: the water balance, double-mass curves, how closely the
river follows each series and at what lag, and storms each missed. It also says how many
gauges' worth of rain each average uses and how much of a gauge's error survives into it.
Given each gauge's WISKI ID it downloads the gauges itself, with reach.io; given a folder of
H19 radar files it checks their layouts (`h19_layouts()`), adds the radar over the catchment,
and sets the radar over each gauge against the gauge. Its settings live in a YAML file: copy the
template beside your data, fill in the area, the time step, the files and the boundary, and
run the script from that folder:

```r
file.copy(system.file("examples", "rain.yml", package = "pdmS7"), "rain.yml")
file.edit("rain.yml")
rain_settings <- read_rain_settings("rain.yml")   # checked; change any of them in R
source(system.file("scripts", "compare_rain.R", package = "pdmS7"))
```

To look at H19 on its own first, `inst/scripts/check_h19.R` checks a folder's layouts and plots
the radar at a point and over a polygon through time, with a map of the total.

## Quick start

```r
library(pdmS7)

config <- read_pdm_config(
  system.file("config", "standard.yml", package = "pdmS7")
)
config$area_km2 <- 44  # supply your catchment area

datetime <- seq(
  as.POSIXct("2026-10-01 00:00:00", tz = "UTC"),
  by = "hour", length.out = 4
)
flow_dt <- sim_pdm(
  rainfall_mm = c(0, 10, 5, 0),
  pet_mm = rep(0.05, 4),
  params = config,
  timestep_min = 60L,
  datetime = datetime
)
flow_dt[, c("datetime", "qsim_cms", "soil_moisture_mm"), with = FALSE]
attr(flow_dt, "water_balance")
```

Rainfall and PET are **depths in mm per interval**, not rates. `timestep_min` is
an integer number of minutes. Discharge is m³/s. Timestamps are converted to
UTC while preserving instants; missing or irregular supplied timestamps are
errors. If no timestamps are supplied, the `datetime` column contains UTC `NA`
values, not invented dates.

## Configuration

`pdm_presets()` lists 13 templates. The templates live in
`inst/config/presets.yml`, and `inst/config/standard.yml` is a standalone example.
YAML is declarative: unknown keys and `!expr` expressions are rejected.

```r
config <- pdm_presets("standard")
config$distribution <- list(type = "lognormal", meanlog = log(100) - 0.5, sdlog = 1)
config$recharge <- list(type = "demand", alpha = 0.5, beta = 1, qsat = 1)
config$groundwater <- list(type = "quadratic", kb = 1000)
model <- pdm_from_config(config)
```

| Component | Choices and parameters |
|---|---|
| Capacity | `pareto(cmin,cmax,b)`; `rectangular(cmin,cmax)`; `triangular(cmin,cmax)`; `exponential(mean)`; `lognormal(meanlog,sdlog)` |
| Recharge | `standard(kg,bg,st)`; `demand(alpha,beta,qsat)`; `split(alpha)` |
| Either routing pathway | `linear(kb)`; `quadratic(kb)`; `cubic(kb,solver)`; `power(k,m,solver,rtol,atol)`; `cascade(k1,k2)`; `exponential(a,gamma)` |
| Catchment controls | `be`, `fc`, `td`, `qc`, `area_km2`, `dt` |

`parameter_catalog()` gives units, valid domains, equations and provenance.
The Figure 5 Pareto parameters are `cmin=0`, `cmax=140`, `b=0.4` (Smax=100 mm).
Other full parameter sets are **illustrative templates, not calibrated catchment
sets**. No published Beverley Brook calibration is implied.

The new `sim_pdm()` interface converts minutes to the **hours** used by the paper
and the component APIs. A configuration list's `dt` is replaced by
`timestep_min / 60`; a supplied model must already match that interval. Coefficients
such as `kg`, `kb`, `k1`, `k2`, `td` retain their documented hour-based units.

## S7 objects and compatibility

```r
model <- pdm_model(
  distribution = FlodeParetoCapacity(cmin = 0, cmax = 300, b = 0.4),
  recharge = FlodeStandardRecharge(kg = 4000, bg = 1, st = 0),
  surface = FlodeCascadeRouting(k1 = 2, k2 = 4),
  groundwater = cubic_routing(kb = 10000)
)
S7::S7_inherits(model, FlodePdmModel)
```

All canonical classes carry the `Flode` prefix. Previous constructor names such
as `ParetoCapacity`, `PDMModel` and `PDMState` remain aliases. The legacy
`run_pdm(model, forcing, state)` API retains `rain`/`pet` inputs and its list of
results, including a data.frame with `q_m3s` and `q_end_m3s` columns.

The unchanged mathematical component names mirror the paper and conventional
probability APIs (e.g. `capacity_cdf`). Their units are documented in help and the
parameter catalog. No implicit unit conversion is introduced into these APIs.

**Saved 0.1.0 S7 objects:** rebuild from the saved configuration under 0.2.0;
canonical class identity has changed. Newly saved states restart within 0.2.0.
Do not change model structure or timestep without transforming/reinitializing
states. No compatibility claim is made for 0.1.0 serialized state objects.

## Water balance, warm-up and restart

`qsim_cms` is interval-average flow; `qsim_end_cms` is endpoint flow. Compare
observations with the correct series. Balance diagnostics use interval volumes,
including water pending in delay queues. Signed `qc` is an external outlet
addition/removal, excluded from the internal storage balance.

```r
first_dt <- sim_pdm(c(0, 10), c(0.05, 0.05), config, 60L, warmup_steps = 1L)
second_dt <- sim_pdm(c(5, 0), c(0.05, 0.05), config, 60L,
  state = attr(first_dt, "final_state"))
# Warm-up rows are retained and flagged; exclude is_warmup rows when scoring.
```

Four ways to start a run:

- **Cold:** `initial_state(model, soil_fraction = 0.5)`, with empty routing stores. Explicit
  soil and routing storages can also be given.
- **Warm from an observed flow:** `initial_state_from_flow(model, observed_m3s,
  baseflow_fraction)` sets every store in steady state with the flow at the start of the run.
  For UK gauged catchments the NRFA baseflow index is a reasonable `baseflow_fraction`.
- **Warm by spin-up:** `spin_up()` repeats a representative forcing period; inspect state
  convergence.
- **Hot:** pass the final state of one run to the next. Restarts are exactly continuous. Store
  checkpoint objects with `saveRDS()` and `readRDS()`, using a caller-configured path.

## Calibration and updating

The legacy calibration API is retained:

```r
config <- pdm_presets("standard")
# fit <- calibrate_pdm(config, forcing, observed_cms,
#   lower = c(distribution.b = 0.05, surface.k1 = 0.1),
#   upper = c(distribution.b = 3, surface.k1 = 10),
#   warmup = 24, objective = "rmse", flow = "q_m3s")
```

These bounds are illustrative. Missing observations are excluded; missing forcing
is rejected. Inspect convergence and validate on independent periods. Debug logs
for rejected parameter trials use `logger::log_debug()`; ordinary simulations
produce no operational console messages. A calling script can configure logger
thresholds/appenders. Runtime code has no tidyverse dependency.

`correct_state()` implements proportional, super-proportional, and
non-proportional endpoint state correction, with explicit external correction
volume. It requires `td=0`. `fit_error_updater()` and `update_forecast()` implement
additive or logarithmic ARMA correction. Use training history available at the
forecast origin, never future observations. AR coefficients use R's sign
convention (`ar=-phi` in the paper).

## Fast, fair calibration

`calibrate_pdm(..., starts = 20L, seed = 42)` runs L-BFGS-B from several starting points and
returns the best, with a per-start table in `start_results`. Every PDM model, and the PACK
snowpack, runs on a compiled engine hundreds of times faster than the R loop, with output that
agrees to rounding. The engine is plain C with an interface
that other languages can call; see `tools/core/README.md`. The
Smith groundwater solver is inaccurate above a 1-hour step and now warns. See the
[performance guide](docs/performance.md) for how these work, parallel runs across basins,
and budgeting a large calibration.

## Snow and multi-objective calibration

`sim_pack()` implements PACK's dry/wet stores, two drainage outlets, temperature
thresholds and areal depletion. `sim_snow_pdm()` couples its effective rainfall
to PDM and returns both restart states. Defaults transcribe the supplied image's
parameter file, with **hourly rate units assumed**; the report's daily typical
set is separately available. See the [snow guide](docs/snow-model.md) for equations,
parameter mapping, the unit uncertainty and numerical interpretations.

`calibrate_pdm_multi()` can vary snow and PDM parameters jointly, returning
an approximate Pareto front and a weighted compromise. Metrics include NSE/KGE
loss, RMSE, log-RMSE, volume bias and peak-magnitude error. Explicit scales and
weights control trade-offs. See the [calibration guide](docs/multi-objective.md).

River-network routing and additional state assimilation are deferred in the
[roadmap](docs/roadmap.md). Existing updating APIs remain available.

## Limitations that matter in pseudo-operations

- Maintainer name/email and Steward/peer approval have not been supplied.
- Presets need catchment calibration, held-out validation and forcing-quality checks.
- This remains an independent implementation, not proprietary UKCEH PDM software.
- Demand recharge follows the paper's interval-depth formula and can depend
  strongly on timestep. Check timestep sensitivity.
- Exponential routing uses a signed log-storage coordinate; it is not a finite
  nonnegative tank. Groundwater abstractions/well-level extensions are not included.
- Fractional `td` uses a conservative outlet-delay convention. Delayed observation
  state smoothing is not implemented.
- Evaporation is capped before recharge when available water is insufficient.
  Requested and actual losses are both reported.

See [source notes](docs/source-notes.md) for equations, apparent Appendix A
corrections, numerical methods and exact scope.

## Development and verification

From the project root after restoring dependencies:

```r
roxygen2::roxygenise()
testthat::test_local()
cov <- covr::package_coverage()
stopifnot(covr::percent_coverage(cov) >= 70)
pkgload::load_all()
stopifnot(length(lintr::lint_package()) == 0)
renv::status()
rcmdcheck::rcmdcheck(args = c("--no-manual"), error_on = "warning")
```

The shared Flode CI workflow is pinned to the style repository commit recorded
in [the review](docs/tier3-review.md), now with `tier: 1`, in `full-checks.yaml`. CI configuration is provided;
remote CI has not been run in a hosted repository. The review distinguishes
completed local checks from outstanding human governance requirements.
