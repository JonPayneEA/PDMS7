# The rainfall factor's range from the balance diagnosis: design

Status: draft for approval. No code is written until this is agreed.

## The problem

`fc`, the rainfall factor, multiplies every step's rain before the PDM sees it. `site.yml` either
fixes it at 1 or searches a range the user types in, such as `[0.9, 1.3]`. Neither uses what
`compare_rain.R` already knows about the water balance:

- **A range too wide** lets the search use `fc` to hide a fault that is not the rain's. A rating
  that reads low at every flow looks, to the model, like rain that is too high. The search
  then lowers `fc`, fits the flow, and the model is wrong for every storm larger than those it
  was fitted to.
- **A range too narrow, or `fc` fixed,** leaves the model with rain it cannot balance. The search
  then bends the store parameters to make up for it, and they stop meaning anything.

The diagnosis already says how far the rain could be out, from the spread between the catchment
averages and gauge under-catch. It also says which suspect, rain or otherwise, best explains a
gap. The range for `fc` should come from that.

## Part 1: the range the water balance allows

Fu's curve, already used by `balance_diagnosis()`, gives the flow a catchment with rain `P` and
potential evaporation `E` (mm a year) should yield:

```
Q(P) = P - P * F(E / P, w),     F(x, w) = 1 + x - (1 + x^w)^(1 / w)
```

with `w` from 1.5 (wet, little evaporation) to 3.5 (dry, much). The diagnosis judges the
observed flow `Q_obs` against `Q(P)` over that range of `w`.

Scaling the rain by `fc` scales `P`. So the factors that bring the balance inside Fu's range are
those for which `Q_obs` lies between `Q(fc P)` at `w = 3.5` and `Q(fc P)` at `w = 1.5`. As
`Q(P)` rises with `P`, the two ends are each one root:

- `fc_water_low` solves `Q(fc P; w = 1.5) = Q_obs`: the least rain that could give the flow,
  in the wettest catchment Fu allows;
- `fc_water_high` solves `Q(fc P; w = 3.5) = Q_obs`: the most rain, in the driest.

When the balance closes, this range contains 1. When it does not, it says by how much the rain
would have to change to close it.

## Part 2: the range the rain evidence allows

The diagnosis also bounds the rain directly, from the series themselves:

- `rain_could_be_high_mm`: the recommended series less the lowest catchment average;
- `rain_could_be_low_mm`: the highest less the recommended series, plus gauge under-catch.

As factors:

```
fc_rain_low  = 1 - rain_could_be_high_mm / P
fc_rain_high = 1 + rain_could_be_low_mm  / P
```

## Part 3: the range searched

The search range is the overlap of the two, and only when the diagnosis points at the rain:

| The balance | The rain as a suspect | `fc` |
|---|---|---|
| closes | any | fixed at 1. Nothing asks for a change |
| deficit or excess | likely or possible | searched over the overlap of parts 1 and 2, widened to include 1 |
| deficit or excess | unlikely | fixed at 1, with a warning: the gap belongs to another suspect, such as the rating or a slow loss, and `fc` would hide it |
| not assessed | any | fixed at 1. Without a complete year there is no balance to judge |

Where the two ranges do not overlap, the rain evidence cannot close the gap alone. Then `fc` is
searched over the rain evidence's range only, and a warning says so. Some of the gap belongs to
another suspect, and the calibration should not be allowed to take it all out of the rain.

A calibrated `fc` at either end of its range is flagged in the run's summary. It says the
balance wanted more than the rain evidence allows.

## Where it is worked out, and where it goes

- `balance_diagnosis()` gains the two ranges in its `gap` table: `fc_water_low`, `fc_water_high`,
  `fc_rain_low` and `fc_rain_high`. A new `fc_range(diagnosis)` turns them into the table
  above's decision: the range, or fixed, with the reason.
- `compare_rain.R` writes it into `calibration_inputs.yml` as `rainfall_factor`: the range (or
  `fixed`), the balance's kind, the rain's verdict, and the reason in a sentence.
- `site.yml`'s `rainfall_factor` gains `auto`, to take the comparison's decision. `fixed` and a
  typed range keep working as now, and win when given. The default stays `fixed` until this has
  been tried on real catchments. Changing it to `auto` is a separate decision.
- The range, its source and its reason are recorded with every run, as the mask and the peak
  tolerance are:
  - in the calibration log, with the bounds each stage searched;
  - in `calibrate_site.R`'s summary, with the calibrated `fc` and whether it sits at a bound.

## The calibration window

The diagnosis judges the comparison's whole period, and the calibration may use part of it. The
range comes from the whole period, which is the longer and steadier record. If the calibration
window is much wetter or drier than the period's mean, the summary says so, as the factor then
carries a balance worked out on other years.

## Tests

Expected values from closed forms:

- **Fu's roots:**
  - for chosen `P`, `E` and `Q_obs`, `Q(fc_water_low P; 1.5)` and `Q(fc_water_high P; 3.5)` equal
    `Q_obs` to 1e-8;
  - for a balance that closes, the range contains 1;
  - one hand-worked case: `P = 1000`, `E = 500` and `w = 2` give
    `F(0.5, 2) = 1.5 - sqrt(1.25) = 0.38197`, so `Q = 618.0` mm. With `Q_obs = 618.0`, the root at
    `w = 2` is `fc = 1`.
- **The rain range:** `rain_could_be_high_mm = 100` with `P = 1000` gives `fc_rain_low = 0.9`.
- **The decision table:** one case for each row, from diagnoses built by hand.
- **No overlap:** the rain range only, with the warning.
- **`site.yml`:** `auto` takes the comparison's range; `fixed` and a typed range override it; `auto`
  with no comparison is `fixed`, and says so.

## Out of scope

- Seasonal factors, or a factor per series: one factor, as the PDM has.
- Changing the default from `fixed` to `auto`.
- Any change to the PDM.

## Open questions for you

1. When the ranges do not overlap, the draft searches the rain evidence's range only. Would you
   rather it stopped and asked, so a person decides how much of the gap is the rain's?
2. Should the range always be widened to include 1, as drafted, so the search can always choose
   "no change"? Or should it be left exactly as the evidence gives it?
3. Is `fixed` the right default for now, with `auto` as the opt-in?
