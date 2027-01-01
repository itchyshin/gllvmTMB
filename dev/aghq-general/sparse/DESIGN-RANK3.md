# Three factors: AGHQ against Laplace, fixed before any run

Written 22 December, 03:39. The main comparison (`DESIGN.md`) had one and two
factors only. This adds three settings with three factors, eight traits and 200
sites: binomial with 2 trials and large variances, counts near 0.3 with large
variances, and a control with 20 trials and modest variances.

The rule, the measures and the failure limits are those of `DESIGN.md`,
unchanged. The scripts are the same; only `cells-rank3.R` differs.

Size: Replicates are the same in all three settings, set by a timing run to
end by 05:30, and at most 150. If the timing allows fewer than 30, the run does
not start. With so few replicates, "no material difference" is weak evidence, so
the standard error is reported beside each verdict. Datasets from the timing run
are replicates 1 and 2 and are kept, since the seeds are fixed.

Not known in advance: Whether 9 nodes are enough. If the timing datasets
change by more than 0.01 with six more nodes, the node count is raised before
the main run and the change is recorded here.

Compute: Totoro, at most 28 single-thread workers.

## Amended 22 December, 04:31, after the timing run and before the main run

Two datasets per setting were timed. AGHQ took 30 to 35 minutes with 2 trials,
47 to 50 minutes with counts, and 25 to 29 minutes with 20 trials. That rules
out 30 replicates by 05:30, so by the text above the run would not start.
Shinichi, about 04:15: "Keep going". The end time is therefore dropped. Only
times, convergence and the node check had been read at this point; the errors of
the two methods had not.

- Size: 30 replicates per setting, expected 2 to 2.6 hours on 28 cores, stopped
  at 3 hours whatever has finished.
- Nodes: 9 throughout. The change with six more nodes was at most 0.0003 for
  binomial and 0.0040 for counts. The limit of 0.01 stays, so the count setting
  may still end as "nodes not enough". Eleven nodes would have taken about twice
  as long.

Outcome: 89 of 90 datasets finished before the 3-hour stop. See `RESULTS.md`.

Report only, added 22 December before any error was read: covariance error with
its paired standard error, shared and unique bias, and the share of fits with a
unique variance at zero (`rank3-extra.R`). None of these enters the verdict.
