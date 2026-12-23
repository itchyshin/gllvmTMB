# Internal diagnostic mirror of the multivariate engine ids.
# family_to_id() in R/fit-multi.R and the C++ switch remain authoritative.
# Keep this file in lockstep with those runtime encodings.

.valid_family <- c(
  gaussian          = 0L,
  binomial          = 1L,
  poisson           = 2L,
  lognormal         = 3L,
  Gamma             = 4L,
  nbinom2           = 5L,
  tweedie           = 6L,
  Beta              = 7L,
  betabinomial      = 8L,
  student           = 9L,
  truncated_poisson = 10L,
  truncated_nbinom2 = 11L,
  delta_lognormal   = 12L,
  delta_gamma       = 13L,
  ordinal_probit    = 14L,
  nbinom1           = 15L,
  multinomial       = 16L,
  zi_poisson        = 17L,
  zi_nbinom2        = 18L,
  zi_binomial       = 19L,
  ordinal_logit     = 20L,
  censored_poisson  = 21L,
  tab               = 22L,
  zitab             = 23L
)

.valid_link <- c(
  logit   = 0L,
  probit  = 1L,
  cloglog = 2L
)
