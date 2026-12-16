#ifndef GLLVMTMB_TAB_H
#define GLLVMTMB_TAB_H

namespace atomic {
template<class Float>
Float tab_beta_fraction(Float a, Float b, Float x) {
  Float c = 1;
  Float d = 1 - (a + b) * x / (a + 1);
  d = 1 / d;
  Float h = d;
  // A fixed iteration count preserves shape derivatives at integer shapes.
  int iterations = a + b <= 200 ? 32 : 100;
  for (int m = 1; m <= iterations; ++m) {
    int twice_m = 2 * m;
    Float k = m * (b - m) * x / ((a + twice_m - 1) * (a + twice_m));
    d = 1 / (1 + k * d);
    c = 1 + k / c;
    h *= d * c;
    k = -(a + m) * (a + b + m) * x /
      ((a + twice_m) * (a + twice_m + 1));
    d = 1 / (1 + k * d);
    c = 1 + k / c;
    h *= d * c;
  }
  return h;
}

template<class Float>
Float tab_log_beta_lower(Float x, Float a, Float b) {
  using std::exp;
  using std::lgamma;
  using std::log;
  using std::log1p;
  bool complement = x > (a + 1) / (a + b + 2);
  Float log_front = lgamma(a + b) - lgamma(a) - lgamma(b) +
    a * log(x) + b * log1p(-x);
  if (complement) {
    Float log_upper = log_front + log(tab_beta_fraction<Float>(b, a, Float(1) - x)) - log(b);
    return log1p(-exp(log_upper));
  }
  return log_front + log(tab_beta_fraction(a, b, x)) - log(a);
}
// The cutoff is fixed data. Only the shapes need derivatives.
TMB_BIND_ATOMIC(tab_log_beta, 011, tab_log_beta_lower(x[0], x[1], x[2]))
}

template<class Type>
Type gll_tab_log_beta(Type cutoff, Type shape1, Type shape2) {
  CppAD::vector<Type> args(4);
  args[0] = cutoff;
  args[1] = shape1;
  args[2] = shape2;
  args[3] = Type(0);
  return atomic::tab_log_beta(args)[0];
}

// Keep the continued fraction within the validated near-mean range.
template<class Type>
Type gll_tab_precision(Type log_phi) {
  Type limit = Type(10000.0);
  return limit * invlogit(log_phi - log(limit));
}

#endif
