# joint pass chance, clustered coverage: Gaussian-copula beta-binomial style within-dataset dependence, gates independent across settings/quantities
set.seed(1); sim<-function(p,k,rho,N,B=4000){ # rho latent corr
 q<-qnorm(p); r<-matrix(0,B,1); sapply(1:B,function(b){z<-rnorm(N);m<-rbinom(N,k,pnorm((q+sqrt(rho)*z)/sqrt(1-rho)))/k;c(mean(m),sd(m)/sqrt(N))})}
deff<-function(p,k,rho){z<-rnorm(2e5);x<-rbinom(2e5,k,pnorm((qnorm(p)+sqrt(rho)*z)/sqrt(1-rho)))/k;var(x)/(p*(1-p)/k)}
cat("deff",deff(.95,8,.12),deff(.95,28,.2),"\n")
for(N in c(300,400,500,600)) for(p in c(.93,.94,.95)) {a<-sim(p,8,.12,N);b<-sim(p,28,.2,N);z<-qnorm(.95);pa<-mean(a[1,]-z*a[2,]>.93);pb<-mean(b[1,]-z*b[2,]>.93);cat(N,p,"pass mean/var",pa,"corr",pb," five settings x (2+1) gates:",pa^10*pb^5,"\n")}
