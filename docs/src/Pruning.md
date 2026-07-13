# KSS leave-one-worker-out pruning

## What the pruning step guarantees

Kline, Saggio, and Sølvsten (KSS) estimate variance components on a sample whose
firm mobility network remains connected after removing any one worker's complete
observation history. This is a property of the selected raw-observation sample.
It is not a choice between leaving out a worker, a match, or an observation.

The input must be sorted by worker and observation order, as required by
`leave_out_KSS`. Pruning preserves original observation indices and returns
dense worker and firm identifiers.

The implementation follows the released MATLAB routines at commit
[`8b957ff`](https://github.com/rsaggio87/LeaveOutTwoWay/tree/8b957ffeb10b8465a3584fceb0265cccc48379e1):

- [`connected_set.m`](https://github.com/rsaggio87/LeaveOutTwoWay/blob/8b957ffeb10b8465a3584fceb0265cccc48379e1/codes/connected_set.m)
  constructs the initial firm-transition graph.
- [`pruning_unbal_v3.m`](https://github.com/rsaggio87/LeaveOutTwoWay/blob/8b957ffeb10b8465a3584fceb0265cccc48379e1/codes/pruning_unbal_v3.m)
  removes articulation workers to a fixed point.
- [`build_adj.m`](https://github.com/rsaggio87/LeaveOutTwoWay/blob/8b957ffeb10b8465a3584fceb0265cccc48379e1/codes/build_adj.m)
  rebuilds the mover-induced firm-transition graph.
- [`leave_out_KSS.m`](https://github.com/rsaggio87/LeaveOutTwoWay/blob/8b957ffeb10b8465a3584fceb0265cccc48379e1/codes/leave_out_KSS.m)
  applies the final raw-observation singleton filter.

The Julia implementation is an independent translation of that behavior.

## Algorithm

Given sorted raw observations `(worker, firm)`:

1. Construct the firm-transition graph from consecutive observations within
   workers and retain its unique largest component, ranked by number of firms.
2. Identify movers and deduplicate their worker-firm pairs.
3. Construct the mover-only bipartite graph and find articulation workers.
4. Remove every articulation worker's complete raw-observation history.
5. Rebuild the mover-induced firm-transition graph and retain its unique largest
   component, again ranked by number of firms.
6. Repeat steps 2--5 until no articulation worker remains.
7. Drop workers represented by only one raw observation and relabel identifiers.

The routine raises an `ArgumentError` if largest firm components are tied or if
the mover graph disappears. Choosing a tied component by storage order would
make the selected sample arbitrary.

## Difference from the previous selector

The previous Julia selector built the full worker-firm bipartite graph and ranked
components by their total number of worker and firm vertices. The released
MATLAB code ranks components of the firm-transition graph by number of firms.
Those objectives can select different surviving samples.

The graph used to detect articulation workers is not the source of this
difference. Stayers are degree-one leaves. A leaf is never a cut vertex, and
attaching leaves to firm vertices cannot change whether a worker vertex is a cut
vertex. Consequently, the full and mover-only bipartite graphs identify the same
articulation workers on a common sample. They can diverge when the components
remaining after deletion are ranked.

For example, consider a two-worker, three-firm `K(2, 3)` mover core joined by an
articulation worker to one firm with six two-observation stayers. After removing
the bridge worker, firm ranking retains the three-firm mover core (six
observations), while total-vertex ranking retains the one-firm stayer component
(twelve observations).

The previous routine also retained a stale worker count across iterations. This
added isolated phantom vertices and wasted memory, but it does not appear to
alter articulation workers or component selection. Graph dimensions are now
recomputed from the current sample in every round.

Both selectors happen to agree on the public `test.csv` fixture:

- 71,614 input observations;
- 63,462 observations after the initial firm component;
- 56,044 final observations;
- 28,022 workers, 1,684 firms, 34,436 matches, and 6,414 movers.

Agreement on this fixture does not establish that the algorithms are equivalent;
the synthetic component-ranking example demonstrates the difference.

## Pruning versus `leave_out_level`

`get_leave_one_out_set` always constructs the leave-one-worker-out-connected raw
observation sample described above. The `VCHDFESettings.leave_out_level` value
does not change pruning. Its `"match"` and `"obs"` settings apply only
later in `leave_out_estimation`, when the package computes the KSS bias
correction on the already selected sample.
