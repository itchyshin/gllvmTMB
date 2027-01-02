# per-term rule: one covariance term cannot have more free parameters than p(p+1)/2
suppressMessages(library(gllvmTMB))
a<-commandArgs(TRUE);kase<-a[1];p<-as.integer(a[2]);K<-as.integer(a[3]);r<-as.integer(a[4]);n<-as.integer(a[5]);L0<-p*(p+1)/2
rl<-function(k)matrix(rnorm(p*k,0,.9),p);fam<-sub(".*:","",kase);ks<-sub(":.*","",kase)
for(s in 1:4){set.seed(1300+s);tr<-ape::rcoal(n);A<-ape::vcv(tr,corr=TRUE)
 mk<-function(m,C=NULL,k=min(K,p)){z<-matrix(rnorm(m*k),k);e<-matrix(rnorm(p*m),p);if(!is.null(C)){R<-chol(C);z<-z%*%R;e<-e%*%R};rl(k)%*%z+runif(p,.6,1)*e}
 d<-expand.grid(trait=factor(1:p),unit=factor(1:n),rep=1:r);levels(d$unit)<-tr$tip.label;d$occ<-factor(paste(d$unit,d$rep));ti<-as.integer(d$trait);ui<-as.integer(d$unit)
 d$site<-factor((ui-1)%%30+1);d$w<-rnorm(nrow(d));phy<-grepl("phy",ks)
 e<-(if(phy)mk(n,A) else mk(n))[cbind(ti,ui)]
 if(ks=="phyL+unitI")e<-e+mk(n)[cbind(ti,ui)]
 if(ks=="unitL+siteI")e<-e+(runif(p,.5,1)*matrix(rnorm(p*30),p))[cbind(ti,as.integer(d$site))]
 if(ks=="unitL+occL")e<-e+mk(nlevels(d$occ))[cbind(ti,as.integer(d$occ))]
 if(ks=="unitL+slopeI")e<-e+(runif(p,.4,.8)*matrix(rnorm(p*n),p))[cbind(ti,ui)]*d$w
 d$y<-switch(fam,pois=rpois(nrow(d),exp(.5+.6*e)),nb=rnbinom(nrow(d),mu=exp(1+.6*e),size=3),e+rnorm(nrow(d),0,.5))
 fo<-switch(ks,"unitL"=y~0+trait+latent(0+trait|unit,d=K),"unitD"=y~0+trait+dep(0+trait|unit),"unitLn"=y~0+trait+latent(0+trait|unit,d=K,unique=FALSE),
  "unitL+siteI"=y~0+trait+latent(0+trait|unit,d=K)+indep(0+trait|site),"unitL+occL"=y~0+trait+latent(0+trait|unit,d=K)+latent(0+trait|occ,d=K),
  "phyL"=y~0+trait+phylo_latent(unit,d=K,vcv=A,unique=TRUE),"phyD"=y~0+trait+phylo_dep(0+trait|unit,vcv=A),"phyL+unitI"=y~0+trait+phylo_latent(unit,d=K,vcv=A,unique=TRUE)+indep(0+trait|unit),
  "unitL+slopeI"=y~0+trait+trait:w+latent(0+trait|unit,d=K)+indep(0+w|unit))
 args<-c(list(fo,data=d,trait="trait",unit="unit"),if(ks=="unitL+siteI")list(cluster="site"),if(ks=="unitL+occL")list(unit_obs="occ"),if(phy)list(cluster="unit"),if(fam=="pois")list(family=poisson()),if(fam=="nb")list(family=nbinom2()))
 f<-tryCatch(suppressMessages(suppressWarnings(do.call(gllvmTMB,args))),error=function(e){cat("ERR",kase,p,K,r,n,substr(gsub("\n"," ",conditionMessage(e)),1,200),"\n");NULL});if(is.null(f))next
 nm<-names(f$opt$par);ct<-function(...)sum(nm%in%c(...));qB<-ct("theta_rr_B","theta_diag_B");qW<-ct("theta_rr_W","theta_diag_W");qP<-ct("theta_rr_phy","log_sd_phy_diag");se<-ct("log_sigma_eps")
 warn<-any(c(qB,qW,qP)>L0)||(r==1&&!phy&&qB+se>L0)
 o<-f$tmb_obj;b<-f$opt$par;m<-length(b);h<-1e-3;g<-function(x)as.vector(o$gr(x));H<-tryCatch(sapply(1:m,function(i){e<-replace(numeric(m),i,h);(8*(g(b+e)-g(b-e))-(g(b+2*e)-g(b-2*e)))/(12*h)}),error=function(e)NULL)
 me<-if(is.null(H)||any(!is.finite(H)))NA else{H<-(H+t(H))/2;w<-sqrt(abs(diag(H)))+1e-12;signif(min(eigen(H/outer(w,w),TRUE)$values),2)}
 ck<-tryCatch(suppressWarnings(suppressMessages(check_gllvmTMB(f))),error=function(e)NULL);cs<-if(is.null(ck))"NA" else paste(ck$component[ck$status%in%c("WARN","FAIL")&!grepl("rotation",ck$component)],collapse=",")
 cat("P",kase,"p",p,"K",K,"r",r,"n",n,"s",s,"limit",L0,"qB",qB,"qW",qW,"qP",qP,"eps",se,if(warn)"WARN" else "ok","mineig",me,"pd",f$sd_report$pdHess,"flags:",substr(cs,1,120),"\n")}
