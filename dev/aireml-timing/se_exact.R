suppressMessages(library(gllvmTMB,lib.loc="lib3")); a<-commandArgs(TRUE); p<-as.integer(a[1]); reml<-a[2]=="TRUE"; n<-as.integer(a[3]); seed<-as.integer(a[4]); K<-2
ns<-asNamespace("gllvmTMB"); sp<-NULL; o<-ns$.gllvmTMB_run_nlminb_curvature; unlockBinding(".gllvmTMB_run_nlminb_curvature",ns); assign(".gllvmTMB_run_nlminb_curvature",function(args,spec){sp<<-spec;o(args,spec)},ns)
set.seed(seed);L<-matrix(rnorm(K*p,0,.7),p);x<-matrix(rnorm(p*n),p);y<-L%*%matrix(rnorm(K*n),K)+.3*x+runif(p,.5,1.2)*matrix(rnorm(p*n),p)
d<-data.frame(y=c(y),x=c(x),trait=factor(rep(1:p,n)),unit=factor(rep(1:n,each=p)))
tt<-function(e)system.time(e)[[3]]
t1<-tt(f<-suppressMessages(suppressWarnings(gllvmTMB(y~0+trait+x+latent(0+trait|unit,d=K),data=d,trait="trait",unit="unit",REML=reml,control=gllvmTMBcontrol(se=FALSE)))))
ob<-f$tmb_obj;b<-f$opt$par
t2<-tt(s1<-TMB::sdreport(ob,par.fixed=b)); t2b<-tt(H1<-optimHess(b,ob$fn,ob$gr)); t3<-tt(H<-ns$.gllvmTMB_gaussian_curvature(b,sp)$hessian); t4<-tt(s2<-TMB::sdreport(ob,par.fixed=b,hessian.fixed=H))
rel<-function(x,y)max(abs(x/y-1),na.rm=TRUE); q1<-sqrt(diag(s1$cov.fixed));q2<-sqrt(diag(s2$cov.fixed)); rd<-function(s)summary(s,"random")[,2]; rp<-function(s)summary(s,"report")[,2]
cat(sprintf("p%d n%d %s seed %d | search %.2f | sdreport FD %.2f (its Hessian %.2f) exact %.2f (Hessian %.3f) | pd %s %s | rel diff SE: fixed %.1e random %.1e report %.1e | rel diff H %.1e\n",p,n,if(reml)"REML" else "ML",seed,t1,t2,t2b,t4,t3,s1$pdHess,s2$pdHess,rel(q2,q1),rel(rd(s2),rd(s1)),if(length(rp(s1)))rel(rp(s2)[rp(s1)>0],rp(s1)[rp(s1)>0]) else NA,max(abs(H-H1))/max(abs(H))))
