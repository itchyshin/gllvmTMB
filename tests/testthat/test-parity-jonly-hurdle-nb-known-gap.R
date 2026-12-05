## Parity row jonly_hurdle (GLLVModels.jl scorecard #1649): hurdle NB is a KNOWN_GAP.
## Decision (Shinichi, 4 Dec 2026): record hurdle NB as KNOWN_GAP; issue #2063.
##
## GLLVModels.jl fit_hurdle_nb_gllvm(Y; K = 1) has no matching public gllvmTMB call.
## On the 4-trait, 96-site fixture (seed 20261204; GLLVModels.jl dc132ec95, gllvmTMB
## c6a2bced7) the count part differs in two ways, so the fitted log-likelihoods
## differ (-899.7025 in Julia, -901.6074 in R, gap 1.90):
##   1. Dispersion. Julia estimates one shared NB2 size (2.92). gllvmTMB's
##      truncated_nbinom2() estimates one size per trait (2.59, 2.98, 3.4e7, 1.93;
##      the third sits at the Poisson limit).
##   2. Laplace curvature. With hessian = :observed Julia's hurdle NB passes through
##      the expected weight, while the native R template uses its own.
## A match would need an opt-in shared size on truncated_nbinom2() and a decision on
## the curvature; neither is part of this change. No tolerance or default is changed.
## This known gap does not cover hurdle Poisson (tracked separately in #2068).

test_that("hurdle NB matches GLLVModels.jl fit_hurdle_nb_gllvm (KNOWN_GAP, #2063)", {
  skip(paste(
    "KNOWN_GAP #2063: Julia fits one shared NB2 size, gllvmTMB truncated_nbinom2()",
    "one size per trait, and the Laplace curvature differs; fitted logLik gap 1.90",
    "on the 4 Dec 2026 fixture. Needs a shared-size route and a curvature decision."
  ))
})
