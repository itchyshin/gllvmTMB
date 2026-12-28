\name{calibrated_confset}
\alias{calibrated_confset}
\title{Experimental calibrated Gaussian communality confidence set}
\usage{
calibrated_confset(Y, X, K, noise, trait, ranks,
  grid = seq(0, 1, length.out = 41), level = 0.95,
  nsim = 399L, seed = 1L, draws = NULL)
}
\arguments{
\item{Y}{Numeric response matrix with units in rows and traits in columns.}
\item{X}{Numeric fixed-effect design with the same rows as \code{Y}. When names are supplied, align the row names of \code{Y}, \code{X} and both dimensions of \code{K}.}
\item{K}{Known unit kernel for structured variance.}
\item{noise}{Known positive observation variances, one per trait.}
\item{trait}{Focal trait column index.}
\item{ranks}{Two supplied latent ranks.}
\item{grid}{Increasing candidate fractions including zero and one.}
\item{level}{Nominal test-inversion level.}
\item{nsim}{Number of parametric bootstrap draws per candidate.}
\item{seed}{Simulation seed.}
\item{draws}{Optional array panels of supplied response draws, for reproducibility.}
}
\description{
Uses candidate-specific fitted-null simulations to approximate a confidence set
for the fraction of structured variance shared by a trait in a complete
Gaussian model. This opt-in workflow is experimental. It conditions on the
supplied ranks. The components describe a numerical approximation at the
reported grid resolution.
}
\value{
A list with status, fitted fraction and total, numerical set components,
pointwise decisions, fit status, and the maximum grid spacing. A partial set
leaves unresolved candidates visible in the decision table.
}
