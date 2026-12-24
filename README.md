# GasTurbineEngineComponents

<img src="./assets/icon.svg" width="96" align="right"/>

A gas turbine at a power plant wears out slowly, and the wear is hard to see because the
readings move every time the load does. This demo models a 250 MW single-shaft gas turbine,
wears out its turbine section during an hour of changing load, and works out from six noisy
sensors what went wrong, how badly and when.

![Estimated health, the hidden truth, load and exhaust temperature](./docs/images/gt_fault_diagnosis.png)

Built with [Dyad](https://help.juliahub.com/dyad).

> **Status: starting point.** This covers one unit and one turbine fault. The full demo
> planned in [DyadDemos#64](https://github.com/DyadLang/DyadDemos/issues/64) ranks a whole
> fleet for maintenance. See [What is not here yet](#what-is-not-here-yet).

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
| `TestCompressorRigTransient` | compressor alone, settling at its design point |
| `TestHotSectionRigTransient` | combustor and turbine alone, settling at the design point |
| `TestCoreOpenLoopTransient` | whole engine, with a 5 % fuel step |

At equal load, a 20 K hotter day raises the exhaust temperature by 72 K and a badly fouled
compressor raises it by 35 K. The reading alone does not say which one happened.

## Finding the fault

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

- Mismatch between the engine and the model, and a baseline fitted to each unit.
- Estimation as a declared calibration analysis; the filter is a Julia script.
- The fleet: many units, run in parallel and ranked.

## Tests

```sh
julia +dyad-3.6.0 --project=. -e "using Pkg; Pkg.test()"
```

The test groups listed in `test/runtests.jl` are independent, so one can be run alone with
`Pkg.test(test_args = ["rigs"])`.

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


All data is synthetic. `data/gt_field_sensor_data.csv` is written by
`scripts/generate_sensor_data.jl` from `FieldRun` plus random noise with a fixed seed. The
engine parameters are design choices for the demo and do not describe a real product.

The [3.6 upgrade report](./docs/upgrade-3.6-validation.md) compares this version with 3.5.
