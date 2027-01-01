set -e
D=$HOME/lanes/aireml-2172; mkdir -p $D/lib; cd $D
[ -d gllvmTMB ] || git clone -q --depth 1 https://github.com/itchyshin/gllvmTMB.git gllvmTMB
git -C gllvmTMB log --oneline -1
export R_LIBS=$D/lib OMP_NUM_THREADS=1 OPENBLAS_NUM_THREADS=1
MAKEFLAGS=-j8 R CMD INSTALL --no-docs --library=$D/lib gllvmTMB > install.log 2>&1; tail -2 install.log
cat > smoke.R <<'R'
library(gllvmTMB, lib.loc = file.path(Sys.getenv("HOME"), "lanes/aireml-2172/lib"))
set.seed(1); p <- 5; n <- 200
L <- matrix(rnorm(2 * p, 0, .6), p); u <- matrix(rnorm(2 * n), 2)
x <- matrix(rnorm(p * n), p); y <- L %*% u + 0.3 * x + rnorm(p * n)
d <- data.frame(y = c(y), x = c(x), trait = factor(rep(paste0("t", sprintf("%02d", 1:p)), n)),
                unit = factor(rep(sprintf("u%03d", 1:n), each = p)))
print(system.time(f <- gllvmTMB(y ~ 0 + trait + x + latent(0 + trait | unit, d = 2, unique = FALSE),
        data = d, trait = "trait", unit = "unit", REML = TRUE)))
print(names(f)); print(f$opt$par); print(f$opt[c("objective", "iterations", "evaluations", "convergence")])
o <- f$tmb_obj; print(o$par); print(names(o)); print(table(names(o$env$last.par)))
print(str(f$control, max.level = 1))
R
Rscript smoke.R 2>&1 | cut -c1-200
