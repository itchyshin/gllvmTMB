## Fixed-parameter checks of R/aghq-nested.R without installing the package:
## rank 1 against the shipped objective, ranks 1 to 3 against fixed-grid
## integration (tiny-fixture sizes), zero limits, chunking, and the gradient.
here <- dirname(sub("^--file=", "", grep("^--file=", commandArgs(FALSE), value = TRUE)[1L]))
root <- normalizePath(file.path(here, "..", ".."))
env <- new.env()
for (f in c("rank2-poisson-functions.R")) source(file.path(here, f))
source(file.path(root, "R/aghq-nested.R"))
source(file.path(root, "R/aghq-poisson-unique.R"))
source(file.path(root, "R/aghq-control.R"))
fm <- readLines(file.path(root, "R/fit-multi.R"))
grab <- function(name) {
  i <- grep(paste0("^", gsub(".", "\\.", name, fixed = TRUE), " <- function"), fm)[1L]
  j <- i + which(fm[-seq_len(i)] == "}")[1L]
  eval(parse(text = fm[i:j]), globalenv())
}
grab(".gllvmTMB_gh_normal"); grab(".gllvmTMB_aghq_grid")
if (!exists("%||%")) `%||%` <- function(a, b) if (is.null(a)) b else a

make <- function(seed, n, p, d, family = "poisson_log", zero = FALSE) {
  set.seed(seed)
  Lam <- matrix(runif(p * d, 0.2, 0.7) * sample(c(-1, 1), p * d, TRUE), p, d)
  Lam[upper.tri(Lam)] <- 0
  sd <- if (zero) rep(0, p) else runif(p, 0.2, 0.7)
  beta <- if (family == "poisson_log") runif(p, 0, 1.5) else runif(p, -0.7, 0.7)
  eta <- rep(beta, each = n) + matrix(rnorm(n * d), n) %*% t(Lam) + matrix(rnorm(n * p), n) * rep(sd, each = n)
  size <- matrix(if (family == "poisson_log") 1 else 10, n, p)
  Y <- if (family == "poisson_log") matrix(rpois(n * p, exp(eta)), n) else
    matrix(rbinom(n * p, 10, plogis(eta)), n)
  s <- rep(seq_len(n), p); t <- rep(seq_len(p), each = n)
  o <- sample(n * p)                                 # row order must not matter
  data <- list(n_sites = n, n_traits = p, site_id = s[o] - 1L, trait_id = t[o] - 1L,
               y = as.vector(Y)[o], n_trials = as.vector(size)[o],
               offset_vec = numeric(n * p), X_fix = outer(t, seq_len(p), `==`)[o, ] + 0)
  slot <- rbind(cbind(seq_len(d), seq_len(d)), which(row(Lam) > col(Lam), arr.ind = TRUE))
  par <- c(beta, Lam[slot], sd)
  names(par) <- rep(c("b_fix", "theta_rr_B", "theta_diag_B"), c(p, nrow(slot), p))
  list(data = data, par = par, Y = Y, beta = beta, Lam = Lam, sd = sd, size = size)
}
## Reference: fixed Gauss-Legendre in u and z; no modes, no Hermite nodes.
reference <- function(m, no, ni = 161L, B = 7, Bu = 8, logit = FALSE) {
  d <- ncol(m$Lam); go <- gl(no, -B, B); gi <- gl(ni, -Bu, Bu)
  ix <- as.matrix(expand.grid(rep(list(seq_len(no)), d)))
  Z <- matrix(go$x[ix], ncol = d); keep <- rowSums(Z^2) < B^2
  lw <- (rowSums(matrix(log(go$w[ix]), ncol = d)) + rowSums(dnorm(Z, log = TRUE)))[keep]
  Z <- Z[keep, , drop = FALSE]
  dens <- function(y, eta, size) if (logit) dbinom(y, size, plogis(eta), log = TRUE) else dpois(y, exp(eta), log = TRUE)
  tot <- 0
  for (i in seq_len(nrow(m$Y))) {
    v <- lw
    for (j in seq_along(m$sd)) {
      e <- m$beta[j] + drop(Z %*% m$Lam[j, ])
      ## g depends on z through e only: tabulate on the grid of unique values.
      LM <- outer(e, m$sd[j] * gi$x, `+`)
      v <- v + lse_rows(matrix(dens(m$Y[i, j], LM, m$size[i, j]), nrow(LM)) +
                          rep(log(gi$w) + dnorm(gi$x, log = TRUE), each = length(e)))
    }
    mx <- max(v); tot <- tot + mx + log(sum(exp(v - mx)))
  }
  -tot
}
ok <- TRUE
say <- function(label, value, bound) {
  pass <- is.finite(value) && value < bound; ok <<- ok && pass
  cat(sprintf("%-58s %.3e  (< %.0e) %s\n", label, value, bound, if (pass) "ok" else "FAIL"))
}
K <- .aghq_nested_kernels
prob <- function(m, k, kern = "poisson_log")
  .aghq_nested_problem(m$data, names(m$par), ncol(m$Lam), k, c(K[[kern]], name = kern))

m <- make(1, 30, 4, 1)
ship <- .aghq_poisson_unique_objective(m$data, m$par, .gllvmTMB_aghq_grid(1L, 25L))
lp <- m$par; i <- names(lp) == "theta_diag_B"; lp[i] <- log(lp[i])
say("rank 1 = shipped rank-one objective (k = 25)", abs(prob(m, 25L)$evaluate(m$par)$value - ship(lp)), 1e-8)
for (s in 1:3) { m <- make(10 + s, 6, 5, 2); say(sprintf("rank 2 vs fixed grid, k = 15, seed %d", s), abs(prob(m, 15L)$evaluate(m$par)$value - reference(m, 91L)), 1e-6) }
m <- make(21, 3, 6, 3); say("rank 3 vs fixed grid, k = 15", abs(prob(m, 15L)$evaluate(m$par)$value - reference(m, 41L, 101L, 6.5, 7)), 1e-5)
m <- make(31, 6, 5, 2, "binomial_logit"); say("binomial rank 2 vs fixed grid, k = 15", abs(prob(m, 15L, "binomial_logit")$evaluate(m$par)$value - reference(m, 91L, logit = TRUE)), 1e-6)
m <- make(41, 6, 5, 2, zero = TRUE); say("zero unique SD, rank 2, k = 15", abs(prob(m, 15L)$evaluate(m$par)$value - reference(m, 91L)), 1e-6)
m <- make(51, 20, 5, 2); a <- m$par; a[names(a) == "theta_rr_B"][c(2, 6:8)] <- 0
q <- a[names(a) == "theta_rr_B"]
m1 <- m; m1$Lam <- matrix(c(q[1], q[3:5 + 0], NA), ncol = 1)  # placeholder, replaced below
Lam <- matrix(0, 5, 2); sl <- prob(m, 9L)$slot; Lam[sl] <- m$par[names(m$par) == "theta_rr_B"]; Lam[, 2] <- 0
two <- m$par; two[names(two) == "theta_rr_B"] <- Lam[sl]
one <- c(m$par[names(m$par) == "b_fix"], setNames(Lam[, 1], rep("theta_rr_B", 5)), m$par[names(m$par) == "theta_diag_B"])
m1$Lam <- Lam[, 1, drop = FALSE]; m1$par <- one
say("rank 2 with a zero column = rank 1", abs(prob(m, 15L)$evaluate(two)$value - prob(m1, 15L)$evaluate(one)$value), 1e-8)
old <- nested(m$Y, m$beta, m$Lam, m$sd, 9, 9, grad = TRUE)
new <- prob(m, 9L)$evaluate(m$par, TRUE)
say("same value as the prototype", abs(new$value + old$loglik), 1e-8)
say("same gradient as the prototype", max(abs(new$gradient + c(old$grad$beta, old$grad$Lam[sl], old$grad$sd))), 1e-6)
say("moment gradient vs central difference, k = 15", max(abs(prob(m, 15L)$evaluate(m$par, TRUE)$gradient - .aghq_nested_central(prob(m, 15L), m$par))), 1e-4)
big <- make(61, 700, 5, 2); P <- prob(big, 9L)
cat("200 x 5, k = 9 value+gradient s:", system.time(prob(make(62, 200, 5, 2), 9L)$evaluate(make(62, 200, 5, 2)$par, TRUE))[[3L]], "\n")
half <- lapply(list(1:350, 351:700), function(ii) { b <- big; r <- b$data$site_id + 1L; z <- r %in% ii
  b$data[c("y","site_id","trait_id","n_trials","offset_vec")] <- lapply(b$data[c("y","site_id","trait_id","n_trials","offset_vec")], `[`, z)
  b$data$X_fix <- b$data$X_fix[z, ]; b$data$site_id <- match(r[z], ii) - 1L; b$data$n_sites <- 350L; prob(b, 9L)$evaluate(big$par)$value })
say("chunked panel = sum of its halves", abs(P$evaluate(big$par)$value - sum(unlist(half))), 1e-8)
ext <- make(71, 4, 5, 2); ext$data$y[1:3] <- c(0, 400, 3000)
say("extreme counts give a finite value", if (is.finite(prob(ext, 9L)$evaluate(ext$par)$value)) 0 else 1, 0.5)
cat(if (ok) "ENGINE PASS\n" else "ENGINE FAIL\n"); if (!ok) quit(status = 1L)
