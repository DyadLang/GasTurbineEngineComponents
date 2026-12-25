# GasTurbineEngineComponents

<img src="./assets/icon.svg" width="96" align="right"/>

A gas turbine at a power plant wears out slowly, and the wear is hard to see because the
readings move every time the load does. This demo models a 250 MW single-shaft gas turbine
and uses the same model to measure the wear of a unit from a week of hourly readings. It ranks
fleets of ten and fifty by lost power, finds a fouled compressor that exhaust temperature alone misses,
and follows a unit through half a year of wear.

A second estimator watches one unit during an hour of changing load, and works out from six noisy
sensors what went wrong, how badly and when:

![Estimated health, the hidden truth, load and exhaust temperature](./docs/images/gt_fault_diagnosis.png)

Built with [Dyad](https://help.juliahub.com/dyad).

> This is the demo planned in [DyadDemos#64](https://github.com/DyadLang/DyadDemos/issues/64).

## Getting started

This demo needs Dyad 3.6. [Install Dyad Studio](https://juliahub.com/products/dyad-download),
clone this repository and open the folder. From a terminal:

```sh
julia +dyad-3.6.0 --project=scripts -e "using Pkg; Pkg.instantiate()"
julia +dyad-3.6.0 --project=scripts scripts/generate_sensor_data.jl   # rewrites data/
julia +dyad-3.6.0 --project=scripts scripts/gt_fault_estimator.jl     # writes results/
```

The estimator prints its diagnosis after five to eight minutes, most of which is compilation. The figure at the top
is a copy of its `results/gt_health_estimates.png`.

## The model

![The engine: gas path across the middle, sensors above, shaft below](./docs/images/GasTurbineCore.png)

The figure is drawn from the diagram metadata in `dyad/engine.dyad`. Dyad Studio shows the same diagram.

| Component | What it models |
|---|---|
| `GasTurbineCore` | the engine: compressor, combustor, turbine, plenums, shaft and grid-connected generator |
| `Compressor`, `Turbine` | performance maps from public NASA data, scaled to the design point, with health inputs for flow capacity and efficiency |
| `Combustor`, `Plenum`, `PressureLoss` | mass and energy storage, fuel burn and pressure drops |
| `ServiceCondition` | the wear: moves the four health inputs away from 1.0 over a set time |
| `CoolingBleed` | cooling air from the compressor exit to the turbine nozzle and rotor, 18 % of the inlet air; worn seals let more of it through to the rotor |
| `UnitController` | load control, exhaust-temperature limit and inlet guide vane schedule |
| `GasTurbinePlant` | the engine under `UnitController`, following `LoadDispatch` |
| `EstimatorModel` | the same engine with fuel flow and health as parameters, used by the estimator |
| `GasTurbineUnit` | one unit of the fleet: the engine with its own baseline and health factors, and sensor outputs divided by their noise |
| `LoggedUnit` | a unit driven by its hourly log, solved at steady operating points; this is what the calibrations fit |
| `ControlledUnit`, `ScheduledUnit` | a unit under `UnitController`, and the same following a week of load and weather; the source of the fleet data |
| `BaseLoadUnit` | a unit at full output on a 15 °C day, to turn health into megawatts |

At the design point it takes in 600 kg/s of air at a pressure ratio of 18, fires at 1350 °C,
exhausts at 614 °C and delivers 250 MW from 13.25 kg/s of fuel. Heat capacity varies with
temperature and fuel-air ratio, from the species data in NASA TM-4513; the fuel-air ratio of
each component is held at its design value.

## The analyses

| Analysis | What it runs |
|---|---|
| `FieldRun` | one hour of changing load; the turbine wears from 1430 s to 1790 s |
| `HotDayAtEqualLoad`, `FouledCompressorAtEqualLoad` | the same 175 MW before and after the day gets 20 K hotter, or the compressor fouls |
| `HotDayAtBaseLoad` | the design point on exhaust-temperature control, then a day 20 K hotter |
| `UnitWeek` | one week of a unit under changing load and weather, 168 hourly records |
| `BaselineFit` | calibration of the four baseline factors on a week when the unit was clean |
| `HealthEstimate` | calibration of the four health factors on a recent week, with the baseline held |
| `BaselineFitWithSeals`, `HealthEstimateWithSeals` | the same two with the rotor cooling flow as a fifth factor and a fifth sensor |
| `LoggedWeek` | the logged week of a unit with given factors; two of these runs show what a factor does to the sensors |
| `BaseLoadCapability` | output and heat rate at base load on an ISO day |
| `TestCompressorRigTransient` | compressor alone, settling at its design point |
| `TestHotSectionRigTransient` | combustor and turbine alone, settling at the design point |
| `TestCoreOpenLoopTransient` | whole engine, with a 5 % fuel step |

At equal load, a 20 K hotter day raises the exhaust temperature by 72 K and a badly fouled
compressor raises it by 35 K. The reading alone does not say which one happened.

## Estimating the health of one unit

```sh
julia +dyad-3.6.0 --project=scripts scripts/estimate_unit.jl
```

`BaselineFit` and `HealthEstimate` are calibration analyses. Each fits four factors (flow capacity
and efficiency of the compressor and of the turbine) to 168 hourly readings of compressor discharge
pressure and temperature, exhaust temperature and power, with fuel flow, vane position and weather
taken from the log. Every signal is divided by its sensor noise; otherwise power, in watts, would
decide the fit alone.

The baseline comes first, because a map that is 1 to 2 % off looks exactly like a unit that has worn
by 1 to 2 %. It is fitted once, on a week when the unit was clean, and then held. For the example
unit in `assets/logs`, which has a different baseline from the maps and is both fouled and eroded:

| | Injected | Error with the baseline | Error without it |
|---|---:|---:|---:|
| Compressor flow capacity | −4.0 % | −0.29 | +1.27 |
| Compressor efficiency | −1.2 % | +0.07 | −1.09 |
| Turbine flow capacity | +2.0 % | +0.05 | −1.72 |
| Turbine efficiency | −2.0 % | −0.07 | +1.06 |

Errors are in percentage points. The target was 0.5.

Four sensors are just enough for four factors, so it matters that no mix of factors leaves all of them unchanged.
`health_uncertainty` in `src/fleet.jl` checks this without a fit, from how much each factor moves each reading over the
week. The noise alone gives standard errors of 0.08 and 0.04 points for the compressor (flow, efficiency), 0.08 and 0.03
for the turbine. This check was made for the example unit only. It takes the baseline as known and leaves out the
difference in map shape, which causes most of the errors in the table.

The data does not come from the model that is fitted. It comes from the dynamic engine under its own
controller, with noise of 0.25 % on pressure and temperatures and 0.5 % on power and fuel flow, and
with maps whose shape is slightly different. The estimator treats each hourly reading as a steady
operating point, which holds because the engine settles within a minute. Weather and vane position
are logged without noise, and apart from the maps the two models are the same engine: the effect of the
vanes, the cooling flows and the pressure losses are known exactly. A real unit would be harder.

Some fits end with a warning and the return code `Infeasible`. The simulated week is accurate to about 0.02
standard deviations of the sensors, so close to the minimum the loss is not smooth and the last line search can
fail. The factors are good all the same: other starting points and repeated runs give the same ones to about 0.05
percentage points, so the last digits in these tables can differ from run to run. The warning prints the remaining misfit
in units of sensor noise, and the ranking tables have it for every fit; 1 to 1.5 is a good fit.

## Which unit to repair first

```sh
julia +dyad-3.6.0 --project=scripts scripts/fleet_demo.jl 2    # 2 worker processes
```

This draws ten units with a fixed seed: three healthy, seven fouled, eroded or both. It writes two
weeks of logs for each, runs `BaselineFit` and `HealthEstimate` on them, and ranks the units by the
power they have lost against their own clean state, at full output on a 15 °C day. Then it fouls
the compressor of GT-01, a healthy unit (−5 % flow, −2 % efficiency), and estimates that unit again.

| Rank | Unit | Lost power | True loss | Heat rate | Mean exhaust temperature | Rank by exhaust temperature |
|---:|---|---:|---:|---:|---:|---:|
| 1 | GT-08 | 22.6 MW | 23.1 MW | +4.5 % | 552 °C | 5 |
| **2** | **GT-01, just fouled** | **19.9 MW** | **19.4 MW** | **+2.4 %** | **532 °C** | **10** |
| 3 | GT-05 | 16.4 MW | 16.3 MW | +2.3 % | 603 °C | 1 |
| 4 | GT-03 | 13.3 MW | 13.3 MW | +3.4 % | 568 °C | 3 |
| 5 | GT-10 | 12.0 MW | 10.8 MW | +3.2 % | 541 °C | 8 |
| 6 | GT-09 | 10.2 MW | 10.3 MW | +3.2 % | 595 °C | 2 |
| 7 | GT-07 | 8.6 MW | 8.8 MW | +1.1 % | 548 °C | 7 |
| 8 | GT-06 | 7.7 MW | 7.9 MW | +1.0 % | 535 °C | 9 |
| 9 | GT-04, healthy | −0.1 MW | 0 | 0.0 % | 551 °C | 6 |
| 10 | GT-02, healthy | −0.1 MW | 0 | −0.1 % | 564 °C | 4 |

"True loss" is the model run with the injected factors. It leaves out the small difference in map shape.

GT-01 was eighth before it was fouled. Its exhaust got 35 K hotter and still reads the coolest of
the ten, because its week was cold; a list sorted by exhaust temperature sends the crew to a
healthy unit, GT-02, long before GT-01.

The largest error of any health factor in this fleet is 0.34 percentage points. That is not a guarantee
for every fleet: in three others (seeds 3, 4 and 11, taken without a rule) 1 of the 120 factors missed
the target of 0.5, with an error of 0.55 in the turbine flow of a unit that was both fouled and eroded.
The likely cause is the difference in map shape, which the four factors cannot follow.

The scenario was chosen to show this. The fouled unit is the healthy one with the coldest week, and
the seed is the only one of the first ten for which that unit really is among the worst three. Both
choices use only the injected faults, never the estimates.

The first run is mostly compilation: from a fresh clone it took 34 minutes with two worker processes on a busy
machine. After that, one unit takes about 10 s to calibrate (both fits, one core). The tables go to `results/`.

## A fleet of fifty

```sh
julia +dyad-3.6.0 --project=scripts scripts/fleet_scaling.jl 4    # 4 worker processes
```

Fifty units, 15 healthy and 35 degraded, go through the same two calibrations in parallel. They are drawn with the seed
of the fleet of ten; no other seed was tried for fifty. The ten with the largest projected loss at full output on a
15 °C day, where "true loss" again leaves out the difference in map shape:

| Rank | Unit | Lost power | True loss | True rank | Heat rate | Rank by exhaust temperature |
|---:|---|---:|---:|---:|---:|---:|
| 1 | GT-36 | 41.4 MW | 41.6 MW | 1 | +9.5 % | 14 |
| 2 | GT-49 | 36.9 MW | 36.2 MW | 2 | +10.6 % | 5 |
| 3 | GT-28 | 36.3 MW | 35.4 MW | 3 | +8.7 % | 6 |
| 4 | GT-48 | 33.6 MW | 33.4 MW | 5 | +8.8 % | 25 |
| 5 | GT-46 | 33.5 MW | 33.0 MW | 6 | +9.7 % | 15 |
| 6 | GT-43 | 33.3 MW | 33.7 MW | 4 | +7.3 % | 8 |
| 7 | GT-17 | 31.4 MW | 30.8 MW | 7 | +6.0 % | 10 |
| 8 | GT-37 | 24.9 MW | 25.3 MW | 8 | +6.2 % | 22 |
| 9 | GT-41 | 24.8 MW | 23.7 MW | 9 | +6.7 % | 18 |
| 10 | GT-15 | 23.3 MW | 22.6 MW | 12 | +6.5 % | 7 |

Nine of the ten truly worst units are in the estimated top ten, and none of the ten is healthy. The missing one,
GT-38, is eleventh: it lost 1 MW more than GT-15 and is estimated 0.6 MW lower. The exhaust temperature
list has four of the ten worst in its top ten. All fifty units are in
[`docs/fleet50_ranking.csv`](./docs/fleet50_ranking.csv).

One of the 200 health factors misses the target of 0.5 percentage points: the turbine flow of GT-23, a healthy unit,
comes out 0.55 to 0.57 low, depending on where the last line search stops. More than half of that is the shape error
of its turbine map, which the four factors cannot follow: simulated again without the shape error, the same unit is
0.22 low. The typical (root mean square) error is 0.16 to 0.17 points for the flow capacities and 0.06 to 0.07 for the
efficiencies.

In the run behind the table, 6 of the 100 fits ended with `Infeasible`, all of them health estimates of healthy units.
Which fits do so changes from run to run, and it can be a baseline or a degraded unit too. Their misfit is no larger than
that of the others: every fit ended between 1.1 and 1.4 times the sensor noise. The table has the return code and the
misfit of every fit.

![Time to estimate 1, 10, 50 and 500 units](./docs/images/fleet_scaling.png)

| Units | Wall-clock time | Work per unit | Speed-up |
|---:|---:|---:|---:|
| 1 | 11 s | 10.2 s | 0.9 |
| 10 | 39 s | 10.8 s | 2.7 |
| 50 | 141 s | 10.3 s | 3.6 |
| 500 | 25 min | 11.5 s | 3.8 |

"Work per unit" is the time of the two calibrations in one process, and the speed-up is all the work divided by the
wall-clock time. The clock also covers the projected loss, so a single unit comes out below 1. This was measured on 4
worker processes with one thread each, limited to 8 cores of a busy 80-core Arm server; a second run gave the same
times within 6 %, and a third, with more other work on the machine, took 26, 48 and 161 s for 1, 10 and 50 units. The
clock starts when every process has estimated one unit, because the first one is nearly all compilation: with a warm
precompile cache that took 6 minutes, without it more. Simulating the logs is not included either: 1000 weeks took 22
minutes.

Time grows in proportion to the number of units, because no unit depends on another. More processes are the way to go
faster; each takes 3 to 5 GB of memory. In the fleet of 500, 4 units have a factor that misses the target of 0.5
points, and the largest error is 0.56.

## Worn seals

Worn seals let more cooling air through to the turbine rotor. The four sensors above cannot see that. To check, the
readings of one week are linearized around the clean engine, and the sensor noise gives the uncertainty each factor
would have at best:

| Standard error, in points | 4 factors, 4 sensors | 5 factors, 4 sensors | 5 factors, 5 sensors |
|---|---:|---:|---:|
| Compressor flow capacity | 0.07 | 0.07 | 0.07 |
| Compressor efficiency | 0.04 | 0.04 | 0.04 |
| Turbine flow capacity | 0.08 | **2.6** | 0.08 |
| Turbine efficiency | 0.03 | **1.3** | 0.03 |
| Rotor cooling flow | | **33** | 0.08 |

A week of changing load and weather does not help: 10 % more cooling flow gives almost the same readings as a turbine
with 0.8 % more flow and 0.4 % less efficiency. So seal wear is only estimated for a unit that has one more sensor, a
flow meter for the rotor cooling air with 1 % noise and no drift. That is an assumption of this demo, and we found no public
source for how common such a meter is. It only helps on an engine where the leaking air passes through the metered line. Air
that leaks past a seal inside the engine would not show.

For the example unit with worn seals:

```sh
julia +dyad-3.6.0 --project=scripts scripts/estimate_unit.jl assets/logs/example_seals_clean.csv assets/logs/example_seals_recent.csv
```

| | Injected | Error with the flow meter | Error of the four-factor fit without it |
|---|---:|---:|---:|
| Compressor flow capacity | −4.0 % | −0.15 | −0.25 |
| Compressor efficiency | −1.2 % | +0.04 | +0.08 |
| Turbine flow capacity | +2.0 % | +0.22 | **+1.75** |
| Turbine efficiency | −2.0 % | −0.11 | **−0.88** |
| Rotor cooling flow | +20 % | +0.06 | not estimated |

With the meter, seal wear is read almost directly from the measured flow; what the model adds is that the turbine is no
longer blamed for it. The data and the estimator also share the same law for the cooling passage, which a real engine
would not follow exactly.

Without the meter the fit looks good and blames the turbine. The fleets above have no seal wear and no flow meter; on a
real unit, "turbine erosion" from four sensors can also mean worn seals. That seals wear and then leak more is described in
[US patent 9593590](https://patents.google.com/patent/US9593590B2/en), for a seal between a stator and the rotor inside the
engine.

Seal wear is the parameter `f_seal` of the engine, not an input like the other four factors. It is constant during one
simulation, so `ServiceCondition` cannot make it grow. The next section uses a new value for each week.

## Following the wear of one unit

```sh
julia +dyad-3.6.0 --project=scripts scripts/track_unit.jl
```

Half a year of hourly readings from one unit, 4368 in all. Its compressor fouls and its turbine erodes a little more every
week, and from week 10 its seals wear too. The Kalman filter described below follows the five health factors, starting
from "clean" and with the baseline from one week before:

![Estimated and injected health over 26 weeks](./docs/images/health_track.png)

The band only covers the sensor noise and the expected drift, not the difference in map shape. That is why the injected
value lies inside it for only 60, 97, 70, 64 and 84 % of the hours, in the order of the panels.

The weekly means stay within 0.10 points for the compressor efficiency, 0.18 for the turbine
efficiency, 0.3 for the two flow capacities and 0.39 for the cooling flow. Once compiled, the filter takes about half a
minute for all 4368 readings.

| Loss at full output in week 26 | Power | Fuel per kWh |
|---|---:|---:|
| From the estimated factors | 35.1 MW | +9.3 % |
| From the injected factors | 37.1 MW | +9.9 % |

The estimate is 2 MW too low, mostly because of the difference in map shape: the same unit without it gives 36.9 MW.

Other units can do worse. The same wear was run three times with other noise and another baseline, and with the shape
error of all four maps at its largest. These runs are not in the repository. The turbine flow capacity was then up to 0.38, 0.54 and 0.68 points off, above the
0.5 points aimed for in two of the three. The other factors stayed within 0.45. Without the shape error, the same three
units stayed within 0.17 points for the first four factors and 0.36 for the cooling flow.

At one reading an hour the engine is always settled, so the filter solves for the steady state instead of stepping
through the hour. It is told the true noise levels of the sensors.

How fast it reacts is a choice: it expects each factor to drift by 0.01 points an hour (0.04 for the cooling flow), which
averages the noise over a few days. A sudden change would take that long to show, and during steady wear the estimate
trails a little behind. That matters most for the cooling flow, which wears fastest. For the unit above and the three
others, its largest error was 0.28 to 0.39 points with these settings, 0.47 to 0.62 with half the drift and 0.18 to 0.31
with twice the drift. The other four factors changed by 0.07 points at most.

Three limits showed in further runs, which are not in the repository either:

- Seals that wear faster are followed less closely. At 1.7 points a week instead of 1.2, the cooling flow was up to 0.59
  points off for one unit and 0.44 for another, and at 2.1 points a week up to 0.52.
- A sudden change also shows up in the wrong factor. After a compressor wash that gave back 2.5 points of flow capacity,
  the mean of that week was 0.77 points off for the compressor flow and 0.79 for the turbine flow. The turbine flow took
  two more weeks to come back within 0.5 points.
- A factor that does not change can still seem to. On a unit where only the seals wore, the estimated compressor flow
  moved from −0.2 to +0.2 points over the half year. The likely cause is the map shape again: with the seasons, the
  engine runs at other points of its maps than in the week of the baseline.

Tracking is a script around the declared engine model, not a declared analysis.

## Finding the fault while it happens

`scripts/gt_fault_estimator.jl` is an unscented Kalman filter whose process model is the
compiled `EstimatorModel`. It sees only the sensor log: speed, compressor discharge pressure
and temperature, exhaust temperature, power and fuel flow.

| | Injected | Estimated |
|---|---:|---:|
| Compressor flow capacity | 0 % | +0.08 ± 0.13 % |
| Compressor efficiency | 0 % | +0.04 ± 0.08 % |
| Turbine flow capacity | +2.00 % | +2.04 ± 0.13 % |
| Turbine efficiency | −2.50 % | −2.55 ± 0.08 % |
| Start of wear | 1430 s | 1440 s |

This is a best case. The log comes from the same model the estimator uses, so there is no
mismatch between the two, and the filter is told the true noise levels.

## Tests

```sh
julia +dyad-3.6.0 --project=. -e "using Pkg; Pkg.test()"
```

The test groups listed in `test/runtests.jl` are independent, so one can be run alone with
`Pkg.test(test_args = ["rigs"])`. `estimation`, `fleet`, `fleet50`, `seal_wear` and `tracking` take longest.
`fleet50` starts two worker processes, which take 3 to 5 GB of memory each, and took 50 minutes on a busy machine.
All groups together took 63 minutes, with the packages precompiled.

## Maps and data sources

| Data | Source | Licence |
|---|---|---|
| Compressor map | `HPC.map` from [nasa/T-MATS](https://github.com/nasa/T-MATS) (public NEPP tables 3001 to 3003) | Apache 2.0 |
| Turbine map | `HPT.map` from nasa/T-MATS (public NEPP tables 1269 and 1270) | Apache 2.0 |
| Heat capacity | NASA TM-4513, fitted in `src/gas_properties.jl` | US government work |

Unmodified copies of the maps and their licence are in [`data/maps`](./data/maps). They describe
generic aircraft engine cores. `scripts/build_maps.jl` turns them into lookup tables of flow and
efficiency relative to the design point, and the model multiplies those by its own design values.
Two things are design assumptions: the effect of closing the inlet guide vanes (1 % less flow per
degree and a small efficiency loss), and the constant flow and efficiency outside the ends of the
public speed lines. The compressor file does have blocks for two vane settings, but they are the same at
design speed, so they do not say what the vanes do there; see [`data/maps/README.md`](./data/maps/README.md).

## Sensor logs

All sensor data is synthetic. `assets/logs` is written by `scripts/generate_example_logs.jl`, and the
fleet logs by `scripts/fleet_demo.jl`; the code is in `src/fleet.jl`. `data/gt_field_sensor_data.csv` is written by
`scripts/generate_sensor_data.jl` from `FieldRun` plus random noise with a fixed seed. The
engine parameters are design choices for the demo and do not describe a real product.

The [3.6 upgrade report](./docs/upgrade-3.6-validation.md) compares this version with 3.5.
