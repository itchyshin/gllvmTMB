a<-as.integer(commandArgs(TRUE)); suppressMessages(pkgload::load_all("lz3",quiet=TRUE,compile=FALSE)); ns<-asNamespace("gllvmTMB")
closed<-ns$.gllvmTMB_run_nlminb_closed; cnt<-c(0,0)
sw<-function(on){unlockBinding(".gllvmTMB_run_nlminb_closed",ns);assign(".gllvmTMB_run_nlminb_closed",if(on)function(args,spec){r<-closed(args,spec);cnt[1+is.null(r)]<<-cnt[1+is.null(r)]+1;r}else function(args,spec)NULL,ns)}
q<-function(e)suppressMessages(suppressWarnings(e))
for(s in a[1]:a[2]) for(REML in c(FALSE,TRUE)){set.seed(s);p<-sample(3:7,1);n<-sample(c(20,30,60),1);K<-sample(1:2,1);if(p<4)K<-1;sc<-sample(c(1,1,100),1)
L<-matrix(rnorm(K*p,0,1),p);y<-sc*(L%*%matrix(rnorm(K*n),K)+runif(p,.02,1)*matrix(rnorm(p*n),p));x<-matrix(rnorm(p*n),p)
d<-data.frame(y=c(y),x=c(x),trait=factor(rep(1:p,n)),unit=factor(rep(1:n,each=p)))
F<-function()tryCatch(q(gllvmTMB(y~0+trait+x+latent(0+trait|unit,d=K),data=d,trait="trait",unit="unit",REML=REML)),error=function(e)NULL)
sw(FALSE);t0<-system.time(o<-F())[[3]];sw(TRUE);cnt<-c(0,0);t1<-system.time(w<-F())[[3]]
cat("K",s,REML,"dobj",signif(w$opt$objective-o$opt$objective,3),"closed",cnt[1],"back",cnt[2],w$opt$gaussian_hessian,o$opt$gaussian_hessian,"conv",w$opt$convergence,o$opt$convergence,"pd",w$sd_report$pdHess,o$sd_report$pdHess,"t",t0,t1,"\n")}
