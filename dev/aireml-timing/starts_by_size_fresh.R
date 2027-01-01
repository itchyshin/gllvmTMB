## Misses by number of starts and dataset size. Rscript size_grid.R PKG I0 STEP
a<-commandArgs(TRUE); suppressMessages(pkgload::load_all(a[1],quiet=TRUE,compile=FALSE))
g<-expand.grid(reml=c(FALSE,TRUE),seed=101:136,p=c(4,5,6,8,10,15,20,30),n=c(15,20,30,45,60,90,120,200,300)); set.seed(1); g<-g[g$p*g$n<=3000,]; g<-g[sample(nrow(g)),]
for(i in seq(as.integer(a[2]),nrow(g),by=as.integer(a[3]))){p<-g$p[i];n<-g$n[i];set.seed(5e4+1000*p+n+1e5*g$seed[i]);K<-(g$seed[i]-1)%%3+1;sdL<-c(.3,.8,2)[((g$seed[i]-1)%/%3)%%3+1];if(p<2*K+1)K<-1
L<-matrix(rnorm(K*p,0,sdL),p);x<-matrix(rnorm(p*n),p);y<-L%*%matrix(rnorm(K*n),K)+.3*x+runif(p,.1,1.5)*matrix(rnorm(p*n),p)
d<-data.frame(y=c(y),x=c(x),trait=factor(rep(1:p,n)),unit=factor(rep(1:n,each=p)))
f<-tryCatch(suppressMessages(suppressWarnings(gllvmTMB(y~0+trait+x+latent(0+trait|unit,d=K),data=d,trait="trait",unit="unit",REML=g$reml[i],control=gllvmTMBcontrol(se=FALSE,n_init=30L)))),error=function(e)NULL)
if(is.null(f)){cat("ERR",p,n,K,sdL,g$reml[i],g$seed[i],"\n");next}
h<-f$restart_history;if(is.list(h)&&!is.data.frame(h))h<-do.call(rbind,lapply(h,as.data.frame));o<-ifelse(h$convergence==0,h$objective,NA);b<-min(o,na.rm=TRUE);m<-sapply(c(1,3,6,10,15,20),function(k)min(o[seq_len(k+1)],na.rm=TRUE)-b)
cat("G",p,n,K,sdL,g$reml[i],g$seed[i],f$opt$gaussian_hessian%||%"off",sprintf("%.4f",m),sprintf("%.3f",mean(h$elapsed_s)),"\n")}
cat("GEND\n")
