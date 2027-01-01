a<-commandArgs(TRUE); suppressMessages(pkgload::load_all("fixd",quiet=TRUE,compile=FALSE)); s<-as.integer(a[1]); reml<-a[2]=="TRUE"; best<-as.numeric(a[4])
set.seed(s)
p<-sample(4:8,1);n<-sample(c(15,25,40,60),1);K<-sample(1:2,1);sdL<-sample(c(.3,.8,2),1)
L<-matrix(rnorm(K*p,0,sdL),p);x<-matrix(rnorm(p*n),p);y<-L%*%matrix(rnorm(K*n),K)+.3*x+runif(p,.1,1.5)*matrix(rnorm(p*n),p)
d<-data.frame(y=c(y),x=c(x),trait=factor(rep(1:p,n)),unit=factor(rep(1:n,each=p)))
for(ex in c(FALSE,TRUE)){f<-suppressMessages(suppressWarnings(gllvmTMB(y~0+trait+x+latent(0+trait|unit,d=K),data=d,trait="trait",unit="unit",REML=reml,control=gllvmTMBcontrol(se=FALSE,gaussian_hessian=ex,n_init=3L))))
o<-f$tmb_obj;b<-f$opt$par;f0<-o$fn(b);ip<-which(names(b)=="theta_diag_B");sdr<-apply(y-.3*x,1,sd);r<-exp(b[ip])/sdr;low<-which(r<.02)
## slope in psi^2 (relative to trait variance) at a collapsed psi, by a small step
sl<-vapply(low,numeric(1),FUN=function(t){q<-b;q[ip[t]]<-0.5*log(exp(2*b[ip[t]])+1e-4*sdr[t]^2);(o$fn(q)-f0)/1e-4})
## restart with collapsed psi raised
kick<-b;kick[ip[low]]<-log(.2*sdr[low]);kr<-if(length(low))nlminb(kick,o$fn,o$gr,control=list(eval.max=2000,iter.max=1500))$objective else NA
H<-optimHess(b,o$fn,o$gr);ev<-min(eigen((H+t(H))/2,TRUE,TRUE)$values)
cat(sprintf("%-6s %d %-4s K%d %-4s gap %.4f | collapsed %d of %d min ratio %.1e | slopes %s | after raise gap %.4f | min eig %.1e\n",a[3],s,if(reml)"REML" else "ML",K,if(ex)"new" else "old",f0-best,length(low),p,min(r),paste(signif(sl,2),collapse=","),kr-best,ev))}
