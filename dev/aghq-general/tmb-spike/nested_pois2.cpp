// Nested adaptive Gauss-Hermite for the rank-two Poisson model.
// Inner modes (per cell) and outer modes (per site) are found by a FIXED number
// of Newton steps written in AD arithmetic, so the tape differentiates the whole
// solve and gr() is the exact gradient of the reported objective.
#include <TMB.hpp>

// Adaptive scalar rule for one cell. out = (logg, d1, w, du).
template<class Type>
void inner_cell(Type eta, Type y, Type s, int m_in,
                const vector<Type>& zi, const vector<Type>& lwi, Type* out) {
  Type v = 0;
  for (int it = 0; it < m_in; it++) {
    Type mu = exp(eta + s * v);
    v = v + (s * (y - mu) - v) / (1 + s * s * mu);
  }
  Type sc = Type(1) / sqrt(1 + s * s * exp(eta + s * v));
  int k = zi.size();
  vector<Type> Tm(k), U(k), MU(k);
  Type lse = Type(-INFINITY);
  Type lg = lgamma(y + 1);
  for (int m = 0; m < k; m++) {
    U[m] = v + sc * zi[m];
    Type LM = eta + s * U[m];
    MU[m] = exp(LM);
    Tm[m] = y * LM - MU[m] - lg - U[m] * U[m] / 2 - Type(0.9189385332046727) + lwi[m];
    lse = logspace_add(lse, Tm[m]);
  }
  Type em = 0, em2 = 0, du = 0;
  for (int m = 0; m < k; m++) {
    Type P = exp(Tm[m] - lse);
    em += P * MU[m];
    em2 += P * MU[m] * MU[m];
    du += P * (y - MU[m]) * U[m];
  }
  out[0] = lse + log(sc);
  out[1] = y - em;
  out[2] = em - (em2 - em * em);
  out[3] = du;
}

template<class Type>
Type objective_function<Type>::operator() () {
  DATA_MATRIX(Y);            // n x p
  DATA_VECTOR(zo); DATA_VECTOR(lwo);   // outer GH rule
  DATA_VECTOR(zi); DATA_VECTOR(lwi);   // inner GH rule
  DATA_MATRIX(z0);           // n x 2 warm start
  DATA_INTEGER(m_out); DATA_INTEGER(m_in);
  PARAMETER_VECTOR(beta);    // p
  PARAMETER_VECTOR(lamfree); // 2p-1
  PARAMETER_VECTOR(sd);      // p
  int n = Y.rows(), p = Y.cols(), ko = zo.size();
  matrix<Type> Lam(p, 2);
  for (int j = 0; j < p; j++) {
    Lam(j, 0) = lamfree[j];
    Lam(j, 1) = (j == 0) ? Type(0) : lamfree[p + j - 1];
  }
  Type nll = 0;
  Type out[4];
  for (int i = 0; i < n; i++) {
    Type m1 = z0(i, 0), m2 = z0(i, 1);
    Type h11 = 1, h12 = 0, h22 = 1;
    for (int st = 0; st <= m_out; st++) {
      Type g1 = -m1, g2 = -m2;
      h11 = 1; h12 = 0; h22 = 1;
      for (int j = 0; j < p; j++) {
        Type eta = beta[j] + Lam(j, 0) * m1 + Lam(j, 1) * m2;
        inner_cell(eta, Type(Y(i, j)), sd[j], m_in, zi, lwi, out);
        g1 += out[1] * Lam(j, 0); g2 += out[1] * Lam(j, 1);
        h11 += out[2] * Lam(j, 0) * Lam(j, 0);
        h12 += out[2] * Lam(j, 0) * Lam(j, 1);
        h22 += out[2] * Lam(j, 1) * Lam(j, 1);
      }
      if (st == m_out) break;   // last pass only supplies H at the final mode
      Type det = h11 * h22 - h12 * h12;
      m1 += (h22 * g1 - h12 * g2) / det;
      m2 += (-h12 * g1 + h11 * g2) / det;
    }
    Type r11 = sqrt(h11), r12 = h12 / r11, r22 = sqrt(h22 - r12 * r12);
    Type logdet = -(log(r11) + log(r22));
    Type lse = Type(-INFINITY);
    for (int a = 0; a < ko; a++) for (int b = 0; b < ko; b++) {
      Type x1 = m1 + zo[a] / r11 - r12 / (r11 * r22) * zo[b];
      Type x2 = m2 + zo[b] / r22;
      Type t = lwo[a] + lwo[b] - (x1 * x1 + x2 * x2) / 2 - Type(2 * 0.9189385332046727);
      for (int j = 0; j < p; j++) {
        Type eta = beta[j] + Lam(j, 0) * x1 + Lam(j, 1) * x2;
        inner_cell(eta, Type(Y(i, j)), sd[j], m_in, zi, lwi, out);
        t += out[0];
      }
      lse = logspace_add(lse, t);
    }
    nll -= lse + logdet;
  }
  return nll;
}
