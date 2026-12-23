source("setup.R");p<-8L;d<-2L;K<-.aghq_nested_kernel_for(2L,0L);nm<-rep(c("b_fix","theta_rr_B","theta_diag_B"),c(p,15,p))
for(n in c(100L,300L,800L)){set.seed(1);L<-matrix(.5,p,2);L[1,2]<-0;L[seq(2,8,2),2]<- -.5;Y<-matrix(rpois(n*p,exp(tcrossprod(matrix(rnorm(2*n),n),L)+.4*rnorm(n*p))),n);tr<-rep(1:p,each=n)
D<-list(n_sites=n,n_traits=p,site_id=rep(1:n,p)-1L,trait_id=tr-1L,y=as.vector(Y),n_trials=rep(1,n*p),offset_vec=numeric(n*p),X_fix=outer(tr,1:p,`==`)+0)
P<-.aghq_nested_problem(D,nm,d,9L,K);th<-c(rep(0,p),L[P$slot],rep(.4,p));cat(n,cpu(for(i in 1:4)P$evaluate(th,TRUE))/4,"\n")}
