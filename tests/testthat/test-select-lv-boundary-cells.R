## Cell-by-cell pin of the table in the rank-selection article ("Which
## combinations the named-source selector accepts"). The same 34 small datasets
## and the same calls were used for the one-time comparison with GLLVModels.jl.
##
## What is pinned here:
##   * every distinct refusal and every distinct "no winner because of the
##     design" message the table relies on (one case each, fixed text);
##   * for one representative family of each table row, every column and both
##     kinds of score, whether R takes the route (it scores the candidates, or
##     fails a fit check) or refuses.
## The other families in a row, and the Julia side, come from the one-time
## comparison, not from this test. Fits are tiny (20 groups, 4 traits); all of
## the calls stop before fitting or fit in well under a second each.
## Each cell above is run with one information score. A second block runs the
## other two (aic, bic, bic_sites) on every such cell. A third block checks that
## multinomial and zero-truncated NB1 are refused by name, and that crossed NB1,
## NB2 and beta-binomial counts with a missing response, or a cell with one
## trial, stop with an error.

.bt_dir <- testthat::test_path("fixtures", "rank-boundary-table")
.bt_nm <- function(x) formatC(x, width = 2, flag = "0")
.bt_kern <- function(name, k, pre = "g") {
  K <- as.matrix(utils::read.csv(file.path(.bt_dir, paste0("K_", name, ".csv")), header = FALSE))
  dimnames(K) <- list(paste0(pre, .bt_nm(seq_len(k))), paste0(pre, .bt_nm(seq_len(k))))
  K
}
.bt_families <- list(
  gaussian = list(f = function() gaussian()), gaussianfixed = list(f = function() gaussian(), extra = list(known_sigma_eps = 0.5)),
  lognormal = list(f = function() lognormal()), poisson = list(f = function() poisson()),
  zip = list(f = function() zi_poisson()), zinb2 = list(f = function() zi_nbinom2()),
  zib = list(f = function() zi_binomial(), trials = TRUE), censored = list(f = function() censored_poisson(), kind = "censored"),
  truncpoisson = list(f = function() truncated_poisson()), truncnb2 = list(f = function() truncated_nbinom2()),
  hurdlepoisson = list(f = function() hurdle_poisson()), hurdlenb2 = list(f = function() hurdle_nbinom2()),
  hurdlebeta = list(f = function() delta_beta()), nb1 = list(f = function() nbinom1()), nb2 = list(f = function() nbinom2()),
  gamma = list(f = function() Gamma(link = "log")), exponential = list(f = function() exponential()),
  beta = list(f = function() Beta()), bernoulli = list(f = function() binomial()),
  binomial = list(f = function() binomial(), trials = TRUE), binomialprobit = list(f = function() binomial("probit"), trials = TRUE),
  binomialcloglog = list(f = function() binomial("cloglog"), trials = TRUE), betabinomial = list(f = function() betabinomial(), trials = TRUE),
  student = list(f = function() student()), ordinallogit = list(f = function() ordinal_logit()), ordinalprobit = list(f = function() ordinal_probit()),
  tweedie = list(f = function() tweedie()), deltalognormal = list(f = function() delta_lognormal()), deltagamma = list(f = function() delta_gamma()),
  compoisson = list(f = function() COMPoisson()),
  mixgp = list(f = function() list(t1 = gaussian(), t2 = gaussian(), t3 = poisson(), t4 = poisson())),
  mixgnb2 = list(f = function() list(t1 = gaussian(), t2 = gaussian(), t3 = nbinom2(), t4 = nbinom2())),
  mixpnb2 = list(f = function() list(t1 = poisson(), t2 = poisson(), t3 = nbinom2(), t4 = nbinom2())),
  mixggamnb2 = list(f = function() list(t1 = gaussian(), t2 = Gamma(link = "log"), t3 = nbinom2(), t4 = nbinom2())),
  mixgb = list(f = function() list(t1 = gaussian(), t2 = gaussian(), t3 = binomial(), t4 = binomial())),
  mixgnb1 = list(f = function() list(t1 = gaussian(), t2 = gaussian(), t3 = nbinom1(), t4 = nbinom1())),
  mixbetagam = list(f = function() list(t1 = Beta(), t2 = Beta(), t3 = Gamma(link = "log"), t4 = Gamma(link = "log"))),
  multinomial = list(f = function() multinomial(), data = "poisson"),
  truncnb1 = list(f = function() truncated_nbinom1(), data = "nb1"),
  linkgaussianlog = list(f = function() gaussian(link = "log")), linkpoissonid = list(f = function() poisson(link = "identity")),
  linkgammainv = list(f = function() Gamma(link = "inverse")))

## Run one cell and say what happened: an error, or a result with its messages.
.bt_run <- function(fid, struct, score, mutate = NULL) {
  spec <- .bt_families[[fid]]
  raw <- utils::read.csv(file.path(.bt_dir, paste0(if (is.null(spec$data)) fid else spec$data, ".csv")))
  if (!is.null(mutate)) raw <- mutate(raw)
  for (g in c("g_one", "g_rep", "left", "right", "third")) {
    raw[[g]] <- factor(paste0(if (g %in% c("g_one", "g_rep")) "g" else substr(g, 1, 1), .bt_nm(raw[[g]])))
  }
  ycols <- paste0("t", 1:4)
  ks <- list()
  crossed <- struct %in% c("cross2", "cross3")
  if (struct == "phytip") {
    ks$K <- .bt_kern("10a", 10)
    rhs <- "phylo_latent(0 + trait | g_rep, vcv = K, d = 1, unique = TRUE) + latent(0 + trait | g_rep, d = 1, unique = TRUE)"
    ranks <- list(phy = 0:1, tip = 0L); unit <- "g_rep"; key <- raw$g_rep
  } else if (struct == "animal") {
    ks$K <- .bt_kern("10a", 10)
    rhs <- "animal_latent(0 + trait | g_rep, A = K, d = 1, unique = TRUE) + latent(0 + trait | g_rep, d = 1, unique = TRUE)"
    ranks <- list(animal = 0:1, tip = 0L); unit <- "g_rep"; key <- raw$g_rep
  } else {
    layouts <- list(
      one = list(terms = list(list("g_one", "20a", 20, "a")), ranks = list(a = 0:1), unit = "g_one"),
      same2 = list(terms = list(list("g_one", "20a", 20, "a"), list("g_one", "20b", 20, "b")), ranks = list(a = 0:1, b = 0L), unit = "g_one"),
      rep2 = list(terms = list(list("g_rep", "10a", 10, "a"), list("g_rep", "10b", 10, "b")), ranks = list(a = 0:1, b = 0L), unit = "g_rep"),
      masked = list(terms = list(list("g_rep", "10a", 10, "a"), list("g_rep", "10b", 10, "b")), ranks = list(a = 0:1, b = 0L), unit = "g_rep"),
      cross2 = list(terms = list(list("left", "4", 4, "left"), list("right", "5", 5, "right")), ranks = list(left = 0L, right = 0:1), unit = "measurement"),
      cross3 = list(terms = list(list("left", "4", 4, "left"), list("right", "5", 5, "right"), list("third", "2", 2, "third")),
                    ranks = list(left = 0L, right = 0L, third = 0:1), unit = "measurement"))
    sp <- layouts[[struct]]
    rhs <- paste(vapply(sp$terms, function(t) {
      ks[[paste0("K_", t[[4]])]] <<- .bt_kern(t[[2]], t[[3]], if (t[[1]] %in% c("g_one", "g_rep")) "g" else substr(t[[1]], 1, 1))
      sprintf("kernel_latent(%s, K = K_%s, name = \"%s\", d = \"auto\", unique = TRUE)", t[[1]], t[[4]], t[[4]])
    }, ""), collapse = " + ")
    ranks <- sp$ranks; unit <- sp$unit; key <- raw[[sp$terms[[1]][[1]]]]
  }
  if (struct == "masked") {
    rows <- c(3, 8, 12, 17)
    for (i in seq_along(rows)) raw[[ycols[(rows[i] %% 4) + 1]]][rows[i]] <- NA
  }
  folds <- (as.integer(sub("^[a-z]", "", as.character(key))) - 1L) %% 4L + 1L
  censored <- identical(spec$kind, "censored")
  d <- raw
  if (censored) {
    d <- do.call(rbind, lapply(1:4, function(t) data.frame(raw[c("measurement", "g_one", "g_rep", "left", "right", "third")],
      trait = factor(paste0("t", t), levels = ycols), y = raw[[paste0("t", t)]], censored = as.integer(raw[[paste0("n", t)]] > 0))))
    d <- d[order(d$measurement, d$trait), ]
    folds <- rep(folds, each = 4L)
  }
  if (grepl("^ordinal", fid)) for (cc in ycols) d[[cc]] <- as.integer(d[[cc]])
  resp <- if (isTRUE(spec$trials)) paste0("t", 1:4, " = cbind(t", 1:4, ", n", 1:4, " - t", 1:4, ")") else ycols
  fo <- if (censored) stats::as.formula(paste("cbind(y, censored) ~ 0 + trait +", rhs)) else
    stats::as.formula(paste0("traits(", paste(resp, collapse = ", "), ") ~ 1 + ", rhs))
  env <- new.env(parent = globalenv())
  for (nmk in names(ks)) assign(nmk, ks[[nmk]], env)
  environment(fo) <- env
  a <- list(formula = fo, data = d, ranks = ranks, criterion = score, family = spec$f(), unit = unit)
  if (!identical(fid, "compoisson")) a$control <- gllvmTMBcontrol(se = FALSE, aghq = FALSE, n_init = 1L)
  if (!crossed) a$cluster <- unit
  if (struct == "masked") a$missing <- miss_control(response = "include")
  if (score == "blocked_cv") a$folds <- folds
  if (score == "bic_sites" && crossed) a$site_groups <- if (censored) rep(raw$left, each = 4L) else raw$left
  if (!is.null(spec$extra)) a <- c(a, spec$extra)
  res <- tryCatch(suppressWarnings(suppressMessages(do.call(select_lv, a))), error = function(e) e)
  if (inherits(res, "error")) {
    return(list(kind = "refused", text = gsub("\\s+", " ", conditionMessage(res))))
  }
  msg <- tryCatch(unique(c(res$table$message, res$folds$message)), error = function(e) character())
  list(kind = "result", text = gsub("\\s+", " ", paste(msg[!is.na(msg)], collapse = " | ")))
}

.bt_design <- "cannot be fitted under this design|Crossed kernels require"

.bt_cells <- data.frame(
  family = c("bernoulli", "bernoulli", "beta", "betabinomial", "betabinomial", "betabinomial", "betabinomial", "betabinomial", "betabinomial", "betabinomial", "betabinomial", "betabinomial", "betabinomial", "censored", "censored", "censored", "censored", "deltagamma", "deltagamma", "deltagamma", "deltagamma", "deltagamma", "deltagamma", "deltagamma", "deltagamma", "deltagamma", "deltagamma", "deltalognormal", "exponential", "gamma", "gamma", "gamma", "gamma", "gamma", "gamma", "gamma", "gamma", "gamma", "gamma", "gamma", "gamma", "gaussian", "gaussian", "gaussian", "gaussian", "gaussian", "gaussian", "gaussian", "gaussian", "gaussian", "gaussian", "gaussian", "gaussian", "gaussianfixed", "gaussianfixed", "gaussianfixed", "gaussianfixed", "gaussianfixed", "gaussianfixed", "gaussianfixed", "gaussianfixed", "gaussianfixed", "gaussianfixed", "hurdlebeta", "hurdlenb2", "hurdlepoisson", "hurdlepoisson", "hurdlepoisson", "hurdlepoisson", "hurdlepoisson", "hurdlepoisson", "hurdlepoisson", "hurdlepoisson", "hurdlepoisson", "hurdlepoisson", "linkgammainv", "linkgammainv", "linkgammainv", "linkgammainv", "linkgammainv", "linkgammainv", "linkgammainv", "linkgammainv", "linkgammainv", "linkgammainv", "linkgammainv", "linkgammainv", "linkgaussianlog", "linkgaussianlog", "linkgaussianlog", "linkgaussianlog", "linkpoissonid", "linkpoissonid", "linkpoissonid", "linkpoissonid", "lognormal", "mixbetagam", "mixbetagam", "mixbetagam", "mixbetagam", "mixbetagam", "mixbetagam", "mixbetagam", "mixbetagam", "mixbetagam", "mixbetagam", "mixgb", "mixgb", "mixgnb1", "mixgnb1", "mixgnb1", "mixgnb1", "mixgnb1", "mixgnb1", "mixgnb1", "mixgnb1", "mixgnb1", "mixgnb1", "mixgp", "mixgp", "mixgp", "mixgp", "mixgp", "mixgp", "mixgp", "mixgp", "mixgp", "mixgp", "nb1", "nb1", "nb1", "nb1", "nb1", "nb1", "nb1", "nb1", "nb1", "nb1", "nb2", "nb2", "nb2", "nb2", "nb2", "nb2", "nb2", "nb2", "nb2", "nb2", "nb2", "nb2", "ordinallogit", "ordinalprobit", "poisson", "poisson", "poisson", "poisson", "poisson", "poisson", "poisson", "poisson", "poisson", "poisson", "poisson", "poisson", "student", "truncnb2", "truncpoisson", "tweedie", "tweedie", "tweedie", "tweedie", "tweedie", "tweedie", "tweedie", "tweedie", "tweedie", "tweedie", "zib", "zinb2", "zip", "zip", "zip", "zip", "zip", "zip", "zip", "zip", "zip", "zip"),
  structure = c("cross2", "one", "one", "cross2", "cross2", "cross3", "cross3", "one", "one", "phytip", "phytip", "same2", "same2", "cross2", "cross3", "one", "same2", "cross2", "cross2", "cross3", "cross3", "one", "one", "phytip", "phytip", "same2", "same2", "one", "one", "animal", "animal", "cross2", "cross2", "cross3", "cross3", "one", "one", "phytip", "phytip", "same2", "same2", "animal", "animal", "cross2", "cross2", "cross3", "cross3", "one", "one", "phytip", "phytip", "same2", "same2", "cross2", "cross2", "cross3", "cross3", "one", "one", "phytip", "phytip", "same2", "same2", "one", "one", "cross2", "cross2", "cross3", "cross3", "one", "one", "phytip", "phytip", "same2", "same2", "cross2", "cross2", "cross3", "cross3", "one", "one", "one", "one", "phytip", "phytip", "same2", "same2", "one", "one", "one", "one", "one", "one", "one", "one", "one", "cross2", "cross2", "cross3", "cross3", "one", "one", "phytip", "phytip", "same2", "same2", "one", "one", "cross2", "cross2", "cross3", "cross3", "one", "one", "phytip", "phytip", "same2", "same2", "cross2", "cross2", "cross3", "cross3", "one", "one", "phytip", "phytip", "same2", "same2", "cross2", "cross2", "cross3", "cross3", "one", "one", "phytip", "phytip", "same2", "same2", "animal", "animal", "cross2", "cross2", "cross3", "cross3", "one", "one", "phytip", "phytip", "same2", "same2", "one", "one", "animal", "animal", "cross2", "cross2", "cross3", "cross3", "one", "one", "phytip", "phytip", "same2", "same2", "one", "one", "one", "cross2", "cross2", "cross3", "cross3", "one", "one", "phytip", "phytip", "same2", "same2", "one", "one", "cross2", "cross2", "cross3", "cross3", "one", "one", "phytip", "phytip", "same2", "same2"),
  score = c("bic_sites", "blocked_cv", "blocked_cv", "bic", "blocked_cv", "aic", "blocked_cv", "bic_sites", "blocked_cv", "aic", "blocked_cv", "aic", "blocked_cv", "aic", "aic", "blocked_cv", "bic", "aic", "blocked_cv", "aic", "blocked_cv", "bic", "blocked_cv", "bic_sites", "blocked_cv", "aic", "blocked_cv", "bic", "blocked_cv", "bic", "blocked_cv", "bic_sites", "blocked_cv", "bic_sites", "blocked_cv", "bic", "blocked_cv", "aic", "blocked_cv", "aic", "blocked_cv", "aic", "blocked_cv", "aic", "blocked_cv", "aic", "blocked_cv", "bic", "blocked_cv", "bic_sites", "blocked_cv", "bic", "blocked_cv", "aic", "blocked_cv", "aic", "blocked_cv", "bic", "blocked_cv", "aic", "blocked_cv", "bic", "blocked_cv", "bic", "bic", "aic", "blocked_cv", "aic", "blocked_cv", "bic", "blocked_cv", "bic", "blocked_cv", "aic", "blocked_cv", "aic", "blocked_cv", "aic", "blocked_cv", "aic", "bic", "bic_sites", "blocked_cv", "aic", "blocked_cv", "aic", "blocked_cv", "aic", "bic", "bic_sites", "blocked_cv", "aic", "bic", "bic_sites", "blocked_cv", "blocked_cv", "aic", "blocked_cv", "aic", "blocked_cv", "aic", "blocked_cv", "aic", "blocked_cv", "aic", "blocked_cv", "bic", "blocked_cv", "aic", "blocked_cv", "aic", "blocked_cv", "aic", "blocked_cv", "aic", "blocked_cv", "aic", "blocked_cv", "aic", "blocked_cv", "aic", "blocked_cv", "bic", "blocked_cv", "bic", "blocked_cv", "aic", "blocked_cv", "aic", "blocked_cv", "aic", "blocked_cv", "bic", "blocked_cv", "bic_sites", "blocked_cv", "bic", "blocked_cv", "bic", "blocked_cv", "aic", "blocked_cv", "aic", "blocked_cv", "bic", "blocked_cv", "aic", "blocked_cv", "bic", "blocked_cv", "blocked_cv", "blocked_cv", "bic", "blocked_cv", "aic", "blocked_cv", "bic", "blocked_cv", "bic", "blocked_cv", "aic", "blocked_cv", "aic", "blocked_cv", "blocked_cv", "blocked_cv", "blocked_cv", "aic", "blocked_cv", "aic", "blocked_cv", "bic", "blocked_cv", "bic", "blocked_cv", "aic", "blocked_cv", "blocked_cv", "blocked_cv", "bic_sites", "blocked_cv", "bic_sites", "blocked_cv", "bic", "blocked_cv", "aic", "blocked_cv", "aic", "blocked_cv"),
  expect = c("refused", "refused", "refused", "routed", "routed", "refused", "refused", "routed", "refused", "routed", "routed", "design", "refused", "design", "design", "refused", "design", "refused", "refused", "refused", "refused", "refused", "refused", "routed", "routed", "refused", "refused", "refused", "refused", "refused", "refused", "refused", "refused", "refused", "refused", "routed", "refused", "routed", "routed", "design", "refused", "refused", "refused", "refused", "refused", "refused", "refused", "routed", "refused", "routed", "refused", "routed", "routed", "routed", "routed", "refused", "refused", "routed", "refused", "routed", "refused", "routed", "routed", "refused", "refused", "refused", "refused", "refused", "refused", "refused", "refused", "routed", "routed", "refused", "refused", "refused", "refused", "refused", "refused", "refused", "refused", "refused", "refused", "refused", "refused", "refused", "refused", "refused", "refused", "refused", "refused", "refused", "refused", "refused", "refused", "refused", "refused", "refused", "refused", "refused", "refused", "refused", "refused", "refused", "refused", "refused", "refused", "refused", "refused", "refused", "refused", "refused", "refused", "refused", "refused", "refused", "refused", "refused", "refused", "refused", "refused", "refused", "refused", "refused", "routed", "routed", "refused", "refused", "routed", "routed", "refused", "refused", "routed", "refused", "routed", "routed", "routed", "routed", "refused", "refused", "routed", "routed", "routed", "routed", "routed", "refused", "routed", "routed", "routed", "routed", "refused", "refused", "refused", "refused", "routed", "routed", "routed", "routed", "routed", "refused", "routed", "refused", "routed", "routed", "refused", "refused", "refused", "refused", "refused", "refused", "refused", "refused", "refused", "routed", "routed", "refused", "refused", "refused", "refused", "refused", "refused", "refused", "refused", "routed", "refused", "routed", "routed", "design", "refused"),
  pattern = c("site_groups requires crossed kernels with criterion = 'bic_sites'", "Binomial blocked CV currently requires trait intercepts, a fixed phylo", "Beta blocked CV currently requires trait intercepts, a fixed phylogene", "", "", "Crossed rank selection needs separately named kernel sources on distin", "Crossed rank selection needs separately named kernel sources on distin", "", "Beta-binomial blocked CV currently requires trait intercepts, a fixed", "", "", "The requested multi-kernel uniqueness terms cannot be fitted under thi", "Beta-binomial blocked CV currently requires trait intercepts, a fixed", "Crossed kernels require native Gaussian identity, Poisson log, NB1 log", "Crossed kernels require distinctly named intercept-only kernel sources", "Censored Poisson blocked CV currently requires trait intercepts, a fix", "The requested multi-kernel uniqueness terms cannot be fitted under thi", "Delta Gamma rank selection needs repeated measurements within units, t", "Delta Gamma rank selection needs repeated measurements within units, t", "Delta Gamma rank selection needs repeated measurements within units, t", "Delta Gamma rank selection needs repeated measurements within units, t", "Delta Gamma rank selection needs repeated measurements within units, t", "Delta Gamma rank selection needs repeated measurements within units, t", "", "", "Delta Gamma rank selection needs repeated measurements within units, t", "Delta Gamma rank selection needs repeated measurements within units, t", "Delta lognormal rank selection needs repeated measurements within unit", "Exponential blocked CV currently requires trait intercepts, a fixed ph", "Animal rank selection requires complete Gaussian BIC or Gaussian", "Animal rank selection requires complete Gaussian BIC or Gaussian", "site_groups requires crossed kernels with criterion = 'bic_sites'", "Gamma blocked CV currently requires trait intercepts, a fixed phylogen", "site_groups requires crossed kernels with criterion = 'bic_sites'", "Gamma blocked CV currently requires trait intercepts, a fixed phylogen", "", "Gamma blocked CV currently requires trait intercepts, a fixed phylogen", "", "", "The requested multi-kernel uniqueness terms cannot be fitted under thi", "Gamma blocked CV currently requires trait intercepts, a fixed phylogen", "Animal rank selection requires complete Gaussian BIC or Gaussian", "Animal rank selection requires complete Gaussian BIC or Gaussian", "Crossed-kernel rank selection requires exactly two named fixed kernel", "Crossed-kernel rank selection requires exactly two named fixed kernel", "Crossed rank selection needs separately named kernel sources on distin", "Crossed rank selection needs separately named kernel sources on distin", "", "Named-kernel Gaussian blocked CV requires exactly two fixed named kern", "", "Blocked CV currently requires one row per unit, trait intercepts, a fi", "", "", "", "", "Crossed rank selection needs separately named kernel sources on distin", "Crossed rank selection needs separately named kernel sources on distin", "", "Named-kernel Gaussian blocked CV requires exactly two fixed kernel_lat", "", "Blocked CV currently requires one row per unit, trait intercepts, a fi", "", "", "Hurdle Beta rank selection needs repeated measurements within units, t", "Hurdle NB2 rank selection needs repeated measurements within units, tr", "Hurdle Poisson rank selection needs repeated measurements within units", "Hurdle Poisson rank selection needs repeated measurements within units", "Hurdle Poisson rank selection needs repeated measurements within units", "Hurdle Poisson rank selection needs repeated measurements within units", "Hurdle Poisson rank selection needs repeated measurements within units", "Hurdle Poisson rank selection needs repeated measurements within units", "", "", "Hurdle Poisson rank selection needs repeated measurements within units", "Hurdle Poisson rank selection needs repeated measurements within units", "Named rank selection cannot score Gamma (link inverse) by aic. Structu", "Named rank selection cannot score Gamma (link inverse) by blocked_cv", "Named rank selection cannot score Gamma (link inverse) by aic. Structu", "Named rank selection cannot score Gamma (link inverse) by blocked_cv", "Named rank selection cannot score Gamma (link inverse) by aic. Structu", "Named rank selection cannot score Gamma (link inverse) by bic. Structu", "Named rank selection cannot score Gamma (link inverse) by bic_sites. S", "Named rank selection cannot score Gamma (link inverse) by blocked_cv", "Named rank selection cannot score Gamma (link inverse) by aic. Structu", "Named rank selection cannot score Gamma (link inverse) by blocked_cv", "Named rank selection cannot score Gamma (link inverse) by aic. Structu", "Named rank selection cannot score Gamma (link inverse) by blocked_cv", "Named rank selection cannot score gaussian (link log) by aic. Structur", "Named rank selection cannot score gaussian (link log) by bic. Structur", "Named rank selection cannot score gaussian (link log) by bic_sites. St", "Named rank selection cannot score gaussian (link log) by blocked_cv. S", "Named rank selection cannot score poisson (link identity) by aic. Stru", "Named rank selection cannot score poisson (link identity) by bic. Stru", "Named rank selection cannot score poisson (link identity) by bic_sites", "Named rank selection cannot score poisson (link identity) by blocked_c", "Lognormal blocked CV currently requires trait intercepts, a fixed phyl", "Mixed rank selection supports Gaussian identity, Poisson log, Exponent", "Mixed rank selection supports Gaussian identity, Poisson log, Exponent", "Mixed rank selection supports Gaussian identity, Poisson log, Exponent", "Mixed rank selection supports Gaussian identity, Poisson log, Exponent", "Mixed rank selection supports Gaussian identity, Poisson log, Exponent", "Mixed rank selection supports Gaussian identity, Poisson log, Exponent", "Mixed rank selection supports Gaussian identity, Poisson log, Exponent", "Mixed rank selection supports Gaussian identity, Poisson log, Exponent", "Mixed rank selection supports Gaussian identity, Poisson log, Exponent", "Mixed rank selection supports Gaussian identity, Poisson log, Exponent", "Mixed rank selection requires repeated observed responses for a Gaussi", "Mixed rank selection requires trait intercepts, a fixed phylogenetic k", "Mixed rank selection supports Gaussian identity, Poisson log, Exponent", "Mixed rank selection supports Gaussian identity, Poisson log, Exponent", "Mixed rank selection supports Gaussian identity, Poisson log, Exponent", "Mixed rank selection supports Gaussian identity, Poisson log, Exponent", "Mixed rank selection supports Gaussian identity, Poisson log, Exponent", "Mixed rank selection supports Gaussian identity, Poisson log, Exponent", "Mixed rank selection supports Gaussian identity, Poisson log, Exponent", "Mixed rank selection supports Gaussian identity, Poisson log, Exponent", "Mixed rank selection supports Gaussian identity, Poisson log, Exponent", "Mixed rank selection supports Gaussian identity, Poisson log, Exponent", "Mixed rank selection requires repeated observed responses for a Gaussi", "Mixed rank selection requires trait intercepts, a fixed phylogenetic k", "Mixed rank selection requires repeated observed responses for a Gaussi", "Mixed rank selection requires trait intercepts, a fixed phylogenetic k", "Mixed rank selection requires repeated observed responses for a Gaussi", "Mixed rank selection requires trait intercepts, a fixed phylogenetic k", "", "", "Mixed rank selection requires repeated observed responses for a Gaussi", "Mixed rank selection requires trait intercepts, a fixed phylogenetic k", "", "", "Crossed rank selection needs separately named kernel sources on distin", "Crossed rank selection needs separately named kernel sources on distin", "", "Named-kernel NB1 blocked CV requires exactly two fixed named kernel te", "", "", "", "", "Animal rank selection requires complete Gaussian BIC or Gaussian", "Animal rank selection requires complete Gaussian BIC or Gaussian", "", "", "", "", "", "Named-kernel NB2 blocked CV requires exactly two fixed named kernel te", "", "", "", "", "Ordinal logit blocked CV currently requires trait intercepts, a fixed", "Ordinal probit blocked CV currently requires trait intercepts, a fixed", "Animal rank selection requires complete Gaussian BIC or Gaussian", "Animal rank selection requires complete Gaussian BIC or Gaussian", "", "", "", "", "", "Named-kernel Poisson blocked CV requires exactly two fixed kernel_late", "", "Poisson blocked CV requires one row per unit, trait intercepts, and ph", "", "", "Student-t blocked CV currently requires trait intercepts, a fixed phyl", "Zero-truncated NB2 blocked CV currently requires trait intercepts, a f", "Zero-truncated Poisson blocked CV currently requires trait intercepts", "Tweedie rank selection needs repeated measurements within units, trait", "Tweedie rank selection needs repeated measurements within units, trait", "Tweedie rank selection needs repeated measurements within units, trait", "Tweedie rank selection needs repeated measurements within units, trait", "Tweedie rank selection needs repeated measurements within units, trait", "Tweedie rank selection needs repeated measurements within units, trait", "", "", "Tweedie rank selection needs repeated measurements within units, trait", "Tweedie rank selection needs repeated measurements within units, trait", "Zero-inflated binomial blocked CV currently requires trait intercepts", "Zero-inflated NB2 blocked CV currently requires trait intercepts, a fi", "site_groups requires crossed kernels with criterion = 'bic_sites'", "Zero-inflated Poisson blocked CV currently requires trait intercepts", "site_groups requires crossed kernels with criterion = 'bic_sites'", "Zero-inflated Poisson blocked CV currently requires trait intercepts", "", "Zero-inflated Poisson blocked CV currently requires trait intercepts", "", "", "The requested multi-kernel uniqueness terms cannot be fitted under thi", "Zero-inflated Poisson blocked CV currently requires trait intercepts"),
  stringsAsFactors = FALSE
)

test_that("table cells: refusals, design messages and accepted routes (one family per row)", {
  skip_on_cran()
  withr::local_options(cli.num_colors = 1L)
  for (i in seq_len(nrow(.bt_cells))) {
    cell <- .bt_cells[i, ]
    out <- .bt_run(cell$family, cell$structure, cell$score)
    label <- paste(cell$family, cell$structure, cell$score)
    if (cell$expect == "refused") {
      expect_identical(out$kind, "refused", label = label)
      expect_true(grepl(cell$pattern, out$text, fixed = TRUE), label = paste(label, "->", out$text))
    } else if (cell$expect == "design") {
      expect_identical(out$kind, "result", label = label)
      expect_true(grepl(cell$pattern, out$text, fixed = TRUE), label = paste(label, "->", out$text))
    } else {
      expect_identical(out$kind, "result", label = paste(label, out$text))
      expect_false(grepl(.bt_design, out$text), label = paste(label, "->", out$text))
    }
  }
})

test_that("COM-Poisson routes in R (tiny data, rejected at the fold audit before any fit)", {
  skip_on_cran()
  d <- data.frame(site = rep(letters[1:4], each = 2),
                  y1 = c(1L, 2L, 3L, 1L, NA, NA, NA, NA),
                  y2 = c(NA, NA, NA, NA, 1L, 2L, 2L, 4L),
                  y3 = rep(c(2L, 1L), 4))
  fold <- rep(1:2, each = 4)
  labels <- unique(d$site)
  K <- 0.4^abs(outer(seq_along(labels), seq_along(labels), "-")); dimnames(K) <- list(labels, labels)
  K2 <- 0.2^abs(outer(seq_along(labels), seq_along(labels), "-")); dimnames(K2) <- dimnames(K)
  I4 <- diag(length(labels)); dimnames(I4) <- dimnames(K)
  call <- function(rhs, ranks, ...) {
    fo <- stats::as.formula(paste("traits(y1, y2, y3) ~ 1 +", rhs)); environment(fo) <- environment()
    select_lv(fo, d, unit = "site", family = COMPoisson(), ranks = ranks, criterion = "blocked_cv", folds = fold, ...)
  }
  two <- "kernel_latent(site, K = K, unique = TRUE, name = \"phy\") + kernel_latent(site, K = %s, unique = TRUE, name = \"tip\")"
  ## accepted: two fixed kernels on one grouping, with or without an identity kernel
  for (second in c("I4", "K2")) {
    res <- call(sprintf(two, second), list(phy = 0L, tip = 0L))
    expect_true(is.list(res))
    expect_false(res$complete)
  }
  ## refused: one kernel, the phylogeny-plus-ordinary pair, and any information score
  expect_error(call("kernel_latent(site, K = K, unique = TRUE, name = \"phy\")", list(phy = 0L)),
               "requires exactly two fixed named kernel terms", fixed = TRUE)
  expect_error(call("phylo_latent(0 + trait | site, vcv = K, d = 1, unique = TRUE) + latent(0 + trait | site, d = 1, unique = TRUE)",
                    list(phy = 0L, tip = 0L)),
               "requires exactly two fixed named kernel terms", fixed = TRUE)
  expect_error(select_lv(stats::as.formula(paste("traits(y1, y2, y3) ~ 1 +", sprintf(two, "I4"))), d, unit = "site",
                         family = COMPoisson(), ranks = list(phy = 0L, tip = 0L), criterion = "aic"),
               "currently requires blocked CV", fixed = TRUE)
})

test_that("table cells: aic, bic and bic_sites take the same route on every cell", {
  skip_on_cran()
  withr::local_options(cli.num_colors = 1L)
  info <- c("aic", "bic", "bic_sites")
  ## The score name appears in some refusal messages; compare the rest.
  same_text <- function(x) gsub("\\b(aic|bic_sites|bic)\\b", "<score>", x)
  cells <- unique(.bt_cells[.bt_cells$score %in% info, c("family", "structure")])
  expect_gte(nrow(cells), 80L)
  for (i in seq_len(nrow(cells))) {
    f <- cells$family[i]; st <- cells$structure[i]
    out <- lapply(stats::setNames(info, info), function(s) .bt_run(f, st, s))
    label <- paste(f, st)
    if (st == "animal" && f == "gaussian") {
      ## The animal route accepts complete Gaussian BIC only (see the table notes);
      ## the other animal cells are refused with every score.
      for (s in c("aic", "bic_sites")) {
        expect_identical(out[[s]]$kind, "refused", label = paste(label, s))
        expect_true(grepl("Animal rank selection requires complete Gaussian BIC", out[[s]]$text, fixed = TRUE),
                    label = paste(label, s, "->", out[[s]]$text))
      }
      expect_identical(out$bic$kind, "result", label = paste(label, "bic"))
      next
    }
    expect_identical(out$aic$kind, out$bic$kind, label = paste(label, "aic kind"))
    expect_identical(same_text(out$aic$text), same_text(out$bic$text), label = paste(label, "aic text"))
    clean <- out$bic$kind == "result" && !grepl(.bt_design, out$bic$text)
    same_bs <- identical(out$bic_sites$kind, out$bic$kind) &&
      identical(same_text(out$bic_sites$text), same_text(out$bic$text))
    if (st %in% c("cross2", "cross3") && !clean && !same_bs) {
      ## Crossed kernels outside the crossed list: site_groups is refused by name.
      expect_identical(out$bic_sites$kind, "refused", label = paste(label, "bic_sites kind"))
      expect_true(grepl("site_groups requires crossed kernels with criterion = 'bic_sites'", out$bic_sites$text, fixed = TRUE),
                  label = paste(label, "bic_sites ->", out$bic_sites$text))
    } else {
      expect_identical(out$bic_sites$kind, out$bic$kind, label = paste(label, "bic_sites kind"))
      expect_identical(same_text(out$bic_sites$text), same_text(out$bic$text), label = paste(label, "bic_sites text"))
    }
  }
})

test_that("families outside the table are refused by name", {
  skip_on_cran()
  withr::local_options(cli.num_colors = 1L)
  for (fam in c("multinomial", "truncnb1")) {
    for (st in c("one", "cross2", "phytip")) {
      for (sc in c("bic", "blocked_cv")) {
        out <- .bt_run(fam, st, sc)
        label <- paste(fam, st, sc)
        expect_identical(out$kind, "refused", label = label)
        expect_true(grepl(paste0("Named rank selection cannot score ",
                                 if (fam == "multinomial") "multinomial" else "truncated_nbinom1", " (link "), out$text, fixed = TRUE),
                    label = paste(label, "->", out$text))
      }
    }
  }
})

test_that("crossed NB1, NB2 and beta-binomial counts stop on a missing response or a one-trial cell", {
  skip_on_cran()
  withr::local_options(cli.num_colors = 1L)
  missing_cell <- function(raw) { raw$t1[3] <- NA; raw }
  one_trial <- function(raw) { raw$n1[3] <- 1L; raw$t1[3] <- min(raw$t1[3], 1L); raw }
  for (fam in c("nb1", "nb2", "betabinomial")) {
    for (sc in c("bic", "blocked_cv")) {
      out <- .bt_run(fam, "cross2", sc, mutate = missing_cell)
      expect_identical(out$kind, "refused", label = paste(fam, sc, "missing"))
      expect_true(grepl("Crossed NB1, NB2 and beta-binomial rank selection requires complete responses", out$text, fixed = TRUE),
                  label = paste(fam, sc, "->", out$text))
    }
  }
  for (sc in c("bic", "blocked_cv")) {
    out <- .bt_run("betabinomial", "cross2", sc, mutate = one_trial)
    expect_identical(out$kind, "refused", label = paste("one trial", sc))
    expect_true(grepl("with at least two trials", out$text, fixed = TRUE), label = paste("one trial", sc, "->", out$text))
  }
})
