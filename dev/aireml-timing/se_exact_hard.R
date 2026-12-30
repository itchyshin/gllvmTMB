suppressMessages(library(gllvmTMB,lib.loc="lib3"));a<-commandArgs(TRUE)
ns<-asNamespace("gllvmTMB"); sp<-NULL; o<-ns$.gllvmTMB_run_nlminb_curvature; unlockBinding(".gllvmTMB_run_nlminb_curvature",ns); assign(".gllvmTMB_run_nlminb_curvature",function(args,spec){sp<<-spec;o(args,spec)},ns)
for(s in seq(as.integer(a[1]),1399,by=100)){set.seed(s)
p<-sample(4:8,1);n<-sample(c(15,25,40,60),1);K<-sample(1:2,1);sdL<-sample(c(.3,.8,2),1)
L<-matrix(rnorm(K*p,0,sdL),p);x<-matrix(rnorm(p*n),p);y<-L%*%matrix(rnorm(K*n),K)+.3*x+runif(p,.1,1.5)*matrix(rnorm(p*n),p)
d<-data.frame(y=c(y),x=c(x),trait=factor(rep(1:p,n)),unit=factor(rep(1:n,each=p)))
for(r in c(TRUE,FALSE)){f<-suppressMessages(suppressWarnings(gllvmTMB(y~0+trait+x+latent(0+trait|unit,d=K),data=d,trait="trait",unit="unit",REML=r,control=gllvmTMBcontrol(se=FALSE))));ob<-f$tmb_obj;b<-f$opt$par
s1<-suppressWarnings(TMB::sdreport(ob,par.fixed=b));s2<-suppressWarnings(TMB::sdreport(ob,par.fixed=b,hessian.fixed=ns$.gllvmTMB_gaussian_curvature(b,sp)$hessian))
ps<-grepl("diag_B",names(b));q1<-suppressWarnings(sqrt(diag(s1$cov.fixed)));q2<-suppressWarnings(sqrt(diag(s2$cov.fixed)));sdt<-apply(y-.3*x,1,sd);low<-any(exp(b[ps])/sdt<.02)
f1<-summary(s1,if(r)"random" else "fixed");f2<-summary(s2,if(r)"random" else "fixed");i<-rownames(f1)=="b_fix"
cat("E",s,r,low,s1$pdHess,s2$pdHess,signif(max(abs(q2/q1-1)[!ps]),2),signif(max(abs(q2/q1-1)[ps]),2),signif(max(abs(f2[i,2]/f1[i,2]-1)),2),"\n")}}
cat("EEND\n")
