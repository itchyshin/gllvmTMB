# Cell kernels for the generic nested AGHQ engine.
# Each kernel: ll, d1 = dll/deta, d2 = d2ll/deta2, optional daux = dll/dlog(phi).
# All are vectorised over y and eta (same length); aux$size / aux$phi are
# scalar or same-length vectors.

.log1pexp <- function(x) ifelse(x > 0, x + log1p(exp(-x)), log1p(exp(x)))

aghq_kernels <- list()

# ---- poisson_log -----------------------------------------------------------
# ll = y*eta - exp(eta) - lgamma(y+1).  d2 = -exp(eta) < 0: CONCAVE.
aghq_kernels$poisson_log <- list(
  name = "poisson_log",
  ll = function(y, eta, aux) y * eta - exp(eta) - lgamma(y + 1),
  d1 = function(y, eta, aux) y - exp(eta),
  d2 = function(y, eta, aux) -exp(eta) + 0 * y,
  daux = NULL, concave = TRUE, aux_names = character(0)
)

# ---- binomial, three links -------------------------------------------------
# ll = lchoose(n,y) + y*log p + (n-y)*log(1-p).  With log p and log(1-p) both
# concave in eta for logit, probit, cloglog (log-concave inverse links and
# log-concave complements), ll is a nonnegative combination: CONCAVE.
aghq_kernels$binomial_logit <- list(
  name = "binomial_logit",
  ll = function(y, eta, aux) lchoose(aux$size, y) + y * eta - aux$size * .log1pexp(eta),
  d1 = function(y, eta, aux) y - aux$size * plogis(eta),
  d2 = function(y, eta, aux) { p <- plogis(eta); -aux$size * p * plogis(-eta) },
  daux = NULL, concave = TRUE, aux_names = "size"
)

# Probit: hazards r1 = phi/Phi(eta), r2 = phi/Phi(-eta), via log-scale tails.
# log Phi is log-concave (Mills ratio), so CONCAVE.
.probit_r <- function(eta) {
  lz <- dnorm(eta, log = TRUE)
  list(lp = pnorm(eta, log.p = TRUE), lq = pnorm(-eta, log.p = TRUE),
       r1 = exp(lz - pnorm(eta, log.p = TRUE)), r2 = exp(lz - pnorm(-eta, log.p = TRUE)))
}
aghq_kernels$binomial_probit <- list(
  name = "binomial_probit",
  ll = function(y, eta, aux) {
    r <- .probit_r(eta); n <- aux$size
    lchoose(n, y) + ifelse(y == 0, 0, y * r$lp) + ifelse(n - y == 0, 0, (n - y) * r$lq)
  },
  d1 = function(y, eta, aux) { r <- .probit_r(eta); y * r$r1 - (aux$size - y) * r$r2 },
  d2 = function(y, eta, aux) {
    r <- .probit_r(eta)
    -y * r$r1 * (eta + r$r1) - (aux$size - y) * r$r2 * (r$r2 - eta)
  },
  daux = NULL, concave = TRUE, aux_names = "size"
)

# Cloglog: p = 1 - exp(-t), t = exp(eta); log p = log(-expm1(-t)), log q = -t.
# g = dlog p/deta = t e^-t / (1-e^-t); g' = g*(1 - t/(1-e^-t)) <= 0.  CONCAVE.
.cll_g <- function(eta) {
  t <- exp(eta)
  g <- t * exp(-t) / (-expm1(-t))
  h <- ifelse(t < 1e-6, -t / 2 + t^2 / 12, 1 - t / (-expm1(-t)))  # 1 - t/(1-e^-t)
  list(t = t, g = g, gp = g * h, lp = log(-expm1(-t)))
}
aghq_kernels$binomial_cloglog <- list(
  name = "binomial_cloglog",
  ll = function(y, eta, aux) {
    k <- .cll_g(eta); n <- aux$size
    lchoose(n, y) + ifelse(y == 0, 0, y * k$lp) - (n - y) * k$t
  },
  d1 = function(y, eta, aux) { k <- .cll_g(eta); y * k$g - (aux$size - y) * k$t },
  d2 = function(y, eta, aux) { k <- .cll_g(eta); y * k$gp - (aux$size - y) * k$t },
  daux = NULL, concave = TRUE, aux_names = "size"
)

# ---- nbinom2_log -----------------------------------------------------------
# mu = e^eta, var = mu + mu^2/phi.  Let w = mu/(mu+phi) = plogis(eta - log phi).
# d1 = y - (y+phi) w; d2 = -(y+phi) w (1-w) < 0 for fixed phi: CONCAVE in eta.
.nb_lpm <- function(eta, lphi) pmax(lphi, eta) + log1p(exp(-abs(lphi - eta)))
aghq_kernels$nbinom2_log <- list(
  name = "nbinom2_log",
  ll = function(y, eta, aux) {
    phi <- aux$phi; lphi <- log(phi); lpm <- .nb_lpm(eta, lphi)
    lgamma(y + phi) - lgamma(phi) - lgamma(y + 1) + phi * (lphi - lpm) + y * (eta - lpm)
  },
  d1 = function(y, eta, aux) y - (y + aux$phi) * plogis(eta - log(aux$phi)),
  d2 = function(y, eta, aux) {
    z <- eta - log(aux$phi); -(y + aux$phi) * plogis(z) * plogis(-z)
  },
  daux = function(y, eta, aux) {
    phi <- aux$phi; lphi <- log(phi); lpm <- .nb_lpm(eta, lphi)
    phi * (digamma(y + phi) - digamma(phi) + lphi - lpm + 1 - (phi + y) * exp(-lpm))
  },
  concave = TRUE, aux_names = "phi"
)

# ---- gamma_log -------------------------------------------------------------
# shape a = phi, mean mu = e^eta, rate a/mu.
# ll = a log a - lgamma(a) + (a-1) log y - a*eta - a*y*e^-eta.
# d2 = -a*y*e^-eta < 0 for y > 0: CONCAVE.
aghq_kernels$gamma_log <- list(
  name = "gamma_log",
  ll = function(y, eta, aux) {
    a <- aux$phi
    a * log(a) - lgamma(a) + (a - 1) * log(y) - a * eta - a * y * exp(-eta)
  },
  d1 = function(y, eta, aux) aux$phi * (y * exp(-eta) - 1),
  d2 = function(y, eta, aux) -aux$phi * y * exp(-eta),
  daux = function(y, eta, aux) {
    a <- aux$phi
    a * (log(a) + 1 - digamma(a) + log(y) - eta - y * exp(-eta))
  },
  concave = TRUE, aux_names = "phi"
)

# ---- validator -------------------------------------------------------------
# Central difference with one Richardson step (h, h/2): error ~ h^4.
.rich <- function(f, x, h = 1e-5) {
  D <- function(s) (f(x + s) - f(x - s)) / (2 * s)
  (4 * D(h / 2) - D(h)) / 3
}
.rel <- function(a, b) abs(a - b) / pmax(1, abs(b))

aghq_kernel_check <- function(kernel, y, eta, aux, tol = 1e-6) {
  k <- kernel
  ref1 <- .rich(function(e) k$ll(y, e, aux), eta)
  ref2 <- .rich(function(e) k$d1(y, e, aux), eta)
  a1 <- k$d1(y, eta, aux); a2 <- k$d2(y, eta, aux)
  mx <- function(v) if (all(is.finite(v))) max(v) else Inf
  q <- c(d1_vs_ll = mx(.rel(a1, ref1)), d2_vs_d1 = mx(.rel(a2, ref2)))
  if (!is.null(k$daux)) {
    lphi <- log(aux$phi)
    refa <- .rich(function(lp) { au <- aux; au$phi <- exp(lp); k$ll(y, eta, au) }, lphi)
    q <- c(q, daux_vs_ll = mx(.rel(k$daux(y, eta, aux), refa)))
  }
  max_d2 <- max(a2)
  fin <- all(is.finite(k$ll(y, eta, aux))) && all(is.finite(a1)) && all(is.finite(a2))
  ok <- fin && all(q <= tol) && (!isTRUE(k$concave) || max_d2 <= 1e-10)
  list(ok = ok,
       errors = data.frame(quantity = c(names(q), "max_d2"), value = c(unname(q), max_d2)),
       max_d2 = max_d2)
}
