# Experimental calibrated sets for fixed-rank Gaussian communality

The opt-in uses the private coevolution quartet Gaussian likelihood and fitted-null bootstrap. It accepts a complete response matrix, a design, a known unit kernel, known observation variance and two supplied ranks. The result preserves separate grid components and unresolved candidates. Set endpoints between grid points are numerical approximations. The first route is scoped to communality, with new exact constrained adapters needed for direct variance, repeatability and correlation.

The implementation is adapted from the private coevolution + gllvm workspace. The native R engine starts from candidate/gllvmTMB/R/uncertainty-quartet.R. The native Julia engine starts from the audited solver oracle/rescue/uncertainty_quartet.jl. No installed default path has been redirected.

The methods do not establish coverage after rank selection or calibrated full-set coverage in production. Weak information and optimiser differences can change availability. Keep the first implementation local while those issues are reviewed.
