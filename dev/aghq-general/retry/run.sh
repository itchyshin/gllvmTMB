#!/bin/bash
# Usage: run.sh <replicates> <processes> <folder>   Totoro only; one thread per process.
export OMP_NUM_THREADS=1 OPENBLAS_NUM_THREADS=1 MKL_NUM_THREADS=1
here=$(cd "$(dirname "$0")" && pwd); mkdir -p "$3"; export here out="$3"
job(){ for step in $(if (( ($1 + $2) % 2 )); then echo fit-current fit-wide; else echo fit-wide fit-current; fi) restart; do
  s=$(date +%s); timeout 1800 Rscript --vanilla "$here/one.R" $1 $2 $step "$out" > "$out/s$1-r$2-$step.log" 2>&1; echo "$1,$2,$step,$?,$(( $(date +%s) - s ))"; done; }
export -f job
echo "setting,rep,step,exit,wall" > "$out/status.csv"
for r in $(seq 1 "$1"); do for s in 1 2 3 4 5 6; do echo "$s $r"; done; done | xargs -P "$2" -L 1 bash -c 'job $0 $1' >> "$out/status.csv"
echo RETRY DONE
