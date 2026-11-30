# compare_rain(settings): design

Status: agreed 2026-11-30, with the three recommendations taken; built in 0.69.0, with the
departure noted under The stages. This is step 3 of
`compare-rain-refactor-plan.md`. Steps 1 and 2 (0.67.0, 0.68.0) moved the analysis and the
data in into the package.

## Where it stands

`compare_rain.R` is 3,386 lines. What is left is three things:

- **orchestration**, about 900 lines: which averages run, what is kept between runs (the
  radar extract, the cells, and the merges and their keys), the candidate rating's fit, and
  the order of the stages;
- **plots**, about 1,200 lines: 16 PNGs, each with a HOW TO READ note beside it;
- **the report**, about 800 lines: `report.html` and `summary.md`, built from those notes and
  the tables.

The script still runs in the caller's global environment. Each setting becomes a variable,
and every section reads what the earlier ones left.

## The proposal

### One function, one object

```r
x <- compare_rain(read_rain_settings("rain.yml"))
x                      # the ranking, what is recommended, the warnings
x$ranking              # every table by name
```

`compare_rain(settings, report = TRUE)` runs the comparison and writes the output folder as
now: the CSVs, `catchment_rain/`, `calibration_inputs.yml`, the PNGs, `report.html` and
`summary.md`. It returns a `pdm_rain_comparison` list:

| Element | What |
|---|---|
| `settings` | the settings as used |
| `series` | time, flow, PET, and every rain series on the steps compared |
| `built`, `skipped` | the averages built, and those asked for and not built, with why |
| `ranking`, `recommended` | as in `rain_ranking.csv` and `recommended_for_calibration.csv` |
| `balance`, `events`, `weights`, `response`, `radar`, `clocks`, `influence` | each check's tables |
| `diagnosis`, `follow_up`, `flow_quality`, `pet` | where the balance fails, and the data checks |
| `handoff` | what `calibration_inputs.yml` holds |
| `warnings` | the hand-off's warnings |
| `folder` | the output folder |

The object has a print method, so a run can be read in the console as well as from the files.

`report = FALSE` skips the plots and the report, for a batch or a test where only the tables
matter. The CSVs and the hand-off are still written. The radar's files kept between runs live
in the output folder, so the folder is always needed.

### The stages

`compare_rain()` calls one internal function a stage, each taking the settings and the earlier
stages' results by name and returning its own:

1. `.rain_stage_data()`: the boundary, the gauges, the files onto one step, the long-term
   average and the corrections;
2. `.rain_stage_averages()`: the weighted averages, the surfaces and the radar, with what is
   kept between runs;
3. `.rain_stage_checks()`: checks 1 to 7b;
4. `.rain_stage_decide()`: the ranking, the recommendation, what each gauge adds, the radar by
   season, where the balance fails and the hand-off;
5. `.rain_plots()` and `.rain_report()`: the PNGs, `report.html` and `summary.md`, from the
   results alone.

As built, stages 1 and 2 are one (`.rain_stage_data()`), and each stage draws its own plots
when `report = TRUE`, rather than a separate plot stage. Several plots sit inside the branch
that makes their data (the effective gauges inside the weights, the radar against the gauges
inside the radar, drop-one-gauge inside its rebuild), and lifting them out would mean repeating
each branch's condition. The report stage (`.rain_stage_report()`) builds the report from the
results alone, as planned.

No stage reads a variable it was not given. The stages call the step 1 and step 2 functions;
the orchestration they still hold is what is left in the script now. The reach.io and
reach.rate functions are passed in, as now. The candidate fit stays a direct
`reach.rate::fit_rating()` call inside a function the script hands in, so the recorded call
does not change.

### Stopping early

Two settings stop the script part way today: an empty `gauge_ids` lists the gauges nearby,
and `radar_scan_only` lists the radar's layouts. Both call `quit()` or `invokeRestart()`, which
a function cannot. `compare_rain()` returns instead:

- `pdm_gauge_search`, the gauges nearby with the map and a `gauge_ids` line ready to paste;
- `pdm_radar_layouts`, the layouts.

Each has a print method that says what to do next.

### The HOW TO READ notes

The report reads each plot's note from the script's comments (`read_plot_notes()`). Once the
plots are in the package, there is no script to read them from, because an installed package
keeps no R sources. The notes move to one file, `inst/notes/rain_comparison_plots.R`, in the
same comment form, one block a plot. `read_plot_notes()` reads it as it reads the script now.
The note and its plot then sit in different files, so a test checks that every PNG the
comparison draws has a note, and every note has a PNG.

### The script

`compare_rain.R` becomes about 40 lines. It reads `rain.yml` (or takes `rain_settings` from the
session), calls `compare_rain()`, prints the result and says where the report is. The
pipeline's copy, and RStudio users, see the same files as now. The script's version check
moves to 0.69.0.

### Exports

- `compare_rain()` and the print methods for its three results;
- `read_plot_notes()`, which is already exported.

The `.rain_*` functions stay internal: they are the parts, and `compare_rain()` is the
interface.

## How it is checked

- **Before and after:** the same three-site harness, every file compared, now through the thin
  script. The PNGs and the report should be byte for byte the same, as the plotting code moves
  unchanged.
- **Committed tests:**
  - the stages on small hand-built sites (`gauge_source: files`, no network);
  - the early returns and their classes;
  - the notes test above.

  An end-to-end `compare_rain(report = FALSE)` on a synthetic site checks the object's
  structure and the files written, and a few values known by construction. One example: a
  gauge copied twice under two names is recommended once, as a near-copy.

## Risks

- **Size.** About 3,000 lines move. As in steps 1 and 2, it goes one commit a stage, with the
  harness run after each.
- **The global environment.** Some code relies on `exists()` and `<<-` against the script's
  environment, such as `rain_variogram`, `located` and the skipped methods. Each becomes an
  explicit element of a stage's result. A missed one shows in the harness as an error or a
  changed file.
- **Settings changed in R.** Users today change `rain_settings` and source the script. That
  still works: the script passes `rain_settings` to `compare_rain()`.

## Decisions wanted

1. **`report = FALSE`:** whether `compare_rain()` should be able to skip the plots and the
   report (recommended, for batches and tests), or always write everything.
2. **The notes:** a file in `inst/notes/` read by `read_plot_notes()` (recommended), or the
   notes as R text inside the plot functions, which loses the comment form the script uses.
3. **Early stops:** return a classed result (recommended), or stop with an error that says what
   to do.
