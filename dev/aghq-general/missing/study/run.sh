# Totoro, from ~/aghq-general-smoke, with the package in lib20 (commit cbf443283; built before the branch moved onto main, same R code).
export OMP_NUM_THREADS=1 OPENBLAS_NUM_THREADS=1 MKL_NUM_THREADS=1 OMP_THREAD_LIMIT=1; mkdir -p miss/main
export R_LIBS=$HOME/aghq-general-smoke/lib20:$(Rscript -e 'cat(.libPaths(),sep=":")')
xargs -P 100 -L 1 sh -c 'timeout 9000 Rscript --vanilla pkg20/dev/aghq-general/missing/study/one.R "$0" "$1" "$2" "$3" miss/main > /dev/null 2>&1' < jobs20.txt
echo "STUDY DONE $(date)"
