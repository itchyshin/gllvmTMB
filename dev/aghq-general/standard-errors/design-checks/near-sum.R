x<-readRDS("near-1.rds"); options(width=160,digits=3); cat("fits",length(unique(x$rep)),"conv",mean(x$conv[!duplicated(x$rep)]),"NA se",sum(is.na(x$se)),"\n")
v<-x[x$what=="lv",]; print(table(cut(v$sd,c(-1,1e-4,.01,.05,.1,.2,5)))); x$cov<-abs(x$est-x$true)<=1.96*x$se
print(aggregate(cov~what,x,mean)); z<-x[x$what=="z",]; print(aggregate(cbind(cov,est=tanh(est),half=1.96*se)~nz,z,function(q)c(mean=mean(q),n=length(q))))
w<-v[v$sd>=1e-4&v$sd<.05,]; print(w[,c("rep","i","est","se","se5","true","sd","truesd")]); q<-z[z$small>0&z$nz<z$small,]; print(q[,c("rep","i","est","se","se5","true","nz","small")])
b<-z[z$nz<2,]; b$lo<-tanh(b$est-1.96*b$se);b$hi<-tanh(b$est+1.96*b$se); cat("width>1.5:",mean(b$hi-b$lo>1.5)," |r|>.99:",mean(abs(tanh(b$est))>.99),"\n")
