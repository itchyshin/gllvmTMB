# 2026-12-14 Mixed Gaussian and Poisson rank selection

At `7834675ed`, the focused selector suite passed 583 assertions and
skipped three legacy heavy tests. Six native fits qualified on the
replicated fixture. Observation BIC selected (0,2). AIC and group BIC
selected (1,1). The largest raw native gradient was `9.11e-5` and all
optimizer codes were zero. The Julia comparisons at the same estimates
agree within `5.35e-12` across the six points. See the
[checkpoint](../after-task/2026-12-14-structured-mixed-ranks.md).
