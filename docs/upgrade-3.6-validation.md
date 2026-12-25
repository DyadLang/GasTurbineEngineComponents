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

## Analyses added later

Measured on Linux with the same rule, for the 250 MW engine. The reference is again Rodas5P at 1e-10. Times are
for the solver alone; `UnitWeek` is compared at its 168 hourly records.

| Analysis | `Auto` error | `AutoImplicit` error | `Auto` / `AutoImplicit` time | Declared |
|---|---:|---:|---:|---|
| `HotDayAtEqualLoad` | 9.1e-7 | 2.9e-7 | 0.106 / 0.109 s | `AutoImplicit()` |
| `FouledCompressorAtEqualLoad` | 2.5e-7 | 2.7e-7 | 0.086 / 0.091 s | `AutoImplicit()` |
| `HotDayAtBaseLoad` | 2.6e-6 | 1.4e-6 | 0.064 / 0.068 s | `AutoImplicit()` |
| `BaseLoadCapability` | 2.0e-8 | 1.7e-7 | 0.013 / 0.013 s | `Auto()` |
| `UnitWeek` | 1.3e-5 | 8.4e-4 | 5.38 / 5.31 s | `Auto()` |

The table above was measured on the smaller engine the repository had at the time.

## Estimator

`scripts/gt_fault_estimator.jl`, run on 3.6 with the sensor log saved on 3.5, gives the same
health estimates to 1e-14 and the same diagnosis. The log regenerated on 3.6 matches the
saved one to better than 1e-3 in every column's own unit.

The analysis notebook in `scripts/` was not run.
