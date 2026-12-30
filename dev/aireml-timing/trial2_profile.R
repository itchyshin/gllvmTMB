src <- readLines("trial2.R"); i <- grep('^if \\(args\\[1\\] == "check"\\)', src)
commandArgs <- function(...) "none"; eval(parse(text = src[1:(i-1)]))
z <- make(20L, 200L, 1); f0 <- fit(z, FALSE, TRUE)
for (w in c("shipped", "observed")) { swap(w, z, FALSE, fixed_s2(f0)); Rprof("p.out", interval = .01); f <- fit(z, FALSE, TRUE); Rprof(NULL)
  s <- summaryRprof("p.out")$by.total; n <- gsub('"', "", rownames(s))
  k <- grepl("run_nlminb|sdreport|MakeADFun|run_passes|run_one|svd|curv2|check_|health|identif|^gllvmTMB:::|gllvmTMB_|^\\.gllvm|optimHess|bound|record|qualif|spHess|chol|solve", n)
  cat("==", w, "\n"); print(head(data.frame(n = n, sec = s$total.time)[k, ], 28), row.names = FALSE) }
