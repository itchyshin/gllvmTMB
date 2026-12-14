# Homepage covariance equation

## 1. Goal

Display the covariance equation under “What the model does” on the pkgdown homepage.

## 2. Implemented

The README uses Greek letters and HTML superscript and subscript tags. The published homepage served the old LaTeX fence as a code block.

## 3. Files changed

The README equation and this report.

## 3a. Decisions

Use HTML that the README and pkgdown can both display without a math renderer.

## 4. Checks run

`pkgdown::check_pkgdown()` and `pkgdown::build_home(quiet = FALSE)` completed. Pandoc emitted deprecation warnings for its MathML option. `pandoc -f gfm -t html README.md` also rendered the equation as a paragraph. `git diff --check` passed.

## 5. Tests of the tests

The live page contains a preformatted math block. The local page contains the equation as a paragraph with the transpose and index tags.

## 6. Consistency audit

Searched `rg -n 'Σ = ΛΛ|<pre class="math"' pkgdown-site/index.html`. The model equation keeps the same terms and indexing. This markup edit requires no simulation, package example changes, or likelihood review. The shared check log has recent edits on the structured rank lane, so the verification record is here.

## 7. Roadmap tick

The local homepage fix is ready. Deployment and three-platform CI are pending.

## 8. What did not go smoothly

Pkgdown emitted repeated MathML option deprecation warnings during the build.

## 9. Follow-up

Publish through the regular pkgdown workflow when the current PR queue allows it.

## 10. Review scope

Reviewed the source diff and generated HTML locally. Package tests and article renders were outside the scope of the homepage markup edit.
