# 04_sarima_corrigido.R - correção do contrafactual da pandemia (D39).
# Problema do original (R/03_analises.R, fig_contrafactual): escolhia por AIC entre modelos com d = 0 e d = 1,
# cujas verossimilhanças não são comparáveis (a diferenciação muda os dados modelados).
# Correção: d e D definidos ANTES por testes na série pré-pandemia (KPSS/ADF; OCSB/Canova-Hansen); depois
# auto.arima só com esse d e D (stepwise = FALSE, approximation = FALSE). Diagnóstico de resíduos (Ljung-Box, ACF),
# validação com origem móvel no pré-pandemia contra ETS, sensibilidades (escala logit; ETS).
# Série: desfecho principal (prévia + paliativa estádio IV), mensal, treino até fev/2020. Associação temporal, não efeito causal.
# Uso (da raiz): Rscript R/04_sarima_corrigido.R
suppressPackageStartupMessages({ library(data.table); library(ggplot2); library(forecast) })
set.seed(20121122)
dsai <- "resultados/sarima_corrigido"; dir.create(dsai, showWarnings = FALSE, recursive = TRUE)
INICIO <- as.IDate("2020-03-01")
s <- fread("resultados/fig1_serie_principal.csv")[, mes_diag := as.IDate(mes_diag)]
grade <- data.table(mes_diag = as.IDate(seq(as.Date(min(s$mes_diag)), as.Date(max(s$mes_diag)), by = "month")))
y <- s[grade, on = "mes_diag"][, prop := zoo::na.approx(prop, maxgap = 2, na.rm = FALSE)]     # igual ao original
pre <- y[mes_diag < INICIO & !is.na(prop)]; pos <- y[mes_diag >= INICIO]
ts_pre <- ts(pre$prop, frequency = 12, start = c(year(pre$mes_diag[1]), month(pre$mes_diag[1])))
h <- nrow(pos)
logit <- function(p) log(p / (1 - p)); expit <- function(x) 1 / (1 + exp(-x))
cat(sprintf("Série pré-pandemia: %s a %s (%d meses); pós: %d meses\n", min(pre$mes_diag), max(pre$mes_diag), nrow(pre), h))

# ------------------------------------------------------------------ 1. ordens de diferenciação por testes (regra fixada antes)
# Regra: D pelo OCSB (padrão do forecast), conferido pelo Canova-Hansen; d na série já diferenciada sazonalmente (se D = 1)
# pelo KPSS (padrão), conferido pelo ADF. Discordância é reportada; vale o teste-padrão.
testes <- function(x, rot) {
  D_ocsb <- nsdiffs(x, test = "ocsb"); D_ch <- nsdiffs(x, test = "ch")
  xs <- if (D_ocsb > 0) diff(x, lag = 12, differences = D_ocsb) else x
  d_kpss <- ndiffs(xs, test = "kpss"); d_adf <- ndiffs(xs, test = "adf"); d_pp <- ndiffs(xs, test = "pp")
  data.table(serie = rot, D_ocsb, D_canova_hansen = D_ch, d_kpss, d_adf, d_pp, D_usado = D_ocsb, d_usado = d_kpss)
}
tt <- rbind(testes(ts_pre, "proporção"), testes(logit(ts_pre), "logit"))
fwrite(tt, file.path(dsai, "testes_diferenciacao.csv")); cat("\n== Testes de diferenciação (pré-pandemia)\n"); print(tt)

# ------------------------------------------------------------------ 2. modelos
ajusta <- function(x, d, D) auto.arima(x, d = d, D = D, seasonal = TRUE, stepwise = FALSE, approximation = FALSE, method = "ML")
m_sar <- ajusta(ts_pre, tt[1, d_usado], tt[1, D_usado])
m_log <- ajusta(logit(ts_pre), tt[2, d_usado], tt[2, D_usado])
m_ets <- ets(ts_pre)
m_ets_log <- ets(logit(ts_pre))
# sensibilidade: KPSS (d = 1) e ADF/PP (d = 0) discordam - típico de série estacionária em torno de tendência.
# Alternativa d = 0 com tendência linear determinística (regressão com erros ARMA sazonais)
tempo_pre <- seq_along(ts_pre); tempo_pos <- length(ts_pre) + seq_len(h)
m_d0 <- auto.arima(ts_pre, d = 0, D = 0, xreg = cbind(tendencia = tempo_pre), seasonal = TRUE, stepwise = FALSE, approximation = FALSE, method = "ML")
cat("\n== Modelos escolhidos\n")
mods <- data.table(modelo = c("SARIMA (proporção) - PRINCIPAL", "SARIMA (logit)", "ETS (proporção)", "ETS (logit)", "SARIMA d = 0 + tendência linear"),
                   especificacao = c(forecast:::arima.string(m_sar), forecast:::arima.string(m_log), m_ets$method, m_ets_log$method, forecast:::arima.string(m_d0)),
                   aic = c(m_sar$aic, m_log$aic, m_ets$aic, m_ets_log$aic, m_d0$aic))
print(mods)

# ------------------------------------------------------------------ 3. diagnóstico de resíduos
lb <- function(m, rot) { r <- residuals(m); k <- length(coef(m))
  rbindlist(lapply(c(12, 24), function(L) { t <- Box.test(r, lag = L, type = "Ljung-Box", fitdf = if (inherits(m, "Arima")) length(m$coef) else 0)
    data.table(modelo = rot, lag = L, estatistica = unname(t$statistic), p_valor = t$p.value) })) }
diag <- rbind(lb(m_sar, "SARIMA (proporção)"), lb(m_log, "SARIMA (logit)"), lb(m_ets, "ETS (proporção)"), lb(m_ets_log, "ETS (logit)"), lb(m_d0, "SARIMA d = 0 + tendência"))
fwrite(diag, file.path(dsai, "ljung_box.csv")); cat("\n== Ljung-Box dos resíduos\n"); print(diag)
png(file.path(dsai, "diagnostico_residuos_sarima.png"), width = 2400, height = 1500, res = 200)
par(mfrow = c(2, 2)); r <- residuals(m_sar)
plot(r, main = paste("Resíduos -", forecast:::arima.string(m_sar)), ylab = "resíduo"); abline(h = 0, lty = 2)
acf(r, lag.max = 36, main = "ACF dos resíduos"); pacf(r, lag.max = 36, main = "PACF dos resíduos")
qqnorm(r, main = "Q-Q normal"); qqline(r); dev.off()

# ------------------------------------------------------------------ 4. validação com origem móvel (pré-pandemia), h = 1..12
# Janela expansiva a partir de 72 meses; SARIMA com a ORDEM escolhida (reestimada a cada origem) vs. ETS (reselecionado).
f_sar <- function(x, h) forecast(Arima(x, order = m_sar$arma[c(1, 6, 2)], seasonal = list(order = m_sar$arma[c(3, 7, 4)], period = 12),
                                       include.mean = any(c("intercept", "mean") %in% names(coef(m_sar))), include.drift = "drift" %in% names(coef(m_sar)), method = "ML"), h = h)
f_ets <- function(x, h) forecast(ets(x), h = h)
f_snaive <- function(x, h) snaive(x, h = h)
e_sar <- tsCV(ts_pre, f_sar, h = 12, initial = 72); e_ets <- tsCV(ts_pre, f_ets, h = 12, initial = 72); e_sn <- tsCV(ts_pre, f_snaive, h = 12, initial = 72)
cvt <- rbindlist(lapply(list(SARIMA = e_sar, ETS = e_ets, `Sazonal ingênuo` = e_sn), function(e)
  data.table(h = 1:12, rmse_pp = 100 * sqrt(colMeans(e^2, na.rm = TRUE)), mae_pp = 100 * colMeans(abs(e), na.rm = TRUE))), idcol = "modelo")
cv_res <- cvt[, .(rmse_medio_pp = mean(rmse_pp), mae_medio_pp = mean(mae_pp), rmse_h1_pp = rmse_pp[h == 1], rmse_h12_pp = rmse_pp[h == 12]), by = modelo]
fwrite(cvt, file.path(dsai, "validacao_origem_movel.csv")); cat("\n== Validação com origem móvel (pré-pandemia; erro em pontos percentuais)\n"); print(cv_res)

# ------------------------------------------------------------------ 5. contrafactual
prev <- function(m, rot, escala = c("prop", "logit"), xreg = NULL) { escala <- match.arg(escala); f <- if (is.null(xreg)) forecast(m, h = h, level = 95) else forecast(m, xreg = xreg, level = 95)
  tr <- if (escala == "logit") expit else function(z) z
  data.table(mes_diag = pos$mes_diag, observado = pos$prop, previsto = pmin(pmax(tr(as.numeric(f$mean)), 0), 1),
             ic95_inf = pmin(pmax(tr(as.numeric(f$lower)), 0), 1), ic95_sup = pmin(pmax(tr(as.numeric(f$upper)), 0), 1), modelo = rot) }
cf <- rbind(prev(m_sar, "SARIMA corrigido (proporção)"), prev(m_log, "SARIMA corrigido (logit)", "logit"),
            prev(m_ets, "ETS (proporção)"), prev(m_ets_log, "ETS (logit)", "logit"),
            prev(m_d0, "SARIMA d = 0 + tendência linear", xreg = cbind(tendencia = tempo_pos)))
antigo <- fread("resultados/fig2_contrafactual_principal.csv")[, .(mes_diag = as.IDate(mes_diag), observado, previsto = previsto_sem_pandemia, ic95_inf, ic95_sup, modelo = "Original: ARIMA(2,0,2)(1,0,1)[12] (AIC com d misturado)")]
cf <- rbind(antigo, cf)[, dif_pp := 100 * (observado - previsto)]
fwrite(cf, file.path(dsai, "contrafactual_todos.csv"))
per <- function(a, b) cf[between(mes_diag, as.IDate(a), as.IDate(b)), .(dif_pp = mean(dif_pp, na.rm = TRUE)), by = modelo]
tab <- Reduce(function(a, b) merge(a, b, by = "modelo", sort = FALSE), list(
  per("2020-03-01", "2020-12-01")[, .(modelo, `mar-dez/2020` = dif_pp)], per("2021-01-01", "2021-12-01")[, .(modelo, `2021` = dif_pp)],
  per("2022-01-01", "2099-12-01")[, .(modelo, `2022 em diante` = dif_pp)],
  cf[, .(fora_ic95 = sum(observado > ic95_sup | observado < ic95_inf, na.rm = TRUE), meses = .N), by = modelo]))
tab <- merge(tab, rbind(data.table(modelo = antigo$modelo[1], especificacao = "ARIMA(2,0,2)(1,0,1)[12] with non-zero mean"),
                        data.table(modelo = unique(cf$modelo)[-1], especificacao = mods$especificacao)), by = "modelo", sort = FALSE)
fwrite(tab, file.path(dsai, "contrafactual_tabela_antigo_vs_novo.csv"))
cat("\n== Contrafactual: observado - previsto (pontos percentuais), antigo vs. novo\n"); print(tab[, lapply(.SD, function(x) if (is.numeric(x)) round(x, 1) else x)])

# ------------------------------------------------------------------ 6. figura (antigo vs. novo)
COR <- c("Original: ARIMA(2,0,2)(1,0,1)[12] (AIC com d misturado)" = "grey55", "SARIMA corrigido (proporção)" = "#E07B00",
         "SARIMA corrigido (logit)" = "#9C5BCD", "ETS (proporção)" = "#2A9D8F", "ETS (logit)" = "#76C7BE", "SARIMA d = 0 + tendência linear" = "#C2185B")
novo <- cf[modelo == "SARIMA corrigido (proporção)"]
g <- ggplot() +
  geom_ribbon(data = novo, aes(as.Date(mes_diag), ymin = ic95_inf, ymax = ic95_sup), fill = "#E07B00", alpha = .15) +
  geom_line(data = y[mes_diag >= as.IDate("2015-01-01")], aes(as.Date(mes_diag), prop), colour = "#1F4E9A", linewidth = .8, na.rm = TRUE) +
  geom_line(data = cf, aes(as.Date(mes_diag), previsto, colour = modelo, linetype = modelo == "SARIMA corrigido (proporção)"), linewidth = .9) +
  geom_vline(xintercept = as.Date(INICIO), linetype = "dotted", colour = "grey40") +
  scale_colour_manual(NULL, values = COR) + scale_linetype_manual(values = c(`TRUE` = "solid", `FALSE` = "dashed"), guide = "none") +
  scale_y_continuous(labels = function(x) paste0(round(100 * x), "%")) +
  labs(title = "Contrafactual da pandemia - desfecho principal (prévia + paliativa estádio IV)",
       subtitle = sprintf("Azul: observado. Principal corrigido: %s (faixa = IC 95%%). Treino até fev/2020. Associação temporal, não efeito causal.", forecast:::arima.string(m_sar)),
       x = "Mês do diagnóstico", y = "Iniciaram após 60 dias") +
  theme_minimal(base_size = 12) + theme(legend.position = "bottom", legend.direction = "vertical")
ggsave(file.path(dsai, "fig2_contrafactual_corrigido.png"), g, width = 12, height = 7, dpi = 200, bg = "white")
writeLines(capture.output(print(mods), print(tt), print(cv_res), print(tab)), file.path(dsai, "resumo_sarima_corrigido.txt"))
message("04 concluído")
