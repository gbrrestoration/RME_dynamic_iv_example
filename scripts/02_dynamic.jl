using ReefModEngine
using ADRIAMCDA
using DataFrames
import GeoDataFrames as GDF

init_rme("../data/rme_ml_2026_03_14")

set_option("thread_count", 1)
set_option("use_fixed_seed", 1)
set_option("fixed_seed", 123.0)

# --- Configuration ---

n_corals = 5_000_000      # corals to outplant per year
top_n = 40                # number of top-ranked reefs to target
start_year = 2024
iv_start_year = 2030
end_year = 2100
RCP_scen = "SSP 2.45"
gcm = "CNRM_ESM2_1"
reps = 1
deployment_density = fill(1.5 / 6, 6)

# MCDA preferences (criteria order matches columns of the criteria matrix below)
prefs = Dict(
    :names => ["heat", "cyclone_loss", "cover"],
    :weights => [1.0, 0.5, 0.8],
    :directions => [minimum, minimum, minimum]
)

all_ids = reef_ids()
all_areas = reef_areas()   # km²
n_reefs = length(all_ids)

PDP_reefs = GDF.read("../data/PDP_reef_details.gpkg")
considered_north_reefs = (PDP_reefs.PDP_region .== "North") .& (PDP_reefs.is_large .== true)
selected_north_reefs = PDP_reefs[considered_north_reefs, :]
considered_ids = selected_north_reefs.RME_GBRMPA_ID
considered_areas = reef_areas(considered_ids)

reefset_name = "monitored_reefs"

# Setup store
result_store = ResultStore(start_year, end_year)
rep_offset, batch_reps = init_dynamic_results!(result_store, reps)

# Reusable per-reef state buffers
n_reefset = length(considered_ids)
heat_buf = zeros(n_reefset)
cyc_buf = zeros(n_reefset)
cover_buf = zeros(n_reefset)

# Run model
@time for r in 1:reps
    @RME runCreate(
        "dynamic_iv"::Cstring,
        start_year::Cint,
        end_year::Cint,
        RCP_scen::Cstring,
        gcm::Cstring,
        r::Cint
    )::Cint

    run_init()

    # Create monitoring reef set after init (runCreate/runInit reset engine state)
    @RME reefSetAddFromIdList(
        reefset_name::Cstring, considered_ids::Ptr{Cstring}, length(considered_ids)::Cint
    )::Cint

    # Store initial state before any processing
    store_year!(result_store, start_year, r, rep_offset, batch_reps)

    for yr in start_year:(end_year - 1)
        next_yr = yr + 1

        # 1. MCDA on current year to determine where to intervene next year
        @RME runGetData(
            "max_dhw"::Cstring, reefset_name::Cstring, 1::Cint,
            yr::Cint, r::Cint, heat_buf::Ref{Cdouble}, n_reefset::Cint
        )::Cint
        @RME runGetData(
            "cyclone_loss_pct"::Cstring, reefset_name::Cstring, 1::Cint,
            yr::Cint, r::Cint, cyc_buf::Ref{Cdouble}, n_reefset::Cint
        )::Cint
        @RME runGetData(
            "coral_pct"::Cstring, reefset_name::Cstring, 1::Cint,
            yr::Cint, r::Cint, cover_buf::Ref{Cdouble}, n_reefset::Cint
        )::Cint

        # 2. Set intervention for next_yr BEFORE processing
        # NOTE: last intervention year must be < end_year (RME constraint)
        if (next_yr >= iv_start_year) && (next_yr < end_year)
            @info "Setting intervention for $(next_yr)"
            iv_remove()
            @RME reefSetRemoveAll()::Cint

            # Recreate monitoring reef set after clearing all reef sets
            @RME reefSetAddFromIdList(
                reefset_name::Cstring, considered_ids::Ptr{Cstring},
                length(considered_ids)::Cint
            )::Cint

            top_idx = top_reef_indices(
                prefs, top_n; heat=heat_buf, cyclone_loss=cyc_buf, cover=cover_buf
            )
            top_ids = considered_ids[top_idx]
            top_areas = considered_areas[top_idx]

            rs_name = "priority_reefs_$(next_yr)"
            iv_name = "outplant_$(next_yr)"

            @RME reefSetAddFromIdList(
                rs_name::Cstring, top_ids::Ptr{Cstring}, length(top_ids)::Cint
            )::Cint
            set_outplant_deployment!(
                iv_name, rs_name, n_corals, next_yr, top_areas, deployment_density
            )
            set_outplant_tolerance!(iv_name, 5.0, 0.25)
        end

        # 3. Process yr → next_yr with intervention for next_yr now active
        @info "Processing year $(yr) → $(next_yr)"
        @RME runProcessYears(1::Cint)::Cint

        # 4. Store results for next_yr (just computed)
        store_year!(result_store, next_yr, r, rep_offset, batch_reps)
    end
end

# Save results
reef_info = DataFrame(;
    reef_id=all_ids,
    area_km2=all_areas
)

base_store_path = "../data/results_dynamic"
mkpath(base_store_path)
save_result_store(base_store_path, result_store, reef_info)

## Plotting ##

using CairoMakie, GraphMakie, GeoMakie
using ADRIA
# result_store = load_result_store(base_store_path, 1)

considered_idx = match_ids(considered_ids)

tc = result_store.results.total_cover

s_tac = ADRIA.metrics.scenario_total_cover(tc[:, considered_idx, :])
sel_tac = ADRIA.metrics.scenario_total_cover(sum(tc[:, considered_idx, 1]; dims=2))
sel_tac2 = ADRIA.metrics.scenario_total_cover(sum(tc[:, considered_idx, 2]; dims=2))

scen_groups = ReefModEngine.scenario_groups(result_store)
f = ADRIA.viz.scenarios(s_tac, scen_groups; opts=Dict(:histogram => false))
save("../figs/dynamic.png", f)

# Bespoke plots for the memo
f = Figure()
ax = Axis(f[1, 1])
lines!(ax, sel_tac2 .- sel_tac; label="Difference")
axislegend(ax; position=:lt)
ax.title = "Dynamic deployments"
ax.ylabel = "Cover [m²]"
save("../figs/dynamic_diff.png", f)

# Plot number of corals deployed
deployed = result_store.iv_yearly_scenario[:, [:year, Symbol("number of corals")]]
rename!(deployed, Symbol("number of corals") => :noc)

f = Figure()
ax = Axis(f[1, 1])
lines!(ax, deployed.year, deployed.noc ./ 1e6; label="Number of corals")
axislegend(ax; position=:rt)
ax.ylabel = "Number of coral [M]"
save("../figs/dynamic_corals.png", f)
