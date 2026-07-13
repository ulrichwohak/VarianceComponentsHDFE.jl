using CSV
using DataFrames
using LightGraphs

const PRUNING_SETTINGS = VCHDFESettings(print_level = 0)

function count_movers(first_id, second_id)
    firms_by_worker = [Set{Int}() for _ = 1:maximum(first_id)]
    for (worker, firm) in zip(first_id, second_id)
        push!(firms_by_worker[worker], firm)
    end
    return count(firms -> length(firms) > 1, firms_by_worker)
end

@testset "Official KSS pruning" begin
    @testset "firm-ranked component after articulation deletion" begin
        first_id = [
            1, 1, 1,
            2, 2, 2,
            3, 3,
            4, 4,
            5, 5,
            6, 6,
            7, 7,
            8, 8,
            9, 9,
        ]
        second_id = [
            1, 2, 3,
            1, 2, 3,
            3, 4,
            4, 4,
            4, 4,
            4, 4,
            4, 4,
            4, 4,
            4, 4,
        ]
        y = collect(101.0:120.0)

        result = get_leave_one_out_set(
            y,
            first_id,
            second_id,
            PRUNING_SETTINGS,
            nothing,
        )

        @test result.obs == collect(1:6)
        @test result.y == y[result.obs]
        @test result.first_id == [1, 1, 1, 2, 2, 2]
        @test result.second_id == [1, 2, 3, 1, 2, 3]
    end

    @testset "stayer leaves do not change articulation workers" begin
        mover_graph = Graph(7)
        for worker = 1:2, firm = 1:3
            add_edge!(mover_graph, worker, 3 + firm)
        end
        add_edge!(mover_graph, 3, 3 + 3)
        add_edge!(mover_graph, 3, 3 + 4)

        full_graph = Graph(13)
        for worker = 1:2, firm = 1:3
            add_edge!(full_graph, worker, 9 + firm)
        end
        add_edge!(full_graph, 3, 9 + 3)
        add_edge!(full_graph, 3, 9 + 4)
        for worker = 4:9
            add_edge!(full_graph, worker, 9 + 4)
        end

        mover_articulation_workers = filter(vertex -> vertex <= 3, articulation(mover_graph))
        full_articulation_workers = filter(vertex -> vertex <= 9, articulation(full_graph))
        @test mover_articulation_workers == full_articulation_workers == [3]
    end

    @testset "articulation cascade reaches a later round" begin
        first_id = [1, 1, 1, 2, 2]
        second_id = [1, 2, 3, 1, 2]
        y = zeros(length(first_id))
        error, output = mktemp() do _, stream
            error = redirect_stdout(stream) do
                try
                    get_leave_one_out_set(
                        y,
                        first_id,
                        second_id,
                        VCHDFESettings(print_level = 2),
                        nothing,
                    )
                    nothing
                catch exception
                    exception
                end
            end
            flush(stream)
            seekstart(stream)
            return error, read(stream, String)
        end

        @test error isa ArgumentError
        messages = collect(eachmatch(r"articulation points: 1", output))
        @test length(messages) == 2
    end

    @testset "singletons are counted from raw rows" begin
        first_id = [1, 1, 2, 2, 3]
        second_id = [1, 2, 1, 2, 1]
        y = collect(1.0:5.0)

        result = get_leave_one_out_set(
            y,
            first_id,
            second_id,
            PRUNING_SETTINGS,
            nothing,
        )

        @test result.obs == collect(1:4)
        @test result.first_id == [1, 1, 2, 2]
        @test result.second_id == [1, 2, 1, 2]
    end

    @testset "ambiguous and unidentified samples fail clearly" begin
        tied_first_id = [1, 1, 2, 2, 3, 3, 4, 4]
        tied_second_id = [1, 2, 1, 2, 3, 4, 3, 4]
        tied_y = zeros(length(tied_first_id))
        @test_throws ArgumentError find_connected_set(
            tied_y,
            tied_first_id,
            tied_second_id,
            PRUNING_SETTINGS,
        )

        stayer_first_id = [1, 1, 2, 2]
        stayer_second_id = [1, 1, 1, 1]
        stayer_y = zeros(length(stayer_first_id))
        error = try
            get_leave_one_out_set(
                stayer_y,
                stayer_first_id,
                stayer_second_id,
                PRUNING_SETTINGS,
                nothing,
            )
            nothing
        catch exception
            exception
        end
        @test error isa ArgumentError
        @test occursin("mover", lowercase(sprint(showerror, error)))
    end

    @testset "public KSS fixture" begin
        fixture_path = joinpath(pkgdir(VarianceComponentsHDFE), "test.csv")
        fixture = DataFrame(CSV.File(fixture_path; header = false))
        first_id = fixture[:, 1]
        second_id = fixture[:, 2]
        y = fixture[:, 4]

        @test length(y) == 71_614

        connected = find_connected_set(y, first_id, second_id, PRUNING_SETTINGS)
        @test length(connected.obs_id) == 63_462

        pruned = prunning_connected_set(
            connected.y,
            connected.first_id,
            connected.second_id,
            connected.obs_id,
            PRUNING_SETTINGS,
        )
        final = drop_single_obs(
            pruned.y,
            pruned.first_id,
            pruned.second_id,
            pruned.obs_id,
        )

        @test length(final.obs_id) == 56_044
        @test maximum(final.first_id) == 28_022
        @test maximum(final.second_id) == 1_684
        @test length(Set(zip(final.first_id, final.second_id))) == 34_436
        @test count_movers(final.first_id, final.second_id) == 6_414

        combined = get_leave_one_out_set(
            y,
            first_id,
            second_id,
            PRUNING_SETTINGS,
            nothing,
        )
        @test combined.obs == final.obs_id
    end
end
