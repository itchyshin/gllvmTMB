# Fast guard and numerical checks; no model construction or optimization.

psi_guard_table <- function() {
  data.frame(kernel = "k", trait = "a", scale = 2,
             stringsAsFactors = FALSE)
}

psi_guard_resolve <- function(p = psi_guard_table(), kernels = "k",
                              flags = 1L, traits = c("a", "b"),
                              multi = FALSE) {
  .gllvmTMB_resolve_kernel_psi_sd_prior(p, kernels, flags, traits, multi)
}

psi_guard_obj <- function(random = integer()) {
  p <- c(0.25, log(2), -0.5, log(3))
  names(p) <- c("beta", "log_sd_phy_diag", "beta", "log_sd_phy_diag")
  list(par = p, env = list(random = random),
       fn = function(p, shift = 0) sum(p^2) / 2 + shift,
       gr = function(p, ...) p,
       he = function(p, ...) diag(length(p)))
}

test_that("kernel markers remain lazy and return invisible NULL", {
  expect_identical(withVisible(kernel_latent(no_group, no_K, d = no_d)),
                   list(value = NULL, visible = FALSE))
  expect_null(kernel_dep(no_group, no_K, rho = NULL))
  expect_null(kernel_indep(no_group, no_K, common = no_common))
  expect_null(kernel_scalar(no_group, no_K))
  expect_identical(unique(c("a", "a", "b")), c("a", "b"))
  expect_identical(base::unique(c(1L, 1L)), 1L)
})

test_that("bar extraction ignores malformed and ambiguous expressions", {
  rhs <- .gllvmTMB_lme4_bar_rhs
  expect_identical(rhs(quote(0 + trait | site)), "site")
  expect_identical(rhs(quote(1 | "site")), "site")
  for (x in list(NULL, 1, quote(site), quote(a + b), quote(1 | f(site)),
                 quote(1 | NA_character_), quote(1 | ""), quote(1 | "  "),
                 call("|", 1), call("|", 1, quote(x), quote(y)),
                 quote(`|`(, x)), quote(`|`(1, )),
                 call("|", 1, c("x", "y")), call("|", 1, matrix("x")))) {
    expect_identical(rhs(x), NA_character_)
  }
})

test_that("bare grouping uses matched arguments and preserves formula order", {
  groups <- .gllvmTMB_kernel_bare_groups
  f <- y ~ kernel_indep(K = A, unit = site) +
    kernel_latent(K = B, unit = species, d = 1) +
    kernel_dep("other", K = C) + kernel_unique(g, K = D) +
    kernel_scalar(unit = unit_id, K = E) + kernel_indep(x | trait, K = K)
  z <- groups(f)
  expect_identical(z$fn, c("kernel_indep", "kernel_latent", "kernel_dep",
                           "kernel_unique", "kernel_scalar"))
  expect_identical(z$group, c("site", "species", "other", "g", "unit_id"))
  empty <- data.frame(fn = character(), group = character(),
                      stringsAsFactors = FALSE)
  for (f in list(NULL, quote(x), y ~ x, y ~ kernel_indep(K = A),
                 y ~ kernel_latent(d = rank, K = A),
                 y ~ kernel_latent(name = nm, K = A),
                 y ~ kernel_indep(unit = NULL, K = A),
                 y ~ kernel_indep(, K = A), y ~ kernel_indep("", K = A),
                 y ~ kernel_indep("  ", K = A),
                 y ~ kernel_indep(NA_character_, K = A),
                 y ~ kernel_dep(f(site), K = A),
                 y ~ kernel_indep(1 + x | site, K = A))) {
    expect_identical(groups(f), empty)
  }
  expect_identical(groups(y ~ I(x) + kernel_dep(site, K = K))$group, "site")
  expect_identical(groups(y ~ kernel_indep(site, K = A, invalid = 1))$group,
                   "site")
  expect_identical(groups(y ~ kernel_indep(K = A, invalid = 1)), empty)
  # 'un' is ambiguous between unit and unique; do not guess a grouping
  # column or mistake the first named kernel argument for one.
  expect_identical(groups(y ~ kernel_latent(K = B, un = species, d = 1)),
                   empty)
})

test_that("phylo and animal group discovery respects bar conventions", {
  phy <- .gllvmTMB_phylo_bare_groups
  animal <- .gllvmTMB_animal_bare_groups
  expect_identical(phy(y ~ phylo_latent(d = 1, species = 0 + trait | taxon))$group,
                   "taxon")
  expect_identical(phy(y ~ phylo_latent(0 + trait | taxon, d = 1))$group,
                   "taxon")
  expect_identical(phy(y ~ phylo_indep(0 + trait | taxon))$group, "taxon")
  expect_identical(animal(y ~ animal_indep(0 + trait | id, A = A))$group, "id")
  expect_length(animal(y ~ animal_latent(1 + x | id, A = A, d = 1))$group, 0L)
  expect_length(phy(y ~ phylo_latent(d = rank))$group, 0L)
})

test_that("structured keyword discovery distinguishes calls from variables", {
  written <- .structured_keywords_written
  expect_identical(written(y ~ phylo + kernel_latent + x), character())
  expect_identical(written(y ~ phylo(x) + phylo + kernel_dep(g, K = phylo) +
                             kernel_dep + phylo(x)), c("phylo", "kernel_dep"))
  expect_identical(written(y ~ animal_latent(id, A = A) +
                             kernel_indep(unit, K = K) + gr(site)),
                   c("animal_latent", "kernel_indep", "gr"))
  expect_identical(written(y ~ gllvmTMB::kernel_indep(g, K = K)),
                   "kernel_indep")
  expect_identical(written(~ kernel_latent(, K = K)), "kernel_latent")
  expect_identical(written(NULL), character())
  expect_identical(written(quote(x)), character())
  expect_identical(written(call("~")), character())
  expect_identical(.gllvmTMB_kernel_fn_from_modes(c(NA, "unique", "latent")),
                   "kernel_latent")
  expect_identical(.gllvmTMB_kernel_fn_from_modes(character()), "kernel_indep")
})

test_that("NULL prior bypasses all prior machinery", {
  expect_null(.gllvmTMB_resolve_kernel_psi_sd_prior(NULL, bad, bad, bad, bad))
  expect_null(.gllvmTMB_kernel_psi_sd_prior_route(NULL, bad, bad, bad, bad))
  obj <- psi_guard_obj()
  expect_identical(.gllvmTMB_attach_kernel_psi_sd_prior(obj, NULL), obj)
})

test_that("prior schemas and target columns must be unambiguous vectors", {
  invalid <- "gllvmTMB_kernel_psi_prior_invalid"
  p <- psi_guard_table()
  bad_names <- cbind(p, extra = 1)
  names(bad_names)[4L] <- NA_character_
  dup <- cbind(p, extra = 1)
  names(dup)[4L] <- "scale"
  for (x in list(list(), as.matrix(p), p[0, ], p[1:2], bad_names, dup,
                 transform(p, shape = 2, rate = 1), transform(p, rate = 1),
                 transform(p, kernel = NA_character_),
                 transform(p, trait = NA_character_),
                 transform(p, trait = ""), transform(p, trait = "  "),
                 transform(p, kernel = "\t"), transform(p, kernel = 1),
                 transform(p, trait = factor("a")))) {
    expect_error(psi_guard_resolve(x), class = invalid)
  }
  for (nm in names(p)) {
    q <- p
    q[[nm]] <- matrix(q[[nm]], 1L, 1L)
    expect_error(psi_guard_resolve(q), class = invalid)
  }
  malformed <- structure(list(kernel = "k", trait = c("a", "b"),
                              scale = c(1, 1)), class = "data.frame",
                         row.names = c(NA_integer_, -2L))
  expect_error(psi_guard_resolve(malformed), class = invalid)
  expect_identical(psi_guard_resolve(p[c(3, 1, 2)])$parameter_index, 1L)
})

test_that("density parameters reject invalid types, bounds and precision", {
  invalid <- "gllvmTMB_kernel_psi_prior_invalid"
  for (s in list(NA_real_, NaN, Inf, -Inf, 0, -1, 1e-200, 1e200,
                 TRUE, "1", factor("1"), list(1))) {
    p <- psi_guard_table()
    p$scale <- s
    expect_error(psi_guard_resolve(p), class = invalid)
  }
  g <- data.frame(kernel = "k", trait = "a", shape = 2, rate = 3,
                  stringsAsFactors = FALSE)
  for (nm in c("shape", "rate")) {
    for (v in list(NA_real_, NaN, Inf, -Inf, 0, -1, TRUE, "1", matrix(2))) {
      q <- g
      q[[nm]] <- v
      expect_error(psi_guard_resolve(q), class = invalid)
    }
  }
  expect_error(psi_guard_resolve(transform(g, shape = 1)), class = invalid)
  expect_error(psi_guard_resolve(transform(g, shape = 0.99)), class = invalid)
  expect_identical(psi_guard_resolve(g)$parameter_index, 1L)
  expect_identical(psi_guard_resolve(transform(g, rate = 0.01))$rate, 0.01)
})

test_that("kernel and trait registries cannot silently misroute priors", {
  internal <- "gllvmTMB_kernel_psi_prior_internal"
  unknown <- "gllvmTMB_kernel_psi_prior_target_unknown"
  expect_error(psi_guard_resolve(kernels = character(), flags = integer()),
               class = unknown)
  for (x in list(1, factor("k"), NA_character_, "", " ", matrix("k"),
                 c("k", "k"), c("k", NA_character_))) {
    expect_error(psi_guard_resolve(kernels = x, flags = rep(1L, length(x)),
                                   multi = TRUE), class = internal)
  }
  for (x in list(NULL, character(), 1, factor("a"), NA_character_, "", "\t",
                 matrix("a"), c("a", "a"), c("a", NA_character_))) {
    expect_error(psi_guard_resolve(traits = x), class = internal)
  }
  for (x in list(NULL, integer(), 1:2, NA, NA_real_, NaN, Inf, -Inf,
                 -1, 2, 0.5, "1", factor("1"), list(1), matrix(1))) {
    expect_error(psi_guard_resolve(flags = x), class = internal)
  }
  for (x in list(NULL, logical(), NA, 0, "FALSE", c(TRUE, FALSE), matrix(FALSE))) {
    expect_error(psi_guard_resolve(multi = x), class = internal)
  }
  expect_error(psi_guard_resolve(kernels = c("k", "j"), flags = c(1, 1)),
               class = internal)
  expect_error(psi_guard_resolve(flags = FALSE),
               class = "gllvmTMB_kernel_psi_prior_without_psi")
  expect_error(psi_guard_resolve(kernels = "other"), class = unknown)
  expect_error(psi_guard_resolve(traits = "other"), class = unknown)
  expect_identical(psi_guard_resolve(flags = TRUE)$parameter_name,
                   "log_sd_phy_diag")
})

test_that("omitted selectors and duplicate pairs resolve without collisions", {
  p <- psi_guard_table()
  p$kernel <- ""
  expect_identical(psi_guard_resolve(p)$kernel, "k")
  expect_error(psi_guard_resolve(p, c("k", "j"), c(1, 1), multi = TRUE),
               class = "gllvmTMB_kernel_psi_prior_target_unknown")
  expect_error(psi_guard_resolve(rbind(p, psi_guard_table())),
               class = "gllvmTMB_kernel_psi_prior_invalid")
  expect_error(psi_guard_resolve(rbind(p, p)),
               class = "gllvmTMB_kernel_psi_prior_invalid")
  q <- data.frame(kernel = c("x\ry", "x"), trait = c("z", "y\rz"),
                  scale = c(1, 2), stringsAsFactors = FALSE)
  z <- psi_guard_resolve(q, q$kernel, c(1, 1), q$trait, TRUE)
  expect_identical(z$parameter_index, c(1L, 4L))
})

test_that("multi-kernel offsets skip kernels without Psi and retain integer indices", {
  p <- data.frame(kernel = c("j", "k", "j"), trait = c("b", "a", "a"),
                  scale = c(2, 3, 4), stringsAsFactors = FALSE)
  for (flags in list(c(1, 0, 1), c(TRUE, FALSE, TRUE), c(1L, 0L, 1L))) {
    z <- psi_guard_resolve(p, c("k", "off", "j"), flags, multi = TRUE)
    expect_identical(z$kernel_index, c(3L, 1L, 3L))
    expect_identical(z$trait_index, c(2L, 1L, 1L))
    expect_identical(z$parameter_index, c(4L, 1L, 3L))
    expect_identical(z$parameter_name, rep("log_sd_kernel_diag", 3L))
  }
  p$kernel[1L] <- "off"
  expect_error(psi_guard_resolve(p, c("k", "off", "j"), c(1, 0, 1),
                                 multi = TRUE),
               class = "gllvmTMB_kernel_psi_prior_without_psi")
  # A large cross-product need not be allocated to check index overflow.
  keys <- paste0("k", seq_len(47000L))
  traits <- paste0("t", seq_len(47000L))
  p <- data.frame(kernel = keys[47000L], trait = traits[1L], scale = 1,
                  stringsAsFactors = FALSE)
  expect_error(psi_guard_resolve(p, keys, rep(1L, length(keys)), traits, TRUE),
               class = "gllvmTMB_kernel_psi_prior_internal")
})

test_that("routing rejects unsupported fits and malformed flags", {
  route <- function(control = list(), engine = "tmb", estimator = "ml",
                    REML = FALSE) {
    .gllvmTMB_kernel_psi_sd_prior_route(psi_guard_table(), engine, estimator,
                                        REML, control)
  }
  unsupported <- "gllvmTMB_kernel_psi_prior_unsupported"
  conflict <- "gllvmTMB_kernel_psi_prior_penalty_conflict"
  expect_null(route())
  expect_null(route(NULL))
  expect_null(route(list(integration = "laplace", aghq = FALSE)))
  expect_null(route(list(aghq_ridge_explicit = FALSE, aghq_ridge = 1)))
  expect_null(route(list(aghq_ridge_explicit = TRUE, aghq_ridge = Inf)))
  expect_null(route(list(loading_ridge_other = 1, integration_other = "bad")))
  expect_error(route(engine = "julia"), class = unsupported)
  expect_error(route(estimator = "mspl"), class = unsupported)
  expect_error(route(REML = TRUE), class = unsupported)
  expect_error(route(list(integration = "variational")), class = unsupported)
  expect_error(route(list(aghq = TRUE)), class = unsupported)
  expect_error(route(1), class = unsupported)
  expect_error(route(REML = NULL), class = unsupported)
  for (v in list(NA, logical(), 0, "FALSE", c(TRUE, FALSE), matrix(FALSE))) {
    expect_error(route(REML = v), class = unsupported)
    expect_error(route(list(aghq = v)), class = unsupported)
    expect_error(route(list(aghq_ridge_explicit = v)), class = unsupported)
  }
  expect_error(route(list(loading_ridge = 0.1)), class = conflict)
  expect_error(route(list(aghq_ridge_explicit = TRUE, aghq_ridge = 0.1)),
               class = conflict)
})

test_that("attachment rejects malformed resolved tables and indices", {
  attach <- .gllvmTMB_attach_kernel_psi_sd_prior
  obj <- psi_guard_obj()
  p <- psi_guard_resolve()
  internal <- "gllvmTMB_kernel_psi_prior_internal"
  missing <- "gllvmTMB_kernel_psi_prior_parameter_missing"
  invalid <- "gllvmTMB_kernel_psi_prior_invalid"
  for (q in list(list(), p[0, ], p[setdiff(names(p), "parameter_index")],
                 transform(p, parameter_name = NA_character_),
                 transform(p, parameter_name = "beta"),
                 transform(p, parameter_name = factor(parameter_name)),
                 transform(p, kernel = ""), transform(p, trait = NA_character_),
                 transform(p, kernel = 1), transform(p, trait = "  "))) {
    expect_error(attach(obj, q), class = internal)
  }
  mixed <- rbind(p, transform(p, parameter_name = "log_sd_kernel_diag"))
  expect_error(attach(obj, mixed), class = internal)
  for (nm in c("kernel", "trait", "parameter_name")) {
    q <- p
    q[[nm]] <- matrix(q[[nm]])
    expect_error(attach(obj, q), class = internal)
  }
  for (v in list(0, -1, 1.5, 3, NA_integer_, NaN, Inf, -Inf, "1", TRUE,
                 factor("1"), matrix(1), list(1))) {
    q <- p
    q$parameter_index <- v
    expect_error(attach(obj, q), class = missing)
  }
  expect_error(attach(obj, rbind(p, p)), class = missing)
  no_block <- obj
  names(no_block$par) <- NULL
  expect_error(attach(no_block, p), class = missing)
  q <- p
  q$scale <- NULL
  expect_error(attach(obj, q), class = invalid)
  q$shape <- 2
  expect_error(attach(obj, q), class = invalid)
  expect_error(attach(obj, transform(p, shape = 2, rate = 1)), class = invalid)
  expect_error(attach(obj, transform(p, scale = 0)), class = invalid)
  two <- rbind(p, transform(p, trait = "b", parameter_index = 2L))
  broken <- unclass(two)
  broken$scale <- 2
  class(broken) <- "data.frame"
  expect_error(attach(obj, broken), class = invalid)
  broken <- unclass(two)
  broken$parameter_index <- 1L
  class(broken) <- "data.frame"
  expect_error(attach(obj, broken), class = missing)
})

test_that("half-normal objective and its derivatives use the correct block positions", {
  obj <- psi_guard_obj()
  p <- data.frame(kernel = c("k", "k"), trait = c("b", "a"),
                  scale = c(3, 4), stringsAsFactors = FALSE)
  z <- .gllvmTMB_attach_kernel_psi_sd_prior(obj, psi_guard_resolve(p))
  info <- z$kernel_psi_sd_prior
  expect_identical(info$indices, c(4L, 2L))
  expect_identical(info$target_names, c("k:b", "k:a"))
  expect_identical(info$density, "half_normal")
  expect_false(info$jacobian)
  expect_identical(info$measure, "natural_sd")
  expect_identical(info$likelihood_he, obj$he)
  pen <- -sum(stats::dnorm(c(3, 2), sd = c(3, 4), log = TRUE) + log(2))
  expect_equal(info$penalty(obj$par), pen)
  expect_equal(z$fn(), obj$fn(obj$par) + pen)
  expect_equal(z$fn(shift = 5), obj$fn(obj$par) + pen + 5)
  expect_equal(z$gr(), obj$par + c(0, 0.25, 0, 1))
  expect_equal(z$he(), diag(c(1, 1.5, 1, 3)))
  expect_equal(info$likelihood_gr(obj$par), obj$par)
  expect_equal(info$likelihood_fn(obj$par), obj$fn(obj$par))
})

test_that("standardized half-normal derivatives avoid intermediate overflow", {
  obj <- psi_guard_obj()
  obj$par[2L] <- log(1e155)
  p <- psi_guard_resolve(transform(psi_guard_table(), scale = 1e150))
  z <- .gllvmTMB_attach_kernel_psi_sd_prior(obj, p)
  expect_true(is.finite(z$fn()))
  expect_true(all(is.finite(z$gr())))
  expect_true(all(is.finite(z$he())))
  expect_equal(unname(z$gr()[2L] - obj$par[2L]), 1e10, tolerance = 1e-10)
  expect_equal(z$he()[2L, 2L] - 1, 2e10, tolerance = 1e-10)
})

test_that("Gamma penalties preserve natural-SD derivatives and likelihood metadata", {
  obj <- psi_guard_obj(random = 1L)
  p <- data.frame(kernel = "k", trait = "a", shape = 3, rate = 4,
                  stringsAsFactors = FALSE)
  z <- .gllvmTMB_attach_kernel_psi_sd_prior(obj, psi_guard_resolve(p))
  info <- z$kernel_psi_sd_prior
  expect_identical(info$density, "gamma")
  expect_identical(info$criterion, "natural_scale_penalized_map")
  expect_false(info$jacobian)
  expect_false(info$calibrated_sampling_covariance)
  expect_null(info$likelihood_he)
  expect_equal(info$penalty(obj$par), -stats::dgamma(2, 3, rate = 4, log = TRUE))
  expect_equal(z$gr(), obj$par + c(0, 6, 0, 0))
  expect_equal(z$he(), diag(c(1, 9, 1, 1)))
  under <- obj$par
  under[2L] <- -1000
  expect_true(is.finite(info$penalty(under)))
  expect_equal(unname(z$gr(under)[2L]), -1002)
  obj$he <- NULL
  z <- .gllvmTMB_attach_kernel_psi_sd_prior(obj, psi_guard_resolve(p))
  expect_null(z$he)
  expect_null(z$kernel_psi_sd_prior$likelihood_he)
})
