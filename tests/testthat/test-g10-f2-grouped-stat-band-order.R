# G10-F2: predictive_check(type = "stat_grouped") must attach each group's
# simulated band to the SAME group as its observed statistic.
#
# The observed statistic comes from tapply(), which orders groups by the
# grouping variable (numeric order, or factor-level order). The simulated bands
# came from split() on a character vector, which orders groups as text
# ("1", "10", "2", ...). The two were then bound by position, so with 10 or
# more numeric ids, or a factor whose levels are not alphabetical, the bands sat
# on the wrong groups.

fake_g10f2_draws <- function(group_value) {
  ## One row per group; the observed statistic is the group's rank and every
  ## simulated draw equals 100 * rank, so a correctly aligned band satisfies
  ## sim_median == 100 * observed for each group.
  rank_value <- as.numeric(group_value)
  list(
    observed = rank_value,
    simulations = matrix(rep(100 * rank_value, times = 4L), ncol = 4L),
    row_data = data.frame(
      .row = seq_along(group_value),
      grp = group_value,
      stringsAsFactors = FALSE
    )
  )
}

test_that("stat_grouped bands follow numeric group order (G10-F2)", {
  testthat::skip_if_not_installed("ggplot2")
  draws <- fake_g10f2_draws(1:12)
  df <- gllvmTMB:::.gllvmTMB_plot_stat_grouped(draws, "grp", "mean")$data
  expect_equal(as.character(df$group), as.character(1:12))
  expect_equal(unname(df$sim_median), 100 * df$observed)
  expect_equal(unname(df$sim_low), 100 * df$observed)
  expect_equal(unname(df$sim_high), 100 * df$observed)
})

test_that("stat_grouped bands follow non-alphabetical factor levels (G10-F2)", {
  testthat::skip_if_not_installed("ggplot2")
  grp <- factor(
    c("low", "mid", "high"),
    levels = c("low", "mid", "high")
  )
  draws <- fake_g10f2_draws(grp)
  df <- gllvmTMB:::.gllvmTMB_plot_stat_grouped(draws, "grp", "mean")$data
  expect_equal(as.character(df$group), c("low", "mid", "high"))
  expect_equal(unname(df$sim_median), 100 * df$observed)
})
