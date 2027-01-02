.temporal_spatial_rep_fixture <- function() {
  key <- expand.grid(
    series = paste0("s", 1:4), occasion = 1:4,
    measurement = c("m1", "m2"), KEEP.OUT.ATTRS = FALSE,
    stringsAsFactors = FALSE
  )
  key$lon <- c(0, 1, 0, 1, .2, .8, .3, .7, .1, .9, .4, .6, .25, .75, .45, .55)[
    match(paste(key$series, key$occasion), paste(rep(paste0("s", 1:4), each = 4), rep(1:4, 4)))]
  key$lat <- c(0, 0, 1, 1, .8, .2, .7, .3, .4, .6, .9, .1, .25, .75, .55, .45)[
    match(paste(key$series, key$occasion), paste(rep(paste0("s", 1:4), each = 4), rep(1:4, 4)))]
  data <- key[rep(seq_len(nrow(key)), each = 3L), , drop = FALSE]
  data$trait <- rep(paste0("t", 1:3), nrow(key))
  data$value <- with(data, as.numeric(factor(trait)) + .1 * occasion +
    c(s1 = -.2, s2 = .15, s3 = .05, s4 = .3)[series] +
    c(m1 = -.03, m2 = .03)[measurement])
  list(data = data, mesh = make_mesh(data, c("lon", "lat"), cutoff = .05))
}

.temporal_spatial_rep_fit <- function(fx) {
  suppressWarnings(gllvmTMB(
    value ~ 0 + trait +
      temporal_indep(0 + trait | series, time = occasion, replicate = measurement) +
      spatial_indep(0 + trait | coords, mesh = fx$mesh),
    data = fx$data, unit = "series", family = gaussian(), silent = TRUE,
    control = gllvmTMBcontrol(se = FALSE)
  ))
}

.temporal_spatial_rep_dense_nll <- function(fit, fixed, product = FALSE) {
  par <- fit$tmb_obj$env$parList(fixed); td <- fit$tmb_data
  pair <- fit$temporal$pair_table
  phi <- (1 - 1e-6) * tanh(par$theta_temporal_time)
  Ktime <- phi ^ abs(outer(pair$time, pair$time, `-`))
  Ktime[outer(pair$series, pair$series, `!=`)] <- 0
  kappa <- exp(par$log_kappa_spde)
  Q <- kappa^4 * as.matrix(td$spde_M0) + 2 * kappa^2 * as.matrix(td$spde_M1) +
    as.matrix(td$spde_M2)
  Kspace <- as.matrix(td$A_proj) %*% solve(Q) %*% t(as.matrix(td$A_proj))
  state <- td$temporal_state_id + 1L; trait <- td$trait_id + 1L
  temporal_var <- diag(exp(2 * par$theta_temporal_diag), td$n_traits)
  spatial_var <- diag(exp(-2 * par$log_tau_spde), td$n_traits)
  V <- if (product) {
    Ktime[state, state] * Kspace * temporal_var[trait, trait]
  } else {
    Ktime[state, state] * temporal_var[trait, trait] +
      Kspace * spatial_var[trait, trait]
  }
  diag(V) <- diag(V) + exp(2 * par$log_sigma_eps[[1L]])
  residual <- td$y - drop(td$X_fix %*% par$b_fix); L <- chol(V)
  .5 * (length(residual) * log(2 * pi) + 2 * sum(log(diag(L))) +
    sum(backsolve(L, residual, transpose = TRUE)^2))
}
