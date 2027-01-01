# Run from the package root.
library(TMB)
pilot_dir <- tempfile("tab-cover-numerics-")
dir.create(pilot_dir)
copied <- file.copy(c("dev/tab-cover/tab_pilot.cpp", "src/gllvmTMB_tab.h"),
                    pilot_dir)
stopifnot(all(copied))
setwd(pilot_dir)
compile("tab_pilot.cpp", flags = "-O1 -g0", framework = "TMBad")
dyn.load(dynlib("tab_pilot"))
grid <- expand.grid(a = c(0.2, 0.8, 3, 25, 200), b = c(0.2, 1, 8, 200))
for (delta in c(0.001, 0.05, 0.25, 0.49)) {
  near_mean <- expand.grid(total = c(1000, 5000, 10000),
                           mean = c(delta, 1 - delta,
                                    delta * 0.99, 1 - delta * 0.99))
  checks <- rbind(grid, data.frame(a = near_mean$total * near_mean$mean,
                                  b = near_mean$total * (1 - near_mean$mean)))
  for (y in c(0, 1)) {
    obj <- MakeADFun(list(delta = delta, y = y), list(shape = c(0, 0)),
                     DLL = "tab_pilot", silent = TRUE)
    reference <- function(p) {
      s <- exp(p)
      if (y == 1) s <- rev(s)
      -pbeta(delta, s[1], s[2], log.p = TRUE)
    }
    for (i in seq_len(nrow(checks))) {
      p <- log(as.numeric(checks[i, ]))
      target <- reference(p)
      h <- 1e-5
      gradient <- vapply(1:2, function(j) {
        step <- diag(2)[, j] * h
        (reference(p + step) - reference(p - step)) / (2 * h)
      }, numeric(1))
      stopifnot(abs(obj$fn(p) - target) <= 1e-7 * (1 + abs(target)))
      stopifnot(all(abs(obj$gr(p) - gradient) <= 1e-4 * (1 + abs(gradient))))
      stopifnot(all(is.finite(obj$he(p))))
    }
  }
}
set.seed(671)
y <- rbeta(1000, 1.25, 1.5)
y[y < 0.1] <- 0
y[y > 0.9] <- 1
stopifnot(any(y == 0), any(y == 1))
obj <- MakeADFun(list(delta = 0.1, y = y), list(shape = c(0, 0)),
                 DLL = "tab_pilot", silent = TRUE)
fit <- nlminb(obj$par, obj$fn, obj$gr)
print(exp(fit$par))
stopifnot(fit$convergence == 0L, max(abs(obj$gr(fit$par))) < 1e-3)
cat("TAB_NUMERICAL_PILOT_PASS\n")
