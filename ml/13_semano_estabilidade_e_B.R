# 13_semano_estabilidade_e_B.R - Parte 2, itens 3 e 4 (D37):
#  (3) estabilidade do multinível "A sem ano" (pendência da limitação 10): Laplace vs. nAGQ = 0, como em 06d (D35);
#  (4) seção do MODELO B (Prever, exploratório): desempenho com as métricas do A nos três testes, curva de
#      calibração e comparação lado a lado A vs. B (quanto se perde sem as informações do hospital).
# Uso (da raiz): Rscript ml/13_semano_estabilidade_e_B.R <saida>
source("ml/modelos_def.R")
suppressPackageStartupMessages(library(ggplot2))
saida <- commandArgs(TRUE)[1]
E <- preparar_modelos(saida); dout <- "ml/saidas"; dfig <- "ml/figuras"
b <- carregar_base(saida); tr <- b[particao == "treino"]; te <- b[particao != "treino"]

# ------------------------------------------------------------------ (3) estabilidade do multinível A sem ano
g1 <- readRDS(file.path(E$dm, "Multinível_A_semano.rds"))
f0 <- file.path(E$dm, "Multinível_A_semano_nAGQ0.rds")
if (file.exists(f0)) g0 <- readRDS(f0) else {
  g0 <- lme4::glmer(update(formula_glm(VARS$A_semano), . ~ . + (1 | cnes)), data = tr, family = binomial, nAGQ = 0,
                    control = lme4::glmerControl(optimizer = "bobyqa")); saveRDS(g0, f0) }
fx <- data.table(termo = names(lme4::fixef(g1)), laplace = lme4::fixef(g1), nagq0 = lme4::fixef(g0))[, dif := laplace - nagq0]
p1 <- predict(g1, te, type = "response", allow.new.levels = TRUE); p0 <- predict(g0, te, type = "response", allow.new.levels = TRUE)
auc_p <- function(p) paste(sprintf("%.5f", sapply(split(seq_along(p), te$particao, drop = TRUE), function(i) auc_roc(te$y[i], p[i]))), collapse = "/")
est <- data.table(modelo = "Multinível A sem ano", max_dif_coef_log_or = max(abs(fx$dif)), mediana_dif_coef = median(abs(fx$dif)),
                  dp_cnes_laplace = lme4::getME(g1, "theta"), dp_cnes_nagq0 = lme4::getME(g0, "theta"),
                  max_dif_prev = max(abs(p1 - p0)), cor_prev = cor(p1, p0), auc_laplace = auc_p(p1), auc_nagq0 = auc_p(p0))
fwrite(est, file.path(dout, "glmer_estabilidade_A_semano.csv")); cat("== (3) Estabilidade do multinível A sem ano\n"); print(t(est))

# ------------------------------------------------------------------ (4) modelo B
d <- fread(file.path(dout, "desempenho_testes_bootstrap.csv"))
ROT <- c(t2019 = "2019", t2020_21 = "2020-2021", t2022_25 = "2022-2025 (principal)")
fmt_ic <- function(v, a, z) sprintf("%.3f (%.3f-%.3f)", v, a, z)
tabB <- dcast(d[conjunto == "B", .(teste = ROT[grupo], modelo, metrica, txt = fmt_ic(valor, ic_inf, ic_sup))], teste + modelo ~ metrica, value.var = "txt")
setcolorder(tabB, c("teste", "modelo", "auc", "auc_pr", "brier", "cal_int", "cal_slope"))
fwrite(tabB, file.path(dout, "modelo_B_desempenho.csv")); cat("\n== (4a) Modelo B - desempenho (IC 95% bootstrap, B = 200)\n"); print(tabB)
# A vs B lado a lado (mesmos modelos; o multinível não existe no B)
ab <- dcast(d[conjunto %in% c("A", "B") & metrica %in% c("auc", "brier", "auc_pr")], grupo + modelo + metrica ~ conjunto, value.var = "valor")[!is.na(B)]
ab[, `:=`(teste = ROT[grupo], perda_sem_hospital = B - A)]
abw <- dcast(ab, teste + modelo ~ metrica, value.var = c("A", "B", "perda_sem_hospital"))
fwrite(abw, file.path(dout, "modelo_A_vs_B.csv")); cat("\n== (4b) A vs. B (perda = B - A; AUC negativa e Brier positivo = pior sem o hospital)\n")
print(abw[, lapply(.SD, function(x) if (is.numeric(x)) round(x, 3) else x)])
# calibração do B
prB <- as.data.table(arrow::read_parquet(file.path(DIR_ML(saida), "previsoes_B.parquet")))
modsB <- c("Logística", "Random Forest", "XGBoost", "SVM", "MLP")
cc <- rbindlist(lapply(names(ROT), function(g) rbindlist(lapply(modsB, function(m) cbind(teste = ROT[[g]], modelo = m,
                 curva_calibracao(prB[particao == g, y], prB[particao == g][[m]]))))))
cc[, teste := factor(teste, levels = ROT)]
g <- ggplot(cc, aes(p_media, y_obs, colour = modelo)) + geom_abline(linetype = "dashed", colour = "grey60") + geom_line() + geom_point(size = 1) +
  facet_wrap(~teste) + coord_equal(xlim = c(0, 1), ylim = c(0, 1)) +
  labs(title = "Calibração por teste temporal - modelo B (só variáveis da paciente)", subtitle = "Decis de risco previsto; linha tracejada = calibração perfeita",
       x = "Probabilidade prevista", y = "Proporção observada > 60 dias", colour = NULL) + theme_minimal(base_size = 11) + theme(legend.position = "top")
ggsave(file.path(dfig, "calibracao_B.png"), g, width = 12, height = 5, dpi = 200, bg = "white")
message("13 concluído")
