using ReefModEngine
using DataFrames
import GeoDataFrames as GDF

init_rme("../data/rme_ml_2026_03_14")

set_option("thread_count", 1)
set_option("use_fixed_seed", 1)
set_option("fixed_seed", 123.0)

# --- Configuration ---

n_corals = 5_000_000        # corals to outplant per year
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

largest_n_reefs = sortperm(considered_areas; rev=true)[1:top_n]
considered_ids = considered_ids[largest_n_reefs]
considered_areas = considered_areas[largest_n_reefs]

result_store = ResultStore(start_year, end_year)

@time for r in 1:reps
    reset_rme()

    @RME runCreate(
        "static_iv"::Cstring,
        start_year::Cint,
        end_year::Cint,
        RCP_scen::Cstring,
        gcm::Cstring,
        1::Cint
    )::Cint

    @RME reefSetAddFromIdList(
        "reefset_north"::Cstring, considered_ids::Ptr{Cstring}, length(considered_ids)::Cint
    )::Cint

    # NOTE: last_year must be < end_year or RME will crash
    set_outplant_deployment!(
        "north_deploy", "reefset_north",
        n_corals, n_corals,
        iv_start_year, end_year - 1,
        1, considered_areas, deployment_density
    )
    set_outplant_tolerance!("north_deploy", 5.0, 0.25)

    run_init()
    @RME runProcess()::Cint

    concat_results!(result_store, start_year, end_year, 1)
end

# Save results
reef_info = DataFrame(;
    reef_id=all_ids,
    area_km2=all_areas
)

base_store_path = "../data/results_static"
mkpath(base_store_path)
save_result_store(base_store_path, result_store, reef_info)

############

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
save("../figs/static.png", f)

# Bespoke plots for the memo
f = Figure()
ax = Axis(f[1, 1])
lines!(ax, sel_tac2 .- sel_tac; label="Difference")
axislegend(ax; position=:lt)
ax.title = "Static deployments"
ax.ylabel = "Cover [m²]"
save("../figs/static_diff.png", f)

# Plot number of corals deployed
deployed = result_store.iv_yearly_scenario[:, [:year, Symbol("number of corals")]]
rename!(deployed, Symbol("number of corals") => :noc)

f = Figure()
ax = Axis(f[1, 1])
lines!(ax, deployed.year, deployed.noc ./ 1e6; label="Number of corals")
axislegend(ax; position=:rt)
ax.ylabel = "Number of coral [M]"
save("../figs/static_corals.png", f)
