# 06c_convergencia_glmer.R - checa a convergência dos multiníveis (D34). O teste padrão do lme4 usa o gradiente
# ABSOLUTO (tol 0,002), que tende a falso alarme com n grande; o diagnóstico recomendado pelos autores do lme4 é o
# gradiente RELATIVO (passo de Newton, solve(H, g)) < 0,001, e comparar com um reajuste partindo da solução final.
# Uso (da raiz): Rscript ml/06c_convergencia_glmer.R <saida>
source("ml/funcoes_ml.R")
saida <- commandArgs(TRUE)[1]
dm <- file.path(DIR_ML(saida), "modelos")
res <- rbindlist(lapply(c(A = "glmer_A.rds", A_semano = "Multinível_A_semano.rds"), function(f) {
  g <- readRDS(file.path(dm, f))
  d <- g@optinfo$derivs
  rel <- max(abs(solve(d$Hessian, d$gradient)))
  sc <- lme4::getME(g, "theta")
  data.table(arquivo = f, n = nrow(g@frame), n_cnes = length(unique(g@frame$cnes)), grad_abs_max = max(abs(d$gradient)),
             grad_relativo_max = rel, singular = lme4::isSingular(g), dp_cnes = unname(sc), loglik = as.numeric(logLik(g)))
}))
print(res)
fwrite(res, "ml/saidas/convergencia_glmer.csv")
