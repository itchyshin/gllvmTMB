# 2026-12-14 Grouped beta-binomial held-group prediction

R `89299e077` passed both structured-selector test files with two
existing opt-in heavy skips. Four rank pairs scored across four
whole-group folds and refit (0,2) on 400 success and trial pairs
with 29 free parameters. The shortcut reproduced the explicit
selection and refit. Separate held success and trial changes
preserved the native training inputs, precisions and estimates.
See the [checkpoint](../after-task/2026-12-14-structured-betabinomial-prediction.md).
