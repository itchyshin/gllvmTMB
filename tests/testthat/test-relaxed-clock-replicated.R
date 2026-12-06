.relaxed_clock_test_tree <- function() {
  ape::read.tree(text = "((A:0.4,B:0.3):0.2,(C:0.5,D:0.7):0.1);")
}

.relaxed_clock_test_y <- function(rates, n = 32L) {
  lengths <- c(0.2, 0.4, 0.3, 0.1, 0.5, 0.7)
  basis <- sqrt(2) * cos(2 * pi * outer(1:10, 0:(n - 1L)) / n)
  d <- sqrt(rates * lengths) * basis[1:6, ]
  rbind(d[1L, ] + d[2L, ], d[1L, ] + d[3L, ],
        d[4L, ] + d[5L, ], d[4L, ] + d[6L, ]) + sqrt(0.03) * basis[7:10, ]
}

test_that("the shared-data relaxed-clock reference matches Julia", {
  skip_if_not_installed("ape")
  tree <- .relaxed_clock_test_tree()
  y <- .relaxed_clock_test_y(c(0.7, 0.9, 1.3, 1.8, 0.45, 1.1))
  fit <- .gllvm_fit_relaxed_clock(tree, y, fixed_tau2 = 0.6, fixed_sigma2_eps = 0.03)
  expect_true(fit$converged)
  expect_false(fit$tau2_boundary)
  expect_false(fit$sigma_eps_boundary)
  expect_identical(fit$iterations, 76L)
  # Julia 1.12.7, GLLVModels.jl dc132ec95c90a1172dda90e2f7ba25c885698898, Totoro.
  # Julia orders branches A, B, C, D, AB, CD; ape orders by its input edge rows.
  julia_rates <- c(0.8895038747227261, 1.2051758105098689, 0.6040251981415856,
                   1.1156741909147057, 0.8031351407855274, 1.1629235203556243)
  expect_equal(fit$rates, julia_rates[c(5, 1, 2, 6, 3, 4)], tolerance = 1e-9)
  expect_equal(fit$mean_log_rate, -0.06557360295186036, tolerance = 1e-9)
  expect_equal(fit$objective_trace[c(1L, fit$iterations)],
               c(179.4966700660527, 179.78134936322905), tolerance = 1e-9)
  expect_equal(fit$node_means[, 1L], c(1.5541547362785813, 1.5871537657473611,
                                      1.4290199638277978, 2.029309806677927,
                                      0, 0.7420657310112373, 0.5557058097000305),
               tolerance = 1e-9)
  expect_identical(fit$edge, tree$edge)
})

test_that("free relaxed-clock variances match Julia and keep floor flags", {
  skip_if_not_installed("ape")
  tree <- .relaxed_clock_test_tree()
  y <- .relaxed_clock_test_y(c(0.7, 0.9, 1.3, 1.8, 0.45, 1.1))
  fit <- .gllvm_fit_relaxed_clock(tree, y)
  expect_false(fit$converged)
  expect_true(fit$tau2_boundary)
  expect_false(fit$sigma_eps_boundary)
  expect_identical(fit$iterations, 200L)
  expect_identical(fit$tau2, 1e-4)
  expect_equal(fit$sigma2_eps, 0.06258499459772, tolerance = 1e-9)
  expect_equal(fit$rates, c(0.8893208404021272, 0.8892909515640073, 0.889477560164067,
                           0.889374765067325, 0.8890195153167713, 0.8896176065376737),
               tolerance = 1e-9)
  expect_equal(fit$objective_trace[[fit$iterations]], 164.02039688820247, tolerance = 1e-9)

  constant <- .gllvm_fit_relaxed_clock(tree, .relaxed_clock_test_y(rep(1, 6L)),
                                       fixed_sigma2_eps = 0.03)
  expect_identical(constant$iterations, 2L)
  expect_true(constant$tau2_boundary)
  expect_false(constant$converged)
  expect_equal(constant$rates, rep(1, 6L), tolerance = 1e-9)

  zeros <- .gllvm_fit_relaxed_clock(tree, matrix(0, 4L, 32L))
  expect_identical(zeros$sigma2_eps, 1e-8)
  expect_true(zeros$sigma_eps_boundary)
  expect_true(zeros$tau2_boundary)
  expect_false(zeros$converged)
  expect_equal(zeros$objective_trace[[zeros$iterations]], 2955.519608076769,
               tolerance = 1e-9)
})

test_that("a free prior variance matches Julia away from its floor", {
  skip_if_not_installed("ape")
  tree <- .relaxed_clock_test_tree()
  y <- .relaxed_clock_test_y(c(0.2, 0.7, 3, 3.2, 0.4, 1.1), n = 128L)
  fit <- .gllvm_fit_relaxed_clock(tree, y, fixed_sigma2_eps = 0.03)
  expect_true(fit$converged)
  expect_false(fit$tau2_boundary)
  expect_identical(fit$iterations, 166L)
  expect_equal(fit$tau2, 0.7849109793596003, tolerance = 1e-9)
  expect_equal(fit$rates, c(0.3943055344086902, 0.630407430524029, 2.8527303226654106,
                           2.838367203109661, 0.4688035768499146, 1.0960579083347195),
               tolerance = 1e-9)
})

test_that("replicated Brownian data recover heterogeneous rates with pinned variance", {
  skip_if_not_installed("ape")
  withr::local_seed(1206)
  tree <- .relaxed_clock_test_tree()
  rates <- c(0.2, 0.7, 3, 3.2, 0.4, 1.1)
  n <- 800L
  d <- sqrt(rates * tree$edge.length) * matrix(rnorm(6L * n), 6L)
  y <- rbind(d[1L, ] + d[2L, ], d[1L, ] + d[3L, ],
             d[4L, ] + d[5L, ], d[4L, ] + d[6L, ]) +
    matrix(rnorm(4L * n, sd = sqrt(0.03)), 4L)
  fit <- .gllvm_fit_relaxed_clock(tree, y, fixed_tau2 = 0.6,
                                  fixed_sigma2_eps = 0.03, max_iter = 800L)
  expect_true(fit$converged)
  expect_lt(max(abs(log(fit$rates / rates))), 0.3)
  expect_error(.gllvm_fit_relaxed_clock(tree, y, fixed_sigma2_eps = 0), "positive finite scalars")
  expect_error(.gllvm_fit_relaxed_clock(tree, y[, 1L]), "finite matrix")
  y[1L, 1L] <- Inf
  expect_error(.gllvm_fit_relaxed_clock(tree, y), "finite matrix")
})

test_that("a zero response scale cannot certify finite rates with pinned variances", {
  skip_if_not_installed("ape")
  tree <- ape::read.tree(text = "(A:1e-8,B:1e-8);")
  fit <- .gllvm_fit_relaxed_clock(tree, matrix(0, 2L, 32L),
                                  fixed_tau2 = 0.6, fixed_sigma2_eps = 0.03)
  expect_false(fit$tau2_boundary)
  expect_false(fit$sigma_eps_boundary)
  expect_true(all(is.finite(fit$rates)))
  expect_false(fit$converged)
})
