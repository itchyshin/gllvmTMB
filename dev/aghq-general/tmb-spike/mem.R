args <- as.integer(commandArgs(TRUE)); n <- args[1]; ko <- args[2]; mo <- args[3]; mi <- args[4]
source("common.R"); dd <- sim(n, 5); pr <- pack(dd$beta, dd$Lam, dd$sd); uu <- unpack(pr, 5)
z <- nested(dd$Y, uu$beta, uu$Lam, uu$sd, ko, ko)$mode
ob <- mk(dd$Y, ko, ko, mo, mi, z, pr); invisible(ob$fn(pr)); invisible(ob$gr(pr))
cat("done n", n, "ko", ko, "m_out", mo, "m_in", mi, "\n")
