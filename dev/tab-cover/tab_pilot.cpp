#include <TMB.hpp>
#include "gllvmTMB_tab.h"

template<class Type>
Type objective_function<Type>::operator() () {
  DATA_SCALAR(delta);
  DATA_VECTOR(y);
  PARAMETER_VECTOR(shape);
  Type a = exp(shape(0));
  Type b = exp(shape(1));
  Type lower = gll_tab_log_beta(delta, a, b);
  Type upper = gll_tab_log_beta(delta, b, a);
  Type nll = 0;
  for (int i = 0; i < y.size(); ++i) {
    if (y(i) == Type(0)) nll -= lower;
    else if (y(i) == Type(1)) nll -= upper;
    else nll -= dbeta(y(i), a, b, true);
  }
  return nll;
}
