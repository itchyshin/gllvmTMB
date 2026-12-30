test_that("animal_indep(pedigree=) with id+dam only errors with animal pedigree columns (#1981)", {
  skip_on_cran()
  ped <- data.frame(id = 1:8, dam = c(NA, 1:7))
  dat <- data.frame(
    animal = as.character(1:8),
    trait = rep(c("t1", "t2"), each = 8),
    value = rnorm(16)
  )
  err <- expect_error(
    gllvmTMB(
      value ~ 0 + trait + animal_indep(0 + trait | animal, pedigree = ped),
      data = dat,
      unit = "animal"
    )
  )
  msg <- conditionMessage(err)
  expect_match(msg, "pedigree")
  expect_match(msg, "sire")
  expect_no_match(msg, "phylo_vcv")
})

test_that("pedigree errors keep accepting the animal/father synonyms (#1981)", {
  ped <- data.frame(animal = 1:8, father = c(NA, 1:7))
  dat <- data.frame(
    animal = as.character(1:8),
    trait = rep(c("t1", "t2"), each = 8),
    value = rnorm(16)
  )
  err <- expect_error(
    gllvmTMB(
      value ~ 0 + trait + animal_indep(0 + trait | animal, pedigree = ped),
      data = dat,
      unit = "animal"
    )
  )
  msg <- conditionMessage(err)
  expect_match(msg, "at least 3 columns")
  expect_no_match(msg, "Missing column")
  expect_no_match(msg, "phylo_vcv")
})

.bad_ped_data <- function() {
  set.seed(1981)
  ids <- paste0("i", 1:12)
  d <- expand.grid(
    id = factor(ids, levels = ids), rep = 1:3, trait = factor(paste0("t", 1:3))
  )
  d$value <- stats::rnorm(12)[as.integer(d$id)] + stats::rnorm(nrow(d))
  d
}

.good_ped <- function() {
  data.frame(
    id = paste0("i", 1:12),
    sire = c(rep(NA, 4), rep("i1", 4), rep("i5", 4)),
    dam = c(rep(NA, 4), rep("i2", 4), rep("i3", 4))
  )
}

.animal_fit <- function(formula, ...) {
  suppressMessages(suppressWarnings(gllvmTMB(
    formula, data = .bad_ped_data(), trait = "trait", unit = "id",
    cluster = "id", control = gllvmTMBcontrol(se = FALSE), ...
  )))
}

test_that("every animal_*() route reports a malformed pedigree (#1981)", {
  bad <- .good_ped()[c("id", "dam")]
  dup <- .good_ped()[c(1:12, 12), ]
  for (f in list(
    value ~ 0 + trait + animal_scalar(id, pedigree = bad),
    value ~ 0 + trait + animal_indep(0 + trait | id, common = TRUE, pedigree = bad),
    value ~ 0 + trait + animal_indep(0 + trait | id, pedigree = bad),
    value ~ 0 + trait + animal_latent(id, d = 1, pedigree = bad)
  )) {
    msg <- conditionMessage(expect_error(.animal_fit(f)))
    expect_match(msg, "at least 3 columns")
    expect_no_match(msg, "phylo_vcv")
  }
  msg <- conditionMessage(expect_error(.animal_fit(
    value ~ 0 + trait + animal_scalar(id, pedigree = dup)
  )))
  expect_match(msg, "Duplicated id")
})

test_that("a malformed pedigree is not an error when the fit does not need it (#1981)", {
  skip_on_cran()
  bad <- .good_ped()[c("id", "dam")]
  A <- pedigree_to_A(.good_ped())
  for (f in list(
    list(
      value ~ 0 + trait + animal_indep(0 + trait | id, pedigree = bad),
      value ~ 0 + trait + animal_indep(0 + trait | id, A = A)
    ),
    list(
      value ~ 0 + trait + animal_scalar(id, pedigree = bad),
      value ~ 0 + trait + animal_scalar(id, A = A)
    )
  )) {
    expect_equal(
      .animal_fit(f[[1L]], phylo_vcv = A)$opt$objective,
      .animal_fit(f[[2L]])$opt$objective
    )
  }
  expect_no_error(suppressMessages(suppressWarnings(suggest_lambda_constraint(
    value ~ 0 + trait + latent(0 + trait | id, d = 2) +
      animal_indep(0 + trait | id, pedigree = pedigree_not_defined_yet),
    data = .bad_ped_data(), trait = "trait", unit = "id"
  ))))
})
