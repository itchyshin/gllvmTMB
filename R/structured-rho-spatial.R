# Spatial source strength uses projected marginal variances, not mesh-node
# variances. The source-level IID field is shared by all replicates of a group.
.structured_rho_spatial_prepare <- function(spec,data,A) {
  group <- data[[spec$grouping]]
  if (is.null(group) || !is.atomic(group) || !is.null(dim(group)) ||
      !length(group) || anyNA(group) || (is.numeric(group) && any(!is.finite(group))))
    cli::cli_abort(c(
      "Spatial attenuation requires an observed grouping column with no missing values.",
      ">"="Use a location identifier after the bar, for example {.code spatial_dep(0 + trait | location, rho = 0.5)}."
    ),class="gllvmTMB_structured_rho_spatial_group")
  if (!.structured_rho_matrix_ok(A) || nrow(A) != length(group))
    cli::cli_abort(c(
      "The spatial mesh projection must be finite and have one row per observation.",
      ">"="Supply a numeric projection matrix aligned with the grouping column."
    ),class="gllvmTMB_structured_rho_spatial_group")
  labels <- if(is.factor(group)) levels(group) else unique(as.character(group))
  id <- match(as.character(group),labels)
  first <- match(seq_along(labels),id)
  if(anyNA(first) || anyNA(id)) cli::cli_abort(c(
    "Spatial attenuation requires a mesh projection for every grouping level; remove unused levels explicitly.",
    ">"="Drop unused grouping-factor levels and check the projection row order."
  ),class="gllvmTMB_structured_rho_spatial_group")
  levels_A <- A[first,,drop=FALSE]
  comparison_A <- if (is.matrix(A) && is.integer(A)) 1.0 * A else A
  if(max(abs(comparison_A-levels_A[id,,drop=FALSE]))>1e-12) cli::cli_abort(c(
    "Every spatial source group must use the same coordinates and mesh projection across traits and observation replicates.",
    ">"="Use one location per grouping level or assign distinct identifiers to different locations."
  ),class="gllvmTMB_structured_rho_spatial_group")
  list(id=id-1L,labels=labels,A=levels_A)
}

.structured_rho_spatial_cov <- function(A,M0,M1,M2,kappa) {
  if (!is.numeric(kappa) || !is.null(dim(kappa)) || length(kappa) != 1L ||
      !is.finite(kappa) || kappa <= 0 || !is.finite(kappa^4) || kappa^4 == 0)
    cli::cli_abort(c(
      "The SPDE inverse range kappa must be a finite positive scalar with a representable fourth power.",
      ">"="Pass a positive numerical kappa on the scale of the mesh coordinates."
    ),class="gllvmTMB_structured_rho_spatial_geometry")
  compatible <- function(M) .structured_rho_matrix_ok(M, square = TRUE) && nrow(M) == ncol(A)
  if (!.structured_rho_matrix_ok(A) || !compatible(M0) || !compatible(M1) || !compatible(M2))
    cli::cli_abort(c(
      "The SPDE projection and finite-element matrices are invalid or incompatible.",
      ">"="Supply a finite numeric projection and three finite square matrices with one row per mesh node."
    ),class="gllvmTMB_structured_rho_spatial_geometry")
  Q <- kappa^4*M0+2*kappa^2*M1+M2
  if (!.structured_rho_matrix_ok(Q, square = TRUE)) cli::cli_abort(c(
    "The assembled SPDE precision contains non-finite entries.",
    ">"="Rescale the mesh coordinates or choose a numerically representable kappa."
  ),class="gllvmTMB_structured_rho_spatial_geometry")
  K <- tryCatch(as.matrix(A %*% Matrix::solve(Q,Matrix::t(A))), error = function(err) {
    cli::cli_abort(c(
      "Could not solve the SPDE precision system.",
      ">"="Check the mesh and supply a nonsingular positive-definite SPDE precision."
    ),class="gllvmTMB_structured_rho_spatial_geometry",parent=err)
  })
  if (any(!is.finite(K)) || any(diag(K) <= 0)) cli::cli_abort(c(
    "Projected spatial covariance must have finite entries and positive marginal variances.",
    ">"="Check that every location projects onto the mesh and that the precision is positive definite."
  ),class="gllvmTMB_structured_rho_spatial_geometry")
  K
}

# Scale-free local source-shape diagnostic. This is a numerical convention,
# not a proof of global identification. Three predeclared reference points
# avoid rejecting geometry solely because of one isolated rank deficiency.
.structured_rho_spatial_geometry <- function(A,M0,M1,M2,kappa,rho) {
  .structured_rho_validate(rho)
  if (is.null(rho) || !.structured_rho_matrix_ok(A)) cli::cli_abort(c(
    "Spatial geometry requires a numerical rho and a nonempty finite projection matrix.",
    ">"="Pass a fixed or fitted rho and a numeric projection with one row per location."
  ),class="gllvmTMB_structured_rho_spatial_geometry")
  n_locations <- nrow(A)
  selected <- unique(as.integer(round(seq(1,n_locations,length.out=min(n_locations,64L)))))
  A <- A[selected,,drop=FALSE]
  K <- .structured_rho_spatial_cov(A,M0,M1,M2,kappa)
  h <- 1e-5
  normalize <- function(C) {
    total <- sum(diag(C))
    if (is.finite(total)) return(C / total)
    # A finite positive diagonal can still overflow when summed.
    C <- C / max(diag(C))
    C / sum(diag(C))
  }
  shape <- function(k) {
    C <- .structured_rho_spatial_cov(A,M0,M1,M2,k)
    normalize(.structured_rho_covariance(C,rho))
  }
  dr <- normalize(K)
  diag(dr) <- 0
  dk <- (shape(kappa*exp(h))-shape(kappa*exp(-h)))/(2*h)
  J <- cbind(as.numeric(dr),as.numeric(dk))
  norms <- sqrt(colSums(J^2))
  values <- if(any(!is.finite(norms)) || any(norms<1e-10)) c(1,0) else
    svd(sweep(J,2L,norms,"/"),nu=0,nv=0)$d
  list(relative_singular_value=min(values)/max(values),derivative_norms=norms,
    kappa=kappa,rho=rho,tolerance=1e-8,location_indices=selected,n_locations=n_locations,
    fixed_rho_range_shape_norm=norms[2L])
}

.structured_rho_spatial_admit <- function(A,M0,M1,M2) {
  checks <- lapply(c(.5,1,2),function(k)
    .structured_rho_spatial_geometry(A,M0,M1,M2,k,.5))
  if(all(vapply(checks,function(x)x$relative_singular_value<=1e-8,logical(1))))
    cli::cli_abort(c(
      "This spatial geometry does not numerically separate range and rho at the three reference points.",
      ">"="Fix rho or supply a design with more informative spatial separation. This local numerical check is not a global identification test."
    ),class="gllvmTMB_structured_rho_identification")
  invisible(checks)
}

.structured_rho_spatial_diagnostic <- function(fit) {
  td <- fit$tmb_data;x <- fit$source_strength
  tryCatch(.structured_rho_spatial_geometry(td$spatial_rho_A,td$spde_M0,
    td$spde_M1,td$spde_M2,x$kappa,x$value),error=function(e)
      list(available=FALSE,reason=conditionMessage(e),relative_singular_value=NA_real_))
}

.structured_rho_spatial_contribution <- function(fit,redraw=FALSE) {
  td <- fit$tmb_data;ng <- length(fit$source_strength$labels)
  weights <- .structured_rho_weights(fit)
  pars <- fit$tmb_obj$env$parList(par=fit$tmb_obj$env$last.par.best)
  D <- fit$source_strength$source_diagonal
  Q <- exp(4*pars$log_kappa_spde)*td$spde_M0+
    2*exp(2*pars$log_kappa_spde)*td$spde_M1+td$spde_M2
  factor <- if(redraw && weights[1L]>0) Matrix::Cholesky(Q,perm=FALSE,LDL=FALSE) else NULL
  scores <- function(field,iid,count,sd=rep(1,count)) {
    if(redraw) {
      mesh <- if(weights[1L]>0) sweep(as.matrix(Matrix::solve(factor,
        matrix(stats::rnorm(nrow(Q)*count),nrow(Q),count),system="Lt")),2L,sd,"*") else matrix(0,nrow(Q),count)
      independent <- matrix(stats::rnorm(ng*count),ng,count)
    } else { mesh <- pars[[field]];independent <- pars[[iid]] }
    weights[1L]*(td$spatial_rho_A %*% mesh)+
      weights[2L]*sqrt(D)*sweep(independent,2L,sd,"*")
  }
  out <- matrix(0,ng,td$n_traits)
  if(td$spde_lv_k>0) out <- out+scores("omega_spde_lv","omega_spde_lv_iid",td$spde_lv_k) %*% t(fit$report$Lambda_spde)
  if(td$spde_lv_k==0 || td$spde_lv_unique==1) out <- out+
    scores("omega_spde","omega_spde_iid",td$n_traits,exp(-pars$log_tau_spde))
  out
}
