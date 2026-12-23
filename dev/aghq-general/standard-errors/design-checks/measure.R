source("setup.R"); a <- commandArgs(TRUE); n <- as.integer(a[1]); rep <- as.integer(a[2]); r30 <- a[3]=="r30"; multi <- a[4]=="7"
p <- 8L; d <- 2L; set.seed(9900000L+1000L*(n/100L)+rep)
beta <- c(0.8, runif(p-1L,-1,0.8)); L <- matrix(runif(p*d,.3,.9)*sample(c(-1,1),p*d,TRUE),p); L[1,2] <- 0; sd <- runif(p,.2,.6)
Y <- matrix(rpois(n*p, exp(rep(beta,each=n)+tcrossprod(matrix(rnorm(n*d),n),L)+matrix(rnorm(n*p),n)*rep(sd,each=n))),n)
gone <- as.vector(matrix(runif(n*p),n)) < (if (r30) .3 else 0)
tr <- rep(1:p,each=n); keep <- which(!gone)
D <- list(n_sites=n,n_traits=p,site_id=rep(1:n,p)[keep]-1L,trait_id=tr[keep]-1L,y=as.vector(Y)[keep],n_trials=rep(1,length(keep)),offset_vec=numeric(length(keep)),X_fix=outer(tr[keep],1:p,`==`)+0,is_y_observed=rep(1L,length(keep)))
nm <- rep(c("b_fix","theta_rr_B","theta_diag_B"),c(p,p*d-1L,p)); K <- .aghq_nested_kernel_for(2L,0L)
slot <- rbind(cbind(1:d,1:d), which(row(L)>col(L),arr.ind=TRUE))
warm <- c(beta,L[slot],log(sd)) + rnorm(length(nm),0,.1); names(warm) <- nm
tf <- cpu(f <- .aghq_nested_fit(D,list(par=warm),d,9L,K,list(aghq_multistart=multi)))
P <- .aghq_nested_problem(D,nm,d,9L,K); th <- unname(f$opt$par); th[P$diagonal] <- exp(th[P$diagonal])
tv <- cpu(for(i in 1:3) P$evaluate(th))/3; tg <- cpu(for(i in 1:3) P$evaluate(th,TRUE))/3
free <- setdiff(seq_along(th), P$diagonal[th[P$diagonal]<1e-4])
hess <- function(P,h) { H <- vapply(free,function(i){x<-y<-th;x[i]<-x[i]+h;y[i]<-y[i]-h;((P$evaluate(x,TRUE)$gradient-P$evaluate(y,TRUE)$gradient)/(2*h))[free]},numeric(length(free))); asy <<- max(abs(H-t(H)))/max(abs(H)); (H+t(H))/2 }
pr <- which(lower.tri(diag(p)),arr.ind=TRUE)
g <- function(th){Lm<-matrix(0,p,d);Lm[slot]<-th[P$loading];C<-tcrossprod(Lm);S<-C+diag(th[P$diagonal]^2);c(th[P$fixed],log(diag(S)),atanh(cov2cor(S)[pr]),qlogis(pmin(diag(C)/diag(S),1-1e-12)))}
J <- vapply(free,function(i){x<-y<-th;x[i]<-x[i]+1e-5;y[i]<-y[i]-1e-5;(g(x)-g(y))/2e-5},numeric(length(g(th))))
se <- function(H) sqrt(rowSums((J%*%solve(H))*J)); ok <- is.finite(rowSums(J)) & c(rep(TRUE,2*p+nrow(pr)), th[P$diagonal]>=1e-4)
tH <- cpu(H3 <- hess(P,1e-3)); a3 <- asy; s3 <- se(H3)
H2 <- hess(P,1e-2); H4 <- hess(P,1e-4); P15 <- .aghq_nested_problem(D,nm,d,15L,K); H15 <- hess(P15,1e-3)
rel <- function(H) max(abs(se(H)/s3-1)[ok])
ev <- eigen(H3,symmetric=TRUE); f0 <- P$evaluate(th)$value; step <- .1
curv <- vapply(seq_along(free),function(i){v<-numeric(length(th));v[free]<-ev$vectors[,i]/sqrt(ev$values[i]);vapply(c(.1,.03),function(s)(P$evaluate(th+s*v)$value+P$evaluate(th-s*v)$value-2*f0)/s^2,0)},numeric(2))
cat(sprintf("RESULT n=%d rep=%d arm=%s starts=%s conv=%s agree=%s spread=%.2g fit_cpu=%.1f value=%.3f grad=%.3f hess_cpu=%.1f ratio=%.3f npar=%d nfree=%d asym=%.1e cond=%.0f relSE_h1e-2=%.1e relSE_h1e-4=%.1e relSE_k15=%.1e objcurv_s.1=%.4f..%.4f objcurv_s.03=%.4f..%.4f\n",
 n,rep,a[3],a[4],f$info$converged,f$info$starts_agree,f$info$start_spread,tf,tv,tg,tH,tH/tf,length(th),length(free),a3,max(ev$values)/min(ev$values),rel(H2),rel(H4),rel(H15),min(curv[1,]),max(curv[1,]),min(curv[2,]),max(curv[2,])))
cat("SDs",round(th[P$diagonal],4),"\nSE ranges int",round(range(s3[1:p]),3)," logvar",round(range(s3[p+1:p]),3)," z",round(range(s3[2*p+1:nrow(pr)]),3)," logit c2",round(range(s3[ok][-(1:(2*p+nrow(pr)))]),3),"\n")
