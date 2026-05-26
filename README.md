# RME Dynamic Intervention Example

Demonstrates programmatic interoperation between
[ADRIA](https://github.com/open-AIMS/ADRIA.jl) /
[ADRIAMCDA](https://github.com/open-AIMS/ADRIAMCDA.jl) and
[ReefModEngine.jl](https://github.com/open-AIMS/ReefModEngine.jl) for coral
restoration planning on the Great Barrier Reef.

The core idea is to drive ReefModEngine (RME) simulations with intervention
schedules that are determined adaptively each year by ADRIA's multi-criteria
decision analysis (MCDA), rather than being fixed before the run starts.  Two
approaches are compared:

| Script | Approach |
|--------|----------|
| `scripts/01_static.jl` | **Static interventions** — reef targets are chosen once (by area rank) and held fixed for the entire simulation. |
| `scripts/02_dynamic.jl` | **Dynamic interventions** — after each simulated year, MCDA re-ranks the candidate reefs using live RME outputs (DHW, cyclone loss, coral cover) and updates the outplanting schedule for the following year. |
| `scripts/results_plotting.jl` | Load saved result stores and produce comparison figures. |
| `scripts/example.jl` | Minimal self-contained example (small run, useful as a sanity check). |

---

## Repository layout

```
dynamic_iv_example/
├── data/
│   ├── rme_ml_2026_03_14/          # RME model bundle (not tracked in git — see Setup)
│   ├── PDP_reef_details.gpkg       # Reef geometry / metadata
│   ├── results_static/             # Output written by 01_static.jl
│   └── results_dynamic/            # Output written by 02_dynamic.jl
├── figs/                           # Figures written by results_plotting.jl
├── results/                        # Additional result artefacts
├── scripts/                        # Runnable Julia scripts (see Usage)
├── Project.toml
└── Manifest.toml
```

---

## Setup

### 1. Prerequisites

- Julia ≥ 1.10
- A compiled RME model bundle placed at `data/rme_ml_2026_03_14/`
  (contact the RME modelling team at UQ if you do not already have this)
- `PDP_reef_details.gpkg` placed in `data/` (included in the shared data archive)

### 2. Activate the environment

Open a Julia REPL and activate the local project environment:

```julia
# from the repo root or the dynamic_iv_example directory
import Pkg
Pkg.activate("sandbox/dynamic_iv_example")   # adjust path as needed
Pkg.instantiate()
```

This will download and precompile all required packages:
`ADRIA`, `ADRIAMCDA`, `ReefModEngine`, `DataFrames`, `GeoDataFrames`,
`CairoMakie`, `GeoMakie`, `GraphMakie`.

---

## Usage

> **Important:** all scripts use paths relative to the `scripts/` directory
> (e.g. `"../data/..."`, `"../figs/..."`).  The Julia REPL working directory
> **must** be set to `scripts/` before including or running any script.

```julia
# Set the working directory to scripts/
cd("sandbox/dynamic_iv_example/scripts")

# Then run whichever script you need, e.g.:
include("01_static.jl")   # static-intervention baseline
include("02_dynamic.jl")  # adaptive MCDA-driven run
include("results_plotting.jl")  # generate figures from saved results
```

Alternatively, launch Julia from the `scripts/` directory directly:

```sh
cd sandbox/dynamic_iv_example/scripts
julia --project=.. 01_static.jl
```

### Typical workflow

1. **Run the static baseline** (`01_static.jl`).
   Outputs are saved to `../data/results_static/`.

2. **Run the dynamic simulation** (`02_dynamic.jl`).
   Each year the script reads DHW, cyclone loss, and coral cover from RME,
   calls `top_reef_indices` (ADRIAMCDA) to re-rank the candidate reefs, and
   registers a fresh outplanting intervention before advancing the model.
   Outputs are saved to `../data/results_dynamic/`.

3. **Plot results** (`results_plotting.jl`).
   Loads both result stores and writes comparison figures to `../figs/`.

### Key configuration parameters (top of each script)

| Parameter | Description |
|-----------|-------------|
| `n_corals` | Total corals outplanted per year |
| `top_n` | Number of top-ranked reefs targeted each year |
| `start_year` / `end_year` | Simulation period |
| `iv_start_year` | First year interventions are applied |
| `RCP_scen` / `gcm` | Climate scenario and GCM name |
| `reps` | Number of stochastic replicates |
| `prefs` | MCDA criteria names, weights, and optimisation direction |

---

## Dependencies

| Package | Role |
|---------|------|
| `ReefModEngine` | Julia wrapper around the RME C library; runs coral-cover simulations |
| `ADRIA` | Metrics and visualisation utilities |
| `ADRIAMCDA` | Multi-criteria decision analysis (`top_reef_indices`) |
| `DataFrames` | Tabular result handling |
| `GeoDataFrames` | Reading the reef GeoPackage |
| `CairoMakie` / `GeoMakie` / `GraphMakie` | Plotting |
