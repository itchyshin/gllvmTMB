// Grouped COM-Poisson rate likelihood for the internal named-rank engine.
#ifndef GLLVMTMB_COMPOISSON_RANK_H
#define GLLVMTMB_COMPOISSON_RANK_H

template<class Type>
Type gll_compoisson_source_predictor(const matrix<Type>& effects,
                                    const vector<Type>& sd,
                                    const matrix<Type>& loading,
                                    int group, int trait)
{
  Type contribution = sd(trait) * effects(group, trait);
  for (int k = 0; k < loading.cols(); ++k) {
    contribution += loading(trait, k) * effects(group, sd.size() + k);
  }
  return contribution;
}

#undef TMB_OBJECTIVE_PTR
#define TMB_OBJECTIVE_PTR obj

template<class Type>
Type gll_compoisson_rank_objective(objective_function<Type>* obj)
{
  DATA_VECTOR(observed_count);
  DATA_VECTOR(count_sum);
  DATA_VECTOR(log_factorial_sum);
  DATA_VECTOR(support_log_factorial);
  DATA_IVECTOR(group_index);
  DATA_IVECTOR(trait_index);
  DATA_MATRIX(left_root);
  DATA_MATRIX(right_root);

  PARAMETER_VECTOR(intercept);
  PARAMETER(log_exponent);
  PARAMETER_VECTOR(sd_left);
  PARAMETER_VECTOR(sd_right);
  PARAMETER_MATRIX(loading_left);
  PARAMETER_MATRIX(loading_right);
  PARAMETER_MATRIX(latent_left);
  PARAMETER_MATRIX(latent_right);

  const int cells = observed_count.size();
  const int traits = intercept.size();
  if (cells == 0 || traits == 0 || count_sum.size() != cells ||
      log_factorial_sum.size() != cells || group_index.size() != cells ||
      trait_index.size() != cells || support_log_factorial.size() < 2) {
    error("Invalid COM-Poisson count data dimensions");
  }
  if (sd_left.size() != traits || sd_right.size() != traits ||
      loading_left.rows() != traits || loading_right.rows() != traits ||
      left_root.rows() != right_root.rows() ||
      left_root.cols() != latent_left.rows() || right_root.cols() != latent_right.rows() ||
      latent_left.cols() != traits + loading_left.cols() ||
      latent_right.cols() != traits + loading_right.cols()) {
    error("Invalid COM-Poisson covariance dimensions");
  }

  const Type exponent = exp(log_exponent);
  const matrix<Type> effects_left = left_root * latent_left;
  const matrix<Type> effects_right = right_root * latent_right;
  vector<Type> eta(cells);
  vector<Type> log_partition(cells);
  Type nll = 0;

  for (int j = 0; j < latent_left.size(); ++j) {
    nll -= dnorm(latent_left(j), Type(0), Type(1), true);
  }
  for (int j = 0; j < latent_right.size(); ++j) {
    nll -= dnorm(latent_right(j), Type(0), Type(1), true);
  }
  for (int i = 0; i < cells; ++i) {
    const int group = group_index(i);
    const int trait = trait_index(i);
    if (group < 0 || group >= left_root.rows() || trait < 0 || trait >= traits) {
      error("COM-Poisson group or trait index is out of range");
    }
    eta(i) = intercept(trait) +
      gll_compoisson_source_predictor(effects_left, sd_left, loading_left, group, trait) +
      gll_compoisson_source_predictor(effects_right, sd_right, loading_right, group, trait);
    Type log_z = 0;  // The count-zero term equals one.
    for (int k = 1; k < support_log_factorial.size(); ++k) {
      const Type term = Type(k) * eta(i) - exponent * support_log_factorial(k);
      log_z = logspace_add(log_z, term);
    }
    log_partition(i) = log_z;
    nll += observed_count(i) * log_z + exponent * log_factorial_sum(i) - count_sum(i) * eta(i);
  }

  REPORT(eta);
  REPORT(log_partition);
  return nll;
}

#undef TMB_OBJECTIVE_PTR
#define TMB_OBJECTIVE_PTR this

#endif
