`%||%` <- function(a,b) if (is.null(a)) b else a
ex <- parse("src/R/fit-multi.R"); for (e in ex) if (is.call(e) && identical(as.character(e[[1]]),"<-") && as.character(e[[2]])[1] %in% c(".gllvmTMB_aghq_grid",".gllvmTMB_gh_normal")) eval(e)
source("src/R/aghq-nested.R")
cpu <- function(expr) { t <- proc.time(); force(expr); sum((proc.time()-t)[1:2]) }
