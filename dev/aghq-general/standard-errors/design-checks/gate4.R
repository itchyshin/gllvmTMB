set.seed(2); B<-4000; z<-qnorm(.95); N<-500
f<-function(p,k,rho){q<-qnorm(p);r<-replicate(B,{y<-rbinom(N,k,pnorm((q+sqrt(rho)*rnorm(N))/sqrt(1-rho)))/k;m<-mean(y);s<-sd(y)/sqrt(N);c(m-z*s>.93,m+z*s<.94)});rowMeans(r)}
for(p in c(.92,.93,.94,.945,.95)){a<-f(p,8,.14);b<-f(p,28,.23);cat(p,"mean/var pass,fail",a,"| corr",b,"| all 15 pass",a[1]^10*b[1]^5,"\n")}
de<-function(k,rho){x<-rbinom(4e5,k,pnorm((qnorm(.95)+sqrt(rho)*rnorm(4e5))/sqrt(1-rho)))/k;var(x)/(.0475/k)};cat("deff",de(8,.14),de(28,.23),"\n")
