# Run with julia --project=<instantiated GLLVModels.jl checkout> gen-w50-rrr.jl
# Reference for test-w50-rrr.R: Julia 1.13.5, GLLVModels.jl 75a7a9e132395b1a364545b2f24b740650a7e099.
using GLLVModels, Distributions

function fixture(name)
    rows = split.(readlines(joinpath(@__DIR__, "data-xcov-$name.csv"))[2:end], ',')
    @assert length(rows) == 500
    Y = zeros(Int, 5, 100)
    X = zeros(100, 2)
    for (i, row) in enumerate(rows)
        t, s = mod1(i, 5), cld(i, 5)
        @assert parse(Int, row[1]) == s && strip(row[2], '"') == "t$t"
        Y[t, s] = parse(Int, row[3])
        x = parse.(Float64, row[4:5])
        t == 1 ? X[s, :] = x : @assert X[s, :] == x
    end
    Y, X
end

for (name, family) in (("poisson", Poisson()), ("binomial", Binomial()))
    Y, X = fixture(name)
    for grouped in (false, true)
        grouped && name == "poisson" && continue
        N = grouped ? [2 + mod(t + s, 3) for t in 1:5, s in 1:100] : nothing
        y = grouped ? Y + circshift(Y, (0, 1)) : Y
        fit = fit_rrr_gllvm(y; family, X, K = 1, N)
        @assert fit.converged
        println(name, " grouped=", grouped, " logLik=", fit.loglik)
        println("beta: ", join(fit.β, ", "))
        println("slopes: ", join(vec(fit.Λ * fit.B'), ", "))
        println("means at first site: ", join(predict(fit, X[1:1, :]), ", "))
    end
end

let (Y, X) = fixture("poisson")
    X = hcat(X, X[:, 1] .* X[:, 2], X[:, 1].^2)
    fit = fit_rrr_gllvm(Y; X, K = 2)
    @assert fit.converged
    println("poisson K=2 logLik=", fit.loglik)
    println("beta: ", join(fit.β, ", "))
    println("slopes: ", join(vec(fit.Λ * fit.B'), ", "))
end
