\name{calibrated_confset}
\alias{calibrated_confset}
\title{Experimental calibrated confidence sets for Gaussian covariance targets}
\usage{
calibrated_confset(Y, X, K, noise, trait, ranks,
  grid = NULL, level = 0.95, nsim = 399L, seed = 1L, draws = NULL,
  target = "communality", other_trait = NULL)
}
\arguments{
\item{Y}{Complete numeric response matrix with units in rows and traits in columns.}
\item{X}{Numeric fixed-effect design with the same rows as \code{Y}. Align the row names of \code{Y}, \code{X}, and both dimensions of \code{K} when supplied.}
\item{K}{Known unit kernel for structured variance.}
\item{noise}{Known nonnegative observation variances, one per trait.}
\item{trait}{Focal trait column index.}
\item{ranks}{Two supplied latent ranks.}
\item{grid}{Increasing finite candidates. Include 0 and 1 for communality and repeatability, and -1 and 1 for correlation. The default for these targets is 41 equally spaced candidates. Supply a variance grid explicitly, starting at 0.}
\item{level}{Nominal test-inversion level.}
\item{nsim}{Number of parametric bootstrap draws per candidate.}
\item{seed}{Simulation seed.}
\item{draws}{Optional list of supplied numeric response panels. Each column of a panel is one vectorized response in column-major order. The new covariance targets take one panel per candidate, with \code{nsim} columns each. Communality also takes the existing leading unrestricted panel.}
\item{target}{One of \code{"communality"}, \code{"variance"}, \code{"repeatability"}, or \code{"correlation"}.}
\item{other_trait}{A distinct second trait column index for correlation.}
}
\description{
Uses simulations from each constrained Gaussian fit to invert bootstrap
likelihood-ratio tests. The option is experimental and conditions on the
supplied ranks.
}
\details{
Let P be the structured trait covariance multiplying K, and Q the
independent trait covariance including known observation noise. Variance is
P[j,j]. Repeatability is P[j,j] divided by P[j,j] + Q[j,j], measured per unit
of the kernel diagonal. A zero denominator leaves repeatability undefined.
Repeatability one with positive known noise is infeasible. Correlation is
P[j,k] divided by the product of the two structured standard deviations.
It is undefined if either structured variance is zero.
}
\value{
A list with \code{status}, \code{estimate}, \code{fitted_total},
\code{components}, \code{tests}, \code{fit_status}, \code{grid_resolution},
\code{target}, \code{experimental}, and \code{upper_tail_unresolved}.
Candidate rows in \code{tests} expose \code{candidate}, \code{lr},
\code{status}, \code{lower}, \code{upper}, \code{fit_status},
\code{failed}, and \code{skipped}. For the new
targets, \code{fitted_total} is the fitted focal structured variance.
Failed and undefined refits can leave a partial set. The variance output
flags its upper tail as unresolved because larger candidates were untested.
The components approximate test inversion on the supplied grid. Continuous
interval coverage and coverage after rank selection require separate validation.
}
