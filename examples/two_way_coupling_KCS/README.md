# KCS calm water resistance with two-way coupling

[Chinese version](README.zh.md)

## Upstream case

This example is adapted from Jarle Vinje Kramer's `numerical_towing_tank_validation` repository, specifically the KCS calm water resistance case at Fr = 0.2599. It uses the upstream hull and Kelvin wake refinement geometry as well as the original rigid body motion setup, which allows heave and pitch. [Upstream KCS case at commit `2fef04b`][upstream]

## Changes from upstream

| Setting | This example |
| --- | --- |
| Solver and speed | Uses `interFoam` in OpenFOAM v2512. The Froude number is 0.26 and the CFD inflow is 2.19701 m/s in the positive x direction. |
| CFD domain and mesh | The half domain is x ∈ [−6, 6] m and y ∈ [0, 3] m, with symmetry at y = 0. The case uses a 48 × 12 × 44 base mesh, lower refinement levels near the hull, and four hull prism layers in place of six. The supplied mesh has 234,946 cells. |
| HOS initialization | The supplied calm water file uses a periodic 256 × 256 grid with Δx = Δy = 0.16 m and a water depth of 2000 m. |
| Two-way coupling and reference frames | ehWave sends the CFD free surface (`alpha.water = 0.5`) to HOS and mirrors it about y = 0. CFD uses the ship frame and HOS uses the earth frame. The configured frame velocity is `(-2.19701 0 0)` m/s. |
| Relaxation zones | ehWave's `ehEOM` replaces the upstream vertical velocity damping. It relaxes CFD velocity and water volume fraction toward the HOS solution. The three zones are x ∈ [−6, −5.75] m, x ∈ [5.75, 6] m, and y ∈ [2.75, 3] m. Each zone is 0.25 m wide. |
| Time stepping and output | Runs from 0 to 40 s and saves every 5 s. The initial time step is 0.0025 s. OpenFOAM adjusts it using `maxCo = 2` and `maxAlphaCo = 1`, with a maximum step of 0.01 s. |

## ehWave configuration

### HOS wave model

The `wave1` block in [`constant/ehWaveProperties`](constant/ehWaveProperties) selects the HOS wave model and defines the reference frames.

```foam
wave1
{
    waveType        GPLWave;
    filePath        "constant/calm_water_256.bin";
    ipcUrl          "abstract://ehWave-KCS-Fr026-x6-y3-hos256-example";
    serverPath      "./tools/runGPLServer";
    logPath         "log.hos";
    frameVelocity   ( -2.19701 0 0 );
    waterLevel      0;
    mirrorY         true;
}
```

- `GPLWave` exchanges wave data with GPLServer. `serverPath` starts it, `ipcUrl` selects the local connection, and `logPath` sets its log file. `run.sh` assigns a unique address for each run.
- `filePath` points to the supplied [still water HOS initialization file](constant/calm_water_256.bin). A fresh run reads this file directly. It defines a periodic 256 × 256 grid with 0.16 m spacing and a water depth of 2000 m.
- `frameVelocity` is the ship's velocity in the earth frame. At time `t`, ehWave maps the ship frame x coordinate to `x_HOS = x_CFD - 2.19701*t` and converts HOS velocities back to the ship frame. `waterLevel 0` places the still water surface at `z = 0`. `mirrorY true` reflects the CFD surface points across `y = 0` when sending them to HOS.

### HOS to CFD

The `inlet` and `outlet` patches use `ehWaveVel` in [`0/U`](0/U), `fixedFluxPressure` in [`0/p_rgh`](0/p_rgh), and `ehWaveAlpha` in [`0/alpha.water`](0/alpha.water). Both wave boundary conditions reference `waveName wave1`. The mesh groups the upstream, outer side and bottom faces into `inlet`; there is no separate `ground` patch. [`constant/fvOptions`](constant/fvOptions) adds relaxation inside the CFD domain.

```foam
waveRelaxation
{
    type                  ehEOM;
    active                on;
    selectionMode         all;
    zones
    (
        { direction (1 0 0);  width 0.25; origin (-6 0 0); }
        { direction (-1 0 0); width 0.25; origin (6 0 0); }
        { direction (0 -1 0); width 0.25; origin (0 3 0); }
    );
    waveName              wave1;
    characteristicFreq    4.465;
    coeffVel              0.5;
    alphaRelax            true;
    coeffAlpha            0.1;
}
```

Each zone starts at `origin` and extends inward by `width` metres along `direction`. The source considers all cells and its cosine weight falls from one at the outer boundary to zero at the inner edge of each zone. `ehEOM` brings the water velocity toward the HOS velocity. With `alphaRelax true`, it also brings `alpha.water` toward 1 below the HOS surface and 0 above it. `characteristicFreq` (4.465 rad/s) scales the relaxation rates, with multipliers `coeffVel = 0.5` for velocity and `coeffAlpha = 0.1` for the water volume fraction.

### CFD to HOS

[`system/controlDict`](system/controlDict) loads `../../bin/libehWave.so` and enables this function object inside `functions`.

```foam
ehTwoWayCoupling
{
    type            ehTwoWayCoupling;
    enabled         true;
    waveName        wave1;
}
```

The function uses OpenFOAM's `isoSurfaceTopo` to extract points on the CFD `alpha.water = 0.5` isosurface and passes them to `wave1`. The same dictionary defines the separate `waveSurface` function, which writes a VTK surface for inspection at each saved time.

## Running the example

Run `./run.sh` from this directory with OpenFOAM v2512. The script uses the prepared CFD fields in `0/`, the mesh in `constant/polyMesh/`, and initializes HOS from `constant/calm_water_256.bin`. It runs with 8 MPI ranks by default. After the run it reconstructs the CFD fields and copies the HOS state into each saved time directory.

Build ehWave to provide `../../bin/libehWave.so` before running the example. The repository includes the original Linux x86-64 GPLServer executable at [`../../bin/GPLServer`](../../bin/GPLServer).

The solver logs are `log.interFoam` and `log.hos`. The CFD free surface is saved in `postProcessing/waveSurface/`.

## Free surfaces at 40 s

The figure compares the full HOS potential-flow surface with the viscous OpenFOAM free surface (`alpha.water = 0.5`) at 40 s. Both panels use ship-fixed coordinates and the same elevation scale relative to still water. Gray marks locations where no CFD isosurface was sampled; the dark outline shows the hull's intersection with the still-water plane.

![KCS free surfaces at 40 s: full-domain HOS potential flow and OpenFOAM viscous flow](figures/free_surfaces_t40.png)

[upstream]: https://github.com/jarlekramer/numerical_towing_tank_validation/tree/2fef04b4152478b58679cc1e623ab1e1c414a525/calm%20water%20resistance/KCS/Fr0.2599
