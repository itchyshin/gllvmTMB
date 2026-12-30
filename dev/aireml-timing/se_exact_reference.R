suppressMessages(library(gllvmTMB,lib.loc="lib3"));a<-commandArgs(TRUE)
ns<-asNamespace("gllvmTMB"); sp<-NULL; o<-ns$.gllvmTMB_run_nlminb_curvature; unlockBinding(".gllvmTMB_run_nlminb_curvature",ns); assign(".gllvmTMB_run_nlminb_curvature",function(args,spec){sp<<-spec;o(args,spec)},ns)
for(s in seq(as.integer(a[1]),1399,by=100)){set.seed(s)
p<-sample(4:8,1);n<-sample(c(15,25,40,60),1);K<-sample(1:2,1);sdL<-sample(c(.3,.8,2),1)
L<-matrix(rnorm(K*p,0,sdL),p);x<-matrix(rnorm(p*n),p);y<-L%*%matrix(rnorm(K*n),K)+.3*x+runif(p,.1,1.5)*matrix(rnorm(p*n),p)
d<-data.frame(y=c(y),x=c(x),trait=factor(rep(1:p,n)),unit=factor(rep(1:n,each=p)))
for(r in c(TRUE,FALSE)){f<-suppressMessages(suppressWarnings(gllvmTMB(y~0+trait+x+latent(0+trait|unit,d=K),data=d,trait="trait",unit="unit",REML=r,control=gllvmTMBcontrol(se=FALSE))));ob<-f$tmb_obj;b<-f$opt$par
H<-ns$.gllvmTMB_gaussian_curvature(b,sp)$hessian;H1<-optimHess(b,ob$fn,ob$gr);J<-numDeriv::jacobian(ob$gr,b);J<-(J+t(J))/2
se<-function(h){e<-eigen((h+t(h))/2,symmetric=TRUE)$values;list(sqrt(suppressWarnings(diag(tryCatch(solve(h),error=function(e)h*NA)))),min(e),max(e)/min(e))}
a1<-se(H1);a2<-se(H);a3<-se(J);m<-function(x,y)suppressWarnings(signif(max(abs(x/y-1)),2))
cat("R",s,r,"FDvsRef",m(a1[[1]],a3[[1]]),"EXvsRef",m(a2[[1]],a3[[1]]),"mineig",signif(c(a1[[2]],a2[[2]],a3[[2]]),3),"cond",signif(a2[[3]],2),"grad",signif(max(abs(ob$gr(b))),2),"Herr",signif(c(max(abs(H1-J)),max(abs(H-J)))/max(abs(J)),2),"\n")}}
cat("REND\n")
