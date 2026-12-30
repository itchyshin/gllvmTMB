# 2026-12-16 COM-Poisson named rank starts

- `R CMD INSTALL --no-test-load --no-multiarch -l LIB SOURCE`
  passed on archived revisions `0596be5dc` and `ad5701e82`.
  The installed TMBad library matched
  `bfc32b044586619bb6b3ea8b6208a0cae8c4c26b134d98f7a0e8cb0c30dc7378`.
- `testthat::test_file()` on the rank objective, optimizer and
  selection files ran 41 assertions at `0596be5dc` and 47 at
  `ad5701e82`. Both checks passed.
- `check_compoisson_package_r_selector.R --grid` scored 16 of
  16 folds and refitted `(0,0)` on 1,144 counts. It took
  238.85 seconds at `0596be5dc`. All non-restarted candidates
  reproduced their original scores.
- `fit_compoisson_package_r.R` replayed `(1,1)` fold 1 in
  27.37 seconds. The highest training solution scored
  `-438.099447048243` on the held counts. The same-point dense
  score agreed within `1.73e-9`.
- The exported constructor and full fitting shortcut at
  `ad5701e82` scored all 16 required folds. Its candidate, fold,
  comparison, summary and refit tables match the explicit grid
  at `0596be5dc` byte for byte.
