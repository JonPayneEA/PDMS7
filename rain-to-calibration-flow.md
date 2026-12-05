# From rain gauges to a calibrated PDM

How the repositories, scripts, settings files and outputs fit together, as they stand at pdmS7
0.73.0. In the diagrams, dashed links and boxes marked *planned* are the agreed next steps.

## 1. Who owns what

Each package keeps to its own stage:

- fetching sits in reach.io;
- checking sits in Databricks and reach.validate;
- ratings sit in reach.rate;
- the rain comparison and the model sit in pdmS7.

The pipeline repository holds byte-identical copies of the pdmS7 scripts for RStudio users.

```mermaid
flowchart LR
  API["EA Hydrology API"] --> IO["reach.io<br/>fetch rain, flow, stage"]
  DBX["Databricks jobs<br/>(Input_Analysis_Pipeline)<br/>Bronze store, QC, weights"] --> IO
  H19[("H19 radar archive<br/>restricted")] --> CR
  IO --> CR["pdmS7<br/>compare_rain.R"]
  RR["reach.rate<br/>check_flow_record()<br/>fit_rating()<br/>rating_uncertainty()"] --> RV["pdmS7<br/>review_rating()"]
  IO --> RV
  RV --> RO[("My_River/2_rating/<br/>report, summary,<br/>handoff.yml")]
  RO --> CR
  RO --> CS
  CR --> OUT[("My_River/1_rain/<br/>report, summary,<br/>handoff.yml")]
  OUT --> CS["pdmS7<br/>calibrate_site.R"]
  CS --> PDM["calibrated PDM<br/>for pdmS7 or a<br/>hydrodynamic model"]
  COPY["jobs/single_site/<br/>byte-identical copies<br/>of the scripts and YAML"] -.-> CR
  COPY -.-> CS
```

## 2. The files a user touches

Three YAML files drive the rating review, the rain comparison and the calibration.
`2_rating/handoff.yml` carries the rating's findings to the other two, and
`1_rain/handoff.yml` the rain comparison's to the calibration. All sit in one catchment folder,
made by `new_catchment()`, and a `site.yml` beside `1_rain` with no rain of its own takes its
rain from there. A `site.yml` elsewhere names the folder (`rain_comparison:`). `index.md` in the
catchment folder says what has been run.

```mermaid
flowchart TB
  T0["inst/examples/rating.yml<br/>(template)"] -- "new_catchment(), fill in" --> Y0["rating.yml"]
  Y0 --> RRS["read_rating_settings()"]
  RRS --> RV["review_rating()"]
  D0[("data/<br/>flow at 15 minutes, stage,<br/>gaugings, ratings")] --> RV
  RV --> RO[("2_rating/<br/>report, tables/, plots/,<br/>candidate_rating/, series/")]
  RO --> RH["handoff.yml<br/>record check, gaugings by limb,<br/>highest gauged flow, band,<br/>mask, verdict, warnings"]
  RH --> CR0["compare_rain(): the balance"]
  RH --> SS0["read_site_settings():<br/>highest gauged flow; band and<br/>mask without a rain comparison"]
```


```mermaid
flowchart TB
  T1["inst/examples/rain.yml<br/>(template)"] -- "new_catchment(), fill in" --> Y1["rain.yml<br/>beside the data"]
  Y1 --> RS["read_rain_settings()"]
  RS --> CR["compare_rain.R"]
  D[("data/<br/>flow, pet, boundary,<br/>gauges, stage,<br/>gaugings, ratings")] --> CR
  CR --> O[("1_rain/")]
  CR --> IX["index.md<br/>what has run, and when"]
  O --> O1["report.html, report.md<br/>summary.md: the report's<br/>marked blocks"]
  O --> O2["series/*.csv"]
  O --> O4["tables/: radar_season_factors.csv<br/>(for FEWS), clock_check.csv<br/>and the rest"]
  O --> O6["settings_used.yml<br/>plots/, cache/"]
  O --> CI["handoff.yml<br/>rain series in order, rain error,<br/>warnings, mask periods,<br/>rating band, rainfall factor"]
  T2["inst/examples/site.yml<br/>(template)"] -- "new_catchment(), fill in" --> Y2["site.yml<br/>rain_comparison, forecast_use,<br/>peak_tolerance, mask_*,<br/>rainfall_factor, choices"]
  CI --> SS["read_site_settings()"]
  Y2 --> SS
  SS --> CS["calibrate_site.R"]
  CS --> R[("3_checks to 6_uncertainty<br/>reports, review.csv,<br/>4_calibration/project<br/>(the calibration log)")]
```

## 3. Inside one run of compare_rain.R

The sections run top to bottom, and each box names the functions it calls. The report is built
once, as blocks, and the summary is the blocks marked for it, so the two cannot disagree.

```mermaid
flowchart TB
  A["Settings<br/>read_rain_settings()"] --> B["Boundary and gauges<br/>search, then download with reach.io"]
  B --> C["Read and line up<br/>one time step, one period"]
  C --> QC["The flow's quality codes<br/>flow_quality()"]
  QC --> PE["The PET against the temperature<br/>pet_check(), oudin_pet()"]
  PE --> D["Long-term average grid<br/>gauges corrected to it (optional)"]
  D --> E["Catchment averages<br/>thiessen, equal, idw, multiquadric,<br/>kriging, ked_lta"]
  E --> F["H19 radar<br/>h19, h19_bias, h19_season,<br/>multiquadric_h19, ked_h19<br/>test_season_factors()"]
  F --> G["The checks, every series<br/>gaps, water balance, double-mass,<br/>quick response, event by event,<br/>weights, radar against gauges"]
  G --> DO["What each gauge adds<br/>gauge_influence()"]
  DO --> CL["Gauges' clocks<br/>clock_check()"]
  CL --> H["Ranking and<br/>recommended for calibration"]
  H --> I["Radar by season<br/>radar_by_season()"]
  I --> J["Where the balance fails<br/>balance_diagnosis() (with the area that<br/>would close the gap), check_flow_record(),<br/>rating_follow_up(), candidate rating,<br/>rating_uncertainty()"]
  J --> K["Hand-off<br/>fc_range(), mask periods,<br/>rating band<br/>write_calibration_inputs()"]
  K --> L["One report<br/>write_report(summary =)"]
```

## 4. How calibration scores the data

Calibration treats three things differently:

- flow known to be wrong is left out, and uncertain peaks stay in;
- where the forecast's use needs true flow, errors within the rating's band are forgiven;
- the rainfall factor is searched only where the balance says the rain is at fault.

```mermaid
flowchart TB
  CI["calibration_inputs.yml"] --> M["calibration_mask()<br/>missed events, off-curve flow,<br/>mask_periods, mask_quality<br/>(never a flow for being high)"]
  CI --> FC{"rainfall_factor"}
  FC -- "fixed (default)" --> F1["fc = 1"]
  FC -- "auto, or choices: auto" --> F2["fc_range(): searched only where<br/>the rain is at fault, over what<br/>the balance and the rain agree on"]
  U{"forecast_use"} -- "stage or<br/>hydrodynamic_rated" --> T0["no tolerance:<br/>the rating's error cancels"]
  U -- "hydrodynamic_own" --> T1["peak_band() and tolerate():<br/>half the rating's band forgiven"]
  M --> REG["register_data()<br/>mask, peak tolerance and<br/>every automatic choice,<br/>recorded in the log"]
  F1 --> REG
  F2 --> REG
  T0 --> REG
  T1 --> REG
  REG --> CP["calibrate_project()<br/>structure comparison and<br/>every stage score by them"]
```

## 5. Review, then run again

A run never stops to ask. It records each choice it made for itself. The review list says what
wants a person's eye and which setting overrides it, and for a batch, one table holds every
site's.

```mermaid
flowchart TB
  RUN["calibrate_site.R<br/>(choices: auto or manual)"] --> RV["review_calibration()<br/>review.csv, and the head<br/>of summary.md"]
  BATCH["calibrate_batch()<br/>basin.yml: the same keys,<br/>rain checked against<br/>its comparison"] --> RB["review_batch()<br/>every site in one table"]
  RV --> P{"anything for review?<br/>rain evidence short, fc at a bound,<br/>parameters at bounds, validation<br/>well below calibration"}
  RB --> P
  P -- "no" --> DONE["accept: sign off<br/>in the calibration log"]
  P -- "yes" --> PER(["a person reviews"])
  PER --> SET["change the setting the<br/>finding names in site.yml,<br/>such as rainfall_factor"]
  SET --> AGAIN["run again into a new folder,<br/>previous_project set to the first"]
  AGAIN --> RUN
```

## 6. What is built, and what is next

| Version | What | State |
|---|---|---|
| 0.53.0 | Settings in `rain.yml`, read by `read_rain_settings()` | Merged |
| 0.54.0 | The gauges' clocks: `clock_check()` | Merged |
| 0.55.0 | `calibration_inputs.yml` and `site.yml` section 3 | Merged |
| 0.56.0 | Radar factors tested out of sample: `test_season_factors()` | Merged |
| 0.57.0 | One report; `summary.md` its marked blocks | Merged |
| 0.58.0 | Calibration mask and peak tolerance | Merged |
| 0.59.0 | Rainfall factor's range, `choices: auto`, the review list | Merged |
| 0.60.0 | What each gauge adds: `gauge_influence()`, drop-one-gauge | Merged |
| 0.61.0 | The area that would close the balance's gap | Merged |
| 0.62.0 | Where the flow's quality codes fall: `flow_quality()` | Merged |
| 0.63.0 | The PET checked against the temperature: `pet_check()` | Merged |
| 0.64.0 | The mask and tolerance in the Pareto search and the stress tests | Merged |
| 0.65.0 | The mask in the Bayesian calibration; its autoregression restarts after a gap | Merged |
| 0.66.0 | The batch scored as a site is: `basin.yml`'s scoring keys, `scoring_inputs()`, and each basin's rain checked against its comparison | Merged |
| 0.67.0 | The rain comparison's analysis as functions in the package (refactor, step 1 of 3) | Merged |
| 0.68.0 | The rain comparison's data in as functions: gauges, files, averages, radar and rating (refactor, step 2 of 3) | Merged |
| 0.69.0 | `compare_rain(settings)`: the comparison in one call, the script a wrapper (refactor, step 3 of 3) | Merged |
| 0.70.0 | A practice catchment for the rain comparison, `new_rain_site()`, and the article "Comparing catchment rain" | Merged |
| 0.71.0 | The article "Settings files" and the settings tour | Merged |
| 0.72.0 | One folder a catchment: `new_catchment()`, `index.md`, `catchment_status()`, and `1_rain` in the module shape | Merged |
| 0.73.0 | `2_rating`: `review_rating()` and `rating.yml` | This release |
| 0.74.0 | Calibration as functions; manual and automatic in one log | *planned* |
| 0.75.0 | The batch's basins in the catchment layout | *planned* |
| 0.76.0 | `7_postprocessing`: the AR error correction with reach.postproc | *planned* |
