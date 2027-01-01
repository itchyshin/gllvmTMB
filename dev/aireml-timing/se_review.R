# every reviewer dataset, ML and REML, on the fixed code. Rscript all240.R FROM TO
a<-as.integer(commandArgs(TRUE)); suppressMessages(pkgload::load_all("lz2",quiet=TRUE,compile=FALSE))
q<-function(e)suppressMessages(suppressWarnings(e)); fin<-function(m)all(is.finite(m))
for(s in a[1]:a[2]) for(REML in c(FALSE,TRUE)){set.seed(s);p<-sample(3:7,1);n<-sample(c(20,30,60),1);K<-sample(1:2,1);if(p<4)K<-1;sc<-sample(c(1,1,100),1)
L<-matrix(rnorm(K*p,0,1),p);y<-sc*(L%*%matrix(rnorm(K*n),K)+runif(p,.02,1)*matrix(rnorm(p*n),p));x<-matrix(rnorm(p*n),p)
d<-data.frame(y=c(y),x=c(x),trait=factor(rep(1:p,n)),unit=factor(rep(1:n,each=p)))
F<-function(...)q(gllvmTMB(y~0+trait+x+latent(0+trait|unit,d=K),data=d,trait="trait",unit="unit",REML=REML,...))
f<-tryCatch(F(),error=function(e)NULL); if(is.null(f)){cat("Q",s,REML,"FITERR\n");next}
l<-tryCatch(q(standard_errors(F(control=gllvmTMBcontrol(se=FALSE)))),error=function(e)NULL)
g<-if(REML)NA else tryCatch(sum(!is.finite(q(getREsd(f,"diag_unit")))),error=function(e)-1)
cat("Q",s,REML,f$opt$gaussian_hessian,"pd",f$sd_report$pdHess,"finite",fin(f$sd_report$cov.fixed),"same",identical(l$sd_report$cov.fixed,f$sd_report$cov.fixed),"cellbad",g,"\n")}
