## Rank one, 6 traits, count about 0.3 (cell 5 style), true values new per dataset. One start. How often is an SD in (1e-4, 0.05), and does the SE jump?
source("setup.R"); a <- commandArgs(TRUE); reps <- as.integer(a[1]):as.integer(a[2]); p<-6L;d<-1L;n<-200L;out<-NULL; pr <- which(lower.tri(diag(p)),arr.ind=TRUE)
nm <- rep(c("b_fix","theta_rr_B","theta_diag_B"),c(p,p,p)); K <- .aghq_nested_kernel_for(2L,0L); t0<-proc.time()[[3]]
for (r in reps) { if (proc.time()[[3]]-t0>600) break; set.seed(7700000L+r); beta<-runif(p,-1.2,.3);L<-matrix(runif(p,.35,.8),p);sd<-runif(p,.0,.6)
 Y<-matrix(rpois(n*p,exp(rep(beta,each=n)+tcrossprod(rnorm(n),L)+matrix(rnorm(n*p),n)*rep(sd,each=n))),n); tr<-rep(1:p,each=n)
 D<-list(n_sites=n,n_traits=p,site_id=rep(1:n,p)-1L,trait_id=tr-1L,y=as.vector(Y),n_trials=rep(1,n*p),offset_vec=numeric(n*p),X_fix=outer(tr,1:p,`==`)+0)
 w<-c(beta,L,log(pmax(sd,.1)));names(w)<-nm; f<-.aghq_nested_fit(D,list(par=w),d,9L,K,list(aghq_multistart=FALSE)); if(is.null(f)) {cat("fail",r,"\n");next}
 P<-.aghq_nested_problem(D,nm,d,9L,K);th<-unname(f$opt$par);th[P$diagonal]<-exp(th[P$diagonal]); s<-th[P$diagonal]
 S0<-tcrossprod(L)+diag(sd^2); true<-c(beta,log(diag(S0)),atanh(cov2cor(S0)[pr]))
 g<-function(th){C<-tcrossprod(th[P$loading]);S<-C+diag(th[P$diagonal]^2);c(th[P$fixed],log(diag(S)),atanh(pmin(pmax(cov2cor(S)[pr],-1+1e-12),1-1e-12)))}
 ses<-function(cut){free<-setdiff(seq_along(th),P$diagonal[s<cut]);H<-vapply(free,function(i){h<-1e-3;if(th[i]>0&&i%in%P$diagonal) h<-min(1e-3,s[i-2*p]/10);x<-y<-th;x[i]<-x[i]+h;y[i]<-y[i]-h;((P$evaluate(x,TRUE)$gradient-P$evaluate(y,TRUE)$gradient)/(2*h))[free]},numeric(length(free)));H<-(H+t(H))/2
  J<-vapply(free,function(i){h<-1e-6;x<-y<-th;x[i]<-x[i]+h;y[i]<-y[i]-h;(g(x)-g(y))/(2*h)},numeric(length(true)));V<-tryCatch(solve(H),error=function(e)NULL);if(is.null(V)||min(eigen(H,TRUE,TRUE)$values)<=0)return(rep(NA,length(true)));sqrt(pmax(rowSums((J%*%V)*J),0))}
 se<-ses(1e-4); se5<-if(any(s>=1e-4&s<.05)) ses(.05) else se
 nz<-(s[pr[,1]]<1e-4)+(s[pr[,2]]<1e-4); small<-(s[pr[,1]]<.05)+(s[pr[,2]]<.05)
 out<-rbind(out,data.frame(rep=r,conv=f$info$converged,what=rep(c("int","lv","z"),c(p,p,nrow(pr))),i=seq_along(true),est=g(th),se,se5,true,sd=c(s,s,rep(NA,nrow(pr))),truesd=c(sd,sd,rep(NA,nrow(pr))),nz=c(rep(NA,2*p),nz),small=c(rep(NA,2*p),small)))
 saveRDS(out,sprintf("near-%s.rds",a[1])) }
