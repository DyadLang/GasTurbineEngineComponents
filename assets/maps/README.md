# Map tables

Compressor and turbine flow and efficiency relative to the design point, against corrected speed and a pressure
coordinate. `scripts/build_maps.jl` writes these files from `data/maps/HPC.map` and `data/maps/HPT.map`, which come from
[nasa/T-MATS](https://github.com/nasa/T-MATS) under the Apache License 2.0. They are modified: resampled to a regular
grid and divided by the design values. The licence and the details are in `data/maps`.
