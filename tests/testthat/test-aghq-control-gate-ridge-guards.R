## Small deterministic fixtures: no TMB tape, compilation, or optimization.
aghq_guard_gate_table <- function() {
  data.frame(
    block = 'z_B', size = 3L, n_components = 4L, treewidth = 2L,
    route = 'quadrature', reason = 'synthetic', stringsAsFactors = FALSE
  )
}

aghq_guard_object <- function(H, blocks = rep('z_B', nrow(H)),
                              random = seq_along(blocks)) {
  list(env = list(
    par = stats::setNames(numeric(length(blocks)), blocks), random = random,
    last.par = numeric(length(blocks)),
    spHess = function(par, random) H
  ))
}

aghq_guard_pilot <- function(L = matrix(c(1, 2, 3, 4), 2L, 2L)) {
  structure(list(
    aghq = list(used = TRUE, converged = TRUE, k = 9L, n_starts = 3L,
                ridge_tau = Inf),
    random = 'z_B',
    tmb_data = list(use_rr_B = 1L, family_id_vec = c(1L, 1L),
                    n_trials = rep(1L, 6L), diag_B_skip = c(1L, 1L),
                    n_traits = 2L, d_B = 2L),
    report = list(Lambda_B = L)
  ), class = 'gllvmTMB')
}

test_that('AGHQ count guards reject invalid scalars before integer coercion', {
  bad <- list(NULL, numeric(), c(1, 2), NA_real_, NaN, Inf, -Inf, 0, -1,
              1.5, 2^31, TRUE, '3', factor('3'), 3 + 1i, matrix(3))
  for (x in bad) expect_false(.aghq_is_count(x))
  expect_true(.aghq_is_count(0, 0L))
  expect_true(.aghq_is_count(3))
  expect_true(.aghq_is_count(.Machine$integer.max))
  expect_error(.gauss_hermite_physicist(2^31), 'positive integer')
  expect_error(.gauss_hermite_physicist(50000L), 'Jacobi matrix')
  expect_error(.gauss_hermite_physicist(512L), 'unrepresentable')
  expect_error(.aghq_grid(Inf, 3L), 'positive integer')
  expect_error(.aghq_grid(2L, 1.1), 'positive integer')
  expect_error(.aghq_grid(32L, 2L), 'tensor grid')
  expect_error(.aghq_grid(2L, 50000L), 'tensor grid')
})

test_that('Gauss-Hermite rules preserve adaptive moments, shape and row order', {
  one <- .gauss_hermite_physicist(1)
  expect_identical(one, list(nodes = 0, weights = sqrt(pi)))
  g <- .aghq_grid(3L, 1L)
  expect_identical(dim(g$nodes), c(1L, 3L))
  expect_equal(g$logw, 1.5 * log(2 * pi), tolerance = 1e-13)
  for (k in c(2L, 5L, 11L, 64L)) {
    rule <- .gauss_hermite_physicist(k)
    expect_true(all(diff(rule$nodes) > 0))
    expect_true(all(is.finite(rule$weights) & rule$weights > 0))
    expect_equal(sum(rule$weights), sqrt(pi), tolerance = 1e-12)
    expect_equal(sum(rule$weights * rule$nodes^2), sqrt(pi) / 2,
                 tolerance = 1e-12)
  }
  g <- .aghq_grid(2L, 2L)
  expect_identical(names(g), c('nodes', 'logw'))
  expect_equal(g$nodes, cbind(c(-1, -1, 1, 1), c(-1, 1, -1, 1)),
               tolerance = 1e-12)
  expect_length(g$logw, 4L)
  expect_true(all(is.finite(g$logw)))
  expect_lt(max(.aghq_grid_selftest(c(3L, 5L))$abs_error), 1e-10)
})

test_that('AGHQ resolution retains ladder, optimizer and override contracts', {
  resolve <- function(family, tier, control = list()) {
    .aghq_resolve(family, tier, 4L, 2L, control)
  }
  jj <- resolve(stats::binomial(), 'JJ')
  expect_identical(names(jj), c('k', 'optimizer', 'optArgs', 'reason'))
  expect_identical(jj$k, 7L)
  expect_identical(jj$optimizer, 'lbfgsb')
  expect_equal(jj$optArgs$factr, 1e-12 / .Machine$double.eps)
  expect_length(jj$reason, 1L)
  gh <- resolve(stats::binomial, 'gh')
  expect_identical(gh$optimizer, 'nlminb')
  expect_identical(gh$optArgs, list())
  expect_identical(gh$k, 5L)
  expect_identical(resolve('nbinom2', 'rare')$k, 7L)
  expect_identical(resolve('gaussian', NULL)$k, 5L)
  mixed <- resolve(c('gaussian', 'tweedie'), c(NA, 'gh'))
  expect_identical(mixed$k, 9L)
  expect_length(mixed$reason, 1L)
  expect_identical(resolve('binomial', c('gh', 'jj'))$optimizer, 'lbfgsb')
  expect_identical(resolve('binomial', NA_character_)$optimizer, 'nlminb')
  expect_identical(resolve('ordinal', 'gh', list(aghq = 3))$k, 3L)
  expect_identical(resolve('ordinal', 'gh', list(aghq = 0L))$k, 9L)
  expect_identical(resolve('gaussian', 'gh', list(aghq_ridge = 9))$k, 5L)
  for (k in list(NA_real_, Inf, 2.5, -1, c(5L, 7L), 2^31)) {
    expect_error(resolve('gaussian', 'gh', list(aghq = k)), 'non-negative integer')
  }
})

test_that('automatic admission fails closed without vetoing explicit requests', {
  tab <- aghq_guard_gate_table()
  decide <- function(x = tab, p = 19L, q = 2L) .aghq_auto_decide(x, p, q, 10L)
  yes <- decide()
  expect_identical(names(yes), c('use', 'k', 'reason'))
  expect_true(yes$use)
  expect_identical(yes$k, 5L)
  expect_false(decide(p = 20L)$use)
  expect_match(decide(p = 20L)$reason, 'cutoff')
  expect_null(.aghq_auto_gate(list(aghq = 9L), NULL, 100L, 2L, 10L))
  expect_null(.aghq_auto_gate(list(aghq = 'auto'), tab, 19L, 2L, 10L))
  expect_match(.aghq_auto_gate(list(aghq = 'auto'), tab, 20L, 2L, 10L), 'cutoff')
  for (x in list(NULL, tab[0, ], tab[, -1], list(route = 'quadrature'))) {
    expect_identical(decide(x)$k, NA_integer_)
  }
  for (x in list(NA_real_, NaN, Inf, 0, 1.5, 2^31, '2', c(1, 2))) {
    expect_false(decide(p = x)$use)
    expect_false(decide(q = x)$use)
  }
  for (x in list(NA_character_, 'unknown', 'laplace', 1L)) {
    bad <- tab
    bad$route <- x
    expect_false(decide(bad)$use)
  }
  for (x in list(NA_real_, NaN, Inf, -1, 0.5, 3L, '1')) {
    bad <- tab
    bad$treewidth <- x
    expect_false(decide(bad)$use)
  }
  for (field in c('size', 'n_components')) {
    bad <- tab
    bad[[field]] <- 0L
    expect_false(decide(bad)$use)
  }
  dup <- tab
  dup$extra <- 0L
  names(dup)[ncol(dup)] <- 'route'
  expect_false(decide(dup)$use)
  lap <- tab
  lap$route <- 'laplace'
  lap$treewidth <- NA_integer_
  expect_true(decide(rbind(tab, lap))$use)
  tab$route <- factor(tab$route)
  expect_true(decide(tab)$use)
})

test_that('union-find handles empty, redundant, ranked and invalid unions', {
  expect_identical(.aghq_union_find(0L), list(parent = integer(), rank = integer()))
  expect_error(.aghq_union_find(1.5), 'non-negative integer')
  uf <- .aghq_union_find(5L)
  uf <- .aghq_uf_union(uf, 1L, 2L)
  uf <- .aghq_uf_union(uf, 3L, 4L)
  uf <- .aghq_uf_union(uf, 2L, 4L)
  uf <- .aghq_uf_union(uf, 5L, 1L)
  roots <- vapply(seq_len(5L), function(i) .aghq_uf_find(uf, i), integer(1))
  expect_length(unique(roots), 1L)
  expect_identical(.aghq_uf_union(uf, 1L, 3L), uf)
  expect_identical(.aghq_uf_find(uf, 5), roots[1L])
  for (x in list(0L, 6L, 1.5, NA_integer_, Inf)) {
    expect_error(.aghq_uf_find(uf, x), 'union-find vertex')
  }
  broken <- list(parent = c(2L, 1L), rank = integer(2L))
  expect_error(.aghq_uf_find(broken, 1L), 'cyclic')
  broken$parent <- c(NA_integer_, 2L)
  expect_error(.aghq_uf_find(broken, 1L), 'parent chain')
  broken <- .aghq_union_find(2L)
  broken$rank[1L] <- NA_integer_
  expect_error(.aghq_uf_union(broken, 1L, 2L), 'root rank')
})

test_that('min-fill handles simple graph conventions and the size cap', {
  width <- .aghq_treewidth_upper_bound
  expect_identical(width(list()), 0L)
  expect_identical(width(list(NULL)), 0L)
  expect_identical(width(list(NULL, integer(), NULL)), 0L)
  path <- list(2L, c(1L, 3L), c(2L, 4L), 3L)
  expect_identical(width(path), 1L)
  expect_identical(width(path, size_cap = 3L), 3L)
  expect_identical(width(list(c(1L, 2L, 2L), 3L, 4L, NULL)), 1L)
  cycle <- list(c(2L, 4L), c(1L, 3L), c(2L, 4L), c(1L, 3L))
  expect_identical(width(cycle), 2L)
  clique <- lapply(seq_len(5L), function(i) setdiff(seq_len(5L), i))
  expect_identical(width(clique), 4L)
  expect_error(width(path, size_cap = NA_integer_), 'size_cap')
  expect_error(width(matrix(0, 2L, 2L)), 'adjacency list')
  for (x in list(NA_integer_, 0L, 3L, 1.5, Inf, '2')) {
    expect_error(width(list(x, NULL)), 'neighbors')
  }
})

test_that('gate deduplicates symmetric edges, aggregates blocks and honors exclusions', {
  H <- diag(6L)
  H[1L, 2L] <- H[2L, 1L] <- 0.25
  H[3L, 4L] <- H[4L, 3L] <- 0.25
  blocks <- c(rep('z_B', 4L), 'e_eq', 'b_fix')
  general <- Matrix::sparseMatrix(i = row(H)[H != 0], j = col(H)[H != 0],
                                  x = H[H != 0], dims = dim(H))
  obj <- aghq_guard_object(general, blocks)
  gate <- .aghq_gate(obj, list(REML = 1L), threshold = 1L)
  expect_identical(names(gate), c('block', 'size', 'n_components', 'treewidth',
                                  'route', 'reason'))
  z <- gate[gate$block == 'z_B', ]
  expect_equal(nrow(z), 1L)
  expect_identical(z$size, 2L)
  expect_identical(z$n_components, 2L)
  expect_identical(z$treewidth, 1L)
  expect_identical(z$route, 'quadrature')
  excluded <- gate[gate$block != 'z_B', ]
  expect_true(all(is.na(excluded$treewidth)))
  expect_true(all(excluded$route == 'laplace'))
  expect_match(gate$reason[gate$block == 'b_fix'], 'REML')
  expect_match(gate$reason[gate$block == 'e_eq'], 'equalto')
  expect_true(.aghq_auto_decide(gate, 3L, 2L, 6L)$use)
  symmetric <- aghq_guard_object(Matrix::forceSymmetric(general), blocks)
  expect_equal(.aghq_gate(symmetric, list(REML = 1L), 1L), gate)
  expect_true(all(.aghq_gate(obj, list(REML = 1L), 0L)$route == 'laplace'))
  expect_identical(.aghq_gate(aghq_guard_object(diag(2L)), list(), 0L)$treewidth, 0L)
  hard <- aghq_guard_object(diag(3L), c('p_phy', 'g_kernel', 'g_kernel_diag'))
  expect_true(all(.aghq_gate(hard, list())$route == 'laplace'))
  empty <- .aghq_gate(list(env = list(random = integer())), list())
  expect_identical(names(empty), names(gate))
  expect_equal(nrow(empty), 0L)
})

test_that('gate guards parameter order, Hessian values and dimensions', {
  obj <- aghq_guard_object(diag(2L), c('a', 'b'))
  for (x in list(NA_integer_, -1L, 0.5, Inf)) {
    expect_error(.aghq_gate(obj, list(), x), 'threshold')
  }
  for (idx in list(c(1L, 1L), c(0L, 1L), c(1L, 3L), c(1L, NA_integer_),
                   c(1L, 1.5), c('a', 'b'))) {
    bad <- obj
    bad$env$random <- idx
    expect_error(.aghq_gate(bad, list()), 'random indices')
  }
  bad <- obj
  names(bad$env$par)[1L] <- ''
  expect_error(.aghq_gate(bad, list()), 'block names')
  bad <- aghq_guard_object(diag(3L), c('a', 'b'))
  expect_error(.aghq_gate(bad, list()), 'dimensions')
  bad <- aghq_guard_object(matrix(1, 2L, 3L), c('a', 'b'))
  expect_error(.aghq_gate(bad, list()), 'dimensions')
  bad <- aghq_guard_object(matrix('bad', 2L, 2L))
  expect_error(.aghq_gate(bad, list()), 'real numeric')
  H <- Matrix::sparseMatrix(i = c(1L, 2L), j = c(1L, 2L), x = c(1, Inf))
  expect_error(.aghq_gate(aghq_guard_object(H), list()), 'non-finite')
  reordered <- aghq_guard_object(diag(2L), c('fixed', 'z_B', 'e_eq'), c(3L, 2L))
  gate <- .aghq_gate(reordered, list())
  expect_identical(gate$route[gate$block == 'e_eq'], 'laplace')
  expect_identical(gate$route[gate$block == 'z_B'], 'quadrature')
})

test_that('ridge normalization accepts only supported scalar scales and auto', {
  norm <- .gllvmTMB_normalize_aghq_ridge
  expect_identical(norm('AuTo'), 'auto')
  expect_identical(norm(c(option = 'AUTO')), 'auto')
  expect_identical(norm(2L), 2)
  expect_identical(norm(Inf), Inf)
  expect_identical(norm(0.25), 0.25)
  expect_true(.gllvmTMB_aghq_auto_requested(list(aghq_ridge = 'auto')))
  expect_false(.gllvmTMB_aghq_auto_requested(list(aghq_ridge_explicit = 'auto')))
  for (x in list(NULL, NA_real_, NaN, -Inf, 0, -1, TRUE, '2', 'auto ',
                 c(1, 2), factor('auto'), matrix(2), 2 + 1i)) {
    expect_error(norm(x), 'aghq_ridge')
  }
})

test_that('automatic tau uses the evaluated block, floor, cap and stable RMS', {
  tau <- .gllvmTMB_aghq_auto_tau
  pilot <- aghq_guard_pilot()
  ans <- tau(pilot)
  expect_identical(names(ans), c('ok', 'problem', 'tau_raw', 'tau_used', 'clipped'))
  expect_true(ans$ok)
  expect_null(ans$problem)
  expect_equal(ans$tau_raw, sqrt(30) / 2)
  expect_identical(ans$tau_raw, ans$tau_used)
  expect_false(ans$clipped)
  expect_identical(tau(aghq_guard_pilot(matrix(0, 2L, 2L)))$tau_raw, 1)
  at_cap <- tau(aghq_guard_pilot(matrix(6, 2L, 2L)))
  expect_false(at_cap$clipped)
  expect_identical(at_cap$tau_used, 6)
  huge <- tau(aghq_guard_pilot(matrix(1e300, 2L, 2L)))
  expect_true(is.finite(huge$tau_raw))
  expect_equal(huge$tau_raw / 1e300, 1)
  expect_true(huge$clipped)
  expect_identical(huge$tau_used, 6)
  boundary <- sqrt(.Machine$double.xmax / 4)
  edge <- tau(aghq_guard_pilot(matrix(boundary, 2L, 2L)), Inf)
  expect_true(is.finite(edge$tau_raw))
  expect_equal(edge$tau_raw / boundary, 1)
  single <- aghq_guard_pilot(matrix(3, 1L, 1L))
  single$tmb_data$n_traits <- 1L
  single$tmb_data$d_B <- 1L
  single$tmb_data$diag_B_skip <- 1L
  single$tmb_data$family_id_vec <- 1L
  single$tmb_data$n_trials <- 1L
  expect_true(tau(single)$ok)
  expect_identical(tau(single)$tau_raw, 3)
  extreme <- tau(aghq_guard_pilot(matrix(.Machine$double.xmax, 2L, 2L)), Inf)
  expect_true(is.finite(extreme$tau_used))
  expect_false(extreme$clipped)
  extra <- matrix(Inf, 3L, 3L)
  extra[1:2, 1:2] <- pilot$report$Lambda_B
  expect_equal(tau(aghq_guard_pilot(extra)), ans)
  expect_identical(tau(pilot, cap = 2)$tau_used, 2)
  for (cap in list(NA_real_, NaN, 0, -Inf, c(2, 3), '6')) {
    expect_error(tau(pilot, cap), 'cap')
  }
})

test_that('malformed pilots decline cleanly instead of coercing or indexing', {
  tau <- .gllvmTMB_aghq_auto_tau
  reject <- function(fit, pattern) {
    ans <- tau(fit)
    expect_false(ans$ok)
    expect_match(ans$problem, pattern)
    expect_identical(ans$tau_raw, NA_real_)
    expect_identical(ans$tau_used, NA_real_)
    expect_identical(ans$clipped, NA)
  }
  reject(NULL, 'gllvmTMB')
  for (field in c('used', 'converged', 'k', 'n_starts', 'ridge_tau')) {
    fit <- aghq_guard_pilot()
    names(fit$aghq)[names(fit$aghq) == field] <- paste0(field, '_history')
    expect_false(tau(fit)$ok)
  }
  for (field in c('n_traits', 'd_B', 'use_rr_B', 'family_id_vec',
                  'n_trials', 'diag_B_skip')) {
    fit <- aghq_guard_pilot()
    names(fit$tmb_data)[names(fit$tmb_data) == field] <- paste0(field, '_old')
    expect_false(tau(fit)$ok)
  }
  fit <- aghq_guard_pilot()
  names(fit)[names(fit) == 'report'] <- 'report_old'
  reject(fit, 'loading block')
  expect_match(.gllvmTMB_aghq_auto_final_problem(fit), 'loading scale')
  for (x in list(9.5, '9', NA_real_, Inf, c(9L, 9L))) {
    fit <- aghq_guard_pilot()
    fit$aghq$k <- x
    reject(fit, '9-node')
  }
  for (x in list(1L, 2.5, '2', NA_real_, Inf)) {
    fit <- aghq_guard_pilot()
    fit$aghq$n_starts <- x
    reject(fit, 'multi-start')
  }
  for (x in list(2, -Inf, 'Inf', NA_real_, NULL)) {
    fit <- aghq_guard_pilot()
    fit$aghq$ridge_tau <- x
    reject(fit, 'unpenalised')
  }
  for (field in c('n_traits', 'd_B')) {
    for (x in list(NULL, NA_integer_, 1.5, Inf, 0L, '2')) {
      fit <- aghq_guard_pilot()
      fit$tmb_data[[field]] <- x
      reject(fit, 'loading block')
    }
  }
  for (field in c('use_rr_B', 'family_id_vec', 'n_trials', 'diag_B_skip')) {
    fit <- aghq_guard_pilot()
    fit$tmb_data[[field]] <- NULL
    reject(fit, 'scope')
  }
  fit <- aghq_guard_pilot()
  fit$tmb_data$n_trials[1L] <- 2L
  reject(fit, 'scope')
  fit <- aghq_guard_pilot()
  fit$random <- c('z_B', 'other')
  reject(fit, 'scope')
  for (L in list(NULL, 1:4, matrix(1, 1L, 2L), matrix('1', 2L, 2L))) {
    reject(aghq_guard_pilot(L), 'loading block')
  }
  for (x in c(NA_real_, NaN, Inf, -Inf)) {
    reject(aghq_guard_pilot(matrix(x, 2L, 2L)), 'non-finite')
  }
  fit <- aghq_guard_pilot()
  fit$aghq <- FALSE
  reject(fit, 'did not use')
  fit <- aghq_guard_pilot()
  fit$aghq$converged <- NA
  reject(fit, 'converge')
  expect_match(.gllvmTMB_aghq_auto_final_problem(aghq_guard_pilot(matrix(numeric(), 0L, 0L))),
               'loading')
  expect_null(.gllvmTMB_aghq_auto_final_problem(aghq_guard_pilot()))
})

test_that('automatic ridge wrapper preserves candidate and fallback provenance', {
  run <- .gllvmTMB_fit_aghq_auto_ridge
  control <- list(aghq_ridge = 'auto', start_from = 'initial')
  calls <- list()
  pilot <- aghq_guard_pilot(matrix(8, 2L, 2L))
  successful <- function(ctrl) {
    calls[[length(calls) + 1L]] <<- ctrl
    if (is.infinite(ctrl$aghq_ridge)) return(pilot)
    fit <- aghq_guard_pilot()
    fit$aghq$ridge_tau <- ctrl$aghq_ridge
    fit
  }
  fit <- suppressWarnings(run(successful, control))
  expect_length(calls, 2L)
  expect_identical(calls[[1L]]$aghq, 9L)
  expect_identical(calls[[1L]]$aghq_ridge, Inf)
  expect_false(calls[[1L]]$warn_runaway)
  expect_true(calls[[1L]]$aghq_multistart)
  expect_identical(calls[[2L]]$start_from, pilot)
  expect_identical(calls[[2L]]$aghq_ridge, 6)
  expect_identical(fit$aghq$ridge_source, 'auto_unpenalised_multistart_aghq')
  expect_true(fit$aghq$ridge_auto$clipped)
  expect_false(fit$aghq$ridge_auto$fallback)
  expect_identical(fit$aghq$ridge_tau_raw, 8)
  expect_identical(fit$aghq$ridge_tau_used, 6)
  expect_identical(fit$aghq$ridge_tau_cap, 6)

  calls <- list()
  failed_candidate <- function(ctrl) {
    fit <- successful(ctrl)
    if (identical(ctrl$aghq_ridge, 6)) fit$aghq$converged <- FALSE
    fit
  }
  fallback <- suppressWarnings(run(failed_candidate, control))
  expect_length(calls, 3L)
  expect_identical(calls[[3L]]$start_from, 'initial')
  expect_identical(calls[[3L]]$aghq_ridge, 2)
  expect_true(fallback$aghq$ridge_auto$fallback)
  expect_match(fallback$aghq$ridge_auto$fallback_reason, 'converge')
  expect_identical(fallback$aghq$ridge_tau_used, 2)
  expect_identical(fallback$aghq$ridge_auto$pilot_k, 9L)

  malformed <- function(ctrl) {
    if (is.infinite(ctrl$aghq_ridge)) return('not a fit')
    aghq_guard_pilot()
  }
  fallback <- suppressWarnings(run(malformed, control))
  expect_true(fallback$aghq$ridge_auto$fallback)
  expect_identical(fallback$aghq$ridge_auto$pilot_k, NA_integer_)
  expect_identical(fallback$aghq$ridge_auto$pilot_ridge_tau, NA_real_)
  expect_match(fallback$aghq$ridge_auto$fallback_reason, 'gllvmTMB')

  invoked <- FALSE
  never <- function(ctrl) {
    invoked <<- TRUE
    aghq_guard_pilot()
  }
  expect_error(run(never, control, cap = NaN), 'cap')
  expect_error(run(never, control, fallback_tau = 0), 'fallback_tau')
  expect_false(invoked)
})
