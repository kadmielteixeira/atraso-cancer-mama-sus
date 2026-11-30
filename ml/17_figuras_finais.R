# 17_figuras_finais.R - Parte 4: figuras e tabelas finais da fase de ML, prontas para slides (16:9) e tese.
# Lê só saídas já gravadas em ml/saidas (nenhum modelo é ajustado). Uso (da raiz): Rscript ml/17_figuras_finais.R
suppressPackageStartupMessages({ library(data.table); library(ggplot2) })
dout <- "ml/saidas"; dfin <- "ml/figuras/finais"; dir.create(dfin, showWarnings = FALSE, recursive = TRUE)
tema <- theme_minimal(base_size = 13) + theme(plot.title = element_text(face = "bold"), legend.position = "bottom", panel.grid.minor = element_blank())
COR <- c("Logística" = "#4C78A8", "Multinível" = "#2CA02C", "Random Forest" = "#9467BD", "XGBoost" = "#E45756", "SVM" = "#BAB0AC", "MLP" = "#F2A541")
TES <- c(t2019 = "2019", t2020_21 = "2020–2021", t2022_25 = "2022–2025 (principal)")
salva <- function(g, nome, w = 13.33, h = 7.5) ggsave(file.path(dfin, nome), g, width = w, height = h, dpi = 200, bg = "white")

# 1. AUC (IC 95%) por modelo e teste - conjuntos A e B
d <- fread(file.path(dout, "desempenho_testes_bootstrap.csv"))[conjunto %in% c("A", "B") & metrica == "auc"]
d[, `:=`(teste = factor(TES[grupo], levels = TES), conjunto = fifelse(conjunto == "A", "A (Explicar: paciente + hospital)", "B (Prever: só paciente)"),
         modelo = factor(modelo, levels = rev(names(COR))))]
g <- ggplot(d, aes(valor, modelo, colour = modelo)) + geom_vline(xintercept = 0.5, colour = "grey85") +
  geom_errorbarh(aes(xmin = ic_inf, xmax = ic_sup), height = 0.25) + geom_point(size = 2.5) + facet_grid(conjunto ~ teste, scales = "free_y", space = "free_y") +
  scale_colour_manual(values = COR, guide = "none") + coord_cartesian(xlim = c(0.55, 0.70)) +
  labs(title = "Discriminação por teste temporal (treino 2009–2018)", subtitle = "AUC com IC 95% (bootstrap pareado, B = 200)", x = "AUC", y = NULL) + tema
salva(g, "f1_auc_modelos_testes.png"); fwrite(dcast(d, conjunto + modelo ~ teste, value.var = "valor"), file.path(dout, "final_tab_auc.csv"))

# 2. Calibração: intercepto por modelo e teste (A, A sem ano)
c2 <- fread(file.path(dout, "desempenho_testes_bootstrap.csv"))[conjunto %in% c("A", "A_semano") & metrica == "cal_int"]
c2[, `:=`(teste = factor(TES[grupo], levels = TES), conjunto = fifelse(conjunto == "A", "Com ano", "Sem ano"), modelo = factor(modelo, levels = rev(names(COR))))]
g <- ggplot(c2, aes(valor, modelo, colour = modelo)) + geom_vline(xintercept = 0, linetype = "dashed") +
  geom_errorbarh(aes(xmin = ic_inf, xmax = ic_sup), height = 0.25) + geom_point(size = 2.5) + facet_grid(conjunto ~ teste, scales = "free_y", space = "free_y") +
  scale_colour_manual(values = COR, guide = "none") +
  labs(title = "Calibração em grande (intercepto) – modelo A", subtitle = "< 0: superestima o risco; > 0: subestima. Com o ano, splines extrapolam para cima e árvores ficam no nível de 2018",
       x = "Intercepto de calibração (log-odds)", y = NULL) + tema
salva(g, "f2_calibracao_intercepto.png")

# 3. Fora do município: gradiente por faixa de distância e período
fx <- fread(file.path(dout, "fora_faixas_distancia.csv")); per <- fread(file.path(dout, "fora_periodo.csv"))
f3 <- rbind(fx[, .(faixa, or = or_logistica, ic = ic_log, modelo = "Logística (treino)")], fx[, .(faixa, or = or_multinivel, ic = ic_mult, modelo = "Multinível (treino)")])
f3[, c("lo", "hi") := tstrsplit(ic, "-", type.convert = TRUE)]
f3p <- melt(per[periodo == "t2022_25", .(`1-50` = or_log_1_50, `50-150` = or_log_50_150, `150-300` = or_log_150_300, `>300` = or_log_300mais)], measure.vars = 1:4, variable.name = "faixa", value.name = "or")
f3 <- rbind(f3, f3p[, .(faixa = as.character(faixa), or, ic = NA, modelo = "Logística (2022–2025)", lo = NA, hi = NA)])
f3[, faixa := factor(faixa, levels = c("1-50", "50-150", "150-300", ">300"))]
g <- ggplot(f3, aes(faixa, or, colour = modelo, group = modelo)) + geom_hline(yintercept = 1, colour = "grey60") +
  geom_pointrange(aes(ymin = lo, ymax = hi), position = position_dodge(0.4), na.rm = TRUE) + geom_line(position = position_dodge(0.4)) +
  scale_colour_manual(values = c("#4C78A8", "#2CA02C", "#E45756")) +
  labs(title = "Tratar fora do município: associação cresce com a distância", subtitle = "OR ajustado vs. tratar no próprio município (modelo A sem distância contínua); associação, não efeito causal",
       x = "Distância residência → estabelecimento (km)", y = "OR de início > 60 dias", colour = NULL) + tema
salva(g, "f3_fora_municipio_distancia.png")

# 4. ORs: logística vs. multinível condicional vs. multinível marginal (PA)
om <- fread(file.path(dout, "or_condicional_vs_marginal.csv"))[variavel != "fora_municipio"]
om[, termo := paste0(variavel, ": ", nivel)]
o4 <- melt(om[, .(termo, `Logística` = or_logistica, `Multinível condicional` = or_condicional_mult, `Multinível marginal (PA)` = or_marginal_mult_pa)], id.vars = "termo")
g <- ggplot(o4, aes(value, reorder(termo, value), colour = variable)) + geom_vline(xintercept = 1, colour = "grey60") + geom_point(size = 2.8, alpha = 0.85) +
  scale_x_log10() + scale_colour_manual(values = c("#4C78A8", "#2CA02C", "#98DF8A")) +
  labs(title = "ORs: logística vs. multinível (condicional ao hospital e marginal populacional)", subtitle = "A diferença logística × multinível vem do peso dos hospitais, não da não colapsabilidade",
       x = "OR (escala log)", y = NULL, colour = NULL) + tema
salva(g, "f4_or_logistica_multinivel.png")

# 5. A vs. B (perda sem as informações do hospital)
ab <- fread(file.path(dout, "modelo_A_vs_B.csv"))
ab5 <- melt(ab[, .(teste, modelo, A = A_auc, B = B_auc)], id.vars = c("teste", "modelo"), variable.name = "conjunto", value.name = "auc")
g <- ggplot(ab5, aes(auc, modelo, colour = conjunto)) + geom_line(aes(group = modelo), colour = "grey70") + geom_point(size = 3) + facet_wrap(~teste) +
  scale_colour_manual(values = c(A = "#4C78A8", B = "#F2A541"), labels = c(A = "A (paciente + hospital)", B = "B (só paciente)")) +
  labs(title = "Quanto se perde sem as informações do hospital", subtitle = "AUC do modelo A vs. B nos testes temporais", x = "AUC", y = NULL, colour = NULL) + tema
salva(g, "f5_A_vs_B.png")

# 6. Pós-hoc (se já avaliado): contribuição dos blocos de Andersen
fb <- file.path(dout, "poshoc_desempenho_bootstrap.csv")
if (file.exists(fb)) {
  p <- fread(fb)
  ROT <- c(A0 = "A original", A1 = "+ Paciente (HER2)", A2 = "+ Serviço", A3 = "+ Território", A4 = "+ Taxa histórica hospital (A+)",
           B0 = "B original", B1 = "B + Território", B2 = "+ Taxa região de saúde (B+)")
  p[, `:=`(teste = factor(TES[teste], levels = TES), rot = factor(ROT[etapa], levels = unique(ROT)), familia = fifelse(startsWith(etapa, "A"), "Modelo A", "Modelo B"),
           alg = c(glm = "Logística", mult = "Multinível", xgb = "XGBoost")[algoritmo])]
  g <- ggplot(p, aes(rot, auc, colour = alg, group = alg)) + geom_line() + geom_pointrange(aes(ymin = auc_ic_inf, ymax = auc_ic_sup), size = 0.3) +
    facet_grid(teste ~ familia, scales = "free_x") + scale_colour_manual(values = c(Logística = "#4C78A8", Multinível = "#2CA02C", XGBoost = "#E45756")) +
    labs(title = "PÓS-HOC (exploratório): adição sequencial dos blocos de Andersen", subtitle = "AUC com IC 95% (bootstrap B = 200); variáveis definidas após ver os testes",
         x = NULL, y = "AUC", colour = NULL) + tema + theme(axis.text.x = element_text(angle = 25, hjust = 1))
  salva(g, "f6_poshoc_blocos_andersen.png", h = 9)
}
cat("Figuras finais em", dfin, ":\n"); print(list.files(dfin))
