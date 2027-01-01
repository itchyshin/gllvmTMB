## Pure-R iSDM contract and parity guards. No fitted model or DLL is needed.

isdm_guard_fixture <- function() {
  rows <- data.frame(
    cell_id = c('c1', 'c1', 'c2', 'c2'),
    species = c('a', 'a', 'b', 'b'),
    source = c('GBIF', 'survey', 'gbif', 'SURVEY'),
    survey_event_id = c(NA, 'v1', NA, 'v2'),
    branch = c('count', 'PA', 'count', 'pa'),
    value = c(2, 1, 0, 0), support = c(2, 1, 0.5, 3),
    stringsAsFactors = FALSE
  )
  X <- cbind(env = c(1, 1, 3, 3))
  B <- cbind(access = c(0.25, NA, -0.5, NA))
  list(rows = rows, X = X, B = B)
}

## Check both the primary diagnostic and the next-step text. cli may render
## its named '>' bullet differently across terminal and Unicode settings.
isdm_guard_error <- function(expr, primary, guidance = 'Correct the indicated') {
  err <- tryCatch(force(expr), error = identity)
  expect_error(rlang::cnd_signal(err), primary)
  expect_error(rlang::cnd_signal(err), guidance)
  invisible(err)
}

test_that('row contract preserves normalized designs, gates and response laws', {
  z <- isdm_guard_fixture()
  prepare <- gllvmTMB:::.prepare_isdm_contract
  a <- do.call(prepare, z)
  expect_named(a, c('rows', 'X', 'B', 'B_gbif', 'gbif_row', 'survey_row'))
  expect_identical(a$gbif_row, c(1L, 3L))
  expect_identical(a$survey_row, c(2L, 4L))
  expect_identical(a$X, z$X)
  expect_identical(a$B, z$B)
  expect_identical(a$B_gbif, z$B[c(1, 3), , drop = FALSE])
  expect_identical(a$rows$trait, z$rows$species)
  expect_identical(a$rows$source, rep(c('gbif', 'survey'), 2))
  expect_identical(a$rows$branch, rep(c('count', 'pa'), 2))
  expect_identical(a$rows$family, rep(c('poisson', 'binomial'), 2))
  expect_identical(a$rows$link, rep(c('log', 'cloglog'), 2))
  expect_equal(a$rows$log_support, log(z$rows$support))
  b <- prepare(z$rows, as.data.frame(z$X), as.data.frame(z$B))
  expect_equal(unname(b$X), unname(z$X))
  expect_equal(unname(b$B), unname(z$B))
  z$rows$branch <- 'count'
  expect_true(all(do.call(prepare, z)$rows$link == 'log'))
})

test_that('row contract rejects nonfinite designs, malformed labels and responses', {
  z <- isdm_guard_fixture()
  prepare <- gllvmTMB:::.prepare_isdm_contract
  check <- function(rows = z$rows, X = z$X, B = z$B) prepare(rows, X, B)
  for (x in list(NA_real_, NaN, Inf, -Inf)) {
    bad <- z$X
    bad[1, 1] <- x
    isdm_guard_error(check(X = bad), 'X must be a finite')
  }
  for (x in list(Inf, -Inf)) {
    bad <- z$B
    bad[2, 1] <- x
    isdm_guard_error(check(B = bad), 'B must be a finite')
  }
  bad <- z$B
  bad[1, 1] <- NA_real_
  isdm_guard_error(check(B = bad), 'finite for every gbif')
  bad <- z$B
  bad[2, 1] <- 0
  isdm_guard_error(check(B = bad), 'GBIF-only')
  bad <- z$X
  bad[2, 1] <- 2
  isdm_guard_error(check(X = bad), 'ecological and cell-level')
  for (nm in c('', ' ', NA_character_)) {
    bad <- z$X
    colnames(bad) <- nm
    isdm_guard_error(check(X = bad), 'unique, non-empty')
  }
  isdm_guard_error(check(X = cbind(z$X, z$X)), 'unique, non-empty')
  isdm_guard_error(check(X = z$X[, 1]), 'X must be a finite')
  isdm_guard_error(check(X = z$X[-1, , drop = FALSE]), 'X must be a finite')
  bad <- z$rows
  names(bad)[2] <- 'cell_id'
  isdm_guard_error(check(bad), 'unique, non-empty', 'Name each')
  bad <- z$rows
  bad$cell_id[1] <- '  '
  isdm_guard_error(check(bad), 'cell_id must be present')
  bad <- z$rows
  bad$survey_event_id[2] <- '  '
  isdm_guard_error(check(bad), 'non-missing survey_event_id')
  ## Identifiers of any atomic class, and repeated unused columns, stay accepted.
  ok <- z$rows
  ok$cell_id <- as.Date('2026-01-01') + as.integer(factor(ok$cell_id))
  ok <- cbind(ok, note = 1, note = 2)
  expect_no_error(check(ok))
  bad <- z$rows
  bad$value <- I(matrix(1:8, ncol = 2))
  isdm_guard_error(check(bad), 'finite and numeric', 'Supply one finite')
  for (x in c(0, -1, NA_real_, NaN, Inf)) {
    bad <- z$rows
    bad$support[1] <- x
    isdm_guard_error(check(bad), 'strictly positive', 'Provide one positive')
  }
  bad <- z$rows
  bad$value[2] <- 2
  isdm_guard_error(check(bad), 'binary 0/1', 'Encode absence')
  bad <- z$rows
  bad$value[1] <- 0.5
  isdm_guard_error(check(bad), 'non-negative integer', 'Supply untransformed')
})

test_that('G2d pairing checks visit support and exact cell-trait keys', {
  z <- isdm_guard_fixture()
  rows <- do.call(gllvmTMB:::.prepare_isdm_contract, z)$rows
  pair <- gllvmTMB:::.isdm_assert_gbif_first_visit_pairs
  scenario <- gllvmTMB:::.isdm_requires_exact_first_visit_pairing
  visit <- c(NA, 1, NA, 1)
  expect_true(pair(rows, visit))
  expect_true(pair(rows[4:1, ], rev(visit)))
  expect_true(pair(rbind(rows, rows[2, ]), c(visit, 2)))
  expect_true(scenario('ordinary'))
  expect_false(scenario('unbalanced'))
  for (x in list('', ' ', NA_character_, matrix('ordinary'), character())) {
    isdm_guard_error(scenario(x), 'scenario must', 'Supply a non-empty')
  }
  for (x in c(0, 1.5, NA_real_, Inf)) {
    bad <- visit
    bad[2] <- x
    isdm_guard_error(pair(rows, bad), 'visit indices', 'Number survey visits')
  }
  isdm_guard_error(pair(rows, matrix(visit)), 'source-labelled', 'Supply a non-empty')
  bad <- rows
  bad$trait[2] <- 'other'
  isdm_guard_error(pair(bad, visit), 'pair exactly')
  bad <- rows
  bad$source[2] <- NA_character_
  isdm_guard_error(pair(bad, visit), 'source must be present')
})

test_that('independent observation NLL agrees with thinning identities at both tails', {
  rows <- do.call(gllvmTMB:::.prepare_isdm_contract, isdm_guard_fixture())$rows
  nll <- gllvmTMB:::.isdm_observation_nll
  eta <- c(-0.2, 0.4, 0.2, -0.1)
  bias <- c(0.3, 200, -0.4, -200)
  ans <- nll(rows, eta, bias)
  mu <- rows$support * exp(eta + c(0.3, 0, -0.4, 0))
  ref <- c(stats::dpois(2, mu[1], log = TRUE), log(-expm1(-mu[2])), -mu[3], -mu[4])
  expect_named(ans, c('nll', 'gbif_nll', 'survey_nll', 'log_lik'))
  expect_equal(ans$log_lik, ref, tolerance = 1e-13)
  expect_equal(ans$nll, -sum(ref))
  expect_equal(ans$gbif_nll, -sum(ref[c(1, 3)]))
  expect_equal(ans$survey_nll, -sum(ref[c(2, 4)]))
  expect_equal(ans$nll, ans$gbif_nll + ans$survey_nll)
  expect_equal(nll(rows, eta, 0.3), nll(rows, eta, rep(0.3, 4)))
  expect_equal(nll(rows, eta, bias)$survey_nll, nll(rows, eta)$survey_nll)
  tail <- nll(rows, c(-1000, -1000, -1000, log(100 / 3)))
  expect_equal(tail$log_lik[1], 2 * (log(2) - 1000) - lgamma(3))
  expect_equal(tail$log_lik[2], -1000)
  expect_equal(tail$log_lik[3], 0)
  expect_equal(tail$log_lik[4], -100, tolerance = 1e-12)
  expect_true(is.finite(tail$nll))
  for (x in list(1, rep(NA_real_, 4), matrix(eta, 2), letters[1:4], list(1, 2, 3, 4))) {
    isdm_guard_error(nll(rows, x), 'eta_ecological', 'Supply a finite numeric')
  }
  for (x in list(Inf, NA_real_, matrix(c(1, 1), 1), '0', c(0, 0))) {
    isdm_guard_error(nll(rows, eta, x), 'eta_gbif_bias', 'Supply a finite numeric')
  }
  bad <- rows
  bad$branch[2] <- 'other'
  isdm_guard_error(nll(bad, eta), 'branch must')
  bad <- rows
  bad$source[2] <- 'gbif'
  isdm_guard_error(nll(bad, eta), 'count/Poisson')
  isdm_guard_error(nll(rows[0, ], numeric()), 'normalised', 'Supply non-empty')
})

test_that('admitted laws and declarations cannot be forged by partial matching', {
  law <- gllvmTMB:::.isdm_admitted_law_id
  p <- stats::poisson()
  b <- stats::binomial('cloglog')
  expect_identical(law(p), c(fid = 2L, lid = 0L))
  expect_identical(law(b), c(fid = 1L, lid = 2L))
  expect_null(law(stats::binomial()))
  expect_null(law(structure(list(family_extra = 'poisson', link = 'log'), class = 'family')))
  expect_null(law(structure(list(family = 'poisson', link_extra = 'log'), class = 'family')))
  expect_null(law(structure(1, class = 'family')))
  expect_error(isdm_source('notafamily', ~x), 'must be an R')
  isdm_guard_error(isdm_source(p, y ~ x), 'one-sided', 'Use')
  isdm_guard_error(isdm_source(p), 'one-sided', 'Use')
  isdm_guard_error(isdm_sources(a = p), 'at least two', 'Supply at least two')
  isdm_guard_error(isdm_sources(a = p, a = b), 'unique', 'Rename one')
  isdm_guard_error(isdm_sources(a = p, b = stats::binomial()), 'not admitted', 'Use')
  isdm_guard_error(isdm_sources(a = b, b = b), 'count arm', 'Declare at least one')
  fake <- structure(list(family_extra = p, observation = ~x), class = 'gllvmTMB_isdm_source')
  isdm_guard_error(isdm_sources(a = fake, b = p), 'malformed', 'Rebuild it')
  fam <- isdm_sources(a = isdm_source(p, ~x), b = b)
  expect_identical(names(fam), c('a', 'b'))
  expect_identical(attr(fam, 'family_var'), 'isdm_source')
  expect_identical(attr(fam, 'isdm_source_laws'), rbind(a = law(p), b = law(b)))
  expect_named(attr(fam, 'isdm_observation'), c('a', 'b'))
  expect_null(attr(isdm_sources(a = p, b = p), 'isdm_observation'))
})

test_that('mixed admission checks exact Julia law IDs and complete trait arms', {
  core <- gllvmTMB:::.gllvmTMB_isdm_declared_core
  map <- rbind(a = c(fid = 2L, lid = 0L), b = c(fid = 1L, lid = 2L))
  s <- rep(c('a', 'b'), 2)
  t <- rep(c('sp1', 'sp2'), each = 2)
  f <- rep(c(2L, 1L), 2)
  l <- rep(c(0L, 2L), 2)
  admit <- function(m = map, sel = s, fid = f, lid = l, tr = t, n = 4L) core(m, sel, fid, lid, tr, n)
  expect_true(admit())
  expect_true(admit(sel = factor(s), tr = factor(t)))
  expect_true(admit(map[2:1, , drop = FALSE]))
  expect_true(admit(map[, 2:1, drop = FALSE]))
  expect_true(admit(fid = as.numeric(f), lid = as.numeric(l)))
  for (n in list(NA_integer_, 0, 4.5, Inf, c(4, 4), matrix(c(4, 4), 1), '4')) expect_false(admit(n = n))
  for (x in list(NULL, as.data.frame(map), unname(map), map[, 1, drop = FALSE], matrix(1:4, 2))) expect_false(admit(x))
  bad <- map
  bad[1, 'lid'] <- 2L
  expect_false(admit(bad, lid = rep(2L, 4)))
  bad <- map
  rownames(bad) <- c('a', 'a')
  expect_false(admit(bad))
  bad <- map
  bad[1, 1] <- NA_integer_
  expect_false(admit(bad))
  expect_false(admit(fid = f + 0.1))
  expect_false(admit(lid = l + 0.1))
  expect_false(admit(fid = as.character(f)))
  expect_false(admit(fid = matrix(f, 2)))
  expect_false(admit(sel = c('a', 'b', NA, 'b')))
  expect_false(admit(tr = c('sp1', 'sp1', NA, NA)))
  expect_false(admit(tr = c('sp1', 'sp1', '', '')))
  expect_false(admit(tr = s))
  expect_false(admit(sel = rep('a', 4)))
  expect_false(admit(m = rbind(a = map[1, ], b = map[1, ]), fid = rep(2L, 4), lid = rep(0L, 4)))
})

test_that('observed-arm masks reject coercion and missing source-trait arms', {
  arms <- gllvmTMB:::.gllvmTMB_assert_isdm_observed_arms
  s <- rep(c('a', 'b'), 2)
  t <- rep(c('sp1', 'sp2'), each = 2)
  check <- function(mask, src = s, trait = t, declared = c('a', 'b')) arms(src, trait, mask, declared)
  expect_true(check(rep(TRUE, 4)))
  expect_true(check(rep(1L, 4), factor(s), factor(t)))
  for (mask in list(c(1, 1, 1, NA), c(1, 1, 1, 1.5), rep('1', 4), matrix(1, 4), rep(Inf, 4))) {
    isdm_guard_error(check(mask), 'binary and non-missing', 'Use one')
  }
  isdm_guard_error(check(1), 'misaligned', 'This should not happen')
  isdm_guard_error(check(rep(1, 4), declared = c('a', 'a')), 'valid source', 'Supply non-empty')
  isdm_guard_error(check(rep(1, 4), trait = c(t[-1], NA)), 'valid source', 'Supply non-empty')
  isdm_guard_error(check(c(1, 1, 1, 0)), 'observed response', 'Supply at least one')
})

test_that('masked source designs retain fitted coding and reject nonfinite entries', {
  design <- gllvmTMB:::.gll_isdm_observation_design
  predict_design <- gllvmTMB:::.gll_isdm_observation_prediction_design
  fam <- isdm_sources(a = isdm_source(stats::poisson(), ~0 + x), b = stats::binomial('cloglog'))
  dat <- data.frame(isdm_source = c('a', 'b', 'a', 'b'), x = c(1, NA, 3, NA))
  X <- cbind(ecology = rep(1, 4))
  fit <- design(X, dat, dat$isdm_source, fam)
  basis <- attr(fit, 'isdm_observation_basis')
  expect_identical(colnames(fit), c('ecology', 'isdm_source:a:x'))
  expect_equal(unname(fit[, 2]), c(1, 0, 3, 0))
  expect_named(basis, 'a')
  pred <- function(d = dat, x = X, src = d$isdm_source, train = dat, target = colnames(fit), b = basis) {
    predict_design(x, d, src, fam, train, target, b)
  }
  expect_equal(as.vector(pred()), as.vector(fit))
  expect_equal(as.vector(pred(b = NULL)), as.vector(fit))
  expect_equal(unname(pred(dat[c(2, 4), ], X[c(2, 4), , drop = FALSE])[, 2]), c(0, 0))
  bad <- dat
  bad$x[1] <- Inf
  isdm_guard_error(design(X, bad, bad$isdm_source, fam), 'missing values', 'Remove or impute')
  bad$x[1] <- NA_real_
  isdm_guard_error(pred(bad), 'missing values', 'Remove or impute')
  isdm_guard_error(pred(src = c('a', 'b', 'a', NA)), 'non-missing label', 'Supply a row-aligned')
  isdm_guard_error(pred(src = c('a', 'b', 'a', 'z')), 'undeclared', 'Use the source names')
  isdm_guard_error(pred(target = c('x', 'x')), 'unique, non-missing', 'Supply the fitted')
  bad <- dat
  names(bad)[1] <- 'isdm_source_extra'
  isdm_guard_error(pred(train = bad), 'training data', 'Use the original')
  bad <- basis
  names(bad$a)[names(bad$a) == 'columns'] <- 'columns_extra'
  isdm_guard_error(pred(b = bad), 'basis.*malformed', 'Restore the source')
  isdm_guard_error(design(X[-1, , drop = FALSE], dat, dat$isdm_source, fam), 'aligned with data', 'Supply a numeric')
})

test_that('developer data, spatial projection and early fit guards are DLL-free', {
  z <- isdm_guard_fixture()
  d <- do.call(gllvmTMB:::.isdm_developer_data, z)
  expect_identical(d$x_names, 'isdm_x_env')
  expect_identical(d$b_names, 'isdm_gbif_b_access')
  expect_identical(d$data$isdm_gbif, c(1L, 0L, 1L, 0L))
  expect_equal(d$data[[d$b_names]], c(0.25, 0, -0.5, 0))
  expect_true(is.factor(d$data$trait))
  expect_true(is.factor(d$data$cell_id))
  eta <- gllvmTMB:::.isdm_spatial_eta
  expect_equal(eta(1:4, 4:1, d$data$isdm_gbif), c(5, 2, 5, 4))
  expect_equal(eta(1:2, c(1e100, 2), c(FALSE, TRUE)), c(1, 4))
  for (gate in list(c(0, 2), c(0, NA), c('0', '1'), matrix(0:1))) {
    isdm_guard_error(eta(1:2, 1:2, gate), 'source-gated', 'Supply aligned')
  }
  isdm_guard_error(eta(numeric(), numeric(), numeric()), 'source-gated', 'Supply aligned')
  isdm_guard_error(eta(.Machine$double.xmax, .Machine$double.xmax, 1), 'combined spatial', 'Rescale')
  mesh <- gllvmTMB:::.isdm_validate_spatial_mesh
  expect_true(mesh(list(A_st = diag(4)), 4L))
  isdm_guard_error(mesh(list(A_st_extra = diag(4)), 4), 'requires a gllvmTMB mesh', 'Build a mesh')
  isdm_guard_error(mesh(list(A_st = diag(3)), 4), 'one projection row', 'Rebuild the projection')
  isdm_guard_error(mesh(list(A_st = matrix(Inf, 4)), 4), 'finite numeric projection', 'Supply a finite')
  isdm_guard_error(mesh(list(A_st = matrix(numeric(), 4, 0)), 4), 'finite numeric projection', 'Supply a finite')
  form <- gllvmTMB:::.isdm_formula
  expect_match(paste(deparse(form('x', 'b', 1)), collapse = ' '), 'latent')
  expect_match(paste(deparse(form('x', 'b', 1, TRUE)), collapse = ' '), 'spatial_latent')
  isdm_guard_error(form('x + y', 'b', 1), 'syntactic names', 'Use the ecological')
  fit <- gllvmTMB:::.gll_isdm_fit
  for (rank in list(0, 1.2, Inf, NA_real_, 2^31, matrix(c(1, 1), 1), '1')) {
    isdm_guard_error(fit(NULL, NULL, NULL, d = rank), 'positive integer', 'Choose a finite')
  }
  isdm_guard_error(fit(NULL, NULL, NULL, control = list(aghq_extra = FALSE)), 'Laplace objective')
  ctl <- list(aghq = FALSE)
  isdm_guard_error(fit(NULL, NULL, NULL, control = ctl, silent = NA), 'silent must', 'Set silent')
  isdm_guard_error(fit(NULL, NULL, NULL, control = ctl, spatial = c(TRUE, TRUE)), 'spatial must', 'Set spatial')
  isdm_guard_error(fit(NULL, NULL, NULL, control = ctl, .internal_continuation = 1), 'internal_continuation must', 'Set .internal_continuation')
})
