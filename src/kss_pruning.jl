function _check_pruning_inputs(y, first_id, second_id, obs_id = nothing)
    n_observations = length(y)
    length(first_id) == n_observations ||
        throw(ArgumentError("y and first_id must have the same length"))
    length(second_id) == n_observations ||
        throw(ArgumentError("y and second_id must have the same length"))
    obs_id === nothing || length(obs_id) == n_observations ||
        throw(ArgumentError("y and obs_id must have the same length"))
    n_observations > 0 ||
        throw(ArgumentError("KSS pruning requires at least one observation"))
    return nothing
end

function _dense_ids(ids)
    levels = unique(sort(ids))
    return Int.(indexin(ids, levels)), levels
end

function _select_and_relabel(y, first_id, second_id, obs_id, selection)
    selected_y = y[selection]
    selected_first_id = first_id[selection]
    selected_second_id = second_id[selection]
    selected_obs_id = obs_id[selection]

    dense_first_id, _ = _dense_ids(selected_first_id)
    dense_second_id, _ = _dense_ids(selected_second_id)
    return (
        obs_id = selected_obs_id,
        y = selected_y,
        first_id = dense_first_id,
        second_id = dense_second_id,
    )
end

function _firm_transition_graph(first_id, second_id, firms = unique(sort(second_id)))
    firm_id = Int.(indexin(second_id, firms))
    graph = Graph(length(firms))
    for observation = 2:length(first_id)
        same_worker = first_id[observation] == first_id[observation - 1]
        changed_firm = firm_id[observation] != firm_id[observation - 1]
        same_worker && changed_firm &&
            add_edge!(graph, firm_id[observation - 1], firm_id[observation])
    end
    return graph, firms
end

function _unique_largest_firm_component(graph, stage)
    components = connected_components(graph)
    isempty(components) &&
        throw(ArgumentError("KSS pruning found no firm component $stage"))

    component_sizes = length.(components)
    largest_size = maximum(component_sizes)
    largest_components = findall(==(largest_size), component_sizes)
    if length(largest_components) != 1
        throw(
            ArgumentError(
                "KSS pruning found $(length(largest_components)) tied largest firm " *
                "components $stage ($largest_size firms each)",
            ),
        )
    end
    return components[only(largest_components)]
end

function _mover_workers(first_id, second_id)
    first_firm = zeros(Int, maximum(first_id))
    movers = falses(length(first_firm))
    for observation in eachindex(first_id)
        worker = first_id[observation]
        firm = second_id[observation]
        if first_firm[worker] == 0
            first_firm[worker] = firm
        elseif first_firm[worker] != firm
            movers[worker] = true
        end
    end
    return findall(movers)
end

function _articulation_workers(first_id, second_id)
    mover_workers = _mover_workers(first_id, second_id)
    isempty(mover_workers) && throw(
        ArgumentError(
            "KSS pruning cannot continue because the mover graph has disappeared",
        ),
    )

    mover_index = zeros(Int, maximum(first_id))
    for (index, worker) in enumerate(mover_workers)
        mover_index[worker] = index
    end
    mover_rows = findall(worker -> mover_index[worker] > 0, first_id)
    pairs = Tuple{Int,Int}[]
    for row in mover_rows
        push!(pairs, (mover_index[first_id[row]], second_id[row]))
    end
    unique!(pairs)

    n_movers = length(mover_workers)
    graph = Graph(n_movers + maximum(second_id))
    for (worker, firm) in pairs
        add_edge!(graph, worker, n_movers + firm)
    end

    articulation_workers = filter(vertex -> vertex <= n_movers, articulation(graph))
    return mover_workers[articulation_workers]
end

function _largest_mover_firm_sample(y, first_id, second_id, obs_id)
    mover_workers = _mover_workers(first_id, second_id)
    isempty(mover_workers) && throw(
        ArgumentError(
            "KSS pruning cannot continue because the mover graph has disappeared",
        ),
    )

    is_mover = falses(maximum(first_id))
    is_mover[mover_workers] .= true
    mover_rows = findall(worker -> is_mover[worker], first_id)
    firms = collect(1:maximum(second_id))
    graph, firms = _firm_transition_graph(
        first_id[mover_rows],
        second_id[mover_rows],
        firms,
    )
    component = _unique_largest_firm_component(graph, "after articulation deletion")
    connected_firms = Set(firms[component])
    selection = findall(firm -> firm in connected_firms, second_id)
    return _select_and_relabel(y, first_id, second_id, obs_id, selection)
end

function _official_find_connected_set(y, first_id, second_id, settings)
    _check_pruning_inputs(y, first_id, second_id)
    obs_id = collect(1:length(y))
    graph, firms = _firm_transition_graph(first_id, second_id)
    component = _unique_largest_firm_component(graph, "in the initial sample")
    connected_firms = Set(firms[component])
    selection = findall(firm -> firm in connected_firms, second_id)
    return _select_and_relabel(y, first_id, second_id, obs_id, selection)
end

function _official_prunning_connected_set(
    y,
    first_idvar,
    second_idvar,
    obs_id,
    settings,
)
    _check_pruning_inputs(y, first_idvar, second_idvar, obs_id)
    first_id, _ = _dense_ids(first_idvar)
    second_id, _ = _dense_ids(second_idvar)

    while true
        bad_workers = _articulation_workers(first_id, second_id)
        n_bad_workers = length(bad_workers)
        settings.print_level > 1 && println(
            "Number of $(settings.first_id_display_small) that are articulation points: ",
            n_bad_workers,
        )
        n_bad_workers == 0 && break

        is_bad_worker = falses(maximum(first_id))
        is_bad_worker[bad_workers] .= true
        selection = findall(worker -> !is_bad_worker[worker], first_id)
        isempty(selection) && throw(
            ArgumentError(
                "KSS pruning removed all observations before reaching a fixed point",
            ),
        )

        sample = _select_and_relabel(y, first_id, second_id, obs_id, selection)
        sample = _largest_mover_firm_sample(
            sample.y,
            sample.first_id,
            sample.second_id,
            sample.obs_id,
        )
        obs_id = sample.obs_id
        y = sample.y
        first_id = sample.first_id
        second_id = sample.second_id
    end

    return (
        obs_id = obs_id,
        y = y,
        first_id = first_id,
        second_id = second_id,
    )
end
