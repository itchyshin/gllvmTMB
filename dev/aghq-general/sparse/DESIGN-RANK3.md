# Three factors: AGHQ against Laplace, fixed before any run

Written 22 December, 03:45. The main comparison (`DESIGN.md`) had one and two
factors only. This adds three settings with three factors, eight traits and 200
sites: binomial with 2 trials and large variances, counts near 0.3 with large
variances, and a control with 20 trials and modest variances.

The rule, the measures and the failure limits are those of `DESIGN.md`,
unchanged. The scripts are the same; only `cells-rank3.R` differs.

**Size.** Replicates are the same in all three settings, set by a timing run to
end by 05:30, and at most 150. If the timing allows fewer than 30, the run does
not start. With so few replicates, "no material difference" is weak evidence, so
the standard error is reported beside each verdict. Datasets from the timing run
are replicates 1 and 2 and are kept, since the seeds are fixed.

**Not known in advance.** Whether 9 nodes are enough. If the timing datasets
change by more than 0.01 with six more nodes, the node count is raised before
the main run and the change is recorded here.

**Compute.** Totoro, at most 28 single-thread workers.
