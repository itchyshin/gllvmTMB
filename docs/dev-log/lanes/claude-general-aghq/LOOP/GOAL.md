# Goal: general AGHQ engine (night of 21 to 22 Dec 2026, stop 06:00)

Approved plan: ~/.claude/plans/tranquil-forging-summit-of-b515419d-6449-4689-8e50-c879080b764c.md
Shinichi, 21 Dec: "can you actually keep going till 6 am tomorrow morning"; "Please set the goal and finish for me"; keep the goal meter live.

Deliverable: one generic nested AGHQ engine in R (R/aghq-nested.R) with a
per-family cell-kernel table, for ordinary latent() with free unique
variances, ranks 1 to 3, complete panels, reached through numeric
gllvmTMBcontrol(aghq = k), k >= 9. Local commits only.

Order: tiny-panel gate, kill rules, engine, admission, binomial, pilot,
independent review, morning report.

Kill rules (fixed before any fit; at 9 or more nodes, 20 panels):
K1 more than 2 fits stop with a central-difference gradient above 1e-3 in a
free coordinate after the polish; K2 more than 2 fits differ from the
independent optimiser by more than 1e-3 in log-likelihood; K5 median fit time
at 200 sites by 5 traits above 5 minutes. If one fires: stop the build,
report, revise.

Reading fixed before the first run: both optimisers run from the same four
starts and keep their best; K1 and K2 are judged on that best fit, and the
per-start results are reported beside it. A unique SD below 1e-4 counts as on
the boundary; its coordinate is judged by the one-sided change in objective.

Never tonight: src/, R/aghq-poisson-unique.R, R/aghq-psi-profile.R, register,
NEWS, articles, confint(), push, PR, merge, any run above 3 h, more than 30
Totoro cores.
