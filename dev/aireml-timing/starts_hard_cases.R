a<-commandArgs(TRUE); suppressMessages(pkgload::load_all("fixd",quiet=TRUE,compile=FALSE)); B<-read.table("best.txt"); i0<-as.integer(a[1]); T0<-proc.time()[[3]]
for(r in seq(i0,nrow(B),by=as.integer(a[2]))){s<-B[r,1];reml<-as.logical(B[r,2]);set.seed(s)
p<-sample(4:8,1);n<-sample(c(15,25,40,60),1);K<-sample(1:2,1);sdL<-sample(c(.3,.8,2),1)
L<-matrix(rnorm(K*p,0,sdL),p);x<-matrix(rnorm(p*n),p);y<-L%*%matrix(rnorm(K*n),K)+.3*x+runif(p,.1,1.5)*matrix(rnorm(p*n),p)
d<-data.frame(y=c(y),x=c(x),trait=factor(rep(1:p,n)),unit=factor(rep(1:n,each=p)))
for(ex in c(FALSE,TRUE))for(m in c(3L,6L,10L)){t0<-proc.time()[[3]];f<-tryCatch(suppressMessages(suppressWarnings(gllvmTMB(y~0+trait+x+latent(0+trait|unit,d=K),data=d,trait="trait",unit="unit",REML=reml,control=gllvmTMBcontrol(se=FALSE,gaussian_hessian=ex,n_init=m))))$opt$objective,error=function(e)NA)
cat("S",ex,m,s,reml,f-B[r,3],proc.time()[[3]]-t0,"\n")}}
cat("SEND\n")
