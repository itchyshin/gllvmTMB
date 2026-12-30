# dep() models and larger data: closed-form search against the earlier search
a<-commandArgs(TRUE);suppressMessages(pkgload::load_all("lz3",quiet=TRUE,compile=FALSE));ns<-asNamespace("gllvmTMB");cl<-ns$.gllvmTMB_run_nlminb_closed;cnt<-c(0,0)
sw<-function(on){unlockBinding(".gllvmTMB_run_nlminb_closed",ns);assign(".gllvmTMB_run_nlminb_closed",if(on)function(args,spec){r<-cl(args,spec);cnt[1+is.null(r)]<<-cnt[1+is.null(r)]+1;r}else function(args,spec)NULL,ns)}
kind<-a[1];p<-as.integer(a[2]);n<-as.integer(a[3]);REML<-a[4]=="TRUE";K<-as.integer(a[5])
for(s in 1:as.integer(a[6])){set.seed(100+s);L<-matrix(rnorm(K*p,0,.7),p);x<-matrix(rnorm(p*n),p);y<-L%*%matrix(rnorm(K*n),K)+.3*x+runif(p,.3,1.2)*matrix(rnorm(p*n),p)
d<-data.frame(y=c(y),x=c(x),trait=factor(rep(1:p,n)),unit=factor(rep(1:n,each=p)));fo<-if(kind=="dep")y~0+trait+x+dep(0+trait|unit) else y~0+trait+x+latent(0+trait|unit,d=K)
F<-function()tryCatch(suppressMessages(suppressWarnings(gllvmTMB(fo,data=d,trait="trait",unit="unit",REML=REML,control=gllvmTMBcontrol(n_init=3L)))),error=function(e){cat("ERR",conditionMessage(e),"\n");NULL})
sw(FALSE);o<-F();sw(TRUE);cnt<-c(0,0);w<-F();if(is.null(o)||is.null(w))next
v<-function(f)summary(f$sd_report,"fixed")[,2];cat("D",kind,"p",p,"n",n,"K",K,"REML",REML,"s",s,"dobj",signif(w$opt$objective-o$opt$objective,2),"closed",cnt[1],"back",cnt[2],w$opt$gaussian_hessian%||%"none","pd",w$sd_report$pdHess,o$sd_report$pdHess,"SE rel",signif(tryCatch(max(abs(v(w)/v(o)-1)),error=function(e)NA),2),"\n")}
