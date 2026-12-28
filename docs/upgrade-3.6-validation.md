# GasTurbineEngineComponents: Dyad 3.6 upgrade validation

Validated on 2026-12-24, on Windows.

- **Target:** Dyad CLI `3.6.0 (97a3db867)`, `dyad-3.6.0` (Julia 1.13.4), BlockComponents
  5.1.0, RotationalComponents 3.0.0, DyadInterface 7.6.0, ModelingToolkit 11.46.1.
- **Baseline:** the 3.5.0 project with its own `generated/` code on `dyad-3.5.0`:
  BlockComponents 5.0.0, DyadInterface 7.5.1, ModelingToolkit 11.45.3.

## Source changes

- `[dyad] kernel = "3.6.0"`, BlockComponents compat 5.1.0, editor channel `dyad-3.6.0`,
  `generated/` regenerated.
- `TestCompressorRigTransient` declares `alg = ODEAlg.Auto()`, see below.
- The template `Hello` model and its `World` analysis were removed.
- The engine and plant models did not change.

## Results

Every state was sampled at 201 equally spaced times and compared. Differences are the
largest over all states and samples, relative to that state's largest value. The reference
is Rodas5P at 1e-10; FBDF at 1e-10 agrees with it to 4e-9 or better. All runs returned
`Success`.

| Analysis | 3.5 error | 3.6 `Auto` error | 3.6 `AutoImplicit` error | `Auto` / `AutoImplicit` time | Declared | Declared vs 3.5 |
|---|---:|---:|---:|---:|---|---:|
| `FieldRun` | 3.3e-8 | 1.4e-8 | 6.1e-9 | 0.193 / 0.192 s | default | 3.9e-8 |
| `TestCompressorRigTransient` | 2.1e-7 | 2.1e-7 | 6.3e-6 | 0.067 / 0.063 s | `Auto()` | 4.3e-12 |
| `TestHotSectionRigTransient` | 2.6e-6 | 2.6e-6 | 5.1e-6 | 0.055 / 0.059 s | default | 5.1e-6 |
| `TestCoreOpenLoopTransient` | 4.4e-5 | 4.2e-5 | 4.5e-5 | 0.055 / 0.065 s | default | 4.7e-6 |

The solver choice follows the rule in DyadDemos' `UPGRADE_3_6.md`: `Auto()` where it is at
least about 3× more accurate at a similar time, or as accurate and at least about 1.5×
faster.

This table was measured on the 43 MW engine the repository had at the time. Measured again on the 250 MW engine, on
Linux:

| Analysis | `Auto` error | `AutoImplicit` error | `Auto` / `AutoImplicit` time | Declared |
|---|---:|---:|---:|---|
| `FieldRun` | 8.2e-8 | 1.3e-7 | 0.391 / 0.386 s | default |
| `TestCompressorRigTransient` | 2.7e-7 | 5.9e-6 | 0.0005 / 0.0023 s | `Auto()` |
| `TestHotSectionRigTransient` | 3.7e-6 | 5.8e-6 | 0.0028 / 0.0045 s | default |
| `TestCoreOpenLoopTransient` | 7.5e-5 | 6.9e-5 | 0.031 / 0.027 s | default |

`TestHotSectionRigTransient` would now also qualify for `Auto()`. At 3 ms a run it keeps the default.

## Analyses added later

Measured on Linux with the same rule, for the 250 MW engine. The reference is again Rodas5P at 1e-10. Times are
for the solver alone, except for `UnitWeek`. That row is what `scripts/compare_solvers.jl` prints: the largest relative
error of any state at the 168 hourly records, and the time of the whole analysis with building the model.

| Analysis | `Auto` error | `AutoImplicit` error | `Auto` / `AutoImplicit` time | Declared |
|---|---:|---:|---:|---|
| `HotDayAtEqualLoad` | 9.1e-7 | 2.9e-7 | 0.106 / 0.109 s | `AutoImplicit()` |
| `FouledCompressorAtEqualLoad` | 2.5e-7 | 2.7e-7 | 0.086 / 0.091 s | `AutoImplicit()` |
| `HotDayAtBaseLoad` | 2.6e-6 | 1.4e-6 | 0.064 / 0.068 s | `AutoImplicit()` |
| `BaseLoadCapability` | 2.0e-8 | 1.7e-7 | 0.013 / 0.013 s | `Auto()` |
| `UnitWeek` | 2e-7 to 6e-7 | 3e-7 to 5e-7 | 5.0 / 5.2 s | default |

The schedule of `UnitWeek` bends at every hour, where the records are taken. The analysis declares these times as `tstops`.
Without them a record is interpolated across the bend, and the largest error is far bigger: 3e-4
to 2e-2 in repeated runs. The value depends on where the steps fall, and says nothing about which solver is better.

`LoggedWeek` and the calibrations solve steady operating points, which are algebraic: with a step at every hourly record
`Auto`, `AutoImplicit` and `Rodas5P` take the same 531 steps and all agree with the reference to 1.8e-9. They declare
`Rodas5P()` because it is the only one of the three that never switches method.

## Estimator

`scripts/gt_fault_estimator.jl`, run on 3.6 with the sensor log saved on 3.5, gives the same
health estimates to 1e-14 and the same diagnosis. The log regenerated on 3.6 matches the
saved one to better than 1e-3 in every column's own unit.

The analysis notebook in `scripts/` was not run.
