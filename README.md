# GasTurbineEngineComponents

<img src="./assets/icon.svg" width="96" align="right"/>

A gas turbine at a power plant wears out slowly, and the wear is hard to see because the
readings move every time the load does. This demo models a 250 MW single-shaft gas turbine
and uses the same model to measure the wear of a unit from a week of hourly readings.

A second estimator watches one unit during an hour of changing load, and works out from six noisy
sensors what went wrong, how badly and when:

![Estimated health, the hidden truth, load and exhaust temperature](./docs/images/gt_fault_diagnosis.png)

Built with [Dyad](https://help.juliahub.com/dyad).

> **Status: first milestone of three.** The full demo planned in
> [DyadDemos#64](https://github.com/DyadLang/DyadDemos/issues/64) ranks a fleet of fifty.
> See [What is not here yet](#what-is-not-here-yet).

## Getting started

This demo needs Dyad 3.6. [Install Dyad Studio](https://juliahub.com/products/dyad-download),
clone this repository and open the folder. From a terminal:

```sh
julia +dyad-3.6.0 --project=scripts -e "using Pkg; Pkg.instantiate()"
julia +dyad-3.6.0 --project=scripts scripts/generate_sensor_data.jl   # rewrites data/
julia +dyad-3.6.0 --project=scripts scripts/gt_fault_estimator.jl     # writes results/
```

The estimator takes about five minutes and prints its diagnosis.

## The model

![The engine: gas path across the middle, sensors above, shaft below](./docs/images/GasTurbineCore.png)

| Component | What it models |
|---|---|
| `GasTurbineCore` | the engine: compressor, combustor, turbine, plenums, shaft and grid-connected generator |
| `Compressor`, `Turbine` | performance maps from public NASA data, scaled to the design point, with health inputs for flow capacity and efficiency |
| `Combustor`, `Plenum`, `PressureLoss` | mass and energy storage, fuel burn and pressure drops |
| `ServiceCondition` | the wear: moves the four health inputs away from 1.0 over a set time |
| `CoolingBleed` | cooling air from the compressor exit to the turbine nozzle and rotor, 18 % of the inlet air |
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

The data does not come from the model that is fitted. It comes from the dynamic engine under its own
controller, with noise of 0.25 % on pressure and temperatures and 0.5 % on power and fuel flow, and
with maps whose shape is slightly different. The estimator treats each hourly reading as a steady
operating point, which holds because the engine settles within a minute. Weather and vane position
are logged without noise.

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

## What is not here yet

- The fleet: many units, run in parallel and ranked.
- Seal wear as a fifth kind of damage.
- Following the health of one unit over months.

## Tests

```sh
julia +dyad-3.6.0 --project=. -e "using Pkg; Pkg.test()"
```

The test groups listed in `test/runtests.jl` are independent, so one can be run alone with
`Pkg.test(test_args = ["rigs"])`. `estimation` takes longest, about 10 minutes.

## Maps and data sources

| Data | Source | Licence |
|---|---|---|
| Compressor map | `HPC.map` from [nasa/T-MATS](https://github.com/nasa/T-MATS) (public NEPP tables 3001 to 3003) | Apache 2.0 |
| Turbine map | `HPT.map` from nasa/T-MATS (public NEPP tables 1269 and 1270) | Apache 2.0 |
| Heat capacity | NASA TM-4513, fitted in `src/gas_properties.jl` | US government work |

Unmodified copies of the maps and their licence are in [`data/maps`](./data/maps). They describe
generic aircraft engine cores. `scripts/build_maps.jl` turns them into lookup tables of flow and
efficiency relative to the design point, and the model multiplies those by its own design values.
Two things are design assumptions, because no public data was found for them: the effect of
closing the inlet guide vanes (1 % less flow per degree and a small efficiency loss), and the
constant flow and efficiency outside the ends of the public speed lines.

## Sensor logs

All sensor data is synthetic. `assets/logs` is written by `scripts/generate_example_logs.jl`;
the code is in `src/fleet.jl`. `data/gt_field_sensor_data.csv` is written by
`scripts/generate_sensor_data.jl` from `FieldRun` plus random noise with a fixed seed. The
engine parameters are design choices for the demo and do not describe a real product.

The [3.6 upgrade report](./docs/upgrade-3.6-validation.md) compares this version with 3.5.
