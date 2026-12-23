## The two kernels R/aghq-nested.R ships: value against dpois/dbinom, slopes
## against central differences, and a broken copy of each that must fail.
here <- dirname(sub("^--file=", "", grep("^--file=", commandArgs(FALSE), value = TRUE)[1L]))
source(file.path(here, "..", "..", "R", "aghq-nested.R"))
rel <- function(a, b) max(abs(a - b) / pmax(1, abs(b)))
check <- function(k, poisson) {
  g <- if (poisson) expand.grid(eta = seq(-9, 6, .5), y = c(0, 1, 3, 17, 60), size = 1) else
    subset(expand.grid(eta = seq(-9, 9, .5), size = c(2, 4, 10, 40), y = c(0, 1, 2, 5, 40)), y <= size)
  f <- function(e) k$base(g$y, g$size) + k$core(g$y, e, g$size); h <- 1e-5; mid <- abs(g$eta) <= 5
  ref <- if (poisson) dpois(g$y, exp(g$eta), log = TRUE) else dbinom(g$y, g$size, plogis(g$eta), log = TRUE)
  c(value = rel(f(g$eta)[mid], ref[mid]),
    d1 = rel(k$d1(g$y, g$eta, g$size), (f(g$eta + h) - f(g$eta - h)) / (2 * h)),
    d2 = rel(k$d2(g$y, g$eta, g$size), (k$d1(g$y, g$eta + h, g$size) - k$d1(g$y, g$eta - h, g$size)) / (2 * h)))
}
K <- .aghq_nested_kernels; stopifnot(setequal(names(K), c("poisson_log", "binomial_logit")))
good <- rbind(poisson = check(K$poisson_log, TRUE), binomial = check(K$binomial_logit, FALSE)); print(good, digits = 3)
b1 <- K$poisson_log; b1$d1 <- function(y, eta, size) y + exp(eta)
b2 <- K$binomial_logit; b2$d2 <- function(y, eta, size) -size * plogis(eta)
broken <- c(max(check(b1, TRUE)), max(check(b2, FALSE))); cat("broken copies, largest error:", broken, "\n")
if (all(good < 1e-6) && all(broken > 1e-3)) cat("PACKAGE KERNELS PASS\n") else { cat("PACKAGE KERNELS FAIL\n"); quit(status = 1L) }
