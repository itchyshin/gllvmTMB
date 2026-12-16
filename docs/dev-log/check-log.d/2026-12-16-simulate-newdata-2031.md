# New-data simulation verification

Main at `43c95ecf6` failed three of six assertions in the ordinary latent Poisson regression. It produced negative and fractional values. PR #2031 passed that fixture and the refusal tests, then failed all three metadata assertions taken from #2101. A Gamma row inherited the Poisson family when its factor dropped a fitted level.

The combined patch matches new-data trait labels to the fitted trait levels. It uses those indices in both the family lookup and the response draw. With `pkgload::load_all(compile=FALSE)` against the unchanged native library, `testthat::test_local(filter="simulate-newdata-(label-overlap|family-1979)|predict-simulate-refusal-classes|simulate-multinomial", load_package="none", stop_on_failure=TRUE)` passed 71 assertions with zero failures, warnings or skips. `pkgdown::check_pkgdown()` found no problems. Pandoc reported deprecation warnings for its MathML option. `git diff --check` passed.

The first hosted shard found one additional error message without recovery guidance. Added a recovery instruction to the new diagnostic. The local filter `gapclose-next-steps|simulate-newdata-(label-overlap|family-1979)|predict-simulate-refusal-classes|simulate-multinomial` then passed all 123 assertions.
