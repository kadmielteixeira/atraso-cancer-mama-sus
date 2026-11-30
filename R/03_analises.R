# 03_analises.R - desfechos (D17/D22), sensibilidades (D24), figuras, fluxograma STROBE/RECORD e resumo.txt.
# Tudo descritivo/associativo: nenhuma figura ou número deve ser lido como efeito causal.
suppressPackageStartupMessages({ library(ggplot2); library(survival) })

tema <- function() {
  theme_minimal(base_size = 10) +
    theme(plot.title = element_text(face = "bold", size = 13, colour = TXT1, hjust = 0),
          plot.subtitle = element_text(size = 9.5, colour = TXT2, hjust = 0),
          plot.title.position = "plot", axis.text = element_text(colour = TXT2, size = 9),
          axis.title = element_text(colour = TXT2), panel.grid.major.x = element_blank(),
          panel.grid.minor = element_blank(), panel.grid.major.y = element_line(colour = GRADE, linewidth = .4),
          axis.line = element_line(colour = "#bbbbbb", linewidth = .4),
          legend.position = "top", legend.justification = "left", legend.text = element_text(colour = TXT2, size = 9),
          legend.title = element_text(colour = TXT2, size = 9), plot.background = element_rect(fill = "white", colour = NA))
}
salvar <- function(g, arq, w = 11, h = 5.2) ggsave(arq, g, width = w, height = h, dpi = 150, bg = "white")
pct_eixo <- scales::label_percent(accuracy = 1, decimal.mark = ",")
UF_IBGE <- c("11" = "RO", "12" = "AC", "13" = "AM", "14" = "RR", "15" = "PA", "16" = "AP", "17" = "TO", "21" = "MA", "22" = "PI",
             "23" = "CE", "24" = "RN", "25" = "PB", "26" = "PE", "27" = "AL", "28" = "SE", "29" = "BA", "31" = "MG", "32" = "ES",
             "33" = "RJ", "35" = "SP", "41" = "PR", "42" = "SC", "43" = "RS", "50" = "MS", "51" = "MT", "52" = "GO", "53" = "DF")

# ---------------------------------------------------------------- tabelas
# n, proporção > 60 dias com IC 95% (Wilson) e mediana (p25-p75) do intervalo
resumo_pop <- function(d, by = NULL) {
  f <- function(x, n) { if (!n) return(list(NA_real_, NA_real_)); z <- 1.959964; p <- x / n
    c0 <- (p + z^2 / (2 * n)) / (1 + z^2 / n); h <- z * sqrt(p * (1 - p) / n + z^2 / (4 * n^2)) / (1 + z^2 / n)
    list(c0 - h, c0 + h) }
  d[, { ic <- f(sum(mais_60d), .N)
        .(n = .N, n_mais_60d = sum(mais_60d), pct_mais_60d = round(100 * mean(mais_60d), 1),
          ic95_inf = round(100 * ic[[1]], 1), ic95_sup = round(100 * ic[[2]], 1),
          mediana_dias = as.numeric(median(atraso_dias)), p25 = as.numeric(quantile(atraso_dias, .25)),
          p75 = as.numeric(quantile(atraso_dias, .75))) }, keyby = by]
}
texto_tab <- function(t) paste(capture.output(print(t, row.names = FALSE, class = FALSE)), collapse = "\n")

# ---------------------------------------------------------------- figuras
fig_serie <- function(dados, arq, titulo, rotulo) {
  s <- dados[, .(n = .N, prop = mean(mais_60d)), keyby = mes_diag][n >= 30]   # meses com poucos casos ficam instáveis
  s[, media_12m := if (.N >= 6) zoo::rollapply(prop, 12, mean, align = "center", partial = 6, fill = NA) else NA_real_]
  fwrite(s, sub("\\.png$", ".csv", arq))
  if (nrow(s) < 2) return(s)
  sg <- s[data.table(mes_diag = as.IDate(seq(as.Date(min(s$mes_diag)), as.Date(max(s$mes_diag)), by = "month"))), on = "mes_diag"]
  g <- ggplot(sg, aes(as.Date(mes_diag))) +
    geom_line(aes(y = prop, colour = "Proporção mensal"), linewidth = .5, alpha = .55) +
    geom_line(aes(y = media_12m, colour = "Média móvel de 12 meses"), linewidth = 1.1, na.rm = TRUE) +
    geom_vline(xintercept = as.Date(INICIO_COVID), linetype = "dashed", colour = CINZA_REF, linewidth = .4) +
    annotate("text", x = as.Date(INICIO_COVID), y = Inf, label = "  Pandemia (mar/2020)", hjust = 0, vjust = 1.5, size = 3, colour = TXT2) +
    scale_colour_manual(NULL, values = c("Proporção mensal" = AZUL, "Média móvel de 12 meses" = AZUL),
                        breaks = c("Proporção mensal", "Média móvel de 12 meses")) +
    scale_y_continuous(labels = pct_eixo) +
    labs(title = titulo, subtitle = sprintf("SIA/SUS (APAC). %s. n = %s pacientes em %d meses com 30+ casos (lacunas = meses omitidos).",
                                            rotulo, br(sum(s$n)), nrow(s)),
         x = "Mês do diagnóstico", y = "Iniciaram após 60 dias") + tema()
  salvar(g, arq)
  s
}

fig_contrafactual <- function(s, arq, titulo, log = message) {
  if (nrow(s) < 2) { log("  (série vazia - pulando contrafactual)"); return(invisible()) }
  grade <- data.table(mes_diag = as.IDate(seq(as.Date(min(s$mes_diag)), as.Date(max(s$mes_diag)), by = "month")))
  y <- s[grade, on = "mes_diag"]
  y[, prop := zoo::na.approx(prop, maxgap = 2, na.rm = FALSE)]
  pre <- y[mes_diag < INICIO_COVID & !is.na(prop)]; pos <- y[mes_diag >= INICIO_COVID]
  if (nrow(pre) < 36 || nrow(pos) < 3) {
    log(sprintf("  (série curta demais para o contrafactual: %d meses pré-pandemia, mínimo 36 - pulando)", nrow(pre)))
    return(invisible())
  }
  ts_pre <- ts(pre$prop, frequency = 12, start = c(year(pre$mes_diag[1]), month(pre$mes_diag[1])))
  melhor <- NULL
  for (p in 0:2) for (d in 0:1) for (q in 0:2) for (P in 0:1) for (Q in 0:1) {   # grade do script original
    m <- tryCatch(forecast::Arima(ts_pre, order = c(p, d, q), seasonal = c(P, 0, Q), method = "ML"), error = function(e) NULL)
    if (!is.null(m) && (is.null(melhor) || m$aic < melhor$aic)) melhor <- m
  }
  prev <- forecast::forecast(melhor, h = nrow(pos), level = 95)
  tab <- data.table(mes_diag = pos$mes_diag, observado = pos$prop,
                    previsto_sem_pandemia = pmin(pmax(as.numeric(prev$mean), 0), 1),
                    ic95_inf = pmin(pmax(as.numeric(prev$lower), 0), 1), ic95_sup = pmin(pmax(as.numeric(prev$upper), 0), 1))
  tab[, diferenca_pp := (observado - previsto_sem_pandemia) * 100]
  fwrite(tab, sub("\\.png$", ".csv", arq))
  nome_mod <- forecast:::arima.string(melhor)
  ano <- function(a, b) tab[between(mes_diag, as.IDate(a), as.IDate(b)), mean(diferenca_pp, na.rm = TRUE)]
  log(sprintf("  %s (AIC %.1f). Observado - previsto (p.p.): mar-dez/2020 %+.1f | 2021 %+.1f | 2022 em diante %+.1f | fora do IC95: %d de %d meses",
              nome_mod, melhor$aic, ano("2020-03-01", "2020-12-01"), ano("2021-01-01", "2021-12-01"), ano("2022-01-01", "2099-01-01"),
              tab[, sum(observado > ic95_sup | observado < ic95_inf, na.rm = TRUE)], nrow(tab)))
  g <- ggplot() +
    geom_ribbon(data = tab, aes(as.Date(mes_diag), ymin = ic95_inf, ymax = ic95_sup, fill = "IC 95% da previsão"), alpha = .18) +
    geom_line(data = y, aes(as.Date(mes_diag), prop, colour = "Observado"), linewidth = .8, na.rm = TRUE) +
    geom_line(data = tab, aes(as.Date(mes_diag), previsto_sem_pandemia, colour = "Previsto sem pandemia (SARIMA)"), linetype = "dashed", linewidth = 1) +
    geom_vline(xintercept = as.Date(INICIO_COVID), linetype = "dotted", colour = CINZA_REF) +
    scale_colour_manual(NULL, values = c("Observado" = AZUL, "Previsto sem pandemia (SARIMA)" = LARANJA)) +
    scale_fill_manual(NULL, values = c("IC 95% da previsão" = LARANJA)) +
    scale_y_continuous(labels = pct_eixo) +
    labs(title = titulo,
         subtitle = sprintf("Modelo treinado até fev/2020 e projetado adiante. %s. Associação temporal, não efeito causal.", nome_mod),
         x = "Mês do diagnóstico", y = "Iniciaram após 60 dias") + tema()
  salvar(g, arq)
  invisible(tab)
}

curva_km <- function(fit, rotulo) {
  s <- summary(fit, censored = TRUE)
  st <- if (is.null(s$strata)) rep(rotulo, length(s$time)) else sub("^[^=]*=", "", as.character(s$strata))
  d <- data.table(tempo = s$time, sobrev = s$surv, inf = s$lower, sup = s$upper, grupo = st)
  rbind(d[, .(tempo = 0, sobrev = 1, inf = 1, sup = 1), by = grupo], d, use.names = TRUE)
}

# KM do tempo até o início (todas as pacientes têm o evento): painel geral + painel por grupo
fig_km_grupo <- function(dados, var, cores, arq, titulo, rotulo, log = message) {
  lim60 <- LIMIAR_DIAS / DIAS_MES
  d0 <- curva_km(survfit(Surv(atraso_meses, rep(1, nrow(dados))) ~ 1, data = dados), "Todas")
  p60 <- mean(dados$mais_60d)
  dd <- copy(dados)[, g := get(var)]
  niveis <- intersect(names(cores), unique(dd$g)); dd <- dd[g %in% niveis]
  p_txt <- tryCatch({
    lr <- survdiff(Surv(atraso_meses, rep(1, nrow(dd))) ~ g, data = dd)
    p <- pchisq(lr$chisq, length(lr$n) - 1, lower.tail = FALSE)
    if (p < 0.001) "p < 0,001" else sprintf("p = %s", formatC(p, format = "f", digits = 3, decimal.mark = ","))
  }, error = function(e) "log-rank indisponível")
  d1 <- curva_km(survfit(Surv(atraso_meses, rep(1, nrow(dd))) ~ g, data = dd), "")
  d1[, grupo := factor(grupo, levels = niveis)]
  ns <- dd[, .N, by = g]; rot <- setNames(sprintf("%s (n=%s)", ns$g, br(ns$N)), ns$g)
  base <- list(geom_vline(xintercept = lim60, linetype = "dashed", colour = CINZA_REF, linewidth = .4),
               scale_y_continuous(labels = pct_eixo, limits = c(0, 1.02)), coord_cartesian(xlim = c(0, 24)),
               labs(x = "Meses desde o diagnóstico"), tema())
  g0 <- ggplot(d0, aes(tempo, sobrev)) + geom_ribbon(aes(ymin = inf, ymax = sup), fill = AZUL, alpha = .15) +
    geom_step(colour = AZUL, linewidth = 1) + base +
    annotate("text", x = lim60 + 1, y = min(p60 + .2, .95), hjust = 0, size = 3.2, colour = TXT1,
             label = sprintf("%s ainda sem\niniciar aos 60 dias", pct(p60, 0))) +
    labs(title = titulo, subtitle = sprintf("%s. n = %s. Linha tracejada = 60 dias.", rotulo, br(nrow(dados))),
         y = "Proporção que ainda não iniciou")
  g1 <- ggplot(d1, aes(tempo, sobrev, colour = grupo)) + geom_step(linewidth = 1) + base +
    scale_colour_manual(NULL, values = cores[niveis], labels = rot, drop = TRUE) +
    labs(title = sprintf("Por %s", tolower(sub("_.*", "", var))), subtitle = sprintf("Teste log-rank: %s.", p_txt), y = NULL)
  ggsave(arq, gridExtra::arrangeGrob(g0, g1, ncol = 2), width = 13, height = 5.2, dpi = 150, bg = "white")
}

fig_fluxograma <- function(fl, arq) {
  caixa <- function(x, y, txt, w = 5.6, h = 0.9, cor = "#f4f7fb", borda = "#9fb3c8")
    list(annotate("rect", xmin = x - w / 2, xmax = x + w / 2, ymin = y - h / 2, ymax = y + h / 2, fill = cor, colour = borda, linewidth = .4),
         annotate("text", x = x, y = y, label = txt, size = 3, colour = TXT1, lineheight = .95))
  seta <- function(x0, y0, x1, y1) annotate("segment", x = x0, y = y0, xend = x1, yend = y1, colour = "#7a8ea3",
                                            arrow = grid::arrow(length = grid::unit(.12, "cm")), linewidth = .4)
  n <- function(k) br(fl[[k]])
  ys <- c(14, 12.4, 10.8, 9.2, 7.6, 6.0, 4.4, 2.8, 1.2)
  principal <- c(
    sprintf("APACs de quimioterapia com CID C50, SIA/SUS %s\n%s registros | %s CNS", fl$periodo, n("reg0"), n("cns0")),
    sprintf("Mulheres, CNS e competência válidos\n%s registros | %s pacientes", n("reg3"), n("cns3")),
    sprintf("Casos incidentes (1ª APAC após washout de %d meses)\n%s pacientes", fl$washout, n("incid")),
    sprintf("Datas plausíveis e diagnóstico na janela %s\n%s pacientes", fl$janela_txt, n("janela_pac")),
    sprintf("Intervalo diagnóstico-início de 0 a %s dias\n%s pacientes (coorte de incidentes)", fl$limite, n("coorte")),
    sprintf("Finalidade SIGTAP da 1ª APAC nos grupos de análise\n%s pacientes", n("com_grupo")),
    sprintf("Terapia sistêmica prévia ou paliativa\n%s pacientes", n("prev_pal")),
    sprintf("DESFECHO PRINCIPAL: prévia (qualquer estádio) + paliativa estádio IV\n%s pacientes", n("principal")),
    sprintf("Prévia: quimio/alvo %s | hormônio %s\nPaliativa IV: quimio/alvo %s | hormônio %s",
            n("prev_q"), n("prev_h"), n("palIV_q"), n("palIV_h")))
  excl <- list(
    c(1.6, sprintf("Excluídos: sem CNS, sexo masculino ou\ncompetência inválida: %s registros", br(fl$reg0 - fl$reg3))),
    c(3.2, sprintf("Excluídas: 1ª APAC no período de washout\n(prováveis casos prevalentes): %s", br(fl$cns3 - fl$incid))),
    c(4.8, sprintf("Excluídas: datas ausentes/implausíveis ou\ndiagnóstico fora da janela: %s", br(fl$incid - fl$janela_pac))),
    c(6.4, sprintf("Excluídas: intervalo negativo %s\nou acima de %s dias %s", n("negativo"), fl$limite, n("acima"))),
    c(8.0, sprintf("Excluídas: finalidade fora dos grupos\n(outros tumores/sem procedimento): %s", n("outra"))),
    c(9.6, sprintf("Adjuvante (cirurgia não observável antes): %s\nquimio/alvo %s -> desfecho SECUNDÁRIO\nhormônio %s -> descritivo",
                   n("adj"), n("adj_q"), n("adj_h"))),
    c(11.2, sprintf("Paliativa fora do principal: %s\nestádio 0-III %s | estádio não informado %s\n(entram na sensibilidade i)",
                    n("pal_fora"), n("pal_nao_iv"), n("pal_sem_est"))))
  g <- ggplot() + xlim(-3.2, 9.5) + ylim(0.4, 14.8) + theme_void() +
    theme(plot.background = element_rect(fill = "white", colour = NA), plot.title = element_text(face = "bold", size = 12, hjust = 0)) +
    labs(title = "Fluxograma de seleção da coorte (STROBE/RECORD)")
  for (i in seq_along(principal)) {
    g <- g + caixa(0.9, ys[i], principal[i], cor = if (i == 8) "#e3eefb" else "#f4f7fb", borda = if (i == 8) AZUL else "#9fb3c8")
    if (i > 1) g <- g + seta(0.9, ys[i - 1] - .45, 0.9, ys[i] + .45)
  }
  for (k in seq_along(excl)) {
    yk <- (ys[k] + ys[k + 1]) / 2
    g <- g + seta(0.9, yk, 4.1, yk) + caixa(6.6, yk, excl[[k]][2], w = 5.2, h = 1.0, cor = "#fbf4ef", borda = "#e0b49a")
  }
  ggsave(arq, g, width = 11, height = 11, dpi = 150, bg = "white")
}

fig_comparacao <- function(p, s1, arq) {
  a <- rbind(resumo_pop(p, "ano_diag")[, def := "Principal (paliativa só estádio IV)"],
             resumo_pop(s1, "ano_diag")[, def := "Sensibilidade (i): todas as paliativas"])
  a <- a[n >= 30]
  g <- ggplot(a, aes(ano_diag, pct_mais_60d / 100, colour = def)) +
    geom_ribbon(aes(ymin = ic95_inf / 100, ymax = ic95_sup / 100, fill = def), alpha = .12, colour = NA) +
    geom_line(linewidth = 1) + geom_point(size = 1.6) +
    scale_colour_manual(NULL, values = c(AZUL, LARANJA)) + scale_fill_manual(NULL, values = c(AZUL, LARANJA), guide = "none") +
    scale_y_continuous(labels = pct_eixo) + scale_x_continuous(breaks = scales::breaks_pretty(10)) +
    labs(title = "Descumprimento do prazo de 60 dias: principal vs. sensibilidade (i)",
         subtitle = "Terapia sistêmica como 1º tratamento. A distância entre as linhas é o efeito de incluir paliativas fora do estádio IV (prováveis recidivas).",
         x = "Ano do diagnóstico", y = "Iniciaram após 60 dias (IC 95%)") + tema()
  salvar(g, arq)
}

fig_sim <- function(saida, dir_fig, log = message) {
  sim <- ler_pasta(file.path(saida, "brutos_filtrados", "SIM"), colunas = "DTOBITO")
  if (!nrow(sim)) { log("  (sem dados do SIM - pulando)"); return(invisible()) }
  sim[, dt := as.IDate(sprintf("%08s", DTOBITO), format = "%d%m%Y")]
  n_inv <- sum(is.na(sim$dt)); sim <- sim[!is.na(dt)]
  mensal <- sim[, .(obitos = .N), keyby = .(mes = as.IDate(format(dt, "%Y-%m-01")))]
  anual <- sim[, .(obitos = .N), keyby = .(ano = year(dt))]
  fwrite(mensal, file.path(dir_fig, "sim_obitos_mama_mensal.csv")); fwrite(anual, file.path(dir_fig, "sim_obitos_mama_anual.csv"))
  log(sprintf("  SIM: %s óbitos femininos por C50, %d-%d (%d com data inválida excluídos)", br(nrow(sim)), min(anual$ano), max(anual$ano), n_inv))
  g <- ggplot(mensal, aes(as.Date(mes), obitos)) + geom_line(colour = AZUL, linewidth = .7) +
    scale_y_continuous(limits = c(0, NA)) +
    labs(title = "Óbitos por câncer de mama em mulheres",
         subtitle = "SIM/DATASUS, causa básica CID-10 C50. Contagens brutas; 2025-2026 são dados preliminares.",
         x = "Mês do óbito", y = "Óbitos por mês") + tema()
  salvar(g, file.path(dir_fig, "fig6_sim_obitos_mama.png"))
}

# ---------------------------------------------------------------- etapa de análise
etapa_analise <- function(saida, washout_meses = 12, janela_final_meses = 12, limite_dias = 730, motor = "duckdb") {
  set.seed(20121122)   # Lei 12.732 de 22/11/2012; nada aqui é aleatório, mas fixa por padrão
  dir_fig <- file.path(saida, "resultados"); dir.create(dir_fig, showWarnings = FALSE)
  linhas <- character()
  log <- function(...) { m <- paste0(...); message(m); linhas <<- c(linhas, m) }
  silencio <- function(...) invisible(NULL)
  regua <- strrep("=", 78); secao <- function(t) { log("\n", regua); log(t); log(regua) }
  F <- function(n) file.path(dir_fig, n)

  secao("AGREGAÇÃO E COORTE")
  ag <- agregar(saida, motor, log = log)
  r <- construir_coorte(saida, washout_meses, janela_final_meses, limite_dias, ag = ag, log = log)
  pac <- r$pac
  pac[, `:=`(uf_res = UF_IBGE[substr(mun_res, 1, 2)], uf_trat = UF_IBGE[substr(mun_est, 1, 2)])]
  arrow::write_parquet(pac, file.path(saida, "coorte_pacientes.parquet"))
  fwrite(r$fluxo, F("fluxo_registros.csv")); saveRDS(r$qualidade, F("qualidade.rds"))

  P <- pac[pop_principal == 1]; S1 <- pac[pop_sens_i == 1]; SEC <- pac[pop_secundario == 1]

  # ---- fluxograma
  fl <- list(periodo = sprintf("%s a %s", format(r$janela$cmp_min, "%m/%Y"), format(r$janela$cmp_max, "%m/%Y")),
             washout = washout_meses, limite = br(limite_dias),
             janela_txt = sprintf("%s-%s", format(r$janela$inicio, "%m/%Y"), format(r$janela$fim, "%m/%Y")),
             reg0 = r$fluxo$registros[1], cns0 = r$fluxo$pacientes[1], reg3 = r$fluxo$registros[4], cns3 = r$fluxo$pacientes[4],
             incid = r$fluxo$pacientes[5], janela_pac = r$fluxo[grepl("janela analisada", etapa), pacientes], coorte = nrow(pac),
             negativo = r$qualidade$intervalo_negativo, acima = r$qualidade$intervalo_acima_limite,
             outra = pac[grupo_finalidade == "Outra", .N], com_grupo = pac[grupo_finalidade != "Outra", .N],
             adj = pac[grupo_finalidade == "Adjuvante", .N], adj_q = nrow(SEC),
             adj_h = pac[grupo_finalidade == "Adjuvante" & hormonioterapia_1a_apac == 1, .N],
             prev_pal = nrow(S1), pal_fora = pac[estrato == "Paliativa não IV", .N],
             pal_nao_iv = pac[estrato == "Paliativa não IV" & estadio_informado == 1, .N],
             pal_sem_est = pac[estrato == "Paliativa não IV" & estadio_informado == 0, .N],
             principal = nrow(P), prev_q = P[estrato == "Prévia" & hormonioterapia_1a_apac == 0, .N],
             prev_h = P[estrato == "Prévia" & hormonioterapia_1a_apac == 1, .N],
             palIV_q = P[estrato == "Paliativa IV" & hormonioterapia_1a_apac == 0, .N],
             palIV_h = P[estrato == "Paliativa IV" & hormonioterapia_1a_apac == 1, .N])
  fig_fluxograma(fl, F("fig0_fluxograma_strobe.png"))
  fwrite(data.table(item = names(fl), valor = vapply(fl, function(v) as.character(v)[1], "")), F("fluxograma_contagens.csv"))

  secao("FLUXO E POPULAÇÕES")
  log(texto_tab(r$fluxo))
  log(sprintf("Coorte de incidentes: %s | finalidade fora dos grupos (excluídas): %s", br(nrow(pac)), br(fl$outra)))
  log(sprintf("Adjuvantes: %s (quimio/alvo %s = secundário; hormônio %s = descritivo)", br(fl$adj), br(fl$adj_q), br(fl$adj_h)))
  log(sprintf("Paliativas fora do principal: %s (estádio 0-III %s; sem estádio informado %s)", br(fl$pal_fora), br(fl$pal_nao_iv), br(fl$pal_sem_est)))
  log(sprintf("DESFECHO PRINCIPAL: %s pacientes", br(nrow(P))))

  # ---- desfecho principal
  secao("DESFECHO PRINCIPAL - terapia sistêmica como 1º tratamento (prévia + paliativa estádio IV)")
  tp <- list(geral = resumo_pop(P), tipo = resumo_pop(P, "tipo_1a_apac"), finalidade = resumo_pop(P, "estrato"),
             tipo_finalidade = resumo_pop(P, c("estrato", "tipo_1a_apac")), ano = resumo_pop(P, "ano_diag"),
             uf_res = resumo_pop(P, "uf_res"), estadio = resumo_pop(P, "estadio_cat"))
  for (k in names(tp)) { log(sprintf("-- por %s", k)); log(texto_tab(tp[[k]])); fwrite(tp[[k]], F(sprintf("principal_%s.csv", k))) }
  s <- fig_serie(P, F("fig1_serie_principal.png"), "Terapia sistêmica como 1º tratamento iniciada após 60 dias - câncer de mama, SUS",
                 "Prévia + paliativa estádio IV")
  log("-- Contrafactual da pandemia (principal)")
  fig_contrafactual(s, F("fig2_contrafactual_principal.png"), "Contrafactual da pandemia - terapia sistêmica como 1º tratamento", log = log)
  fig_km_grupo(P, "tipo_1a_apac", c("Quimio/terapia-alvo" = AZUL, "Hormonioterapia" = LARANJA), F("fig3a_km_principal_tipo.png"),
               "Tempo até a terapia sistêmica (1º tratamento)", "Prévia + paliativa estádio IV", log = log)
  fig_km_grupo(P, "estrato", c("Prévia" = AZUL, "Paliativa IV" = AQUA), F("fig3b_km_principal_finalidade.png"),
               "Tempo até a terapia sistêmica (1º tratamento)", "Prévia + paliativa estádio IV", log = log)

  # ---- sensibilidades
  secao("ANÁLISES DE SENSIBILIDADE")
  sens <- list()
  sens[["Principal"]] <- P
  sens[["(i) todas as paliativas, qualquer estádio"]] <- S1
  sens[["(ii) só quimio/terapia-alvo"]] <- P[hormonioterapia_1a_apac == 0]
  sens[["(iii) sem conflito de finalidade na 1ª competência"]] <- P[conflito_1a_cmp == 0]
  for (w in setdiff(c(6, 12, 24), washout_meses)) {
    rw <- construir_coorte(saida, w, janela_final_meses, limite_dias, ag = ag, log = silencio)
    sens[[sprintf("(iv) washout de %d meses", w)]] <- rw$pac[pop_principal == 1]
  }
  rv <- construir_coorte(saida, washout_meses, janela_final_meses, NA, ag = ag, log = silencio)
  sens[["(v) sem o limite de 730 dias"]] <- rv$pac[pop_principal == 1]
  ts_ <- rbindlist(lapply(names(sens), function(k) cbind(definicao = k, resumo_pop(sens[[k]]))))
  log(texto_tab(ts_)); fwrite(ts_, F("sensibilidades.csv"))
  tsl <- rbindlist(lapply(names(sens)[1:4], function(k) cbind(definicao = k, resumo_pop(sens[[k]], "tipo_1a_apac"))))
  log("-- por tipo"); log(texto_tab(tsl)); fwrite(tsl, F("sensibilidades_por_tipo.csv"))

  secao("PRINCIPAL vs. SENSIBILIDADE (i) - efeito das prováveis recidivas")
  cmp <- rbind(cbind(definicao = "Principal", resumo_pop(P, "estrato")),
               cbind(definicao = "Principal", resumo_pop(P)[, estrato := "TOTAL"]),
               cbind(definicao = "Sensibilidade (i)", resumo_pop(S1, "estrato")),
               cbind(definicao = "Sensibilidade (i)", resumo_pop(S1)[, estrato := "TOTAL"]), fill = TRUE)
  log(texto_tab(cmp)); fwrite(cmp, F("comparacao_principal_sens_i.csv"))
  log(sprintf("Diferença no total: %+.1f p.p. (%s vs. %s); mediana %s vs. %s dias",
              resumo_pop(S1)$pct_mais_60d - resumo_pop(P)$pct_mais_60d, pct(mean(S1$mais_60d)), pct(mean(P$mais_60d)),
              median(S1$atraso_dias), median(P$atraso_dias)))
  fig_comparacao(P, S1, F("fig4_principal_vs_sensibilidade_i.png"))

  # ---- secundário e descritivos
  secao("DESFECHO SECUNDÁRIO - tempo até a quimio/terapia-alvo adjuvante (percurso de cuidado, NÃO descumprimento da Lei)")
  t2 <- list(geral = resumo_pop(SEC), estadio = resumo_pop(SEC, "estadio_cat"), ano = resumo_pop(SEC, "ano_diag"))
  for (k in names(t2)) { log(sprintf("-- por %s", k)); log(texto_tab(t2[[k]])); fwrite(t2[[k]], F(sprintf("secundario_%s.csv", k))) }
  fig_km_grupo(SEC[estadio_cat != "Ignorado"], "estadio_cat", c("0-I" = AZUL, "II" = LARANJA, "III" = AQUA, "IV" = AMARELO),
               F("fig5_km_secundario_adjuvante.png"), "Tempo até a quimio/terapia-alvo adjuvante (percurso de cuidado)",
               "Inclui o tempo da cirurgia, não observável. Não é descumprimento da Lei", log = log)

  secao("DESCRITIVOS (misturam indicadores - não usar como descumprimento da Lei)")
  td <- resumo_pop(pac, c("estrato", "tipo_1a_apac"))
  log("-- coorte total de incidentes por estrato e tipo"); log(texto_tab(td)); fwrite(td, F("descritivo_coorte_total.csv"))
  log(sprintf("Coorte total: %s > 60 dias, mediana %d dias (n = %s)", pct(mean(pac$mais_60d)), as.integer(median(pac$atraso_dias)), br(nrow(pac))))

  secao("QUALIDADE DOS DADOS")
  q <- r$qualidade
  for (v in c("datas_dt_diag", "datas_dt_trat")) {
    x <- q[[v]]
    log(sprintf("  %s: vazia %s | inválida %s | antes de 2000 %s (%s) | depois da competência %s (%s)", sub("datas_", "", v),
                br(x["vazia"]), br(x["invalida"]), br(x["antes_2000"]), pct(x["antes_2000"] / x["total"], 2), br(x["depois_cmp"]), pct(x["depois_cmp"] / x["total"], 2)))
  }
  log(sprintf("  CNS com registros F e M: %s | pacientes com >1 data de diagnóstico: %s", pct(q$cns_com_sexo_discordante, 2), pct(q$pac_varios_diag)))

  secao("SIM")
  fig_sim(saida, dir_fig, log = log)
  writeLines(linhas, file.path(dir_fig, "resumo.txt"), useBytes = TRUE)
  message("\nPronto. Resultados em: ", normalizePath(dir_fig))
  invisible(list(pac = pac, sens = sens, fl = fl))
}
