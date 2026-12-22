#!/bin/bash
# Usage: OLD=<library> NEW=<library> run.sh <first> <last> <processes> <folder>   Totoro only; one thread per process.
export OMP_NUM_THREADS=1 OPENBLAS_NUM_THREADS=1 MKL_NUM_THREADS=1
here=$(cd "$(dirname "$0")" && pwd); mkdir -p "$4"; export here out="$4"; base=$(Rscript -e 'cat(.libPaths(),sep=":")'); export base
job(){ for e in $(if (( ($1 + $2) % 2 )); then echo old new; else echo new old; fi); do
  if [ $e = old ]; then l=$OLD; else l=$NEW; fi; s=$(date +%s)
  R_LIBS="$l:$base" timeout 3600 Rscript --vanilla "$here/one.R" $1 $2 $e "$out" > "$out/s$1-r$2-$e.log" 2>&1; echo "$1,$2,$e,$?,$(( $(date +%s) - s ))"; done; }
export -f job
echo "setting,rep,engine,exit,wall" > "$out/status.csv"
for r in $(seq $1 $2); do for s in 1 2 3 4 5 6; do echo "$s $r"; done; done | xargs -P "$3" -L 1 bash -c 'job $0 $1' >> "$out/status.csv"
echo FITS DONE
