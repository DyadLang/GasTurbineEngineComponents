# Source maps

`HPC.map` and `HPT.map` are unmodified copies from
[nasa/T-MATS](https://github.com/nasa/T-MATS), folder
`Resources/JT9D_Public_NPSSv241/Maps_and_Elements`, commit
`ad6e4d5d0d76c229db4eb72ca40ef58d5ddc4014`. T-MATS is published under the Apache License 2.0; see
`LICENSE` in this folder.

| File | Original tables | Design point in the file |
|---|---|---|
| `HPC.map` | public NEPP compressor tables 3001 to 3003 | pressure ratio 23, efficiency 0.852 |
| `HPT.map` | public NEPP turbine tables 1269 and 1270 | pressure ratio 5, efficiency 0.9328 |

They are generic maps for aircraft engine cores. Here they are scaled to an industrial machine at
pressure ratio 18 (compressor) and 16.7 (turbine), so they give a plausible shape and do not
describe a real product. `scripts/build_maps.jl` turns them into the tables in `assets/maps`.
