test_that("get_crs rejects empty data and malformed coordinate names", {
  d <- data.frame(longitude = -123, latitude = 49)
  expect_error(get_crs(d[0, ]), "non-empty data frame")
  expect_error(get_crs(as.matrix(d)), "non-empty data frame")
  expect_error(get_crs(list(longitude = 0, latitude = 0)), "non-empty data frame")
  expect_error(get_crs(NULL), "non-empty data frame")

  invalid_names <- list(
    NULL, character(), "longitude", c("longitude", "latitude", "extra"),
    c("longitude", "longitude"), c(NA_character_, "latitude"),
    c("longitude", NA_character_), c("", "latitude"),
    c("longitude", ""), c("longitude", "missing"), 1:2
  )
  for (nm in invalid_names) {
    expect_error(get_crs(d, nm), "ll_names")
  }

  # Invalid names must not become valid merely because they occur in names(dat).
  blank <- d
  names(blank)[1L] <- ""
  expect_error(get_crs(blank, c("", "latitude")), "ll_names")
  missing <- d
  names(missing)[1L] <- NA_character_
  expect_error(get_crs(missing, c(NA_character_, "latitude")), "ll_names")

  ambiguous <- cbind(d, another = -100)
  names(ambiguous)[3L] <- "longitude"
  expect_error(get_crs(ambiguous), "ll_names")
})

test_that("get_crs validates finite numeric coordinate vectors and ranges", {
  d <- data.frame(longitude = c(-123, -122), latitude = c(49, 50))
  for (bad in list(NA_real_, NaN, Inf, -Inf, 181, -181, "-123", TRUE)) {
    x <- d
    x$longitude <- rep(bad, nrow(d))
    expect_error(get_crs(x), "Longitude must lie")
  }
  for (bad in list(NA_real_, NaN, Inf, -Inf, 91, -91, "49", FALSE)) {
    x <- d
    x$latitude <- rep(bad, nrow(d))
    expect_error(get_crs(x), "Longitude must lie")
  }
  d$longitude <- I(matrix(1:4, nrow = 2L))
  expect_error(get_crs(d), "Longitude must lie")
})

test_that("get_crs preserves zone boundaries and hemisphere conventions", {
  infer <- function(lon, lat) {
    suppressMessages(get_crs(data.frame(longitude = lon, latitude = lat)))
  }
  expect_identical(infer(-180, 0), 32601)
  expect_identical(infer(180, 0), 32660)
  expect_identical(infer(180, -90), 32760)
  expect_identical(infer(-180, 90), 32601)
  expect_identical(infer(0, 0), 32631)
  expect_identical(infer(-0.001, -0.001), 32730)
  expect_identical(infer(-174, 1), 32602)
  expect_identical(infer(-123, 49), 32610)
  expect_identical(infer(-123, -49), 32710)

  d <- data.frame(lon = -123, lat = 49)
  expect_identical(suppressMessages(get_crs(d, c("lon", "lat"))), 32610)
  expect_identical(
    suppressMessages(get_crs(d, c(x = "lon", y = "lat"))),
    32610
  )
})

test_that("get_crs uses deterministic predominant zones and hemispheres", {
  infer <- function(lon, lat) {
    suppressMessages(get_crs(data.frame(longitude = lon, latitude = lat)))
  }
  expect_warning(zone_tie <- infer(c(7, 1), c(1, 1)), "multiple UTM zones")
  expect_identical(zone_tie, 32631)
  expect_identical(suppressWarnings(infer(c(1, 7), c(1, 1))), zone_tie)
  expect_warning(
    zone_majority <- infer(c(7, 1, 7), rep(1, 3)),
    "multiple UTM zones"
  )
  expect_identical(zone_majority, 32632)
  expect_warning(
    hemisphere_tie <- infer(c(1, 1), c(1, -1)),
    "North and south"
  )
  expect_identical(hemisphere_tie, 32731)
  expect_identical(
    suppressWarnings(infer(c(1, 1), c(-1, 1))),
    hemisphere_tie
  )
  expect_warning(
    north <- infer(rep(1, 3), c(-1, 0, 1)),
    "North and south"
  )
  expect_identical(north, 32631)
  expect_identical(
    suppressWarnings(infer(c(7, 1), c(1, -1))),
    32731
  )
})

test_that("add_utm_columns rejects malformed data and output names", {
  skip_if_not_installed("sf")
  d <- data.frame(longitude = -123, latitude = 49)
  expect_error(add_utm_columns(d[0, ]), "non-empty data frame")
  expect_error(
    add_utm_columns(d[0, ], utm_crs = 32610),
    "non-empty data frame"
  )
  expect_error(add_utm_columns(as.matrix(d)), "non-empty data frame")
  expect_error(add_utm_columns(d, c("", "latitude")), "ll_names")
  expect_error(add_utm_columns(d, c("longitude", NA_character_)), "ll_names")
  expect_error(add_utm_columns(d, c("longitude", "longitude")), "ll_names")
  expect_error(add_utm_columns(d, c("longitude", "missing")), "ll_names")

  for (nm in list(
    NULL, character(), "X", c("X", "Y", "Z"), c("X", "X"),
    c(NA_character_, "Y"), c("X", NA_character_), c("", "Y"),
    c("X", ""), 1:2
  )) {
    expect_error(add_utm_columns(d, utm_names = nm), "utm_names")
  }
  expect_error(
    add_utm_columns(d, utm_names = c("longitude", "Y")),
    "already present"
  )
  expect_error(
    add_utm_columns(d, utm_names = c("X", "latitude")),
    "already present"
  )
})

test_that("add_utm_columns validates coordinates even with explicit output CRS", {
  skip_if_not_installed("sf")
  d <- data.frame(longitude = c(-123, -122), latitude = c(49, 50))
  for (bad in list(NA_real_, NaN, Inf, -Inf, "-123", TRUE)) {
    x <- d
    x$longitude <- rep(bad, nrow(d))
    expect_error(
      add_utm_columns(x, utm_crs = 32610),
      "finite numeric values"
    )
  }
  x <- d
  x$latitude <- I(matrix(1:4, nrow = 2L))
  expect_error(add_utm_columns(x, utm_crs = 32610), "finite numeric values")
})

test_that("add_utm_columns preserves rows and scales metres to kilometres", {
  skip_if_not_installed("sf")
  skip_if(is.na(suppressWarnings(sf::st_crs(4326)$wkt)), "PROJ database unavailable")
  d <- data.frame(longitude = c(-123, -122.9), latitude = c(49, 49.1))
  original <- d
  km <- suppressMessages(add_utm_columns(d))
  metres <- add_utm_columns(
    d, utm_names = c("east", "north"), utm_crs = 32610, units = "m"
  )
  expect_identical(d, original)
  expect_named(km, c("longitude", "latitude", "X", "Y"))
  expect_identical(km[names(d)], d)
  expect_equal(nrow(km), nrow(d))
  expect_true(all(is.finite(km$X)))
  expect_true(all(is.finite(km$Y)))
  expect_equal(km$X * 1000, metres$east, tolerance = 1e-10)
  expect_equal(km$Y * 1000, metres$north, tolerance = 1e-10)
  expect_equal(metres$east[[1L]], 500000, tolerance = 1e-8)
})

test_that("add_utm_columns uses requested columns rather than existing sf geometry", {
  skip_if_not_installed("sf")
  skip_if(is.na(suppressWarnings(sf::st_crs(4326)$wkt)), "PROJ database unavailable")
  d <- data.frame(lon = c(-123, -122.9), lat = c(49, 49.1))
  geometry <- sf::st_sfc(
    sf::st_point(c(-121, 47)), sf::st_point(c(-120, 48)), crs = 4326
  )
  spatial <- sf::st_sf(d, geometry = geometry)
  original <- spatial
  expected <- add_utm_columns(d, c("lon", "lat"), utm_crs = 32610)
  result <- add_utm_columns(spatial, c("lon", "lat"), utm_crs = 32610)
  expect_s3_class(result, "sf")
  expect_identical(spatial, original)
  expect_identical(sf::st_geometry(result), sf::st_geometry(original))
  expect_identical(result$lon, d$lon)
  expect_identical(result$lat, d$lat)
  expect_equal(result$X, expected$X)
  expect_equal(result$Y, expected$Y)
})

test_that("mesh coordinates reject empty data and ambiguous or invalid names", {
  d <- data.frame(x = c(0, 1), y = c(1, 0))
  xy <- c("x", "y")
  expect_error(make_mesh(d[0, ], xy, cutoff = 0), "non-empty data frame")
  expect_error(make_mesh(as.matrix(d), xy, cutoff = 0), "non-empty data frame")
  expect_error(make_mesh(NULL, xy, cutoff = 0), "non-empty data frame")
  for (nm in list(
    NULL, character(), "x", c("x", "y", "z"), c("x", "x"),
    c("", "y"), c("x", ""), c(NA_character_, "y"),
    c("x", NA_character_), 1:2
  )) {
    expect_error(make_mesh(d, nm, cutoff = 0), "xy_cols")
  }
  expect_error(make_mesh(d, c("x", "z"), cutoff = 0), "column")
  ambiguous <- cbind(d, extra = 2)
  names(ambiguous)[3L] <- "x"
  expect_error(make_mesh(ambiguous, xy, cutoff = 0), "xy_cols")
  blank <- d
  names(blank)[1L] <- ""
  expect_error(make_mesh(blank, c("", "y"), cutoff = 0), "xy_cols")
})

test_that("mesh coordinate validation rejects non-vector and non-finite inputs", {
  d <- data.frame(x = 1:3, y = 4:6)
  for (bad in list(NA_real_, NaN, Inf, -Inf, "1", TRUE)) {
    x <- d
    x$x <- rep(bad, nrow(d))
    expect_error(make_mesh(x, c("x", "y"), cutoff = 0), "numeric")
  }
  x <- d
  x$x <- I(matrix(1:6, nrow = 3L))
  expect_error(make_mesh(x, c("x", "y"), cutoff = 0), "numeric")
  x <- d
  ## scale() returns a one-column matrix, which is one value per row.
  x$x <- matrix(1:3)
  expect_equal(gllvmTMB:::.gllvm_mesh_coordinates(x, c("x", "y")),
               gllvmTMB:::.gllvm_mesh_coordinates(d, c("x", "y")))
  x <- d
  x$x <- I(list(1, 2, 3))
  expect_error(make_mesh(x, c("x", "y"), cutoff = 0), "numeric")

  # Repeated observation locations are valid and must not be discarded.
  repeated <- rbind(d, d[1L, ])
  loc <- gllvmTMB:::.gllvm_mesh_coordinates(repeated, c("x", "y"))
  expect_identical(dim(loc), c(4L, 2L))
  expect_identical(storage.mode(loc), "double")
  expect_equal(unname(loc[1L, ]), unname(loc[4L, ]))
  expect_identical(colnames(loc), c("x", "y"))
  expect_identical(rownames(loc), rownames(as.matrix(repeated)))
})

test_that("mesh coordinates retain only explicit data frame row names", {
  coordinates <- gllvmTMB:::.gllvm_mesh_coordinates
  d <- data.frame(x = c(1, 2, 3), y = c(4, 5, 6))
  xy <- c("x", "y")
  expect_null(rownames(coordinates(d, xy)))
  expect_identical(coordinates(d, xy), as.matrix(d))
  row.names(d) <- c("first", "second", "third")
  expect_identical(rownames(coordinates(d, xy)), row.names(d))
  expect_identical(coordinates(d, xy), as.matrix(d))
  row.names(d) <- as.character(seq_len(nrow(d)))
  expect_identical(rownames(coordinates(d, xy)), row.names(d))
})

test_that("mesh row labels require an unambiguous scalar column name", {
  d <- data.frame(x = 1:3, y = 4:6, id = letters[1:3])
  labels <- gllvmTMB:::.gllvm_mesh_row_labels
  expect_null(labels(d))
  expect_identical(labels(d, "id"), letters[1:3])
  for (id in list(
    NA_character_, "", character(), c("id", "x"), 1L, factor("id")
  )) {
    expect_error(make_mesh(d, c("x", "y"), cutoff = 0, id_col = id), "id_col")
  }
  expect_error(labels(d, "missing"), "column")
  ambiguous <- cbind(d, extra = letters[4:6])
  names(ambiguous)[4L] <- "id"
  expect_error(labels(ambiguous, "id"), "id_col")
})

test_that("mesh row labels reject missing, empty, duplicate, and shaped values", {
  labels <- gllvmTMB:::.gllvm_mesh_row_labels
  d <- data.frame(x = 1:3, y = 4:6, id = letters[1:3])
  for (bad in list(
    c("a", NA_character_, "c"), c("a", "", "c"),
    c(1, NA_real_, 3), c(1, NaN, 3), factor(c("a", NA, "c"))
  )) {
    x <- d
    x$id <- bad
    expect_error(labels(x, "id"), "non-missing")
  }
  x <- d
  x$id <- c("a", "a", "c")
  expect_error(labels(x, "id"), "uniquely")
  x$id <- I(matrix(1:6, nrow = 3L))
  expect_error(labels(x, "id"), "one label")
  x$id <- I(list("a", c("b", "c"), "d"))
  expect_error(labels(x, "id"), "one label")
  d$id <- factor(letters[1:3])
  expect_identical(labels(d, "id"), letters[1:3])
  d$id <- 1:3
  expect_identical(labels(d, "id"), as.character(1:3))
})

test_that("mesh scalar and count helpers guard non-finite values and overflow", {
  scalar <- gllvmTMB:::.gllvm_validate_scalar
  count <- gllvmTMB:::.gllvm_validate_count
  for (bad in list(
    NULL, numeric(), c(1, 2), NA_real_, NaN, Inf, -Inf,
    TRUE, "1", list(1)
  )) {
    expect_error(scalar(bad, "cutoff"), "finite number")
    expect_error(count(bad, "n_knots"), "finite number")
  }
  expect_identical(scalar(0L, "cutoff", lower = 0), 0)
  expect_identical(scalar(-1, "convex"), -1)
  expect_error(scalar(-1, "cutoff", lower = 0), "at least")
  expect_error(scalar(0, "n_knots", lower = 0, strict = TRUE), "greater than")
  expect_error(count(0, "n_knots"), "greater than")
  expect_error(count(-1, "n_knots"), "greater than")
  expect_error(count(1.1, "n_knots"), "whole number")
  expect_error(count(.Machine$integer.max + 1, "n_knots"), "maximum R integer")
  expect_identical(count(5, "n_knots"), 5L)
  expect_identical(count(.Machine$integer.max, "n_knots"), .Machine$integer.max)
})

test_that("make_mesh validates active numerical controls before construction", {
  d <- expand.grid(x = 0:2, y = 0:2)
  xy <- c("x", "y")
  never <- function(...) stop("constructor must not run")
  for (bad in list(Inf, -Inf, NaN, NA_real_, numeric(), c(1, 2), "a")) {
    expect_error(
      make_mesh(d, xy, cutoff = bad, fmesher_func = never),
      "cutoff"
    )
    for (method in c("kmeans", "cutoff_search")) {
      expect_error(
        make_mesh(d, xy, type = method, n_knots = bad, fmesher_func = never),
        "n_knots"
      )
    }
    expect_error(
      make_mesh(d, xy, type = "kmeans", n_knots = 3, seed = bad,
                fmesher_func = never),
      "seed"
    )
    expect_error(
      make_mesh(d, xy, cutoff = 0.1, convex = bad, fmesher_func = never),
      "convex"
    )
    expect_error(
      make_mesh(d, xy, cutoff = 0.1, concave = bad, fmesher_func = never),
      "concave"
    )
  }
  expect_error(
    make_mesh(d, xy, type = "kmeans", n_knots = 3, seed = NULL,
              fmesher_func = never),
    "constructor must not run"
  )
  for (bad in c(.Machine$integer.max + 1, -.Machine$integer.max - 1)) {
    expect_error(
      make_mesh(d, xy, type = "kmeans", n_knots = 3, seed = bad,
                fmesher_func = never),
      "representable as an R integer"
    )
  }
  expect_error(
    make_mesh(d, xy, type = "cutoff_search", n_knots = .Machine$integer.max + 1,
              fmesher_func = never),
    "maximum R integer"
  )
  # Zero is a permitted cutoff; seed is unused outside k-means construction.
  expect_error(
    make_mesh(d, xy, cutoff = 0, seed = NA_real_, fmesher_func = never),
    "constructor must not run"
  )
})

test_that("invalid seeds do not alter caller RNG state", {
  d <- expand.grid(x = 0:2, y = 0:2)
  never <- function(...) stop("constructor must not run")
  set.seed(9381)
  before <- .Random.seed
  for (bad in list(NA_real_, Inf, c(1, 2), .Machine$integer.max + 1)) {
    expect_error(
      make_mesh(d, c("x", "y"), type = "kmeans", n_knots = 3, seed = bad,
                fmesher_func = never),
      "seed"
    )
    expect_identical(.Random.seed, before)
  }
})

test_that("k-means restores RNG even when centre selection fails", {
  set.seed(9382)
  before <- .Random.seed
  expect_error(
    gllvmTMB:::.gllvm_kmeans_centres(matrix(1:4, ncol = 2L), 3L, 17)
  )
  expect_identical(.Random.seed, before)
})

test_that("k-means restores the absence of an initial RNG state", {
  check <- function() {
    had_seed <- exists(".Random.seed", envir = .GlobalEnv, inherits = FALSE)
    if (had_seed) {
      old_seed <- get(".Random.seed", envir = .GlobalEnv, inherits = FALSE)
    }
    on.exit({
      if (had_seed) {
        assign(".Random.seed", old_seed, envir = .GlobalEnv)
      } else if (exists(".Random.seed", envir = .GlobalEnv, inherits = FALSE)) {
        rm(".Random.seed", envir = .GlobalEnv)
      }
    }, add = TRUE)
    if (had_seed) rm(".Random.seed", envir = .GlobalEnv)
    loc <- as.matrix(expand.grid(x = 0:2, y = 0:2))
    centres <- gllvmTMB:::.gllvm_kmeans_centres(loc, 2L, 17)
    restored <- !exists(".Random.seed", envir = .GlobalEnv, inherits = FALSE)
    expect_true(restored)
    expect_identical(dim(centres), c(2L, 2L))
  }
  check()
})

test_that("degenerate point patterns fail before mesh construction", {
  never <- function(...) stop("constructor must not run")
  same <- data.frame(x = rep(1, 4), y = rep(2, 4))
  expect_error(
    make_mesh(same, c("x", "y"), type = "kmeans", n_knots = 2,
              fmesher_func = never),
    "at least two distinct"
  )
  for (d in list(
    same, same[1L, , drop = FALSE],
    data.frame(x = 1:4, y = 2 * (1:4)),
    data.frame(x = rep(0, 4), y = 1:4),
    data.frame(x = 1:4, y = rep(0, 4))
  )) {
    expect_error(
      make_mesh(d, c("x", "y"), type = "cutoff_search", n_knots = 3,
                fmesher_func = never),
      "spanning two dimensions"
    )
  }
})

test_that("malformed vertex counts are not accepted as mesh candidates", {
  loc <- as.matrix(expand.grid(x = 0:2, y = 0:2))
  valid <- gllvmTMB:::.gllvm_mesh_candidate_is_valid
  expect_false(valid(NULL, loc))
  expect_false(valid(list(n = 3), loc))
  expect_false(valid(structure(1, class = "fm_mesh_2d"), loc))
  expect_false(gllvmTMB:::.gllvm_valid_mesh_size(list(n = nrow(loc), loc = loc)))
  expect_error(
    gllvmTMB:::.gllvm_new_mesh(loc, c("x", "y"), list(n = nrow(loc), loc = loc)),
    "positive"
  )
  for (bad in list(
    NULL, NA_real_, NaN, Inf, -Inf, 0, -1, 1.5, "3", c(2, 3),
    numeric(), .Machine$integer.max + 1, matrix(3, nrow = 1L)
  )) {
    candidate <- structure(list(n = bad, loc = loc), class = "fm_mesh_2d")
    expect_false(valid(candidate, loc))
    expect_error(
      gllvmTMB:::.gllvm_new_mesh(loc, c("x", "y"), candidate),
      "positive"
    )
  }
})

test_that("cutoff search handles failed and malformed constructors cleanly", {
  d <- expand.grid(x = 0:2, y = 0:2)
  for (constructor in list(
    function(...) NULL,
    function(...) stop("triangulation failed"),
    function(...) structure(list(n = NA_real_), class = "fm_mesh_2d"),
    function(...) structure(list(n = Inf), class = "fm_mesh_2d"),
    function(...) structure(list(n = c(2, 3)), class = "fm_mesh_2d")
  )) {
    expect_error(
      make_mesh(d, c("x", "y"), type = "cutoff_search", n_knots = 4,
                fmesher_func = constructor),
      "Could not construct a valid mesh"
    )
  }
})

test_that("mesh normalization rejects malformed objects without subscript errors", {
  normalize <- gllvmTMB:::.gllvm_normalize_mesh
  expect_error(normalize(NULL), "make_mesh")
  expect_error(normalize(list()), "make_mesh")
  expect_error(normalize(structure(1, class = "gllvmTMBmesh")), "make_mesh")
  expect_error(
    normalize(structure(1, class = "sdmTMBmesh"), warn = FALSE),
    "make_mesh"
  )
  expect_error(
    normalize(structure(list(), class = "gllvmTMBmesh")),
    "missing required"
  )
})

test_that("mesh normalization rejects malformed metadata and underlying meshes", {
  skip_if_not_installed("fmesher")
  normalize <- gllvmTMB:::.gllvm_normalize_mesh
  d <- expand.grid(x = 0:3, y = 0:3)
  native <- make_mesh(d, c("x", "y"), cutoff = 0.1)
  expect_identical(normalize(native), native)
  for (bad in list(
    c("x", "x"), c(NA_character_, "y"), c("", "y"),
    c("x", ""), character()
  )) {
    x <- native
    x$xy_cols <- bad
    expect_error(normalize(x), "xy_cols")
  }
  for (bad in list(
    matrix(numeric(), ncol = 2L), matrix("x", nrow = 2L, ncol = 2L),
    matrix(Inf, nrow = 2L, ncol = 2L), matrix(1, nrow = 2L, ncol = 3L),
    matrix(TRUE, nrow = 2L, ncol = 2L)
  )) {
    x <- native
    x$loc_xy <- bad
    expect_error(normalize(x), "loc_xy")
  }
  x <- native
  x$spde <- 1
  expect_error(normalize(x), "sparse")
  x <- native
  x$spde$g1 <- NULL
  expect_error(normalize(x), "sparse")
  x <- native
  x$mesh$n <- NA_real_
  expect_error(normalize(x), "vertex count")
  x <- native
  x$mesh$n <- native$mesh$n + 1L
  expect_error(normalize(x), "vertex count")
  for (bad in list(
    NULL, 1, list(), list(n = native$mesh$n),
    list(n = native$mesh$n, loc = native$mesh$loc),
    structure(1, class = "fm_mesh_2d"),
    structure(list(n = native$mesh$n), class = "fm_mesh_2d")
  )) {
    x <- native
    x["mesh"] <- list(bad)
    expect_error(normalize(x), "vertex count")
  }
  x <- native
  x$mesh$loc <- x$mesh$loc[-1L, , drop = FALSE]
  expect_error(normalize(x), "vertex count")
  x <- native
  x$mesh$loc[1L, 1L] <- Inf
  expect_error(normalize(x), "vertex count")
})

test_that("labelled meshes preserve repeated locations and reject malformed labels", {
  skip_if_not_installed("fmesher")
  d <- expand.grid(x = 0:3, y = 0:3)
  d <- rbind(d, d[1L, ])
  d$id <- paste0("site-", seq_len(nrow(d)))
  mesh <- make_mesh(d, c("x", "y"), cutoff = 0.1, id_col = "id")
  expect_identical(mesh$id_col, "id")
  expect_identical(mesh$row_labels, d$id)
  expect_equal(nrow(mesh$A_st), nrow(d))
  expect_equal(
    as.numeric(mesh$A_st[1L, ]),
    as.numeric(mesh$A_st[nrow(d), ])
  )
  normalize <- gllvmTMB:::.gllvm_normalize_mesh
  expect_identical(normalize(mesh), mesh)
  for (bad in list(
    NULL, NA_character_, "", c("id", "x")
  )) {
    x <- mesh
    x$id_col <- bad
    expect_error(normalize(x), "Labelled mesh metadata")
  }
  for (bad in list(
    NULL, d$id[-1L], rep("duplicate", nrow(d)),
    replace(d$id, 1L, NA_character_), replace(d$id, 1L, ""),
    matrix(d$id, ncol = 1L)
  )) {
    x <- mesh
    x$row_labels <- bad
    expect_error(normalize(x), "Labelled mesh metadata")
  }
})

test_that("legacy normalization can be silent and preserves native error classes", {
  skip_if_not_installed("fmesher")
  d <- expand.grid(x = 0:3, y = 0:3)
  mesh <- make_mesh(d, c("x", "y"), cutoff = 0.1)
  legacy <- mesh
  class(legacy) <- "sdmTMBmesh"
  legacy$sdm_spatial_id <- seq_len(nrow(d))
  expect_silent(
    normalized <- gllvmTMB:::.gllvm_normalize_mesh(legacy, warn = FALSE)
  )
  expect_s3_class(normalized, "gllvmTMBmesh")
  expect_false(inherits(normalized, "sdmTMBmesh"))
  expect_null(normalized$sdm_spatial_id)
  expect_identical(normalized, mesh)
  expect_s3_class(legacy, "sdmTMBmesh")
  expect_identical(legacy$sdm_spatial_id, seq_len(nrow(d)))

  old <- legacy
  class(old$mesh) <- "inla.mesh"
  converted <- gllvmTMB:::.gllvm_normalize_mesh(old, warn = FALSE)
  expect_s3_class(converted$mesh, "inla.mesh")
  expect_identical(gllvmTMB:::.gllvm_normalize_mesh(converted), converted)
  old$mesh$n <- old$mesh$n + 1L
  expect_error(
    gllvmTMB:::.gllvm_normalize_mesh(old, warn = FALSE),
    "vertex count"
  )
  for (bad in list(NULL, 1, list(), list(n = mesh$mesh$n))) {
    x <- legacy
    x["mesh"] <- list(bad)
    expect_error(
      gllvmTMB:::.gllvm_normalize_mesh(x, warn = FALSE),
      "vertex count"
    )
  }

  x <- mesh
  x$A_st <- as.matrix(x$A_st)
  expect_error(
    gllvmTMB:::.gllvm_normalize_mesh(x),
    class = "gllvmTMB_mesh_a_st_not_sparse"
  )
  x <- mesh
  x$A_st <- x$A_st[-1L, , drop = FALSE]
  expect_error(
    gllvmTMB:::.gllvm_normalize_mesh(x),
    class = "gllvmTMB_mesh_a_st_row_mismatch"
  )
  x <- mesh
  x$A_st@x[[1L]] <- Inf
  expect_error(
    gllvmTMB:::.gllvm_normalize_mesh(x),
    class = "gllvmTMB_mesh_a_st_nonfinite"
  )
  x <- mesh
  x$A_st[1L, ] <- 0
  expect_error(
    gllvmTMB:::.gllvm_normalize_mesh(x),
    class = "gllvmTMB_mesh_locations_outside"
  )
})

test_that("one-column matrix, 1-d array and data frame coordinates are accepted", {
  skip_if_not_installed("fmesher")
  set.seed(1)
  d <- data.frame(x = runif(40), y = runif(40))
  xy <- c("x", "y")
  scaled <- d
  scaled$x <- scale(d$x)
  scaled$y <- scale(d$y)
  plain <- data.frame(x = as.vector(scaled$x), y = as.vector(scaled$y))
  one_d <- d
  one_d$x <- array(d$x)
  nested <- d
  nested$x <- d["x"]
  cases <- list(list(scaled, plain), list(one_d, d), list(nested, d))
  for (case in cases) {
    got <- make_mesh(case[[1L]], xy, cutoff = 0.1)
    want <- make_mesh(case[[2L]], xy, cutoff = 0.1)
    expect_identical(got$loc_xy, want$loc_xy)
    expect_identical(got$A_st, want$A_st)
    expect_identical(got$spde, want$spde)
  }
})

test_that("one-column matrix longitude and latitude are accepted", {
  skip_if_not_installed("sf")
  skip_if(is.na(suppressWarnings(sf::st_crs(4326)$wkt)), "PROJ database unavailable")
  d <- data.frame(longitude = c(-123, -122), latitude = c(49, 50))
  m <- d
  m$longitude <- matrix(d$longitude, dimnames = list(NULL, "lon"))
  m$latitude <- array(d$latitude)
  expect_identical(suppressMessages(get_crs(m)), suppressMessages(get_crs(d)))
  got <- suppressMessages(add_utm_columns(m))
  want <- suppressMessages(add_utm_columns(d))
  expect_identical(got[c("X", "Y")], want[c("X", "Y")])
})

test_that("k-means accepts seed = NULL and other seeds set.seed() reads", {
  skip_if_not_installed("fmesher")
  set.seed(1)
  d <- data.frame(x = runif(40), y = runif(40))
  fit <- function(seed) {
    make_mesh(d, c("x", "y"), type = "kmeans", n_knots = 10, seed = seed)
  }
  unseeded <- fit(NULL)
  expect_s3_class(unseeded, "gllvmTMBmesh")
  expect_identical(nrow(unseeded$loc_centers), 10L)
  expect_identical(fit("7")$loc_centers, fit(7)$loc_centers)
  expect_identical(fit(TRUE)$loc_centers, fit(1)$loc_centers)
})

test_that("shaped scalars, names and labels give the same mesh as plain ones", {
  skip_if_not_installed("fmesher")
  set.seed(1)
  d <- data.frame(x = runif(40), y = runif(40), id = paste0("s", 1:40))
  xy <- c("x", "y")
  plain <- make_mesh(d, xy, cutoff = 0.1, id_col = "id")
  same <- function(got) {
    expect_identical(got$A_st, plain$A_st)
    expect_identical(got$row_labels, plain$row_labels)
  }
  same(make_mesh(d, xy, cutoff = matrix(0.1), id_col = "id"))
  same(make_mesh(d, array(xy), cutoff = array(0.1), id_col = array("id")))
  same(make_mesh(d, matrix(xy, nrow = 1L), cutoff = 0.1, id_col = "id"))
  for (labels in list(matrix(d$id), array(d$id), I(as.list(d$id)))) {
    x <- d
    x$id <- labels
    same(make_mesh(x, xy, cutoff = 0.1, id_col = "id"))
  }
  expect_identical(
    make_mesh(d, xy, type = "kmeans", n_knots = array(10))$loc_centers,
    make_mesh(d, xy, type = "kmeans", n_knots = 10)$loc_centers
  )
  ll <- data.frame(longitude = c(-123, -122), latitude = c(49, 50))
  expect_identical(
    suppressMessages(get_crs(ll, array(c("longitude", "latitude")))),
    32610
  )
})

test_that("units coordinate columns give the same mesh as plain numbers", {
  skip_if_not_installed("fmesher")
  skip_if_not_installed("units")
  set.seed(1)
  d <- data.frame(x = runif(40), y = runif(40))
  u <- d
  u$x <- units::set_units(d$x, "km", mode = "standard")
  u$y <- units::set_units(d$y, "km", mode = "standard")
  got <- make_mesh(u, c("x", "y"), cutoff = 0.1)
  want <- make_mesh(d, c("x", "y"), cutoff = 0.1)
  expect_identical(got$loc_xy, want$loc_xy)
  expect_identical(got$A_st, want$A_st)
})

test_that("an integer cutoff is applied like the same number", {
  skip_if_not_installed("fmesher")
  set.seed(1)
  d <- data.frame(x = runif(60, 0, 100), y = runif(60, 0, 100))
  got <- make_mesh(d, c("x", "y"), cutoff = 10L)
  want <- make_mesh(d, c("x", "y"), cutoff = 10)
  expect_identical(got$mesh$n, want$mesh$n)
  expect_identical(got$A_st, want$A_st)
})
