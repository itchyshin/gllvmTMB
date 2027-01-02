## refs #1276: results computed with link_residual = "auto" on binary traits
## are on the liability scale of de Villemereuil et al. (2016, Eq. 24). Their
## latent scale (Eq. 4) has no link variance, so the articles must not call
## these results latent-scale.

test_that("binary articles name the liability scale, not the latent scale", {
  for (article in c("joint-sdm.Rmd", "aghq-bernoulli.Rmd")) {
    path <- gllvmTMB_vignette_source_path("articles", article)
    skip_if(is.na(path), "pkgdown articles are not in this check tree")
    txt <- readLines(path, warn = FALSE)
    ## The one sentence that defines the paper's latent scale (Eq. 4) stays.
    bad <- grep("latent[- ]liability|latent[- ]scale|latent response scale",
                txt[!grepl("Eq. 4", txt, fixed = TRUE)],
                ignore.case = TRUE, value = TRUE)
    expect_identical(bad, character(0), info = article)
    expect_true(any(grepl("liability[- ]scale", txt, ignore.case = TRUE)),
                info = article)
  }
})

test_that("?extract_correlations names the liability scale", {
  path <- gllvmTMB_pkg_file("man", "extract_correlations.Rd")
  txt <- paste(readLines(path, warn = FALSE), collapse = " ")
  expect_no_match(txt, "latent-liability", fixed = TRUE)
  expect_match(txt, "on the liability scale", fixed = TRUE)
})
