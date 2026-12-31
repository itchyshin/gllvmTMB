# whole-fit time with an INSTALLED package. Rscript inst.R LIB LABEL P REML SEED
a<-commandArgs(TRUE);suppressMessages(library(gllvmTMB,lib.loc=a[1]));p<-as.integer(a[3]);r<-a[4]=="TRUE";n<-200;set.seed(as.integer(a[5]))
L<-matrix(rnorm(2*p,0,.7),p);x<-matrix(rnorm(p*n),p);y<-L%*%matrix(rnorm(2*n),2)+.3*x+runif(p,.5,1.2)*matrix(rnorm(p*n),p)
d<-data.frame(y=c(y),x=c(x),trait=factor(rep(1:p,n)),unit=factor(rep(1:n,each=p)))
F<-function(se)system.time(f<<-suppressMessages(suppressWarnings(gllvmTMB(y~0+trait+x+latent(0+trait|unit,d=2),data=d,trait="trait",unit="unit",REML=r,control=gllvmTMBcontrol(se=se,n_init=3L)))))[[3]]
w<-F(TRUE);t<-replicate(3,F(TRUE));u<-replicate(3,F(FALSE));F(TRUE);s<-summary(f$sd_report,"fixed")
cat("I",a[2],"p",p,if(r)"REML" else "ML","seed",a[5],"first",w,"| median whole fit",median(t),"| without SE",median(u),"| obj",sprintf("%.6f",f$opt$objective),"sumSE",sprintf("%.6f",sum(s[,2])),"\n")
