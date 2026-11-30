# 06d_glmer_estabilidade.R - estabilidade do multinível A diante do aviso de gradiente (D34):
# compara o ajuste final (Laplace) com o ajuste nAGQ = 0 (aproximação, sem integração no efeito aleatório)
# nos coeficientes, no DP do efeito do hospital e nas previsões dos testes. Diferenças desprezíveis indicam
# que o aviso não altera os resultados. Uso (da raiz): Rscript ml/06d_glmer_estabilidade.R <saida>
source("ml/funcoes_ml.R")
saida <- commandArgs(TRUE)[1]
dm <- file.path(DIR_ML(saida), "modelos")
b <- carregar_base(saida); tr <- b[particao == "treino"]; te <- b[particao != "treino"]
g1 <- readRDS(file.path(dm, "glmer_A.rds"))
f0 <- file.path(dm, "glmer_A_nAGQ0.rds")
if (file.exists(f0)) g0 <- readRDS(f0) else {
  t0 <- Sys.time()
  g0 <- lme4::glmer(update(formula_glm(VARS$A), . ~ . + (1 | cnes)), data = tr, family = binomial, nAGQ = 0,
                    control = lme4::glmerControl(optimizer = "bobyqa"))
  message(sprintf("nAGQ0: %.1f min", as.numeric(difftime(Sys.time(), t0, units = "mins")))); saveRDS(g0, f0)
}
fx <- data.table(termo = names(lme4::fixef(g1)), laplace = lme4::fixef(g1), nagq0 = lme4::fixef(g0))[, dif := laplace - nagq0]
p1 <- predict(g1, te, type = "response", allow.new.levels = TRUE); p0 <- predict(g0, te, type = "response", allow.new.levels = TRUE)
p1f <- predict(g1, te, type = "response", re.form = NA); p0f <- predict(g0, te, type = "response", re.form = NA)
res <- data.table(
  max_dif_coef_log_or = max(abs(fx$dif)), mediana_dif_coef = median(abs(fx$dif)),
  dp_cnes_laplace = lme4::getME(g1, "theta"), dp_cnes_nagq0 = lme4::getME(g0, "theta"),
  max_dif_prev = max(abs(p1 - p0)), p99_dif_prev = quantile(abs(p1 - p0), .99), cor_prev = cor(p1, p0),
  max_dif_prev_fixos = max(abs(p1f - p0f)),
  auc_laplace = sapply(split(seq_along(p1), te$particao, drop = TRUE), function(i) auc_roc(te$y[i], p1[i])) |> paste(collapse = "/"),
  auc_nagq0 = sapply(split(seq_along(p0), te$particao, drop = TRUE), function(i) auc_roc(te$y[i], p0[i])) |> paste(collapse = "/"))
print(t(res)); print(fx[order(-abs(dif))][1:10])
fwrite(res, "ml/saidas/glmer_estabilidade.csv"); fwrite(fx, "ml/saidas/glmer_estabilidade_coef.csv")
