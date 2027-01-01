## refs #1937: a phylogenetic, animal or kernel term needs at least two
## observed levels of its grouping factor.

labs_1937 <- paste0("sp", 1:8)
C_1937 <- matrix(0.2, 8, 8, dimnames = list(labs_1937, labs_1937))
diag(C_1937) <- 1.2

make_1937 <- function(observed) {
  set.seed(1937)
  df <- expand.grid(
    species = factor(observed, levels = labs_1937),
    trait = factor(c("t1", "t2")),
    site = factor(1:6)
  )
  df$x <- stats::rnorm(6)[df$site]
  df$value <- stats::rnorm(nrow(df))
  df
}

fit_1937 <- function(formula, data) {
  suppressMessages(gllvmTMB(
    formula, data = data, unit = "site", cluster = "species",
    family = gaussian(), control = gllvmTMBcontrol(se = FALSE)
  ))
}

terms_1937 <- list(
  phylo_latent = value ~ 0 + trait + phylo_latent(species, d = 1, vcv = C_1937),
  phylo_indep = value ~ 0 + trait + phylo_indep(0 + trait | species, vcv = C_1937),
  phylo_dep = value ~ 0 + trait + phylo_dep(0 + trait | species, vcv = C_1937),
  phylo_scalar = value ~ 0 + trait + phylo_scalar(species, vcv = C_1937),
  animal_latent = value ~ 0 + trait + animal_latent(species, d = 1, A = C_1937),
  animal_indep = value ~ 0 + trait + animal_indep(0 + trait | species, A = C_1937),
  animal_dep = value ~ 0 + trait + animal_dep(0 + trait | species, A = C_1937),
  animal_scalar = value ~ 0 + trait + animal_scalar(species, A = C_1937),
  kernel_latent = value ~ 0 + trait +
    kernel_latent(species, d = 1, K = C_1937, name = "k"),
  kernel_indep = value ~ 0 + trait +
    kernel_indep(species, K = C_1937, name = "k"),
  kernel_dep = value ~ 0 + trait +
    kernel_dep(species, K = C_1937, name = "k"),
  phylo_slope = value ~ 0 + trait + phylo_slope(x | species, vcv = C_1937),
  phylo_latent = value ~ 0 + trait +
    phylo_latent(1 + x | species, d = 1, vcv = C_1937)
)

for (i in seq_along(terms_1937)) {
  local({
    keyword <- names(terms_1937)[[i]]
    formula <- terms_1937[[i]]
    test_that(paste0(keyword, "() refuses one observed species and is named (", i, ")"), {
      skip_on_cran()
      warned <- character()
      err <- tryCatch(
        withCallingHandlers(
          fit_1937(formula, make_1937("sp1")),
          warning = function(w) {
            warned <<- c(warned, conditionMessage(w))
            invokeRestart("muffleWarning")
          }
        ),
        error = identity
      )
      expect_s3_class(err, "gllvmTMB_phylo_insufficient_species")
      expect_match(conditionMessage(err), paste0("`", keyword, "()`"), fixed = TRUE)
      ## The refusal comes before the unreachable-tree warning.
      expect_false(any(grepl("cannot enter the likelihood", warned, fixed = TRUE)))
    })
  })
}

test_that("two observed species are enough to pass the check", {
  skip_on_cran()
  for (keyword in c("phylo_latent", "phylo_scalar")) {
    expect_no_error(suppressWarnings(
      fit_1937(terms_1937[[keyword]], make_1937(c("sp1", "sp2")))
    ))
  }
})

test_that("crossed kernels with several levels per grouping still fit", {
  skip_on_cran()
  asset <- function(file) system.file("extdata", file, package = "gllvmTMB")
  data <- read.csv(asset("rank-crossed-poisson.csv"))
  data$left <- factor(data$left)
  data$right <- factor(data$right)
  read_kernel <- function(file, groups) {
    K <- as.matrix(read.csv(asset(file), header = FALSE))
    dimnames(K) <- list(levels(groups), levels(groups))
    K
  }
  K_left <- read_kernel("rank-crossed-left.csv", data$left)
  K_right <- read_kernel("rank-crossed-right.csv", data$right)
  fit <- suppressWarnings(suppressMessages(gllvmTMB(
    traits(t1, t2, t3, t4, t5) ~ 1 +
      kernel_latent(left, K = K_left, name = "left", d = 1, unique = TRUE) +
      kernel_latent(right, K = K_right, name = "right", d = 1, unique = TRUE),
    data = data, unit = "measurement", family = poisson(),
    control = gllvmTMBcontrol(se = FALSE)
  )))
  expect_true(is.finite(fit$opt$objective))

  ## One level in one grouping is still refused, by the crossing check.
  one <- data[data$right == levels(data$right)[[1L]], ]
  expect_error(
    suppressMessages(gllvmTMB(
      traits(t1, t2, t3, t4, t5) ~ 1 +
        kernel_latent(left, K = K_left, name = "left", d = 1, unique = TRUE) +
        kernel_latent(right, K = K_right, name = "right", d = 1, unique = TRUE),
      data = one, unit = "measurement", family = poisson(),
      control = gllvmTMBcontrol(se = FALSE)
    )),
    class = "gllvmTMB_crossed_kernel_grouping"
  )
})

test_that("a variable that shares a keyword name is not reported as a term", {
  expect_identical(
    .structured_keywords_written(y ~ 0 + trait + phylo_dep(0 + trait | sp, tree = phylo)),
    "phylo_dep"
  )
})
