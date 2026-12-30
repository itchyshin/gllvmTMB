a <- commandArgs(TRUE); suppressMessages(library(gllvmTMB, lib.loc="lib3")); p <- as.integer(a[1]); n <- as.integer(a[2]); reml <- a[3]=="REML"; shared <- a[4]=="shared"
set.seed(p); K <- 2; y <- matrix(rnorm(K*p,0,.6),p)%*%matrix(rnorm(K*n),K)+runif(p,.5,1.5)*matrix(rnorm(p*n),p)
d <- data.frame(y=c(y),trait=factor(rep(1:p,n)),unit=factor(rep(1:n,each=p)))
f1 <- if (shared) y~1+latent(0+trait|unit,d=2) else y~0+trait+latent(0+trait|unit,d=2)
for (e in c(TRUE,FALSE)) { t <- system.time(f <- suppressMessages(suppressWarnings(gllvmTMB(f1,data=d,trait="trait",unit="unit",REML=reml,control=gllvmTMBcontrol(se=FALSE,n_init=1L,svd_start=FALSE,gaussian_hessian=e)))))[[3]]
cat("BIG",a,e,round(t,1),sprintf("%.6f",f$opt$objective),f$opt$convergence,f$opt$iterations,format(f$opt$gaussian_hessian),"\n") }
